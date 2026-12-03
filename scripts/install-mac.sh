#!/bin/zsh
# 编 Release 版并装到 ~/Applications/Dev/HaoDrag.app，旧版正在跑就先退出，装好后打开。
# 用法：scripts/install-mac.sh          （--no-open 只装不打开）
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="$HOME/Applications/Dev"

./scripts/build-app.sh release

pkill -x HaoDrag 2>/dev/null || true
sleep 0.3
mkdir -p "$DEST"
rm -rf "$DEST/HaoDrag.app"
ditto build/HaoDrag.app "$DEST/HaoDrag.app"
echo "已装到 $DEST/HaoDrag.app"

[[ "${1:-}" == "--no-open" ]] || open "$DEST/HaoDrag.app"
