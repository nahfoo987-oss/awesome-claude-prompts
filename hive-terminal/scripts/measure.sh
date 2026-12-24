#!/bin/bash
# Measures the release app: CPU from accumulated process time, memory from Apple's footprint tool.
# Usage: scripts/measure.sh <output directory>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$1"; mkdir -p "$OUT"
BIN="$PWD/dist/Hive Terminal.app/Contents/MacOS/HiveTerminal"
P=11111111-1111-4111-8111-111111111111; T=22222222-2222-4222-8222-222222222222
seconds() { ps -o cputime= -p "$1" | awk -F'[:]' '{ s=0; for (i=1;i<=NF;i++) s=s*60+$i; print s }'; }
# name, workspace, shell startup command, extra launch arguments
run() {
  local name="$1" workspace="$2" rc="$3"; shift 3
  local home z pid a b; home="$(mktemp -d)"; z="$(mktemp -d)"
  printf '%s\n' "$rc" > "$z/.zshrc"
  cat > "$home/workspace.json" <<J
{"version":1,"workspace":"$workspace","tabs":[{"id":"$T","layout":{"pane":{"_0":"$P"}},"panes":[{"id":"$P","launcher":"shell","directory":"/tmp"}],"focused":"$P"}],"selectedTab":"$T","projectRoots":[],"instrumentsVisible":true,"filesVisible":true,"fontSize":14}
J
  HIVE_HOME="$home" ZDOTDIR="$z" SHELL=/bin/zsh "$BIN" -confirmClose NO "$@" >"$OUT/$name.log" 2>&1 & pid=$!
  sleep 15
  a=$(seconds $pid); sleep 20; b=$(seconds $pid)
  footprint -p $pid > "$OUT/$name-footprint.txt" 2>&1 || true
  local mem; mem=$(grep -m1 -iE 'Footprint:' "$OUT/$name-footprint.txt" | sed -E 's/.*Footprint: *([0-9.]+ *[KMG]B).*/\1/')
  echo "$name | $(awk "BEGIN{printf \"%.2f\", ($b-$a)/20*100}")% of one core | $mem footprint | $(ps -o rss= -p $pid | awk '{printf "%.0f MB", $1/1024}') resident" | tee -a "$OUT/measurements.txt"
  kill -TERM $pid 2>/dev/null || true; wait $pid 2>/dev/null || true
}
run genesis genesis ""
run shell-idle shell ""
run shell-idle-metal shell "" -metal YES
run shell-output shell 'while :; do printf "%s line of steady output\n" $RANDOM; sleep 0.02; done'
run shell-output-metal shell 'while :; do printf "%s line of steady output\n" $RANDOM; sleep 0.02; done' -metal YES
