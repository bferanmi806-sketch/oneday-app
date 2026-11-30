/**
 * OneDay Feedback Intake Cloudflare Worker (Scheme A)
 *
 * Receives native iOS in-app feedback payloads and fans out to whichever
 * notification channels you configure via Worker Secrets:
 *   - FEISHU_WEBHOOK_URL   (Feishu / Lark group bot webhook)
 *   - DINGTALK_WEBHOOK_URL (DingTalk group bot webhook)
 *   - GITHUB_TOKEN + GITHUB_REPO (auto-create labeled GitHub Issue, e.g. "yyyyymmmmm/oneday-app")
 *   - RESEND_API_KEY + NOTIFY_EMAIL (send email via Resend)
 *
 * Optional security secret:
 *   - FEEDBACK_APP_TOKEN   (matched against X-OneDay-Feedback-Token header)
 */

const MAX_BODY_BYTES = 2_500_000; // ~2.5 MB (covers text + up to 3 compressed screenshots)

const CATEGORY_META = {
  bug: { label: "使用问题", color: "red", githubLabel: "bug" },
  feature: { label: "功能建议", color: "blue", githubLabel: "enhancement" },
  connection: { label: "连接异常", color: "orange", githubLabel: "connection" },
  other: { label: "其他反馈", color: "grey", githubLabel: "feedback" },
};

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type, X-OneDay-Client, X-OneDay-Feedback-Token",
    },
  });
}

function generateTicketId() {
  const now = new Date();
  const ymd = now.toISOString().slice(0, 10).replace(/-/g, "");
  const rand = crypto.randomUUID().slice(0, 4).toUpperCase();
  return `OD-${ymd}-${rand}`;
}

function formatDiagnosticsMarkdown(diag) {
  if (!diag) return "_用户未附带诊断信息_";
  const lines = [
    `- **App 版本**：OneDay v${diag.appVersion || "?"} (${diag.buildNumber || "?"})`,
    `- **系统版本**：${diag.iosVersion || "?"}`,
    `- **设备型号**：${diag.deviceModel || "?"}`,
    `- **语言区域**：${diag.localeIdentifier || "?"}`,
    `- **服务器状态**：${diag.serverConfigured ? "已配置（已脱敏）" : "未配置"}`,
    `- **当前模型**：${diag.activeModelLabel || "未选择"}`,
    `- **崩溃记录数**：${diag.recentCrashCount ?? 0}`,
  ];
  if (Array.isArray(diag.recentCrashSummaries) && diag.recentCrashSummaries.length > 0) {
    lines.push("", "**近期崩溃摘要：**", ...diag.recentCrashSummaries.map((s) => `- ${s}`));
  }
  if (Array.isArray(diag.recentTraceLines) && diag.recentTraceLines.length > 0) {
    lines.push("", "**近期聊天诊断留痕：**", ...diag.recentTraceLines.map((s) => `- \`${s}\``));
  }
  return lines.join("\n");
}

async function sendToFeishu(webhookUrl, ticketId, payload, meta) {
  const diagText = payload.diagnostics
    ? `v${payload.diagnostics.appVersion} (${payload.diagnostics.buildNumber}) · ${payload.diagnostics.iosVersion} · ${payload.diagnostics.deviceModel}`
    : "未附带诊断信息";
  const card = {
    msg_type: "interactive",
    card: {
      header: {
        title: { tag: "plain_text", content: `[OneDay ${meta.label}] ${ticketId}` },
        template: meta.color,
      },
      elements: [
        {
          tag: "markdown",
          content: `**反馈内容**\n${payload.message}`,
        },
        {
          tag: "markdown",
          content: [
            `**联系方式**：${payload.contact || "未填写"}`,
            `**截图数量**：${Array.isArray(payload.screenshots) ? payload.screenshots.length : 0} 张`,
            `**环境摘要**：${diagText}`,
          ].join("\n"),
        },
      ],
    },
  };
  await fetch(webhookUrl, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(card),
  });
}

async function sendToDingTalk(webhookUrl, ticketId, payload, meta) {
  const text = [
    `### [OneDay ${meta.label}] ${ticketId}`,
    "",
    payload.message,
    "",
    `- **联系方式**：${payload.contact || "未填写"}`,
    `- **截图数量**：${Array.isArray(payload.screenshots) ? payload.screenshots.length : 0}`,
    payload.diagnostics
      ? `- **版本环境**：v${payload.diagnostics.appVersion} (${payload.diagnostics.buildNumber}) / ${payload.diagnostics.iosVersion} / ${payload.diagnostics.deviceModel}`
      : "- **版本环境**：未附带",
  ].join("\n");

  await fetch(webhookUrl, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      msgtype: "markdown",
      markdown: { title: `OneDay 反馈 ${ticketId}`, text },
    }),
  });
}

async function createGitHubIssue(env, ticketId, payload, meta) {
  const titleSnippet = payload.message.replace(/\s+/g, " ").slice(0, 48);
  const body = [
    `> 反馈编号：\`${ticketId}\` · 分类：**${meta.label}** · 来源：OneDay iOS 应用内反馈`,
    "",
    "### 用户描述",
    payload.message,
    "",
    payload.contact ? `**联系方式**：${payload.contact}` : "_未留联系方式_",
    "",
    Array.isArray(payload.screenshots) && payload.screenshots.length > 0
      ? `_附带 ${payload.screenshots.length} 张截图（如需查看原图可配置 R2 对象存储）_`
      : "",
    "",
    "<details>",
    "<summary>脱敏诊断信息</summary>",
    "",
    formatDiagnosticsMarkdown(payload.diagnostics),
    "",
    "</details>",
  ]
    .filter(Boolean)
    .join("\n");

  await fetch(`https://api.github.com/repos/${env.GITHUB_REPO}/issues`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.GITHUB_TOKEN}`,
      Accept: "application/vnd.github+json",
      "User-Agent": "OneDay-Feedback-Worker",
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      title: `[${meta.label}] ${titleSnippet} (${ticketId})`,
      body,
      labels: ["user-feedback", meta.githubLabel],
    }),
  });
}

async function sendViaResend(env, ticketId, payload, meta) {
  const attachments = (payload.screenshots || []).slice(0, 3).map((img, i) => ({
    filename: img.filename || `screenshot-${i + 1}.jpg`,
    content: img.base64Data,
  }));
  const text = [
    `反馈编号：${ticketId}`,
    `反馈类型：${meta.label}`,
    `联系方式：${payload.contact || "未填写"}`,
    "",
    "反馈正文：",
    payload.message,
    "",
    "脱敏诊断信息：",
    formatDiagnosticsMarkdown(payload.diagnostics),
  ].join("\n");

  await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      from: env.RESEND_FROM || "OneDay Feedback <onboarding@resend.dev>",
      to: [env.NOTIFY_EMAIL],
      subject: `[OneDay ${meta.label}] ${ticketId}`,
      text,
      attachments,
    }),
  });
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return jsonResponse({ ok: true }, 204);
    }
    if (request.method !== "POST") {
      return jsonResponse({ ok: false, error: "Method Not Allowed" }, 405);
    }

    if (env.FEEDBACK_APP_TOKEN) {
      const incoming = request.headers.get("X-OneDay-Feedback-Token") || "";
      if (incoming !== env.FEEDBACK_APP_TOKEN) {
        return jsonResponse({ ok: false, error: "Unauthorized" }, 401);
      }
    }

    const contentLength = Number(request.headers.get("Content-Length") || 0);
    if (contentLength > MAX_BODY_BYTES) {
      return jsonResponse({ ok: false, error: "Payload Too Large" }, 413);
    }

    let payload;
    try {
      payload = await request.json();
    } catch {
      return jsonResponse({ ok: false, error: "Invalid JSON" }, 400);
    }

    if (!payload || typeof payload.message !== "string" || payload.message.trim().length < 2) {
      return jsonResponse({ ok: false, error: "Message is required" }, 400);
    }

    const meta = CATEGORY_META[payload.category] || CATEGORY_META.other;
    const ticketId = generateTicketId();

    const tasks = [];
    if (env.FEISHU_WEBHOOK_URL) {
      tasks.push(sendToFeishu(env.FEISHU_WEBHOOK_URL, ticketId, payload, meta));
    }
    if (env.DINGTALK_WEBHOOK_URL) {
      tasks.push(sendToDingTalk(env.DINGTALK_WEBHOOK_URL, ticketId, payload, meta));
    }
    if (env.GITHUB_TOKEN && env.GITHUB_REPO) {
      tasks.push(createGitHubIssue(env, ticketId, payload, meta));
    }
    if (env.RESEND_API_KEY && env.NOTIFY_EMAIL) {
      tasks.push(sendViaResend(env, ticketId, payload, meta));
    }

    await Promise.allSettled(tasks);
    return jsonResponse({ ok: true, ticket_id: ticketId }, 200);
  },
};
