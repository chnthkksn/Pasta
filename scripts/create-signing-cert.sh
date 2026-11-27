#!/usr/bin/env bash
# Creates a free, self-signed "Pasta Self-Signed" code-signing certificate in your login
# keychain. Builds signed with it keep a stable identity, so macOS remembers Pasta's
# Accessibility permission across rebuilds and updates (ad-hoc builds lose it every time).
#
# Usage:
#   ./scripts/create-signing-cert.sh                       create the certificate
#   ./scripts/create-signing-cert.sh pasta.p12             also export it (for CI secrets
#                                                          SIGNING_P12_BASE64 / SIGNING_P12_PASSWORD)
#   ./scripts/create-signing-cert.sh --replace pasta.p12   replace an existing one and export it
# macOS can't export a single private key from the command line, so exporting an existing
# certificate means replacing it. After replacing, re-grant Accessibility once.
set -euo pipefail

NAME="Pasta Self-Signed"
REPLACE=0
if [[ "${1:-}" == "--replace" ]]; then REPLACE=1; shift; fi

if security find-identity -p codesigning | grep -q "$NAME"; then
  if [[ $REPLACE == 0 ]]; then
    echo "\"$NAME\" already exists in your keychain."
    [[ $# -ge 1 ]] && echo "To export it, re-run with --replace (creates a fresh one and exports that)."
    exit 0
  fi
  while security find-identity -p codesigning | grep -q "$NAME"; do
    security delete-identity -c "$NAME" >/dev/null
  done
  echo "Removed the old \"$NAME\"."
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
  printf '%s' "$PASS" > "$1.password"
  chmod 600 "$1" "$1.password"
  echo "Exported $1 (password saved in $1.password). Keep both private; they're git-ignored."
fi
