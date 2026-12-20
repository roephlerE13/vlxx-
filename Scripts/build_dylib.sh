#!/bin/bash
#
# Build CamGhost.dylib — chạy được cả trên Mac (Xcode full) và trên GitHub Actions.
# Không cần Theos, không cần Mac riêng.
#
#   ./Scripts/build_dylib.sh
#   -> build/CamGhost.dylib
#
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=CamGhost
OUT=build
MIN_IOS="${MIN_IOS:-14.0}"
ARCH="${ARCH:-arm64}"

mkdir -p "$OUT"

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
TARGET="${ARCH}-apple-ios${MIN_IOS}"

echo "==> SDK: $SDK"
echo "==> target: $TARGET"

echo "==> compile bootstrap (ObjC, giữ constructor)"
xcrun --sdk iphoneos clang \
  -c Tweak/CamGhostBootstrap.m \
  -o "$OUT/bootstrap.o" \
  -isysroot "$SDK" \
  -target "$TARGET" \
  -fobjc-arc -O2

echo "==> compile + link dylib (Swift)"
xcrun --sdk iphoneos swiftc \
  -sdk "$SDK" \
  -target "$TARGET" \
  -swift-version 5 -O -wmo \
  -emit-library \
  -Xlinker -install_name -Xlinker "@executable_path/${NAME}.dylib" \
  -Xlinker -undefined -Xlinker dynamic_lookup \
  -o "$OUT/${NAME}.dylib" \
  Tweak/*.swift "$OUT/bootstrap.o" \
  -framework Foundation \
  -framework UIKit \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework CoreVideo \
  -framework CoreImage \
  -framework LocalAuthentication

echo "==> ký ad-hoc"
if command -v ldid >/dev/null 2>&1; then
  ldid -S "$OUT/${NAME}.dylib"
else
  codesign -f -s - "$OUT/${NAME}.dylib"
fi

echo "==> kiểm tra"
file "$OUT/${NAME}.dylib"
otool -D "$OUT/${NAME}.dylib" || true
lipo -info "$OUT/${NAME}.dylib"
# -g: external symbols (defined + undefined). KHÔNG dùng -U (undefined only)
# -> CamGhostStart là symbol XUẤT RA, dùng -U sẽ không thấy và tưởng build hỏng.
nm -g "$OUT/${NAME}.dylib" | grep -i "camghoststart" || echo "!! cảnh báo: không thấy symbol CamGhostStart"

ls -lh "$OUT/${NAME}.dylib"
echo "OK -> $(pwd)/$OUT/${NAME}.dylib"
