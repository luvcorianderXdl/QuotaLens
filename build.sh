#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
mode=${1:---local}
identity=-
suffix="-Local"
sign_options=(--options runtime)
case "$mode" in
  --local) echo "本机测试版，未通过 Apple 公证，请勿直接分发。" ;;
  --release)
    identities=$(security find-identity -v -p codesigning | awk '/"Developer ID Application: /{print $2}')
    if [[ -z "$identities" ]]; then
      echo "未找到可用的 Developer ID Application 证书及私钥，已停止发布。" >&2
      exit 1
    fi
    identity=${QUOTALENS_SIGN_ID:-$identities}
    if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]] || ! grep -Fxq "$identity" <<< "$identities"; then
      echo "请用 QUOTALENS_SIGN_ID 指定可用的 Developer ID Application 证书指纹。" >&2
      exit 1
    fi
    profile=${QUOTALENS_NOTARY_PROFILE:-QuotaLens-Notary}
    xcrun --find notarytool >/dev/null
    xcrun --find stapler >/dev/null
    sign_options+=(--timestamp)
    suffix=""
    ;;
  *) echo "用法：./build.sh [--local|--release]" >&2; exit 2 ;;
esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/Install/QuotaLens.app"
mkdir -p "$app/Contents/"{MacOS,Resources} "$work/QuotaLens.iconset"
cp Info.plist "$app/Contents/"
cp ProviderIcons/{CodexLight,CodexDark,Antigravity}.png "$app/Contents/Resources/"
swiftc -O -target arm64-apple-macosx14.0 Feed.swift Recovery.swift Alerts.swift Notifications.swift SystemControls.swift Model.swift Views.swift Settings.swift Metrics.swift Usage.swift Hover.swift Main.swift -o "$app/Contents/MacOS/QuotaLens"
swift Icon.swift "$work/QuotaLens.iconset"
iconutil -c icns "$work/QuotaLens.iconset" -o "$app/Contents/Resources/QuotaLens.icns"
helper="$work/Install/卸载 QuotaLens.app"
mkdir -p "$helper/Contents/MacOS" "$app/Contents/Helpers"
cp Uninstaller.plist "$helper/Contents/Info.plist"
swiftc -O -target arm64-apple-macosx14.0 Cleanup.swift Uninstaller.swift -o "$helper/Contents/MacOS/QuotaLensUninstaller"
codesign --force --sign "$identity" "${sign_options[@]}" "$helper"
codesign --verify --strict --deep "$helper"
ditto "$helper" "$app/Contents/Helpers/卸载 QuotaLens.app"
codesign --force --sign "$identity" "${sign_options[@]}" "$app"
codesign --verify --strict --deep "$app"
ln -s /Applications "$work/Install/Applications"
cp README.txt "$work/Install/使用说明.txt"
hdiutil create -quiet -fs HFS+ -volname "QuotaLens $version" -srcfolder "$work/Install" -format UDZO "$work/QuotaLens.dmg"
image="$work/QuotaLens.dmg"
if [[ "$mode" == --release ]]; then
    codesign --force --timestamp --sign "$identity" "$image"
    codesign --verify --strict "$image"
    xcrun notarytool submit "$image" --keychain-profile "$profile" --wait --output-format json > "$work/result.json"
    state=$(plutil -extract status raw "$work/result.json")
    if [[ "$state" != Accepted ]]; then
        echo "Apple 公证未通过，状态为 $state，提交 ID 为 $(plutil -extract id raw "$work/result.json")" >&2
        exit 1
    fi
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    codesign --verify --strict "$image"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$image"
    spctl --assess --type execute --verbose=2 "$app"
    spctl --assess --type execute --verbose=2 "$helper"
fi
hdiutil verify "$image"
output="$HOME/Downloads/QuotaLens-$version$suffix.dmg"
cp "$image" "$output"
echo "$output"
