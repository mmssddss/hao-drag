#!/bin/zsh
# 构建 SwiftPM 可执行文件并打包签名到 build/HaoDrag.app
# 用法:
#   scripts/build-app.sh [debug|release]              # 默认构建本机架构（release）
#   scripts/build-app.sh release --universal          # 构建 arm64 + x86_64 通用二进制
#   UNIVERSAL=1 scripts/build-app.sh release          # 同上
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
UNIVERSAL="${UNIVERSAL:-0}"
if [[ "${2:-}" == "--universal" ]]; then
    UNIVERSAL=1
fi

APP="build/HaoDrag.app"
BUNDLE_ID="com.maverickli.hao-drag"

if [[ "$UNIVERSAL" == "1" ]]; then
    swift build -c "$CONFIG" --arch arm64 --arch x86_64
    BIN="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)/HaoDrag"
else
    swift build -c "$CONFIG"
    BIN="$(swift build -c "$CONFIG" --show-bin-path)/HaoDrag"
fi

[[ -x "$BIN" ]] || { echo "build failed: $BIN missing" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HaoDrag"
if [[ "$CONFIG" == "release" ]]; then
    strip -S -x "$APP/Contents/MacOS/HaoDrag"
fi

if [[ "$UNIVERSAL" == "1" ]]; then
    ARCHS="$(lipo -archs "$APP/Contents/MacOS/HaoDrag")"
    echo "universal binary archs: $ARCHS"
    [[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || {
        echo "expected arm64 + x86_64 universal binary, got: $ARCHS" >&2
        exit 1
    }
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 优先使用本机固定证书签名，确保重新编译后 macOS 保留「辅助功能」授权
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"

if [[ -n "$IDENTITY" ]]; then
    codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP" >/dev/null
    echo "signed with: $IDENTITY"
else
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP" >/dev/null
    echo "signed ad-hoc (重建后需重新勾选辅助功能权限)"
fi

echo "built $APP"
