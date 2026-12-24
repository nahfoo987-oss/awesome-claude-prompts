"""Compares Hive's hardware readings with macOS command-line tools. Usage: compare-metrics.py <HiveTerminal binary>"""
import json, os, re, subprocess, sys, threading

hive, seconds = sys.argv[1], 10
run = lambda *a: subprocess.run(a, capture_output=True, text=True).stdout
GB = 1024 ** 3


def vm_used():
    """Activity Monitor's definition of memory used, worked out from vm_stat."""
    t = run("vm_stat")
    page = int(re.search(r"page size of (\d+)", t).group(1))
    n = lambda name: int(re.search(re.escape(name) + r":\s+(\d+)", t).group(1))
    return page * (n("Anonymous pages") - n("Pages purgeable") + n("Pages wired down") + n("Pages occupied by compressor"))


def once():
    result = {}
    jobs = [threading.Thread(target=lambda: result.update(hive=json.loads(run(hive, "--metrics", str(seconds))))),
            threading.Thread(target=lambda: result.update(top=run("top", "-l", "2", "-s", str(seconds), "-n", "0")))]
    for j in jobs: j.start()
    for j in jobs: j.join()
    idle = float(re.findall(r"CPU usage:.*?([\d.]+)% idle", result["top"])[-1])
    swap = float(re.search(r"used = ([\d.]+)M", run("sysctl", "-n", "vm.swapusage")).group(1)) * 1024 ** 2
    gpu = re.findall(r'"Device Utilization %"=(\d+)', run("ioreg", "-r", "-c", "IOAccelerator", "-d", "1"))
    return result["hive"], 100 - idle, vm_used(), swap, max(map(int, gpu)) if gpu else None


def rounds(label):
    ok = True
    for i in range(2):
        h, cpu, mem, swap, gpu = once()
        rows = [("CPU %", h.get("cpu", -1) * 100, cpu, 4, "top"), ("Memory GB", h.get("memoryUsed", 0) / GB, mem / GB, 0.4, "vm_stat"),
                ("Swap GB", h.get("swapUsed", -GB) / GB, swap / GB, 0.1, "sysctl")]
        for name, mine, other, limit, tool in rows:
            good = abs(mine - other) <= limit
            ok &= good
            print(f"{'PASS' if good else 'FAIL'} {label} {i + 1} {name}: Hive {mine:.2f}, {tool} {other:.2f}, difference {mine - other:+.2f} (limit {limit})")
        print(f"INFO {label} {i + 1} GPU %: Hive {'n/a' if h.get('gpu') is None else round(h['gpu'] * 100)}, ioreg {gpu}. Same driver counter read moments apart, so not independent.")
        print(f"INFO {label} {i + 1} pressure level {h.get('pressure')}, thermal {h['thermal']}")
    return ok


good = rounds("idle")
# A known load: two busy processes should add about two cores.
load = [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL) for _ in range(2)]
try: good &= rounds("2-core load")
finally:
    for p in load: p.kill(); p.wait()
print("INFO pressure, macOS: " + (run("memory_pressure", "-Q").strip().splitlines() or ["n/a"])[-1])
print("INFO thermal, macOS: " + "; ".join(run("pmset", "-g", "therm").strip().splitlines()))
sys.exit(not good)
