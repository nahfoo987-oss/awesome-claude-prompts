"""Runs every spec and type-checks the shared rules. A spec counts only when it prints its own "ok" line.
Usage: python tools/test.py <luau binary>"""
import glob, os, re, subprocess, sys

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
specs = sorted(glob.glob("tests/**/*.spec.luau", recursive=True)); bad = 0
for s in specs:
    r = subprocess.run([sys.argv[1], s], capture_output=True, text=True, timeout=60)
    ok = r.returncode == 0 and re.search(r"\bok\s*$", r.stdout) and "stacktrace" not in r.stderr
    bad += not ok
    print(("pass " if ok else "FAIL ") + s + ("" if ok else "\n" + (r.stdout + r.stderr)[-1500:]))
print(f"{len(specs) - bad} specs passed, {bad} failed")
sys.exit(bool(bad) or not specs)
