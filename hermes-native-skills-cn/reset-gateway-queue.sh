#!/usr/bin/env bash
# Hermes 网关运行态清账脚本（解决重启后「排队已满」/ 残留运行锁问题）
#
# 适用场景：
#   网关异常重启、断电或强制 kill 后，旧的在飞任务（in-flight run）锁未正常释放，
#   导致 App 发消息一直提示「排队已满」或「会话正忙」。
#
# 安全说明：
#   本脚本只清理临时运行态锁与残留排队状态，绝不删除你的聊天记录、记忆文件或配置。
#
# 用法：
#   ./reset-gateway-queue.sh            # 清理残留运行态并重启 Hermes 网关
#   ./reset-gateway-queue.sh --dry-run  # 仅预览将清理的文件，不执行修改

set -euo pipefail

HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
DRY_RUN=false

if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=true
fi

echo "=================================================="
echo "  Hermes 网关运行态清账工具（防「排队已满」卡死）"
echo "=================================================="
echo "Hermes 目录：$HERMES_HOME"
echo "预览模式   ：$DRY_RUN"
echo ""

# 1. 查找常见运行态锁 / 残留 in-flight 状态文件
CANDIDATES=(
  "$HERMES_HOME/gateway.lock"
  "$HERMES_HOME/run_queue.lock"
  "$HERMES_HOME/runtime/active_runs.json"
  "$HERMES_HOME/runtime/queue_state.json"
  "$HERMES_HOME/state/active_runs.json"
)

FOUND=0
for f in "${CANDIDATES[@]}"; do
  if [ -e "$f" ]; then
    FOUND=$((FOUND + 1))
    if [ "$DRY_RUN" = true ]; then
      echo "  [预览] 将清理残留状态文件：$f"
    else
      rm -f "$f"
      echo "  ✅ 已清理残留状态文件：$f"
    fi
  fi
done

# 清理 *.pid / *.lock 临时残留（仅限 runtime/ 或 tmp/ 子目录）
for dir in "$HERMES_HOME/runtime" "$HERMES_HOME/tmp"; do
  if [ -d "$dir" ]; then
    while IFS= read -r -d '' lockfile; do
      FOUND=$((FOUND + 1))
      if [ "$DRY_RUN" = true ]; then
        echo "  [预览] 将清理临时锁：$lockfile"
      else
        rm -f "$lockfile"
        echo "  ✅ 已清理临时锁：$lockfile"
      fi
    done < <(find "$dir" -maxdepth 2 \( -name "*.lock" -o -name "*in_flight*.json" \) -print0 2>/dev/null || true)
  fi
done

if [ "$FOUND" -eq 0 ]; then
  echo "  ℹ️  未发现残留的本地锁文件。"
fi

# 2. 若已安装 hermes CLI，执行一次干净的网关重启以重置内存队列
if command -v hermes >/dev/null 2>&1; then
  if [ "$DRY_RUN" = true ]; then
    echo ""
    echo "  [预览] 将执行：hermes gateway restart"
  else
    echo ""
    echo "🔄 正在平滑重启 Hermes 网关以重置内存排队状态…"
    hermes gateway restart || echo "  ⚠️  自动重启未成功，请按你的部署方式（systemd / docker / pm2）手动重启一次 Hermes 网关。"
  fi
else
  echo ""
  echo "ℹ️  当前 PATH 未检测到 hermes CLI。若你用 Docker / systemd 部署，请再手动重启一次网关容器/服务。"
fi

echo ""
echo "✅ 清账流程完成。现在回到 OneDay 下拉刷新对话即可恢复正常发送。"
