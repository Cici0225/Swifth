#!/usr/bin/env bash
# XcodeGen + xcodebuild 构建未签名真机 IPA -> build/prebuilt.ipa
# 供 SideStore / AltStore 重签侧载；不需要 Apple 账号或任何 secret。
# 对照 Cici0225/Swift 的 scripts/build-ipa.sh 改名（Swift->Swifth）；
# 批次3迁入知乎表情、批次5图标定稿后，再加回对应存在性检查。
# 环境变量：CONFIGURATION=Release|Debug（默认 Release）。
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT="$PWD"
CONFIGURATION="${CONFIGURATION:-Release}"
DERIVED_DATA=build/DerivedData
PRODUCTS="$DERIVED_DATA/Build/Products/${CONFIGURATION}-iphoneos"
APP_PATH="$PRODUCTS/Swifth.app"
IPA_PATH=build/prebuilt.ipa

echo "== toolchain =="
xcodebuild -version
swift --version || true

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen not found, installing via brew..."
  brew install xcodegen
fi
xcodegen --version

echo "== xcodegen generate =="
xcodegen generate --spec project.yml

echo "== xcodebuild ($CONFIGURATION, unsigned) =="
mkdir -p build
set +e
xcodebuild \
  -project Swifth.xcodeproj \
  -scheme Swifth \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY= \
  build 2>&1 | tee build/xcodebuild.log
build_status=${PIPESTATUS[0]}
set -e
if [ "$build_status" -ne 0 ]; then
  grep -m 20 -E "error:|BUILD FAILED" build/xcodebuild.log | while IFS= read -r line; do
    echo "::error::${line:0:500}"
  done
  exit "$build_status"
fi

if [ ! -d "$APP_PATH" ]; then
  echo "::error::构建产物不存在: $APP_PATH" >&2
  ls -la "$PRODUCTS" || true
  exit 1
fi

echo "== package $IPA_PATH =="
# GENERATE_INFOPLIST_FILE 生成的 Info.plist 可能不含 MinimumOSVersion，
# 打包前补齐（与 deploymentTarget 一致）。
if ! /usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP_PATH/Info.plist" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c 'Add :MinimumOSVersion string 26.0' "$APP_PATH/Info.plist"
  echo "added MinimumOSVersion=26.0 to Info.plist"
fi
echo "MinimumOSVersion: $(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP_PATH/Info.plist" 2>/dev/null || echo unknown)"
echo "BundleIdentifier: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Info.plist" 2>/dev/null || echo unknown)"
ls "$APP_PATH/Frameworks" 2>/dev/null || echo "(no Frameworks dir)"

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/Payload" build
cp -R "$APP_PATH" "$staging/Payload/Swifth.app"
chmod -R u+w "$staging/Payload/Swifth.app"
if ! /usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$staging/Payload/Swifth.app/Info.plist" >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c 'Add :MinimumOSVersion string 26.0' "$staging/Payload/Swifth.app/Info.plist"
fi
rm -f "$IPA_PATH"
(cd "$staging" && zip -qry "$ROOT/$IPA_PATH" Payload)

echo "built: $IPA_PATH ($(wc -c <"$IPA_PATH" | tr -d ' ') bytes)"
unzip -l "$IPA_PATH" | head -30 || true

# 自检：复刻 workflow Package IPA 步的校验。
verify_dir=$(mktemp -d)
unzip -q "$IPA_PATH" -d "$verify_dir"
for key in MinimumOSVersion CFBundleIdentifier; do
  if ! value=$(/usr/libexec/PlistBuddy -c "Print :$key" "$verify_dir/Payload/Swifth.app/Info.plist" 2>&1); then
    echo "::error::Package self-check failed: PlistBuddy $key: $value"
    exit 1
  fi
  echo "self-check $key=$value"
done
rm -rf "$verify_dir"
