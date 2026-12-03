#!/bin/zsh
# 构建 Universal (arm64 + x86_64) Release，Developer ID + Hardened Runtime 签名，
# 打包带 Applications 快捷方式的 DMG，Apple 公证并装订票据，
# 传入 --publish 时自动打 tag、推送并创建 GitHub Release。
#
# 用法:
#   scripts/release.sh <version> [--publish]
#
# 环境变量:
#   NOTARY_PROFILE=<keychain profile>  notarytool 钥匙串配置（默认 allume-notary；置空跳过公证）
#   CODESIGN_IDENTITY=<identity>       覆盖签名证书名称
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh <version> [--publish]}"
PUBLISH=0
[[ "${2:-}" == "--publish" ]] && PUBLISH=1

APP="build/HaoDrag.app"
BUNDLE_ID="com.maverickli.hao-drag"
DMG="dist/HaoDrag-$VERSION.dmg"
NOTARY_PROFILE="${NOTARY_PROFILE-allume-notary}"

[[ -z "$(git status --porcelain)" ]] || {
    echo "working tree not clean; commit or stash changes first" >&2
    exit 1
}

# 0. 运行单元测试确保核心逻辑无回归
swift test

# 1. 写入版本号（CFBundleShortVersionString = version，CFBundleVersion = commit count 单调递增）
BUILD_NUMBER="$(git rev-list --count HEAD)"
plutil -replace CFBundleShortVersionString -string "$VERSION" Resources/Info.plist
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" Resources/Info.plist
if [[ -n "$(git status --porcelain Resources/Info.plist)" ]]; then
    git add Resources/Info.plist
    git commit -q -m "chore: bump version to $VERSION (build $BUILD_NUMBER)"
    BUILD_NUMBER="$(git rev-list --count HEAD)"
    plutil -replace CFBundleVersion -string "$BUILD_NUMBER" Resources/Info.plist
    git commit -q -am "chore: bump version to $VERSION (build $BUILD_NUMBER)" --amend
fi

# 2. 编译 Universal (arm64 + x86_64) 并使用 Developer ID + Hardened Runtime + Timestamp 签名
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || {
    echo "no Developer ID Application identity in keychain" >&2
    exit 1
}

CODESIGN_IDENTITY="$IDENTITY" ./scripts/build-app.sh release --universal
codesign --force --options runtime --timestamp --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep --strict --verbose=1 "$APP"

# 3. 如有公证凭据，先对 .app 公证并装订票据，保证拖入 /Applications 后离线也自带公证票据
mkdir -p dist
TMPDIR_WORK="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_WORK"' EXIT

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    APP_ZIP="$TMPDIR_WORK/HaoDrag-$VERSION.zip"
    ditto -c -k --keepParent "$APP" "$APP_ZIP"
    echo "submitting app bundle for notarization..."
    xcrun notarytool submit "$APP_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    spctl --assess --type execute --verbose=1 "$APP"
fi

# 4. 制作带 /Applications 快捷方式的只读压缩 DMG 并签名
STAGE="$TMPDIR_WORK/dmg-stage"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/HaoDrag.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create \
    -volname "HaoDrag $VERSION" \
    -srcfolder "$STAGE" \
    -ov \
    -format UDZO \
    "$DMG" >/dev/null

codesign --force --timestamp --sign "$IDENTITY" "$DMG"
codesign --verify --verbose=1 "$DMG"

# 5. 对最终 DMG 公证并装订票据
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "submitting DMG for notarization..."
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=1 "$DMG"
    echo "app and DMG notarized and stapled"
else
    echo "WARNING: skipped notarization (NOTARY_PROFILE is empty)"
fi

shasum -a 256 "$DMG"

# 6. 发布 GitHub Release
if (( PUBLISH )); then
    git tag -a "v$VERSION" -m "HaoDrag v$VERSION"
    git push origin main "v$VERSION"
    gh release create "v$VERSION" "$DMG" \
        --title "HaoDrag v$VERSION" \
        --notes "Universal macOS release (Apple Silicon + Intel), signed with Developer ID and notarized by Apple.

### Install
1. Download \`HaoDrag-$VERSION.dmg\`
2. Drag **HaoDrag.app** into **Applications**
3. Launch **HaoDrag** and enable Accessibility permission in **System Settings → Privacy & Security → Accessibility**"
    echo "released v$VERSION"
else
    echo "built $DMG; run again with --publish to tag, push and create the GitHub Release"
fi
