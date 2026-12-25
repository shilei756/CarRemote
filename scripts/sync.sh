#!/bin/bash
# 双会话同步脚本：拉取远端最新进展 + 打印进度日志尾部
# 用法：./scripts/sync.sh
set -e
cd "$(dirname "$0")/.."
echo "=== pull --rebase origin main ==="
git pull --rebase origin main
echo
echo "=== 当前状态（PROGRESS.md 顶部） ==="
sed -n '/^## 当前状态/,/^---$/p' PROGRESS.md
echo "=== 最近进展（最后 25 行） ==="
tail -n 25 PROGRESS.md
