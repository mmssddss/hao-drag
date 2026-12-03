#!/bin/zsh
# 构建 release 版本并安装到 /Applications/HaoDrag.app
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh release

pkill -x HaoDrag 2>/dev/null || true
sleep 0.2

rm -rf /Applications/HaoDrag.app
cp -R build/HaoDrag.app /Applications/HaoDrag.app
open /Applications/HaoDrag.app
echo "installed and launched /Applications/HaoDrag.app"
