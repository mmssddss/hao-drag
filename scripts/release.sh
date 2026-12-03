#!/bin/zsh
# 分别构建 Apple Silicon (arm64) 与 Intel (x86_64) 两个独立 DMG，
# 各自完成 Developer ID + Hardened Runtime 签名、Apple 公证与票据装订，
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

BUNDLE_ID="com.maverickli.hao-drag"
NOTARY_PROFILE="${NOTARY_PROFILE-allume-notary}"
ARCH_LIST=(arm64 x86_64)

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

# 2. 查找 Developer ID 证书
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || {
    echo "no Developer ID Application identity in keychain" >&2
    exit 1
}

mkdir -p dist
TMPDIR_WORK="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_WORK"' EXIT

DMG_FILES=()

package_arch() {
    local arch="$1"
    local app_dir="$TMPDIR_WORK/$arch/HaoDrag.app"
    local dmg="dist/HaoDrag-$VERSION-$arch.dmg"

    echo "=== Building & packaging $arch ==="
    CODESIGN_IDENTITY="$IDENTITY" ./scripts/build-app.sh release --arch "$arch" --out "$app_dir"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$app_dir"
    codesign --verify --deep --strict --verbose=1 "$app_dir"

    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        local app_zip="$TMPDIR_WORK/HaoDrag-$VERSION-$arch.zip"
        ditto -c -k --keepParent "$app_dir" "$app_zip"
        echo "submitting $arch app bundle for notarization..."
        xcrun notarytool submit "$app_zip" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$app_dir"
        spctl --assess --type execute --verbose=1 "$app_dir"
    fi

    local stage="$TMPDIR_WORK/dmg-stage-$arch"
    mkdir -p "$stage"
    ditto "$app_dir" "$stage/HaoDrag.app"
    ln -s /Applications "$stage/Applications"

    rm -f "$dmg"
    hdiutil create \
        -volname "HaoDrag $VERSION ($arch)" \
        -srcfolder "$stage" \
        -ov \
        -format UDZO \
        "$dmg" >/dev/null

    codesign --force --timestamp --sign "$IDENTITY" "$dmg"
    codesign --verify --verbose=1 "$dmg"

    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        echo "submitting $arch DMG for notarization..."
        xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$dmg"
        xcrun stapler validate "$dmg"
        spctl --assess --type open --context context:primary-signature --verbose=1 "$dmg"
        echo "$arch app and DMG notarized and stapled"
    else
        echo "WARNING: skipped notarization for $arch (NOTARY_PROFILE is empty)"
    fi

    shasum -a 256 "$dmg"
    DMG_FILES+=("$dmg")
}

for arch in "${ARCH_LIST[@]}"; do
    package_arch "$arch"
done

# 3. 发布 GitHub Release（同时上传 arm64 与 x86_64 两个 DMG）
if (( PUBLISH )); then
    git tag -a "v$VERSION" -m "HaoDrag v$VERSION"
    git push origin main "v$VERSION"
    gh release create "v$VERSION" "${DMG_FILES[@]}" \
        --title "HaoDrag v$VERSION" \
        --notes "Signed with Apple Developer ID and notarized by Apple (separate Apple Silicon & Intel builds).

### Downloads
- **Apple Silicon (M1 / M2 / M3 / M4+)**: \`HaoDrag-$VERSION-arm64.dmg\`
- **Intel Mac**: \`HaoDrag-$VERSION-x86_64.dmg\`

### Install
1. Download the DMG matching your Mac architecture
2. Drag **HaoDrag.app** into **Applications**
3. Launch **HaoDrag** and enable Accessibility permission in **System Settings → Privacy & Security → Accessibility**"
    echo "released v$VERSION"
else
    echo "built ${DMG_FILES[*]}; run again with --publish to tag, push and create the GitHub Release"
fi
