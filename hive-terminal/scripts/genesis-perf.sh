#!/bin/bash
# Measures how smooth Genesis is with each way of drawing its dial: orb is the current one, the others are what it replaced.
# Usage: scripts/genesis-perf.sh [output folder] [renderers]    (about 2 minutes for each renderer, orb and layers by default; keep Hive in front, hands off)
#        scripts/genesis-perf.sh trace [renderer]               (records Instruments traces to open in Xcode)
set -uo pipefail
cd "$(dirname "$0")/.."
BIN="${HIVE_APP:-$PWD/dist/Hive Terminal.app}/Contents/MacOS/HiveTerminal"
[ -n "${SKIP_BUILD:-}" ] || scripts/bundle.sh | tail -1
[ -x "$BIN" ] || { echo "Build failed. Run scripts/bundle.sh to see why."; exit 1; }
export SHELL=/bin/zsh
STAMP="$(date +%Y%m%d-%H%M%S)"  # every run gets its own folder, so nothing old is overwritten or mixed in
if [ "${1:-}" = trace ]; then
  R="${2:-orb}"; T="$PWD/validation/traces/$STAMP"; mkdir -p "$T"
  for template in "Time Profiler" "Animation Hitches" "Metal System Trace"; do
    xcrun xctrace list templates 2>/dev/null | grep -qx "$template" || { echo "This Xcode has no $template template, skipped."; continue; }
    HIVE_HOME="$(mktemp -d)" "$BIN" -confirmClose NO -dial "$R" -dialMotion full >/dev/null 2>&1 & pid=$!
    sleep 15
    xcrun xctrace record --template "$template" --attach $pid --time-limit 20s --output "$T/$R-${template// /-}.trace"
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
  done
  echo "Open the traces in $T with Instruments."; exit 0
fi
HIVE_VERIFY_PROJECT="$(cd "$(mktemp -d)" && pwd -P)/sample-project"; git init -qb main "$HIVE_VERIFY_PROJECT"; touch "$HIVE_VERIFY_PROJECT/.git/hive-sample"; export HIVE_VERIFY_PROJECT  # never one of your own
OUT="${1:-$PWD/validation/genesis}/$STAMP"; mkdir -p "$OUT"; bad=0
for r in ${2:-layers orb}; do
  HIVE_HOME="$(mktemp -d)" "$BIN" -confirmClose NO -dial "$r" -dialMotion full -frameTest "$OUT/$r.json" -frameSettle "${FRAME_SETTLE:-66}" >"$OUT/$r.log" 2>&1 & pid=$!
  if [ -n "${SHOTS:-}" ]; then sleep "${FRAME_SETTLE:-66}"; screencapture -x "$SHOTS/genesis-$r.png"; fi
  wait $pid; code=$?
  [ -f "$OUT/$r.json" ] || { echo "$r produced no report (exit $code)"; tail -5 "$OUT/$r.log"; bad=1; }
done
python3 - "$OUT" <<'P'
import glob, json, sys
order = ["canvas", "layers", "metal", "orb"]
reports = sorted((json.load(open(f)) for f in glob.glob(sys.argv[1] + "/*.json")), key=lambda r: order.index(r["renderer"]))
if not reports: sys.exit(1)
r = reports[0]
print(f"Display {r['displayHz']} Hz, window {r['window']}, thermal {r['thermal']}, low power {r['lowPower']}")
print("Screen: how often the picture changed. Metal: frames of the orb or Swarm that reached the display, by Metal's own report. Hitch: a gap over 25 ms. Main: longest main-thread gap.\n")
print(f"{'dial':8}{'case':11}{'screen fps':>11}{'Metal fps':>11}{'median ms':>11}{'p95 ms':>9}{'p99 ms':>9}{'worst ms':>10}{'hitches':>9}{'main ms':>9}{'app CPU':>9}{'Mac GPU':>9}{'app MB':>8}")
for r in reports:
    if r["capture"] != "ok": print(f"{r['renderer']}: frames on screen were {r['capture']}")
    for c in r["cases"]:
        s, m = c.get("shown"), c.get("mainThread")
        f = lambda d, k, n=1: f"{d[k]:.{n}f}" if d else "n/a"
        print(f"{r['renderer']:8}{c['name']:11}{f(s,'framesPerSecond'):>11}{f(c.get('presented'),'framesPerSecond'):>11}{f(s,'medianMs'):>11}{f(s,'p95Ms'):>9}{f(s,'p99Ms'):>9}{f(s,'longestMs'):>10}{f(s,'hitches',0):>9}{f(m,'longestMs'):>9}{c['appCPUPercent']:>8.1f}%{f(c,'gpuPercent') if c.get('gpuPercent') is not None else 'n/a':>8}%{f(c,'memoryMB',0) if c.get('memoryMB') is not None else 'n/a':>8}")
        if s and s.get('silentEndMs') is not None and max(s['silentStartMs'], s['silentEndMs']) > 100: print(f"{'':8}  no new picture for {s['silentStartMs']:.0f} ms at the start and {s['silentEndMs']:.0f} ms at the end")
        for k, v in sorted((c.get('switchMs') or {}).items()): print(f"{'':8}  to {k}: " + ' '.join(f'{x:.0f}' for x in v) + ' ms of work until the new screen was committed')
P
[ $? -eq 0 ] && [ $bad -eq 0 ]
