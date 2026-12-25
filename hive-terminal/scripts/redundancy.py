#!/usr/bin/env python3
"""How much of what an agent read was redundant, by meaning and not only word for word. Prints numbers only, never text.

Usage: scripts/redundancy.py SESSION.jsonl... [--embed URL MODEL]
Reads Claude Code session files. Each tool result is cut into pieces of about 800 characters. Every piece gets the first label that fits:
  exact        the same piece came before
  near         at least 80% of its word triples came before in one earlier piece
  later        at least 50% of its triples come again in a later piece: read again, often after a change. The earlier copy is then the one to drop
  meaning      an embedding model finds an earlier piece at least as close as the calibrated limit (only with --embed)
  untouched    none of its rare words turns up in anything the agent wrote afterwards. Only an upper limit: it may still have mattered
  rest         none of these
Shares are given by size, and by carried size: size times the number of later requests until the next compaction, which is what a long session sends again and again.
"""
import json, math, random, re, sys, urllib.request
from collections import Counter, defaultdict

SIZE = 800
word = re.compile(r"[A-Za-z_][A-Za-z0-9_]+|\d+")

def text_of(c):
    if isinstance(c, str): return c
    return "\n".join(b.get("text", "") for b in c or [] if isinstance(b, dict) and b.get("type") == "text")

def read(path):
    """Tool texts, what the agent wrote, request count at each, and where the session was compacted."""
    results, wrote, cuts, seen, n, tools = [], [], [], set(), 0, {}
    for line in open(path, encoding="utf-8", errors="replace"):
        try: o = json.loads(line)
        except ValueError: continue
        if o.get("isSidechain"): continue
        if o.get("subtype") == "compact_boundary": cuts.append(n)
        m = o.get("message") or {}
        c = m.get("content")
        if o.get("type") == "assistant":
            if m.get("id") not in seen: seen.add(m.get("id")); n += 1
            for b in c if isinstance(c, list) else []:
                if b.get("type") == "text": wrote.append((n, b.get("text", "")))
                elif b.get("type") == "tool_use": wrote.append((n, json.dumps(b.get("input"), ensure_ascii=False))); tools[b.get("id")] = b.get("name", "")
        elif o.get("type") == "user" and isinstance(c, list):
            for b in c:
                if b.get("type") == "tool_result":
                    t = text_of(b.get("content"))
                    if t: results.append((n, tools.get(b.get("tool_use_id"), ""), t))
    return results, wrote, cuts, n

def pieces(t):
    out, cur, size = [], [], 0
    for l in t.split("\n"):
        while len(l) > 2 * SIZE: out.append(l[:SIZE]); l = l[SIZE:]
        cur.append(l); size += len(l) + 1
        if size >= SIZE: out.append("\n".join(cur)); cur, size = [], 0
    if cur and (size > 80 or not out): out.append("\n".join(cur))
    return [p for p in out if p.strip()]

def triples(t):
    w = [x.lower() for x in word.findall(t)]
    return {hash(tuple(w[i:i + 3])) for i in range(len(w) - 2)}

def embed(url, model, texts):
    out = []
    for i in range(0, len(texts), 16):
        r = urllib.request.Request(url + "/api/embed", json.dumps({"model": model, "input": [t[:1600] for t in texts[i:i + 16]]}).encode(), {"Content-Type": "application/json"})
        for v in json.load(urllib.request.urlopen(r, timeout=300))["embeddings"]:
            k = math.sqrt(sum(x * x for x in v)) or 1; out.append([x / k for x in v])
    return out

def analyse(path, vectors=None):
    results, wrote, cuts, requests = read(path)
    P = [(at, p, i) for i, (at, _, t) in enumerate(results) for p in pieces(t)]
    if not P: return None
    T = [triples(p) for _, p, _ in P]
    index = defaultdict(list)
    for i, t in enumerate(T):
        for h in t: index[h].append(i)
    def best(i, later):
        c = Counter()
        for h in T[i]:
            hits = index[h]
            if len(hits) > 200: continue   # boilerplate such as brackets and headers
            for j in hits:
                if (j > i if later else j < i) and P[j][2] != P[i][2]: c[j] += 1
        return max((k / len(T[i]) for k in c.values()), default=0)
    # Rare: in at most three pieces, five letters or more.
    count = Counter(w for _, p, _ in P for w in set(x.lower() for x in word.findall(p)) if len(w) >= 5)
    last = {}
    for at, t in wrote:
        for w in set(x.lower() for x in word.findall(t)): last[w] = at
    V, limit = None, None
    if vectors:
        V = vectors([p for _, p, _ in P])
        import numpy as np
        V = np.array(V, dtype="float32")
        # Two random pieces of one session are alike too. The limit is what only 1 in 1,000 random pairs reaches, and never under 0.9.
        r = random.Random(7); pairs = [(r.randrange(len(P)), r.randrange(len(P))) for _ in range(20000)]
        near = sorted(float(V[a] @ V[b]) for a, b in pairs if P[a][2] != P[b][2] and not (T[a] & T[b]))
        limit = max(0.9, near[int(len(near) * 0.999)]) if near else 1.0
    size, carried, seen = Counter(), Counter(), {}
    for i, (at, p, r) in enumerate(P):
        end = next((c for c in cuts if c > at), requests)
        key = re.sub(r"\s+", " ", p.strip())
        if seen.get(key, r) != r: kind = "exact"
        elif T[i] and best(i, False) >= 0.8: kind = "near"
        elif T[i] and best(i, True) >= 0.5: kind = "later"
        elif V is not None and i and max((float(x) for j, x in enumerate(V[:i] @ V[i]) if P[j][2] != r), default=0) >= limit: kind = "meaning"
        else:
            rare = {w for w in (x.lower() for x in word.findall(p)) if len(w) >= 5 and count[w] <= 3}
            kind = "untouched" if rare and not any(last.get(w, -1) > at for w in rare) else "rest"
        seen.setdefault(key, r)
        size[kind] += len(p); carried[kind] += len(p) * max(end - at, 0)
    return dict(requests=requests, compactions=len(cuts), results=len(results), pieces=len(P), chars=sum(size.values()), size=size, carried=carried, limit=limit)

def main():
    a = sys.argv[1:]; vec = None
    if "--embed" in a:
        i = a.index("--embed"); url, model = a[i + 1], a[i + 2]; del a[i:i + 3]
        vec = lambda t: embed(url, model, t)
    kinds = ["exact", "near", "later"] + (["meaning"] if vec else []) + ["untouched", "rest"]
    print(f"{'session':10}{'requests':>9}{'results':>9}{'pieces':>8}{'KB':>7}  {'by':9}" + "".join(f"{k:>11}" for k in kinds))
    for n, f in enumerate(a, 1):
        r = analyse(f, vec)
        if not r: print(f"{n:<10} no tool text"); continue
        for name in ("size", "carried"):
            c = r[name]; t = sum(c.values()) or 1
            head = f"{n:<10}{r['requests']:>9}{r['results']:>9}{r['pieces']:>8}{r['chars'] / 1000:>7.0f}" if name == "size" else " " * 43
            print(head + f"  {name:9}" + "".join(f"{c[k] / t:>10.1%} " for k in kinds) + (f" limit {r['limit']:.2f}" if name == "size" and r["limit"] else ""))
if __name__ == "__main__": main()
