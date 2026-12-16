#!/bin/bash
# Make macOS stop asking for Documents access every time the app is rebuilt.
#
# The permission you grant in that dialog is remembered against the app's code
# signature. build.sh signs ad-hoc ("--sign -"), which carries no identity at all:
# macOS can only key the grant to the exact bytes of the binary, so the next build
# is, as far as it is concerned, a different app — and it asks again.
#
# This makes a self-signed code-signing certificate, once. After it exists, build.sh
# signs with it, every build carries the same identity, and the dialog comes back
# only the first time.
#
# Nothing here is sent anywhere. The certificate is yours, it lives in your login
# keychain, and it is only good for signing code on this Mac — it is not an Apple
# Developer ID and says nothing about the app to anyone else.
#
# Run it once:   ./make-signing-cert.sh
# Undo it:       security delete-certificate -c "Simeon Local Signing"
#
# Releases: ./make-signing-cert.sh "Simeon Release Signing", once ever, on the Mac releases are made on. Every
# release is signed with it (build.sh, release.sh), so on students' Macs each update is the same app and nothing is
# asked again. It's kept: a copy goes, with a password you choose, to ~/Desktop, and on another Mac
#   ./make-signing-cert.sh --import "<that .p12>"
# brings that same one in. Never make a second release certificate and never delete it: a new one makes every
# student's Mac ask for Calendar, Documents and the rest once more.
set -euo pipefail

KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
REL="Simeon Release Signing"
BACKUP_DIR="$HOME/Desktop"

if [ "${1:-}" = "--import" ]; then
  P12="${2:?usage: ./make-signing-cert.sh --import <file.p12>}"
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
  read -r -s -p "The .p12's password: " PASS; echo
  /usr/bin/openssl pkcs12 -in "$P12" -passin "pass:$PASS" -nokeys -clcerts -out "$TMP/cert.pem" 2>/dev/null \
    || /usr/bin/openssl pkcs12 -legacy -in "$P12" -passin "pass:$PASS" -nokeys -clcerts -out "$TMP/cert.pem"
  security import "$P12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign
  echo "   (macOS will ask for your login password: this lets codesign use it)"
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"
  security find-identity -v -p codesigning | grep "$REL" || true
  exit 0
fi

NAME="${1:-Simeon Local Signing}"

if security find-identity -v -p codesigning | grep -q "\"$NAME\""; then
  echo "Already there: \"$NAME\". Nothing to do — just run ./build.sh."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# macOS's own openssl, on purpose. A Homebrew or Anaconda OpenSSL 3 writes the
# bundle with algorithms Apple's Security framework will not read, and the import
# fails with "MAC verification failed during PKCS12 import (wrong password?)".
SSL=/usr/bin/openssl
# A throwaway password for the bundle, which lives for the length of this script.
# Not an empty one: OpenSSL and macOS disagree about how to hash an empty password.
PASS="$("$SSL" rand -hex 12)"     # (not tr < /dev/urandom | head: under pipefail its broken pipe quit the script, silently)

echo "== making a code-signing certificate: $NAME"
echo "   using $SSL — $("$SSL" version)"
DAYS=3650; [ "$NAME" = "$REL" ] && DAYS=10950     # a release's lasts 30 years: releases can't be signed once it's run out
"$SSL" req -x509 -newkey rsa:2048 -nodes -days "$DAYS" -sha256 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null
"$SSL" pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/id.p12" -passout "pass:$PASS" -name "$NAME"

echo "== putting it in your login keychain"
echo "   (macOS may ask for your login password)"
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign

echo "== trusting it for signing code"
echo "   (macOS will ask for your login password again — this is the step that lets"
echo "    codesign use it, and it changes nothing outside your own account)"
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"

if [ "$NAME" = "$REL" ]; then
  # kept, with a password you choose, for the day releases are made on another Mac (--import there)
  mkdir -p "$BACKUP_DIR"
  echo "== keeping a copy in $BACKUP_DIR (choose a password for it, and keep that too)"
  read -r -s -p "Password for the copy: " KEEP; echo
  "$SSL" pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$BACKUP_DIR/$REL.p12" -passout "pass:$KEEP" -name "$NAME"
  chmod 600 "$BACKUP_DIR/$REL.p12"
  echo "   $BACKUP_DIR/$REL.p12 — never on GitHub"
fi

echo
security find-identity -v -p codesigning | grep "$NAME" || true
echo
echo "Done. Now run ./build.sh, open the app, and allow Documents access once more."
echo "That is the last time it should ask."
echo
echo "If a dialog says codesign wants to use the key, choose Always Allow."
