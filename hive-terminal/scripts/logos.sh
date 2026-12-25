#!/bin/bash
# Puts the makers' logos into your own Hive data folder. Hive shows them after its next start. Usage: scripts/logos.sh [folder]
# They come from an MIT-licensed icon package and belong to their owners, so this repository doesn't contain them. See docs/NOTICES.md.
# To go back to Hive's own symbols, delete the folder it names.
set -euo pipefail
OUT="${1:-${HIVE_HOME:-$HOME/Library/Application Support/Hive Terminal}/logos}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
curl -fsSL --max-time 90 https://registry.npmjs.org/@lobehub/icons-static-svg/-/icons-static-svg-1.107.0.tgz -o "$T/icons.tgz"
[ "$(openssl dgst -sha512 -binary "$T/icons.tgz" | openssl base64 -A)" = "eCcev8PGmtOMm67S/bzLHM/XH9XOMbdv5PW8h2gfpT7O81DbD+dz+91+I5P9YPS1HdLXViXFsHZH/jUBBvJNcA==" ] || { echo "The download isn't the expected file, so nothing was changed."; exit 1; }
mkdir -p "$OUT"
for pair in claude:claude codex:codex gemini:gemini antigravity:antigravity ollama:local; do
  tar xzOf "$T/icons.tgz" "package/icons/${pair%%:*}.svg" > "$OUT/${pair##*:}.svg"
done
echo "Five logos are in $OUT"
