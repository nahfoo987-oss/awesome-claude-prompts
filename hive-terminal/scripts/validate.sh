#!/bin/bash
# Everything to check on a physical Mac, in one report. Installs nothing and uses a throwaway Hive data folder.
# Usage: scripts/validate.sh            (about 25 minutes, keep hands off the keyboard while it types)
#        scripts/validate.sh quick      (about 2 minutes: agents and hardware readings only)
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/validation"; REPORT="$OUT/report.txt"; mkdir -p "$OUT"; : > "$REPORT"
APP="dist/Hive Terminal.app/Contents/MacOS/HiveTerminal"
section() { printf '\n== %s ==\n' "$1" | tee -a "$REPORT"; }
# Your home folder and user name are replaced before anything is written to the report.
log() { sed -l -e "s#$HOME#~#g" -e "s#$(id -un)#user#g" | tee -a "$REPORT"; }

section "Machine"
{ sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize; sw_vers -productVersion; xcodebuild -version; git rev-parse --short HEAD; pmset -g batt | head -1; } 2>&1 | log
section "Release build"
scripts/bundle.sh 2>&1 | tail -3 | log
[ -x "$APP" ] || { echo "The build failed. Run scripts/bundle.sh to see why." | log; exit 1; }
section "Agents"
"$APP" --doctor 2>&1 | log
section "Hardware readings against macOS tools"
python3 scripts/compare-metrics.py "$APP" 2>&1 | log
if [ "${1:-}" != quick ]; then
  echo "Hive opens and types by itself for the next few minutes. Please leave the keyboard and mouse alone."
  section "Core tests"
  { swift build --build-tests && swift test --skip-build; } 2>&1 | tail -4 | log
  section "Driven checks, Core Graphics"
  scripts/drive.sh "$OUT/cpu" 2>&1 | log
  section "Driven checks, Metal"
  scripts/drive.sh "$OUT/metal" -metal YES 2>&1 | log
  section "Genesis frame pacing, old dial against new"
  SKIP_BUILD=1 scripts/genesis-perf.sh "$OUT/genesis" 2>&1 | log
  section "CPU, memory and rendering"
  scripts/measure.sh "$OUT/measure" 2>&1 | log
fi
printf '\nReport: %s\nScreenshots: %s\n' "$REPORT" "$OUT/cpu"
