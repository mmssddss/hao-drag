#!/bin/zsh
# 构建并启动 build/HaoDrag.app
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
./scripts/build-app.sh "$CONFIG"

pkill -x HaoDrag 2>/dev/null || true
sleep 0.2
open build/HaoDrag.app
echo "launched build/HaoDrag.app"
