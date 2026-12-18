#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="Mail-PDF-Export"
EXEC_NAME="MailPDFExport"
APP_DIR="$BUILD_DIR/${APP_NAME}.app"
ZIP_PATH="$BUILD_DIR/${APP_NAME}.zip"
SHA_PATH="$BUILD_DIR/${APP_NAME}.zip.sha256"
MIN_MACOS="13.0"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

echo "==> Cleaning previous build..."
rm -rf "$BUILD_DIR"
MODULE_CACHE="$BUILD_DIR/module-cache"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$MODULE_CACHE"

SWIFT_FILES=(
  "$ROOT_DIR/src/main.swift"
  "$ROOT_DIR/src/ExportOptions.swift"
  "$ROOT_DIR/src/HTMLToPDFExporter.swift"
  "$ROOT_DIR/src/LocalMailImporter.swift"
  "$ROOT_DIR/src/MailLibraryImporter.swift"
  "$ROOT_DIR/src/NamingEngine.swift"
  "$ROOT_DIR/src/PDFOCREngine.swift"
  "$ROOT_DIR/src/MailPDFExport.swift"
)

echo "==> Compiling arm64 slice..."
swiftc -O -target "arm64-apple-macosx${MIN_MACOS}" \
  -module-cache-path "$MODULE_CACHE" \
  "${SWIFT_FILES[@]}" \
  -o "$BUILD_DIR/${EXEC_NAME}-arm64"

echo "==> Compiling x86_64 slice..."
swiftc -O -target "x86_64-apple-macosx${MIN_MACOS}" \
  -module-cache-path "$MODULE_CACHE" \
  "${SWIFT_FILES[@]}" \
  -o "$BUILD_DIR/${EXEC_NAME}-x86_64"

echo "==> Creating Universal Binary..."
lipo -create \
  "$BUILD_DIR/${EXEC_NAME}-arm64" \
  "$BUILD_DIR/${EXEC_NAME}-x86_64" \
  -output "$APP_DIR/Contents/MacOS/${EXEC_NAME}"

rm -rf "$BUILD_DIR/${EXEC_NAME}-arm64" "$BUILD_DIR/${EXEC_NAME}-x86_64" "$MODULE_CACHE"

echo "==> Packaging app bundle resources..."
cp "$ROOT_DIR/resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

echo "==> Signing app bundle (identity: ${SIGN_IDENTITY})..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$APP_DIR"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
fi

echo "==> Creating ZIP archive..."
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "==> Generating SHA-256 checksum..."
(
  cd "$BUILD_DIR"
  shasum -a 256 "${APP_NAME}.zip" > "${APP_NAME}.zip.sha256"
)

echo ""
echo "Build complete:"
echo "  App:    $APP_DIR"
echo "  ZIP:    $ZIP_PATH"
echo "  SHA256: $SHA_PATH"
cat "$SHA_PATH"
