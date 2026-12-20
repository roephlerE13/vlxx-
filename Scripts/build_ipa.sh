#!/bin/bash
#
# Build app demo -> IPA KHÔNG ký (giống template: ký bằng Sideloadly/AltStore/TrollStore).
#
#   ./Scripts/build_ipa.sh
#   -> build/GhostCam-<version>-unsigned.ipa
#
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=$(awk '/^name:/{print $2; exit}' project.yml)
VERSION=$(tr -d '\n' < VERSION)
OUT=build
DD="$OUT/dd"

echo "==> app: $NAME  version: $VERSION"

command -v xcodegen >/dev/null 2>&1 || { echo "thiếu xcodegen: brew install xcodegen"; exit 1; }

# .xcodeproj sinh từ project.yml, không commit (xem .gitignore)
xcodegen generate

echo "==> xcodebuild (không ký)"
xcodebuild \
  -project "$NAME.xcodeproj" \
  -scheme "$NAME" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DD" \
  build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS=""

APP=$(find "$DD/Build/Products/Release-iphoneos" -maxdepth 1 -name "*.app" | head -1)
[ -n "$APP" ] || { echo "không thấy .app sau khi build"; exit 1; }
APPNAME=$(basename "$APP" .app)

echo "==> đóng gói"
rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
rm -rf "$OUT/Payload/$APPNAME/_CodeSignature" "$OUT/Payload/$APPNAME/embedded.mobileprovision"

IPA="$OUT/${NAME}-${VERSION}-unsigned.ipa"
rm -f "$IPA"
(cd "$OUT" && zip -qry "$(basename "$IPA")" Payload)

ls -lh "$IPA"
echo "OK -> $(pwd)/$IPA"
