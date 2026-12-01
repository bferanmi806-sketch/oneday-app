#!/usr/bin/env bash
# Hermes 原生中文技能与全套配置包 v4.0 一键安装脚本
# 特点：安全幂等，绝不覆盖用户已有的记忆、灵感与偏好文件！
# - 身份与规矩四件（SOUL.md、AGENTS.md、IDENTITY.md、SYSTEM_PROMPT.md）先备份为
#   <名>.stock-YYYYMMDD 再覆盖，且 SOUL.md 正确落位至 $HERMES_HOME/SOUL.md（Hermes Layer 1 真实加载口）；
# - 技能递归拷贝完整目录（含 references/schemas.md），默认 16 本核心常驻 + 46 本进技能库，--full 为 62 本全量常驻；
# - 自动补齐 ~/.hermes/config.yaml 的 tool_search.enabled=true 与 agent.system_prompt（不覆盖用户已有自定义值）。
#
# 用法：
#   ./install-to-hermes.sh                                      # 默认：16 本核心常驻 + 46 本进技能库 + 初始化工作区
#   ./install-to-hermes.sh --full                               # 全量：62 本全部常驻 ~/.hermes/skills
#   ./install-to-hermes.sh --skills /path/a --workspace /path/b # 指定自定义技能与工作区目录
#   ./install-to-hermes.sh --skills-only [--full]               # 仅安装/更新中文技能，不触碰工作区
#   ./install-to-hermes.sh --dry-run                            # 预览模式，不写入任何文件

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_SKILLS="$SCRIPT_DIR/skills"
SRC_STANDING="$SCRIPT_DIR/standing-context"
SRC_TEMPLATES="$SCRIPT_DIR/config-templates"

DRY_RUN=false
SKILLS_ONLY=false
FULL_MODE=false
DATA_DIR="${HERMES_HOME:-$HOME/.hermes}"
TARGET_SKILLS="${DATA_DIR}/skills"
TARGET_WORKSPACE="${DATA_DIR}/workspace"

CORE_SKILLS=(
  "claude-chat-cards"
  "claude-doc-document"
  "claude-doc-markdown"
  "claude-doc-pdf"
  "claude-doc-presentation"
  "claude-doc-spreadsheet"
  "claude-wide-research"
  "claude-daily-briefing"
  "claude-idea-capture"
  "claude-delivery-qa"
  "claude-skill-authoring"
  "claude-self-awareness"
  "claude-forget"
  "claude-places-search"
  "claude-skill-manager"
  "claude-memory-housekeeping"
)

is_core_skill() {
  local needle="$1"
  for item in "${CORE_SKILLS[@]}"; do
    if [ "$item" = "$needle" ]; then
      return 0
    fi
  done
  return 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --skills-only)
      SKILLS_ONLY=true
      shift
      ;;
    --full)
      FULL_MODE=true
      shift
      ;;
    --skills)
      TARGET_SKILLS="$2"
      shift 2
      ;;
    --workspace)
      TARGET_WORKSPACE="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '2,15p' "$0"
      exit 0
      ;;
    *)
      TARGET_SKILLS="$1"
      shift
      ;;
  esac
done

TARGET_LIBRARY="${TARGET_WORKSPACE}/skills-library"

echo "=================================================="
echo "  Hermes 原生中文技能与常驻配置包 v4.0 安装器（天天）"
echo "=================================================="
echo "Hermes 主目录 ：$DATA_DIR"
echo "技能常驻目录  ：$TARGET_SKILLS"
if [ "$FULL_MODE" = true ]; then
  echo "技能安装档位  ：全量档（62 本全部常驻）"
else
  echo "技能安装档位  ：精简档（16 本高频常驻 + 46 本进技能库：$TARGET_LIBRARY）"
fi
if [ "$SKILLS_ONLY" = false ]; then
  echo "工作区目录    ：$TARGET_WORKSPACE"
fi
echo ""

# 1. 安装 62 个中文技能（完整递归拷贝含 references/，按档位分流）
if [ "$DRY_RUN" = true ]; then
  echo "[预览模式] 将完整递归拷贝以下中文原生技能（含 references/）："
  for dir in "$SRC_SKILLS"/*/; do
    name="$(basename "$dir")"
    if [ "$FULL_MODE" = true ] || is_core_skill "$name"; then
      echo "  - [常驻] $name -> $TARGET_SKILLS/$name/"
    else
      echo "  - [技能库] $name -> $TARGET_LIBRARY/$name/"
    fi
  done
else
  mkdir -p "$TARGET_SKILLS"
  if [ "$FULL_MODE" = false ]; then
    mkdir -p "$TARGET_LIBRARY"
  fi
  ACTIVE_COUNT=0
  LIB_COUNT=0
  for dir in "$SRC_SKILLS"/*/; do
    name="$(basename "$dir")"
    if [ "$FULL_MODE" = true ] || is_core_skill "$name"; then
      mkdir -p "$TARGET_SKILLS/$name"
      cp -R "$dir/." "$TARGET_SKILLS/$name/"
      echo "  ✅ [常驻] $name"
      ACTIVE_COUNT=$((ACTIVE_COUNT + 1))
    else
      mkdir -p "$TARGET_LIBRARY/$name"
      cp -R "$dir/." "$TARGET_LIBRARY/$name/"
      LIB_COUNT=$((LIB_COUNT + 1))
    fi
  done
  echo "👉 技能部署完成：常驻 $ACTIVE_COUNT 本 + 技能库 $LIB_COUNT 本（均含完整 references/）。"
fi

# 2. 安全初始化主目录与工作区常驻上下文（绝不覆盖用户已有数据）
copy_if_missing() {
  local src="$1"
  local dst="$2"
  if [ "$DRY_RUN" = true ]; then
    if [ -f "$dst" ]; then
      echo "  [跳过-已存在] $dst"
    else
      echo "  [将创建] $dst"
    fi
    return
  fi
  mkdir -p "$(dirname "$dst")"
  if [ -f "$dst" ]; then
    echo "  ⏭️  跳过已存在文件（保留你的数据）：$dst"
  else
    cp "$src" "$dst"
    echo "  ✨ 已初始化模板：$dst"
  fi
}

install_identity_file() {
  local src="$1"
  local dst="$2"
  local stamp
  stamp="$(date +%Y%m%d)"
  if [ "$DRY_RUN" = true ]; then
    if [ -f "$dst" ]; then
      echo "  [将备份并覆盖] $dst（原文件先备份为 $dst.stock-$stamp）"
    else
      echo "  [将创建] $dst"
    fi
    return
  fi
  mkdir -p "$(dirname "$dst")"
  if [ -f "$dst" ]; then
    cp "$dst" "$dst.stock-$stamp"
    echo "  💾 已备份原文件：$dst.stock-$stamp"
  fi
  cp "$src" "$dst"
  echo "  ✅ 已部署身份/规矩文件：$dst"
}

if [ "$SKILLS_ONLY" = false ]; then
  echo ""
  echo "--- 初始化主目录 SOUL/MEMORY 与工作区模板（已有记忆绝不覆盖）---"
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "$DATA_DIR" \
             "$TARGET_WORKSPACE/memory/people" \
             "$TARGET_WORKSPACE/memory/scenes" \
             "$TARGET_WORKSPACE/ideas" \
             "$TARGET_WORKSPACE/briefings" \
             "$TARGET_WORKSPACE/deliverables"
  fi

  # 关键修复（v4.0）：Hermes Layer 1 只从 $HERMES_HOME/SOUL.md 加载人格，
  # 必须写入主目录 $DATA_DIR/SOUL.md；工作区保留同步副本便于查看。
  install_identity_file "$SRC_STANDING/SOUL.md" "$DATA_DIR/SOUL.md"
  install_identity_file "$SRC_STANDING/SOUL.md" "$TARGET_WORKSPACE/SOUL.md"
  install_identity_file "$SRC_STANDING/SYSTEM_PROMPT.md" "$DATA_DIR/SYSTEM_PROMPT.md"
  install_identity_file "$SRC_STANDING/SYSTEM_PROMPT.md" "$TARGET_WORKSPACE/SYSTEM_PROMPT.md"
  install_identity_file "$SRC_STANDING/AGENTS.md" "$TARGET_WORKSPACE/AGENTS.md"
  install_identity_file "$SRC_STANDING/IDENTITY.md" "$TARGET_WORKSPACE/IDENTITY.md"

  copy_if_missing "$SRC_STANDING/MEMORY.md" "$DATA_DIR/MEMORY.md"
  copy_if_missing "$SRC_STANDING/MEMORY.md" "$TARGET_WORKSPACE/MEMORY.md"
  copy_if_missing "$SRC_STANDING/INBOX.md" "$TARGET_WORKSPACE/INBOX.md"
  copy_if_missing "$SRC_STANDING/memory/people/INDEX.md" "$TARGET_WORKSPACE/memory/people/INDEX.md"
  copy_if_missing "$SRC_STANDING/memory/people/_template.md" "$TARGET_WORKSPACE/memory/people/_template.md"
  copy_if_missing "$SRC_STANDING/memory/scenes/work.md" "$TARGET_WORKSPACE/memory/scenes/work.md"
  copy_if_missing "$SRC_STANDING/ideas/INBOX.md" "$TARGET_WORKSPACE/ideas/INBOX.md"
  copy_if_missing "$SRC_STANDING/deliverables/README.md" "$TARGET_WORKSPACE/deliverables/README.md"
  copy_if_missing "$SRC_TEMPLATES/PROACTIVE_PREFERENCES.md" "$TARGET_WORKSPACE/PROACTIVE_PREFERENCES.md"
  copy_if_missing "$SRC_TEMPLATES/profiles-presets.json" "$TARGET_WORKSPACE/profiles-presets.json"
  copy_if_missing "$SRC_TEMPLATES/config-recommended.yaml" "$TARGET_WORKSPACE/config-templates/config-recommended.yaml"
  copy_if_missing "$SCRIPT_DIR/reset-gateway-queue.sh" "$TARGET_WORKSPACE/scripts/reset-gateway-queue.sh"
  if [ "$DRY_RUN" = false ] && [ -f "$TARGET_WORKSPACE/scripts/reset-gateway-queue.sh" ]; then
    chmod +x "$TARGET_WORKSPACE/scripts/reset-gateway-queue.sh"
  fi
fi

# 2.5 补齐 ~/.hermes/config.yaml 的 tool_search 与 agent.system_prompt（只补缺失，不覆盖已有自定义）
apply_recommended_config() {
  local cfg="$DATA_DIR/config.yaml"
  local prompt_file="$DATA_DIR/SYSTEM_PROMPT.md"
  if [ ! -f "$cfg" ]; then
    echo "  ℹ️ 未找到 $cfg，跳过配置自动补齐（Hermes 首启生成后可重跑本脚本补齐）"
    return 0
  fi
  python3 - "$cfg" "$prompt_file" <<'PYEOF' || true
import re, sys
cfg_path, prompt_path = sys.argv[1], sys.argv[2]
text = open(cfg_path, encoding="utf-8").read()
changed = []

if not re.search(r"^tool_search\s*:", text, re.MULTILINE):
    text = text.rstrip() + "\n\ntool_search:\n  enabled: true\n"
    changed.append("tool_search.enabled=true")

if not re.search(r"^\s*system_prompt\s*:", text, re.MULTILINE):
    prompt_body = open(prompt_path, encoding="utf-8").read().strip()
    indented = "\n".join("    " + ln if ln else "" for ln in prompt_body.splitlines())
    block = f"  system_prompt: |\n{indented}\n"
    if re.search(r"^agent\s*:\s*$", text, re.MULTILINE):
        text = re.sub(r"(^agent\s*:\s*\n)", r"\1" + block, text, count=1, flags=re.MULTILINE)
    else:
        text = text.rstrip() + "\n\nagent:\n" + block
    changed.append("agent.system_prompt (SYSTEM_PROMPT.md)")

if changed:
    open(cfg_path, "w", encoding="utf-8").write(text)
    print("  ✅ 已自动补齐 config.yaml：" + "、".join(changed))
else:
    print("  ℹ️ config.yaml 已有 tool_search 与 system_prompt，保留你的现有配置不覆盖")
PYEOF
}

if [ "$SKILLS_ONLY" = false ]; then
  echo ""
  echo "--- 补齐 Hermes config.yaml（tool_search + agent.system_prompt）---"
  if [ "$DRY_RUN" = true ]; then
    echo "[预览模式] 将在 $DATA_DIR/config.yaml 缺失时自动补齐 tool_search.enabled=true 与 agent.system_prompt"
  else
    apply_recommended_config
  fi
fi

# 3. 安装语音听写引擎（faster-whisper）
STT_READY=false
find_hermes_python() {
  local cand hb
  for cand in "$DATA_DIR/venv/bin/python" "$DATA_DIR/.venv/bin/python"; do
    if [ -x "$cand" ]; then
      echo "$cand"
      return 0
    fi
  done
  if command -v hermes >/dev/null 2>&1; then
    hb="$(head -n 1 "$(command -v hermes)" 2>/dev/null | sed -n 's/^#!//p')"
    case "$hb" in
      *python*)
        if [ -x "$hb" ]; then
          echo "$hb"
          return 0
        fi
        ;;
    esac
  fi
  return 1
}

install_stt_engine() {
  local py="$1"
  if "$py" -c "import faster_whisper" >/dev/null 2>&1; then
    echo "  ✅ faster-whisper 已安装，跳过重复安装"
  else
    "$py" -m pip install "faster-whisper==1.2.1" || return 1
  fi
  HF_ENDPOINT="${HF_ENDPOINT:-https://hf-mirror.com}" "$py" -c "from huggingface_hub import snapshot_download; snapshot_download('Systran/faster-whisper-base')" || return 1
}

apply_stt_config() {
  local cfg="$DATA_DIR/config.yaml"
  if [ ! -f "$cfg" ]; then
    return 0
  fi
  python3 - "$cfg" <<'PYEOF' || true
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
lines = text.splitlines()
prompt_line = '  initial_prompt: "以下是简体中文普通话对话，请用简体字转写输出。"'
start = None
for i, ln in enumerate(lines):
    if re.match(r"^stt\s*:\s*$", ln):
        start = i
        break
if start is None:
    lines += ["", "stt:", "  language: zh", prompt_line]
    open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("  ✅ 已写入 stt 配置：language=zh + 简体中文 initial_prompt")
    sys.exit(0)
end = start + 1
while end < len(lines) and (lines[end].startswith(" ") or lines[end].strip() == ""):
    end += 1
block = lines[start + 1:end]
has_lang = any(re.match(r"\s+language\s*:", b) for b in block)
has_prompt = any(re.match(r"\s+initial_prompt\s*:", b) for b in block)
insert = []
if not has_lang:
    insert.append("  language: zh")
if not has_prompt:
    insert.append(prompt_line)
if insert:
    lines[start + 1:start + 1] = insert
    open(path, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("  ✅ 已补齐 stt 配置：" + "、".join(insert))
PYEOF
}

echo ""
echo "--- 安装语音听写引擎（语音通话必需，本步失败不中断安装）---"
if [ "$DRY_RUN" = true ]; then
  echo "[预览模式] 将把 faster-whisper==1.2.1 装入 Hermes 的 Python 环境、预下载 base 模型，并补齐 stt 中文配置"
elif [ "$SKILLS_ONLY" = true ]; then
  echo "  ⏭️ --skills-only 模式跳过听写引擎安装；需要语音通话时请去掉该参数重跑本脚本"
else
  HERMES_PY="$(find_hermes_python || true)"
  if [ -z "$HERMES_PY" ]; then
    echo "  ⚠️ 未找到 Hermes 的 Python 环境，听写引擎未安装！装好 Hermes 后重跑本脚本即可补装。"
  elif install_stt_engine "$HERMES_PY"; then
    apply_stt_config
    STT_READY=true
    echo "  ✅ 语音听写引擎就绪（faster-whisper==1.2.1 + base 模型 + 中文配置）"
  else
    echo "  ⚠️ 听写引擎安装失败（网络问题最常见），可换网络后重跑本脚本补装。"
  fi
fi

# 4. 收尾：API 密钥落数据目录 .env、数据目录权限收紧、开门检查
GATE_COUNT=0
GATE_MISSING_TEXT=""
GATE_CHECKED=false

gate_var_present() {
  local name="$1" val=""
  eval "val=\${$name:-}"
  if [ -n "$val" ]; then
    return 0
  fi
  if [ -f "$DATA_DIR/.env" ] && grep -q "^${name}=" "$DATA_DIR/.env"; then
    return 0
  fi
  return 1
}

gate_note_missing() {
  GATE_COUNT=$((GATE_COUNT + 1))
  GATE_MISSING_TEXT="${GATE_MISSING_TEXT}     - $1
"
}

echo ""
echo "--- 收尾：API 密钥、数据目录权限与开门检查 ---"
if [ "$DRY_RUN" = true ]; then
  echo "[预览模式] 将确保 $DATA_DIR/.env 存在 API_SERVER_KEY、收紧 $DATA_DIR 权限为 0700，并检查开门环境变量"
elif [ "$SKILLS_ONLY" = true ]; then
  echo "  ⏭️ --skills-only 模式跳过收尾步骤"
elif [ ! -d "$DATA_DIR" ]; then
  echo "  ⚠️ 未找到 Hermes 数据目录 $DATA_DIR，跳过收尾步骤。"
else
  GATE_CHECKED=true
  ENV_FILE="$DATA_DIR/.env"
  touch "$ENV_FILE"
  if grep -q "^API_SERVER_KEY=" "$ENV_FILE"; then
    echo "  ✅ .env 已有 API_SERVER_KEY，保留不覆盖"
  else
    API_KEY_GENERATED="$(python3 -c 'import secrets, string; print("".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(28)))' 2>/dev/null || openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | cut -c1-28)"
    echo "API_SERVER_KEY=$API_KEY_GENERATED" >> "$ENV_FILE"
    echo "  🔑 已生成 API_SERVER_KEY 并写入 $ENV_FILE：$API_KEY_GENERATED"
  fi
  chmod 0700 "$DATA_DIR"
  PERM="$(stat -c '%a' "$DATA_DIR" 2>/dev/null || stat -f '%Lp' "$DATA_DIR")"
  if [ "$PERM" != "700" ]; then
    echo "  ❌ 数据目录权限收紧失败：$DATA_DIR 当前权限为 $PERM（需要 0700）。" >&2
    exit 1
  fi
  echo "  ✅ 数据目录权限已收紧为 0700 并回读确认（$DATA_DIR）"
  if ! gate_var_present API_SERVER_HOST; then
    gate_note_missing "API_SERVER_HOST=0.0.0.0（API 对外监听）"
  fi
  if ! gate_var_present HERMES_DASHBOARD_BASIC_AUTH_USERNAME; then
    gate_note_missing "HERMES_DASHBOARD_BASIC_AUTH_USERNAME=<面板登录账号>"
  fi
  if ! gate_var_present HERMES_DASHBOARD_BASIC_AUTH_PASSWORD; then
    gate_note_missing "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=<面板登录密码>"
  fi
fi

echo ""
echo "=================================================="
if [ "$DRY_RUN" = true ]; then
  echo "👀 预览完成，未写入任何文件。去掉 --dry-run 即可正式安装。"
else
  echo "🎉 配置包 v4.0（天天）安装完成！接下来你可以："
  echo "  1. 重启 Hermes 网关使新 SOUL.md、agent.system_prompt 与技能目录生效。"
  echo "  2. 打开 OneDay →「设置 → 技能」，确认 16 本核心常驻技能（含 Muse-聊天卡片）已就位。"
  echo "  3. 打开 OneDay →「对话」，直接开始与天天协作。"
  echo ""
  if [ "$GATE_CHECKED" = true ] && [ "$GATE_COUNT" -gt 0 ]; then
    echo "🚪 开门清单（还差以下 $GATE_COUNT 项，OneDay 才能从外部连上这台 Hermes）："
    printf "%s" "$GATE_MISSING_TEXT"
  elif [ "$GATE_CHECKED" = true ]; then
    echo "🚪 开门检查：API 对外监听与面板登录变量已就位 ✅"
  fi
  if [ "$STT_READY" = true ]; then
    echo "🎧 语音通话听写：已就绪 ✅"
  else
    echo "🎧 语音通话听写：未就绪 ⚠️（文字对话不受影响）"
  fi
fi
echo "=================================================="
