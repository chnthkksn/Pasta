#!/usr/bin/env bash
# Packages build/<arch>/Pasta.app into build/Pasta-<version>-<apple-silicon|intel>.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(cat VERSION)}"
ARCH="${ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64) LABEL="apple-silicon" ;;
  x86_64) LABEL="intel" ;;
  *) LABEL="$ARCH" ;;
esac
[[ -d "build/$ARCH/Pasta.app" ]] || ARCH="$ARCH" ./scripts/build-app.sh

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "build/$ARCH/Pasta.app" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

DMG="build/Pasta-$VERSION-$LABEL.dmg"
rm -f "$DMG"
hdiutil create -volname "Pasta" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
echo "Created $DMG"
