#!/usr/bin/env bash
# Creates a free, self-signed "Pasta Self-Signed" code-signing certificate in your login
# keychain. Builds signed with it keep a stable identity, so macOS remembers Pasta's
# Accessibility permission across rebuilds and updates (ad-hoc builds lose it every time).
#
# Optional: pass an output path to also export a .p12 (for the CI secrets
# SIGNING_P12_BASE64 / SIGNING_P12_PASSWORD) so release builds share the same identity.
set -euo pipefail

NAME="Pasta Self-Signed"
if security find-identity -p codesigning | grep -q "$NAME"; then
  echo "\"$NAME\" already exists in your keychain."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
PASS="$(openssl rand -hex 16)"
openssl pkcs12 -export -legacy -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/pasta.p12" -passout "pass:$PASS" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
       -out "$WORK/pasta.p12" -passout "pass:$PASS"

security import "$WORK/pasta.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PASS" -T /usr/bin/codesign
echo "Created \"$NAME\". Rebuild with ./scripts/build-app.sh and it will be used automatically."

if [[ $# -ge 1 ]]; then
  cp "$WORK/pasta.p12" "$1"
  echo "Exported $1 (password: $PASS). Keep both private."
fi
