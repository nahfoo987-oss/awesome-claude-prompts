#!/bin/bash
# Measures the release app: CPU from accumulated process time, memory from Apple's footprint tool.
# Usage: scripts/measure.sh <output directory>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$1"; mkdir -p "$OUT"; : > "$OUT/measurements.txt"
BIN="$PWD/dist/Hive Terminal.app/Contents/MacOS/HiveTerminal"
SETTLE="${SETTLE:-25}" WINDOW="${WINDOW:-60}"
P=11111111-1111-4111-8111-111111111111; T=22222222-2222-4222-8222-222222222222
WORK="$(mktemp -d)"; pid=""
cleanup() { if [ -n "$pid" ]; then kill -9 "$pid" 2>/dev/null || true; fi; rm -rf "$WORK"; }
trap cleanup EXIT
seconds() { ps -o cputime= -p "$1" | awk -F: '{ s=0; for (i=1;i<=NF;i++) s=s*60+$i; print s }'; }
say() { echo "$1" | tee -a "$OUT/measurements.txt"; }
fail() { say "$1 | FAILED: $2"; tail -20 "$OUT/$1.log"; exit 1; }
stop() { kill -9 "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; pid=""; }
# name, workspace, shell startup command, extra launch arguments
run() {
  local name="$1" workspace="$2" rc="$3" home z a b cpu mem rss; shift 3
  home="$WORK/$name"; z="$WORK/$name-zsh"; mkdir -p "$home" "$z"
  printf '%s\n' "$rc" > "$z/.zshrc"
  cat > "$home/workspace.json" <<J
{"version":1,"workspace":"$workspace","tabs":[{"id":"$T","layout":{"pane":{"_0":"$P"}},"panes":[{"id":"$P","launcher":"shell","directory":"/tmp"}],"focused":"$P"}],"selectedTab":"$T","projectRoots":[],"instrumentsVisible":true,"filesVisible":true,"fontSize":14}
J
  HIVE_HOME="$home" ZDOTDIR="$z" SHELL=/bin/zsh "$BIN" -confirmClose NO "$@" >"$OUT/$name.log" 2>&1 & pid=$!
  sleep "$SETTLE"
  kill -0 "$pid" 2>/dev/null || fail "$name" "the app exited early"
  if ls "$home" | grep -q damaged; then fail "$name" "workspace.json was rejected"; fi
  # sessions.jsonl is written when a shell starts, so it tells the two workspaces apart.
  if [ "$workspace" = shell ]; then [ -s "$home/sessions.jsonl" ] || fail "$name" "no shell started"
  else [ ! -e "$home/sessions.jsonl" ] || fail "$name" "a shell started"; fi
  if [ "${1:-}" = -metal ] && ! grep -q '^renderer: metal$' "$OUT/$name.log"; then
    say "$name | not measured, Metal is unavailable here"; stop; return 0
  fi
  a=$(seconds "$pid") || fail "$name" "no CPU time"
  sleep "$WINDOW"
  b=$(seconds "$pid") || fail "$name" "the app exited while being measured"
  cpu=$(awk -v a="$a" -v b="$b" -v w="$WINDOW" 'BEGIN { printf "%.2f", (b-a)/w*100 }')
  rss=$(ps -o rss= -p "$pid" | awk '{ printf "%.0f MB", $1/1024 }') || rss="unknown"
  footprint -p "$pid" > "$OUT/$name-footprint.txt" 2>&1 || true
  mem=$(sed -nE 's/.*Footprint: *([0-9.]+ *[KMG]B).*/\1/p' "$OUT/$name-footprint.txt" | head -1) || true
  # top's MEM column reads the same kernel counter.
  [ -n "$mem" ] || mem="$(top -l 1 -pid "$pid" -stats mem 2>/dev/null | tail -1 || true) (from top)"
  screencapture -x "$OUT/$name.png" 2>/dev/null || true
  say "$name | $cpu% of one core over $WINDOW s | $mem footprint | $rss resident"
  stop
}
# HIVE_PANE_ID limits the loop to the pane: Hive also runs this file once to read PATH.
# zselect waits without starting a process.
OUTPUT='if [[ -n ${HIVE_PANE_ID-} ]]; then zmodload zsh/zselect; while :; do printf "%s line of steady output\n" $RANDOM; zselect -t 2; done; fi'
run genesis genesis ""
run shell-idle shell ""
run shell-idle-metal shell "" -metal YES
run shell-output shell "$OUTPUT"
run shell-output-metal shell "$OUTPUT" -metal YES
