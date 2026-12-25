#!/bin/bash
# Runs the self-driving check twice on one data folder: once to use the app, once to check what was restored.
# Usage: scripts/drive.sh <output directory>. Types into the front window, so leave the keyboard alone.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$1"; mkdir -p "$OUT"; rm -f "$OUT"/report-*.json; quit=0
PROJECT="$(cd "$(mktemp -d)" && pwd -P)/sample-project"; mkdir -p "$PROJECT/src"  # never one of your own projects
(cd "$PROJECT" && git init -qb main . && touch .git/hive-sample && echo '# Sample' > README.md && echo 'print(1)' > src/main.py)
export HIVE_VERIFY_PROJECT="$PROJECT" HIVE_HOME="$(mktemp -d)" HIVE_VERIFY_OUT="$OUT" HIVE_SOURCE="$PWD" SHELL=/bin/zsh
BIN="$(swift build --show-bin-path)/HiveTerminal"
HIVE_EXTRA=("${@:2}")
for phase in 1 2; do
  HIVE_VERIFY_PHASE=$phase "$BIN" -confirmClose NO ${HIVE_EXTRA[@]+"${HIVE_EXTRA[@]}"} > "$OUT/run-$phase.log" 2>&1 & pid=$!
  for ((i = 0; i < 290; i++)); do kill -0 $pid 2>/dev/null || break; sleep 1; done
  if kill -0 $pid 2>/dev/null; then
    echo "Phase $phase is stuck. Sampling it, then stopping it."
    screencapture -x "$OUT/stuck-$phase.png"
    sample $pid 2 -file "$OUT/sample-$phase.txt" >/dev/null 2>&1; grep -m1 -A45 'Call graph' "$OUT/sample-$phase.txt"
    kill -9 $pid
  fi
  wait $pid 2>/dev/null; code=$?; echo "phase $phase exit code $code"; [ $code -eq 0 ] || quit=1
  tail -80 "$OUT/run-$phase.log"
done
python3 - "$OUT" <<'P'
import json, os, sys
files = [f"{sys.argv[1]}/report-{p}.json" for p in (1, 2)]
checks = [x for f in files if os.path.exists(f) for x in json.load(open(f))]
bad = [x for x in checks if not x["passed"]]
print(f"{len(checks) - len(bad)} of {len(checks)} checks passed")
for x in bad: print("FAILED", x["name"], x["detail"])
if len(checks) < 60: print(f"FAILED only {len(checks)} checks ran"); bad = bad or [1]
sys.exit(bool(bad) or not all(map(os.path.exists, files)))
P
checks=$?
cat "$OUT"/run-*.log | grep "^MEASURED" || true
echo "$(cat "$OUT"/run-*.log | grep -c "^SKIP") skipped:"; cat "$OUT"/run-*.log | grep "^SKIP"
[ $quit -eq 0 ] || echo "FAILED the app did not quit cleanly"
[ $checks -eq 0 ] && [ $quit -eq 0 ]
