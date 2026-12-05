#!/usr/bin/env bash
# The exact Android release command, with bounded retry ONLY for transient
# dependency-download failures. Compiler/signing/resource errors fail at once.
set -uo pipefail
log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=1
for delay in 0 30 90; do
  if [ "$delay" -gt 0 ]; then
    echo "Transient repository failure; waiting ${delay}s before retry."
    sleep "$delay"
  fi
  flutter build apk --release 2>&1 | tee "$log"
  status=${PIPESTATUS[0]}
  if [ "$status" -eq 0 ]; then
    exit 0
  fi
  if ! grep -Eq 'Received status code (429|502|503|504)|Gradle threw an error while downloading artifacts from the network|Connection timed out|Read timed out' "$log"; then
    exit "$status"
  fi
done
exit "$status"
