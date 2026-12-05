#!/usr/bin/env bash
# Read the X.509 certificate itself, not version-specific apksigner labels.
# These minSdk21 development APKs include JAR/v1 plus newer APK signatures.
# Call only AFTER apksigner verify has validated consistency of all schemes.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
keytool -printcert -jarfile "$1" -rfc > "$tmp/certificate.pem"
openssl x509 -in "$tmp/certificate.pem" -outform DER -out "$tmp/certificate.der"
sha256sum "$tmp/certificate.der" | cut -d' ' -f1 | tr '[:lower:]' '[:upper:]'
