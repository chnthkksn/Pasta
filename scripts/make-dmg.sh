#!/usr/bin/env bash
# Packages build/Pasta.app into build/Pasta-<version>.dmg with an Applications shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(cat VERSION)}"
[[ -d build/Pasta.app ]] || ./scripts/build-app.sh

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R build/Pasta.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"

DMG="build/Pasta-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Pasta" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
echo "Created $DMG"
