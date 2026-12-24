import glob, os, pathlib, subprocess, sys, tempfile
name = sys.argv[1]; got = [p for p in glob.glob(f"*/{name}.luau") if not p.startswith(("seed/", "hidden/"))]
if len(got) != 1: sys.exit(f"Expected one <folder>/{name}.luau, found {got}")
src = pathlib.Path(got[0]).read_text(); d = tempfile.mkdtemp()
pathlib.Path(d, "m.luau").write_text(src); pathlib.Path(d, "t.luau").write_text('local M = require("./m") :: any\n' + pathlib.Path(__file__).parent.joinpath("hidden", name + ".luau").read_text() + '\nprint("hidden spec ok")')
r = subprocess.run([os.environ.get("LUAU", "luau"), d + "/t.luau"], capture_output=True, text=True, timeout=20)
print((r.stdout + r.stderr).replace(d, "")[-900:]); sys.exit(r.returncode)
