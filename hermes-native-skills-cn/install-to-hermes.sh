#!/usr/bin/env bash
# Hermes 原生中文技能与全套配置包 v3.7 一键安装脚本
# 特点：安全幂等，绝不覆盖用户已有的记忆、目标、灵感与偏好文件！
# 例外：身份/规矩三件（SOUL.md、AGENTS.md、IDENTITY.md）部署时先把已有文件
# 备份为 <名>.stock-YYYYMMDD 再覆盖——Hermes 首启自带原装 SOUL，只补缺失
# 永远装不上本包人格（v3.5 实测教训）。
#
# 用法：
#   ./install-to-hermes.sh                                      # 默认安装技能到 ~/.hermes/skills，初始化工作区到 ~/.hermes/workspace
#   ./install-to-hermes.sh --skills /path/a --workspace /path/b # 指定自定义技能与工作区目录
#   ./install-to-hermes.sh --skills-only                        # 仅安装/更新 62 个中文技能，不触碰工作区
#   ./install-to-hermes.sh --dry-run                            # 预览模式，不写入任何文件

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_SKILLS="$SCRIPT_DIR/skills"
SRC_STANDING="$SCRIPT_DIR/standing-context"
SRC_TEMPLATES="$SCRIPT_DIR/config-templates"

DRY_RUN=false
SKILLS_ONLY=false
TARGET_SKILLS="${HOME}/.hermes/skills"
TARGET_WORKSPACE="${HOME}/.hermes/workspace"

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
    --skills)
      TARGET_SKILLS="$2"
      shift 2
      ;;
    --workspace)
      TARGET_WORKSPACE="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '2,10p' "$0"
      exit 0
      ;;
    *)
      TARGET_SKILLS="$1"
      shift
      ;;
  esac
done

echo "=================================================="
echo "  Hermes 原生中文技能与常驻配置包 v3.7 安装器"
echo "=================================================="
echo "技能目标目录  ：$TARGET_SKILLS"
if [ "$SKILLS_ONLY" = false ]; then
  echo "工作区目标目录：$TARGET_WORKSPACE"
fi
echo ""

# 1. 安装 62 个中文技能（核心常驻＋技能库由 Hermes/技能管理员分流）
if [ "$DRY_RUN" = true ]; then
  echo "[预览模式] 将安装/更新以下中文原生技能："
  for dir in "$SRC_SKILLS"/*/; do
    echo "  - $(basename "$dir") -> $TARGET_SKILLS/$(basename "$dir")/SKILL.md"
  done
else
  mkdir -p "$TARGET_SKILLS"
  SKILL_COUNT=0
  for dir in "$SRC_SKILLS"/*/; do
    name="$(basename "$dir")"
    mkdir -p "$TARGET_SKILLS/$name"
    cp "$dir/SKILL.md" "$TARGET_SKILLS/$name/SKILL.md"
    echo "  ✅ 已安装技能：$name"
    SKILL_COUNT=$((SKILL_COUNT + 1))
  done
  echo "👉 共安装/更新 $SKILL_COUNT 个中文原生技能。"
fi

# 2. 安全初始化工作区常驻上下文、灵感/交付物模板（绝不覆盖已有文件）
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

# 身份/规矩文件专用：先备份已有文件为 <名>.stock-YYYYMMDD，再覆盖部署。
# Hermes 首启会自带一份原装 SOUL.md 占位，用 copy_if_missing 永远装不上本包人格。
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
  echo "--- 初始化工作区记忆、人脉、灵感与交付物目录（已有文件绝不覆盖）---"
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "$TARGET_WORKSPACE/memory/people" \
             "$TARGET_WORKSPACE/memory/scenes" \
             "$TARGET_WORKSPACE/ideas" \
             "$TARGET_WORKSPACE/briefings" \
             "$TARGET_WORKSPACE/deliverables"
  fi

  install_identity_file "$SRC_STANDING/SOUL.md" "$TARGET_WORKSPACE/SOUL.md"
  install_identity_file "$SRC_STANDING/AGENTS.md" "$TARGET_WORKSPACE/AGENTS.md"
  install_identity_file "$SRC_STANDING/IDENTITY.md" "$TARGET_WORKSPACE/IDENTITY.md"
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

# 3. 安装语音听写引擎（faster-whisper）：语音通话靠它把声音转成文字，没装助手听不见声音。
#    本步失败只大声警告、不中断安装（文字聊天不受影响）；重跑本脚本可补装，已装部分自动跳过。
STT_READY=false
find_hermes_python() {
  local cand hb
  for cand in "$HOME/.hermes/venv/bin/python" "$HOME/.hermes/.venv/bin/python"; do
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
  # 预下载 base 模型到 HuggingFace 缓存（默认走国内镜像 hf-mirror；失败可设 HF_ENDPOINT=https://huggingface.co 换官方源重试）
  HF_ENDPOINT="${HF_ENDPOINT:-https://hf-mirror.com}" "$py" -c "from huggingface_hub import snapshot_download; snapshot_download('Systran/faster-whisper-base')" || return 1
}

apply_stt_config() {
  # 只补缺失项：用户已有的 stt 配置一律不覆盖，只提示。
  local cfg="$HOME/.hermes/config.yaml"
  if [ ! -f "$cfg" ]; then
    echo "  ℹ️ 未找到 $cfg，跳过听写配置（Hermes 首次启动生成配置后可重跑本脚本补齐）"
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
else:
    print("  ℹ️ stt.language 与 stt.initial_prompt 已存在，保留你的现有配置不覆盖")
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
    echo "  ⚠️⚠️ 未找到 Hermes 的 Python 环境，听写引擎未安装！语音通话时助手将听不见声音。"
    echo "       装好 Hermes 后重跑本脚本即可补装，或手动执行：<Hermes 的 python> -m pip install faster-whisper==1.2.1"
  elif install_stt_engine "$HERMES_PY"; then
    apply_stt_config
    STT_READY=true
    echo "  ✅ 语音听写引擎就绪（faster-whisper==1.2.1 + base 模型 + 中文配置）"
  else
    echo "  ⚠️⚠️ 听写引擎安装失败（网络问题最常见）：语音通话时助手将听不见声音！"
    echo "       可换网络后重跑本脚本（已装部分会自动跳过），或手动安装 faster-whisper==1.2.1 后重试。"
  fi
fi

# 4. 收尾：API 密钥落数据目录 .env、数据目录权限收紧、开门检查。
#    - App「密码登录」后走 /api/env/reveal 换取 API 密钥，只认数据目录 .env 里的
#      API_SERVER_KEY 行；没这行，登录判失败（v3.5 新人模拟实测）。
#    - 数据目录权限过松（0707 等）时 Hermes 以 unsafe_control_permissions 拒绝
#      执行全部定时任务，必须收紧到 0700 并回读校验。
#    - API_SERVER_HOST 与面板 basic auth 属于 Hermes 容器/进程的环境变量，
#      本脚本设不了：能判定就报 OK，判定缺失就在结尾打印「开门清单」，不静默跳过。
DATA_DIR="${HERMES_HOME:-$HOME/.hermes}"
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
  echo "[预览模式] 将确保 $DATA_DIR/.env 存在 API_SERVER_KEY 行（缺失时生成 28 位密钥写入并提示保存）、将 $DATA_DIR 权限收紧为 0700 并回读校验，并检查开门所需的环境变量"
elif [ "$SKILLS_ONLY" = true ]; then
  echo "  ⏭️ --skills-only 模式跳过收尾步骤；需要 App 连接这台 Hermes 时请去掉该参数重跑本脚本"
elif [ ! -d "$DATA_DIR" ]; then
  echo "  ⚠️ 未找到 Hermes 数据目录 $DATA_DIR（Hermes 似乎尚未安装或未首启），跳过收尾步骤；装好后重跑本脚本补齐。"
else
  GATE_CHECKED=true
  ENV_FILE="$DATA_DIR/.env"
  touch "$ENV_FILE"
  if grep -q "^API_SERVER_KEY=" "$ENV_FILE"; then
    echo "  ✅ .env 已有 API_SERVER_KEY，保留不覆盖"
  else
    # 注意：不能用 tr </dev/urandom | head -c N 生成——pipefail 下 head 关管会让 tr 吃 SIGPIPE 把整个脚本打死（实测 exit 141）
    API_KEY_GENERATED="$(python3 -c 'import secrets, string; print("".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(28)))' 2>/dev/null || openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | cut -c1-28)"
    echo "API_SERVER_KEY=$API_KEY_GENERATED" >> "$ENV_FILE"
    echo "  🔑 已生成 API_SERVER_KEY 并写入 $ENV_FILE："
    echo "     API_SERVER_KEY=$API_KEY_GENERATED"
    echo "     请立刻把这串密钥保存到你的密码库——OneDay 登录换钥与接口调用都要用它，丢了只能重跑本脚本再生成。"
  fi
  chmod 0700 "$DATA_DIR"
  PERM="$(stat -c '%a' "$DATA_DIR" 2>/dev/null || stat -f '%Lp' "$DATA_DIR")"
  if [ "$PERM" != "700" ]; then
    echo "  ❌ 数据目录权限收紧失败：$DATA_DIR 当前权限为 $PERM（需要 0700）。" >&2
    echo "     权限过松时 Hermes 会以 unsafe_control_permissions 拒绝执行全部定时任务，请手动执行：chmod 0700 $DATA_DIR" >&2
    exit 1
  fi
  echo "  ✅ 数据目录权限已收紧为 0700 并回读确认（$DATA_DIR）"
  if ! gate_var_present API_SERVER_HOST; then
    gate_note_missing "API_SERVER_HOST=0.0.0.0（API 对外监听；不设的话 OneDay 从外部连不上这台 Hermes）"
  fi
  if ! gate_var_present HERMES_DASHBOARD_BASIC_AUTH_USERNAME; then
    gate_note_missing "HERMES_DASHBOARD_BASIC_AUTH_USERNAME=<面板登录账号>（OneDay 密码登录要用）"
  fi
  if ! gate_var_present HERMES_DASHBOARD_BASIC_AUTH_PASSWORD; then
    gate_note_missing "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=<面板登录密码>（OneDay 密码登录要用）"
  fi
fi

echo ""
echo "=================================================="
if [ "$DRY_RUN" = true ]; then
  echo "👀 预览完成，未写入任何文件。去掉 --dry-run 即可正式安装。"
else
  echo "🎉 文件初始化完成！接下来你可以："
  echo ""
  echo "  1. 确认 ~/.hermes/config.yaml 已开启 tool_search（见 config-templates/config-recommended.yaml），避免接入大型连接器时撑爆上下文。
  2. 打开 OneDay →「定时」，按 config-templates/cron-presets.json 启用 5 个中文定时任务（或直接把配置包发给 Hermes 让它帮你建好）。
  3. 若网关重启后出现「排队已满」，执行：$TARGET_WORKSPACE/scripts/reset-gateway-queue.sh"
  echo "  2. 打开 OneDay →「分身 → 技能库」下拉刷新，确认 8 个中文技能已出现。"
  echo "  3. 打开 OneDay →「对话」，直接发送："
  echo "     『刚部署好，帮我初始化一下个人偏好和记忆吧，按流程问我几个简单问题就行。』"
  echo ""
  if [ "$GATE_CHECKED" = true ] && [ "$GATE_COUNT" -gt 0 ]; then
    echo "🚪 开门清单（还差以下 $GATE_COUNT 项，OneDay 才能从外部连上这台 Hermes）："
    printf "%s" "$GATE_MISSING_TEXT"
    echo "     上述变量属于 Hermes 容器/进程的环境变量，本脚本无法替你设置：请在你的部署方式里补上（docker run -e / compose 的 environment / systemd 的 Environment），然后重启 Hermes 网关生效。"
    echo ""
  elif [ "$GATE_CHECKED" = true ]; then
    echo "🚪 开门检查：API 对外监听与面板登录变量已就位 ✅"
    echo ""
  fi
  if [ "$STT_READY" = true ]; then
    echo "🎧 语音通话听写：已就绪 ✅ 打开 OneDay 语音通话即可直接说话。"
  else
    echo "🎧 语音通话听写：未就绪 ⚠️ 助手听不见声音，请按上方听写安装警告处理后重跑本脚本补装。"
  fi
  echo ""
  echo "📖 完整新用户指南请看：$SCRIPT_DIR/QUICKSTART-新用户5分钟上手.md"
fi
echo "=================================================="
