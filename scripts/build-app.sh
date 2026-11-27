#!/usr/bin/env bash
# Builds build/<arch>/Pasta.app.
#   ARCH=arm64   Apple Silicon (default on Apple Silicon Macs)
#   ARCH=x86_64  Intel
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(cat VERSION)}"
BUILD="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
ARCH="${ARCH:-$(uname -m)}"
APP="build/$ARCH/Pasta.app"

swift build -c release --arch "$ARCH"
BIN_DIR="$(swift build -c release --arch "$ARCH" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Pasta" "$APP/Contents/MacOS/Pasta"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Signing identity, in order of preference:
#   1. SIGN_IDENTITY env var (e.g. "Developer ID Application: ...")
#   2. a "Pasta Self-Signed" certificate in the keychain (see scripts/create-signing-cert.sh)
#   3. ad-hoc ("-")
# A stable certificate matters: with ad-hoc signing macOS ties the Accessibility
# permission to one exact binary, so every rebuild/update silently loses it.
if [[ -z "${SIGN_IDENTITY:-}" ]] && security find-identity -p codesigning 2>/dev/null | grep -q "Pasta Self-Signed"; then
  SIGN_IDENTITY="Pasta Self-Signed"
fi
codesign --force --options runtime --timestamp=none --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Signed with: ${SIGN_IDENTITY:-ad-hoc}"
echo "Built $APP ($VERSION, build $BUILD, $(lipo -archs "$APP/Contents/MacOS/Pasta"))"
