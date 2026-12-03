#!/bin/zsh
# 构建 SwiftPM 可执行文件并打包签名到 .app
# 用法:
#   scripts/build-app.sh [debug|release]                          # 默认本机架构，输出到 build/HaoDrag.app
#   scripts/build-app.sh release --arch arm64                     # 指定架构，输出到 build/HaoDrag.app
#   scripts/build-app.sh release --arch x86_64 --out build/x86/HaoDrag.app
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
shift || true

TARGET_ARCH=""
APP="build/HaoDrag.app"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)
            TARGET_ARCH="${2:?--arch requires a value (arm64|x86_64)}"
            shift 2
            ;;
        --out)
            APP="${2:?--out requires a path}"
            shift 2
            ;;
        *)
            echo "unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

BUNDLE_ID="com.maverickli.hao-drag"

if [[ -n "$TARGET_ARCH" ]]; then
    swift build -c "$CONFIG" --arch "$TARGET_ARCH"
    BIN="$(swift build -c "$CONFIG" --arch "$TARGET_ARCH" --show-bin-path)/HaoDrag"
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

ARCHS="$(lipo -archs "$APP/Contents/MacOS/HaoDrag")"
echo "built binary arch: $ARCHS ($APP)"
if [[ -n "$TARGET_ARCH" && "$ARCHS" != "$TARGET_ARCH" ]]; then
    echo "expected single arch $TARGET_ARCH, got: $ARCHS" >&2
    exit 1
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
