#!/bin/bash
#
# Inject CamGhost.dylib vào một IPA ĐÃ DECRYPT.
# IPA tải từ App Store bị mã hoá FairPlay -> inject vào là crash ngay.
#
#   ./Scripts/inject_ipa.sh <input.ipa> [TenBinary]
#   -> out/<TenApp>_CamGhost.ipa
#
set -euo pipefail
cd "$(dirname "$0")/.."

IPA="${1:-}"
BIN_NAME="${2:-}"
DY="build/CamGhost.dylib"

if [ -z "$IPA" ]; then
  echo "usage: ./Scripts/inject_ipa.sh <input.ipa> [TenBinary]"
  exit 1
fi
[ -f "$IPA" ] || { echo "không thấy file $IPA"; exit 1; }
[ -f "$DY" ] || { echo "chưa có $DY — chạy ./Scripts/build_dylib.sh trước"; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "==> giải nén"
unzip -q "$IPA" -d "$WORK"

APP=$(find "$WORK/Payload" -maxdepth 1 -name "*.app" | head -1)
[ -n "$APP" ] || { echo "không thấy Payload/*.app trong IPA"; exit 1; }

APP_NAME=$(basename "$APP" .app)
BIN_NAME="${BIN_NAME:-$APP_NAME}"
BIN="$APP/$BIN_NAME"
[ -f "$BIN" ] || { echo "không thấy binary: $BIN (xem lại tên binary trong .app)"; exit 1; }

echo "==> copy dylib vào .app"
cp "$DY" "$APP/CamGhost.dylib"
chmod 755 "$APP/CamGhost.dylib"

# Nguồn giả nhúng thẳng vào bundle: máy thường (TrollStore/Sideloadly) không có
# Filza để thả file vào Documents của app -> nhúng sẵn là xong.
#   GHOST_MEDIA=/duong/dan/video.mp4 ./Scripts/inject_ipa.sh ...
if [ -n "${GHOST_MEDIA:-}" ] && [ -f "${GHOST_MEDIA}" ]; then
  EXT=$(echo "${GHOST_MEDIA##*.}" | tr '[:upper:]' '[:lower:]')
  case "$EXT" in
    jpg|jpeg|png|heic) MEDIA_NAME="source.jpg" ; MODE="image" ;;
    *)                 MEDIA_NAME="source.mov" ; MODE="video" ;;
  esac
  mkdir -p "$APP/CamGhost"
  cp "$GHOST_MEDIA" "$APP/CamGhost/$MEDIA_NAME"
  chmod 644 "$APP/CamGhost/$MEDIA_NAME"

  cat > "$APP/CamGhost/config.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Enabled</key><true/>
  <key>Mode</key><string>${MODE}</string>
  <key>VideoFile</key><string>source.mov</string>
  <key>ImageFile</key><string>source.jpg</string>
  <key>Mirror</key><false/>
  <key>ApplyToVideoOutput</key><true/>
  <key>ApplyToPhotoOutput</key><true/>
  <key>ApplyToImagePicker</key><true/>
  <key>BypassBiometrics</key><false/>
  <key>ShowMovePad</key><true/>
  <key>OffsetX</key><real>0.0</real>
  <key>OffsetY</key><real>0.0</real>
  <key>Scale</key><real>1.0</real>
</dict>
</plist>
PLIST
  echo "==> nhúng nguồn giả: CamGhost/$MEDIA_NAME (Mode=$MODE)"
else
  echo "==> không có GHOST_MEDIA -> app dùng camera thật cho tới khi bạn nạp nguồn"
fi

echo "==> thêm load command"
if ! command -v insert_dylib >/dev/null 2>&1; then
  TMPTOOL=$(mktemp -d)
  curl -sL -o "$TMPTOOL/idl.tar.gz" \
    https://github.com/Tyilo/insert_dylib/archive/refs/heads/master.tar.gz
  tar xzf "$TMPTOOL/idl.tar.gz" -C "$TMPTOOL"
  clang "$TMPTOOL/insert_dylib-master/insert_dylib/main.c" -o "$TMPTOOL/insert_dylib"
  export PATH="$TMPTOOL:$PATH"
fi

if ! insert_dylib --strip-codesig --inplace --all-yes "@executable_path/CamGhost.dylib" "$BIN"; then
  echo ""
  echo "!! insert_dylib thất bại."
  echo "   - Kiểm tra IPA đã decrypt chưa (IPA App Store còn FairPlay -> không sửa được header)."
  echo "   - Kiểm tra 'binary_name' đúng chưa."
  echo "   - Một số binary arm64 hết chỗ trong header (không đủ padding) -> cần optool hoặc"
  echo "     build dylib thành .framework rồi nhúng, gửi mình biết app nào để xử lý riêng."
  exit 1
fi

echo "==> dọn chữ ký cũ"
find "$APP" -name "_CodeSignature" -type d -exec rm -rf {} + 2>/dev/null || true
rm -f "$APP/embedded.mobileprovision"

echo "==> ký ad-hoc"
if command -v ldid >/dev/null 2>&1; then
  ldid -S "$BIN" || true
  ldid -S "$APP/CamGhost.dylib" || true
else
  # không có ldid (formula đã bị bỏ) -> codesign ad-hoc, Sideloadly/TrollStore vẫn re-sign lại
  codesign -f -s - "$BIN" || true
  codesign -f -s - "$APP/CamGhost.dylib" || true
fi

echo "==> kiểm tra load command"
otool -L "$BIN" | grep -q "CamGhost.dylib" || { echo "inject thất bại"; exit 1; }
otool -L "$BIN" | grep "CamGhost.dylib"

echo "==> đóng gói IPA"
ROOT=$(pwd)
mkdir -p out
OUT="out/${APP_NAME}_CamGhost.ipa"
rm -f "$OUT"
(cd "$WORK" && zip -qry "$ROOT/$OUT" Payload)

ls -lh "$OUT"
echo "OK -> $(pwd)/$OUT"
