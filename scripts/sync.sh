#!/bin/bash
# 双会话同步脚本：拉取远端最新进展 + 打印进度日志
# 用法：./scripts/sync.sh
cd "$(dirname "$0")/.." || exit 1

echo "=== pull --rebase origin main ==="
# github.com 主站偶尔连不上（api.github.com 稳定），所以拉取失败不中断脚本：
# 先照常打印本地进度，网络恢复后再重试 pull 即可。
if ! GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=30 \
     git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 \
     pull --rebase origin main; then
  echo "⚠️ 拉取失败（网络问题，稍后重试：git pull --rebase origin main）"
fi

echo
echo "=== 本地当前状态（PROGRESS.md 顶部） ==="
sed -n '/^## 当前状态/,/^---$/p' PROGRESS.md
echo "=== 最近进展（最后 25 行） ==="
tail -n 25 PROGRESS.md
echo
echo "=== 本地与远端差异 ==="
git log --oneline origin/main -1 2>/dev/null | sed 's/^/远端最新: /'
git log --oneline -1 | sed 's/^/本地最新: /'
git status --short | head -10
