# OneDay 应用内反馈接收服务（Cloudflare Worker）

配合 OneDay iOS 端原生「意见反馈」页使用，免费额度每天 10 万次请求，零服务器运维。

## 3 分钟部署步骤

1. 进入本目录并部署：
   ```bash
   cd Scripts/feedback-worker
   npx wrangler login
   npx wrangler deploy
   ```
   部署后会得到类似 `https://oneday-feedback-worker.<your-subdomain>.workers.dev` 的地址。

2. 按需配置一个或多个通知通道（可多选，互不冲突）：
   ```bash
   # 飞书群机器人（推荐，实时卡片通知）
   npx wrangler secret put FEISHU_WEBHOOK_URL

   # 钉钉群机器人
   npx wrangler secret put DINGTALK_WEBHOOK_URL

   # 自动创建 GitHub Issue
   npx wrangler secret put GITHUB_TOKEN
   npx wrangler secret put GITHUB_REPO   # 例如 yyyyymmmmm/oneday-app

   # 邮件接收（含截图附件，使用 Resend）
   npx wrangler secret put RESEND_API_KEY
   npx wrangler secret put NOTIFY_EMAIL

   # 可选：接口校验 Token（防刷）
   npx wrangler secret put FEEDBACK_APP_TOKEN
   ```

3. 在 iOS 工程 `Info.plist` 中填入 Worker 地址（与可选 Token）：
   - `OneDayFeedbackEndpointURL`: 你的 Worker URL
   - `OneDayFeedbackAppToken`: （可选）与 `FEEDBACK_APP_TOKEN` 一致

未配置 `OneDayFeedbackEndpointURL` 时，App 会自动平滑降级为系统邮件 / 一键复制脱敏报告 / GitHub Issues 提交，不会报错卡死。
