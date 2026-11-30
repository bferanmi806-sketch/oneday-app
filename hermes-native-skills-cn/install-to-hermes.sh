#!/usr/bin/env bash
# Hermes 原生中文技能与全套配置包 v2.1 一键安装脚本
# 特点：安全幂等，绝不覆盖用户已有的记忆、目标、灵感与偏好文件！
#
# 用法：
#   ./install-to-hermes.sh                                      # 默认安装技能到 ~/.hermes/skills，初始化工作区到 ~/.hermes/workspace
#   ./install-to-hermes.sh --skills /path/a --workspace /path/b # 指定自定义技能与工作区目录
#   ./install-to-hermes.sh --skills-only                        # 仅安装/更新 9 个中文技能，不触碰工作区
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
echo "  Hermes 原生中文技能与常驻配置包 v2.1 安装器"
echo "=================================================="
echo "技能目标目录  ：$TARGET_SKILLS"
if [ "$SKILLS_ONLY" = false ]; then
  echo "工作区目标目录：$TARGET_WORKSPACE"
fi
echo ""

# 1. 安装 9 个中文原生技能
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

# 2. 安全初始化工作区常驻上下文、目标/灵感/交付物模板（绝不覆盖已有文件）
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

if [ "$SKILLS_ONLY" = false ]; then
  echo ""
  echo "--- 初始化工作区记忆、人脉、目标、灵感与交付物目录（已有文件绝不覆盖）---"
  if [ "$DRY_RUN" = false ]; then
    mkdir -p "$TARGET_WORKSPACE/memory/people" \
             "$TARGET_WORKSPACE/memory/scenes" \
             "$TARGET_WORKSPACE/goals" \
             "$TARGET_WORKSPACE/ideas" \
             "$TARGET_WORKSPACE/briefings" \
             "$TARGET_WORKSPACE/deliverables"
  fi

  copy_if_missing "$SRC_STANDING/SOUL.md" "$TARGET_WORKSPACE/SOUL.md"
  copy_if_missing "$SRC_STANDING/AGENTS.md" "$TARGET_WORKSPACE/AGENTS.md"
  copy_if_missing "$SRC_STANDING/MEMORY.md" "$TARGET_WORKSPACE/MEMORY.md"
  copy_if_missing "$SRC_STANDING/INBOX.md" "$TARGET_WORKSPACE/INBOX.md"
  copy_if_missing "$SRC_STANDING/memory/people/INDEX.md" "$TARGET_WORKSPACE/memory/people/INDEX.md"
  copy_if_missing "$SRC_STANDING/memory/people/_template.md" "$TARGET_WORKSPACE/memory/people/_template.md"
  copy_if_missing "$SRC_STANDING/memory/scenes/work.md" "$TARGET_WORKSPACE/memory/scenes/work.md"
  copy_if_missing "$SRC_STANDING/goals/INDEX.md" "$TARGET_WORKSPACE/goals/INDEX.md"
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
  echo "  2. 打开 OneDay →「分身 → 技能库」下拉刷新，确认 9 个中文技能已出现。"
  echo "  3. 打开 OneDay →「对话」，直接发送："
  echo "     『刚部署好，帮我初始化一下个人偏好和记忆吧，按流程问我几个简单问题就行。』"
  echo ""
  echo "📖 完整新用户指南请看：$SCRIPT_DIR/QUICKSTART-新用户5分钟上手.md"
fi
echo "=================================================="
