"""Sculpts the four tidal creatures, the egg, the boats, plants, finds and wreck from smooth shapes, paints them, and writes
src/shared/Sculpts/<id>.luau (read by the game) and assets/<id>.glb (for importing by hand).
Units are studs, Y is up, creatures face +Z. Usage: python art/sculpt.py [id ...]
Needs: numpy scikit-image fast-simplification trimesh"""
import base64, os, sys
import numpy as np
from skimage.measure import marching_cubes
import fast_simplification, trimesh

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
A = lambda *v: np.array(v, float)
def hexa(h): return A(*(int(h[i:i+2], 16) / 255 for i in (0, 2, 4)))
TEAL, DEEP, SKY, CREAM, RUST, CORAL = map(hexa, ("2C7383", "1B4654", "58A9AE", "EBDDBD", "B8583C", "E2765A"))
PALE, MOSS, LEAF, BRASS, VERD, ROPE = map(hexa, ("F0B08E", "6F8A4E", "93A95A", "B98A3A", "4F9C86", "D3B988"))
WOOD, INK, AMBER, GLOW, STONE = map(hexa, ("6E5A4B", "15191C", "F0A42E", "FFD27A", "C9BCA0"))

def rot(x=0, y=0, z=0):
    cx, sx, cy, sy, cz, sz = np.cos(x), np.sin(x), np.cos(y), np.sin(y), np.cos(z), np.sin(z)
    return A([1,0,0],[0,cx,-sx],[0,sx,cx]) @ A([cy,0,sy],[0,1,0],[-sy,0,cy]) @ A([cz,-sz,0],[sz,cz,0],[0,0,1])

def ball(c, r, R=None):
    c, r = A(*c), A(*r) if np.ndim(r) else A(r, r, r)
    def f(p):
        q = p - c
        if R is not None: q = q @ R
        k0 = np.linalg.norm(q / r, axis=-1); k1 = np.linalg.norm(q / r**2, axis=-1)
        return k0 * (k0 - 1) / np.maximum(k1, 1e-6)
    return f

def limb(a, b, ra, rb):
    a, b = A(*a), A(*b); d = b - a; L = d @ d
    def f(p):
        t = np.clip(((p - a) @ d) / L, 0, 1)
        return np.linalg.norm(p - a - t[..., None] * d, axis=-1) - (ra + (rb - ra) * t)
    return f

def ring(c, R, r, axis=1):
    c = A(*c); o = [i for i in range(3) if i != axis]
    def f(p):
        q = p - c
        return np.hypot(np.hypot(q[..., o[0]], q[..., o[1]]) - R, q[..., axis]) - r
    return f

def path(pts, radii, n=14):
    """a smooth tube through points"""
    pts = A(*pts); t = np.linspace(0, len(pts) - 1, n); out = []
    pad = np.vstack([2 * pts[0] - pts[1], pts, 2 * pts[-1] - pts[-2]])
    def at(u):
        i = min(int(u), len(pts) - 2); f = u - i; a, b, c, d = pad[i:i+4]
        return 0.5 * (2*b + (c-a)*f + (2*a-5*b+4*c-d)*f*f + (3*b-a-3*c+d)*f**3)
    P = [at(u) for u in t]; Rr = np.interp(t, range(len(pts)), radii)
    return [limb(P[i], P[i+1], Rr[i], Rr[i+1]) for i in range(n - 1)]

def noise(p, s, seed=0):
    r = np.random.default_rng(seed); v = 0
    for i in range(7):
        k = r.normal(size=3); k *= s * (0.7 + 0.25 * i) / np.linalg.norm(k); v = v + np.sin(p @ k + r.uniform(0, 6.3))
    return v / 3.2

class Sculpt:
    """shapes = [(sdf, colour, blend)]; carve = [(sdf, colour)]"""
    def __init__(self): self.s, self.c, self.paint, self.bump = [], [], None, None
    def add(self, f, col, k=0.12):
        for g in (f if isinstance(f, list) else [f]): self.s.append((g, col, k))
        return self
    def carve(self, f, col): self.c.append((f, col)); return self
    def dist(self, p):
        d = None
        for f, _, k in self.s:
            e = f(p)
            if d is None: d = e; continue
            h = np.clip(0.5 + 0.5 * (d - e) / k, 0, 1); d = d * (1 - h) + e * h - k * h * (1 - h)
        for f, _ in self.c:
            e = -f(p); h = np.clip(0.5 + 0.5 * (e - d) / 0.03, 0, 1); d = d * (1 - h) + e * h + 0.03 * h * (1 - h)
        if self.bump: d = d + self.bump(p)
        return d
    def mesh(self, lo, hi, faces, step=0.045):
        ax = [np.arange(l, h, step) for l, h in zip(lo, hi)]
        g = np.stack(np.meshgrid(*ax, indexing="ij"), -1)
        v, f, _, _ = marching_cubes(self.dist(g).astype(np.float32), 0, spacing=(step,) * 3)
        v = v + A(*lo)
        if len(f) > faces: v, f = fast_simplification.simplify(v.astype(np.float32), f.astype(np.int64), 1 - faces / len(f))
        v = v.astype(float); e = 0.02
        n = np.stack([self.dist(v + e * a) - self.dist(v - e * a) for a in np.eye(3)], -1)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        tri = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
        if np.sum(tri * n[f[:, 0]]) < 0: f = f[:, ::-1]
        w = np.stack([np.exp(-np.clip(s(v), 0, 9) / 0.045) + 1e-9 for s, _, _ in self.s], 1)
        col = (w @ np.stack([c for _, c, _ in self.s])) / w.sum(1, keepdims=True)
        for s, c in self.c: col = np.where((np.abs(s(v)) < 0.03)[:, None], c, col)
        if self.paint: col = self.paint(v, n, col)
        # soft shading in the folds, the way a hand-painted texture has it
        ao = np.ones(len(v))
        for r in (0.12, 0.3): ao *= 0.62 + 0.38 * np.clip(self.dist(v + n * r) / r, 0, 1)
        col = col * (0.42 + 0.58 * ao)[:, None] * (1 + 0.07 * noise(v, 9, 5))[:, None] * (0.9 + 0.14 * n[:, 1:2])
        return v, f, n, np.clip(col, 0, 1)

def mix(a, b, t): t = np.clip(t, 0, 1)[:, None]; return a * (1 - t) + b * t

def fin(root, tips, col, tip_col, thick=0.045, dip=0.2, m=5, n=5):
    """a webbed fin: straight ribs from root points to tips, cloth sagging between them"""
    root, tips = A(*root), A(*tips); K = len(root); V, C = [], []
    cols = (K - 1) * m + 1
    for i in range(cols):
        u = i / m; k = min(int(u), K - 2); t = u - k
        a, b = root[k] * (1 - t) + root[k+1] * t, tips[k] * (1 - t) + tips[k+1] * t
        web = 4 * t * (1 - t)
        for j in range(n + 1):
            s = j / n * (1 - dip * web); V.append(a + (b - a) * s)
            c = col * (1 - j / n) + tip_col * j / n
            C.append(c * (0.62 + 0.38 * min(1, web * 2.2)) * (0.86 if j == n else 1))
    V, C = A(*V), A(*C); F = []
    for i in range(cols - 1):
        for j in range(n):
            q = i * (n + 1) + j; F += [(q, q + n + 1, q + 1), (q + 1, q + n + 1, q + n + 2)]
    F = np.array(F); N = np.zeros_like(V); fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for i in range(3): np.add.at(N, F[:, i], fn)
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    ribs = [lambda_mesh(root[k], tips[k], thick * 1.5, thick * 0.6, col * 0.55) for k in range(K)]
    return join((np.vstack([V + N * thick / 2, V - N * thick / 2]), np.vstack([F, F[:, ::-1] + len(V)]), np.vstack([N, -N]), np.vstack([C, C])), *ribs)

def lambda_mesh(a, b, ra, rb, col, sides=6):
    d = b - a; d = d / np.linalg.norm(d); x = np.cross(d, A(0.3, 1, 0.2)); x /= np.linalg.norm(x); y = np.cross(d, x)
    t = np.arange(sides) * 2 * np.pi / sides; r = np.cos(t)[:, None] * x + np.sin(t)[:, None] * y
    V = np.vstack([a + r * ra, b + r * rb]); F = []
    for i in range(sides):
        j = (i + 1) % sides; F += [(i, j, i + sides), (j, j + sides, i + sides)]
    F += [(sides, sides + i, sides + i + 1) for i in range(1, sides - 1)]
    return V, np.array(F), np.vstack([r, r]), np.tile(col, (2 * sides, 1))

def eye(c, r, look, iris=AMBER):
    s = trimesh.creation.icosphere(subdivisions=3, radius=1); n = s.vertices; look = A(*look) / np.linalg.norm(look)
    d = n @ look; up = np.cross(look, np.cross(A(0, 1, 0), look)); up /= np.linalg.norm(up); side = np.cross(up, look)
    col = np.tile(iris, (len(n), 1)) * (1.05 - 0.35 * np.clip((n @ up + 0.2), 0, 1))[:, None]
    col[d < 0.5] = iris * 0.35
    pupil = ((n @ side) / 0.36) ** 2 + ((n @ up) / 0.5) ** 2 < 1
    col[pupil & (d > 0)] = INK
    shine = np.linalg.norm(n - (look * 0.86 + up * 0.4 + side * 0.28), axis=1) < 0.27
    col[shine] = 1
    keep = (d > -0.45)[s.faces].all(1); used = np.unique(s.faces[keep]); at = np.zeros(len(n), int); at[used] = range(len(used))
    return n[used] * r + A(*c), at[s.faces[keep]], n[used].copy(), np.clip(col, 0, 1)[used]

def join(*ms):
    V, F, N, C, o = [], [], [], [], 0
    for v, f, n, c in ms: V.append(v); F.append(f + o); N.append(n); C.append(c); o += len(v)
    return np.vstack(V), np.vstack(F), np.vstack(N), np.vstack(C)

def flip(m): v, f, n, c = m; s = A(-1, 1, 1); return v * s, f[:, ::-1], n * s, c
def line(pts, r=.022, col=None, n=14):
    """a drawn line, such as a mouth, laid on the skin"""
    q = path(pts, (r,) * len(pts), n); del q
    t = np.linspace(0, len(pts) - 1, n); P = np.stack([np.interp(t, range(len(pts)), A(*pts)[:, i]) for i in range(3)], 1)
    return join(*[lambda_mesh(P[i], P[i+1], r, r, INK if col is None else col, 5) for i in range(n - 1)])
def on(s, pts, lift=.004):
    """push points out onto the surface of a sculpt along Z"""
    out = []
    for x, y, z in pts:
        zs = np.linspace(z + .8, z - .8, 400); d = s.dist(np.stack([np.full(400, x), np.full(400, y), zs], 1)); hit = np.argmax(d < 0)
        out.append((x, y, zs[hit] + lift))
    return out
def pair(m): return join(m, flip(m))

def skin(belly=0.0, spots=0.35, rust=None):
    def paint(v, n, c):
        base = np.linalg.norm(c - TEAL, axis=1) < 0.12
        k = noise(v, 5, 1); s = mix(c, DEEP, (k - 0.1) * 1.3); s = mix(s, SKY, (noise(v, 7, 2) - spots) * 3)
        s = mix(s, PALE * 0.95, (noise(v, 13, 3) - 0.75) * 4)
        s = mix(s, CREAM, (-n[:, 1] - belly) * 3)
        return np.where(base[:, None], s, c)
    return paint

def skimmer():
    s = Sculpt(); s.paint = skin(0.15)
    s.add(ball((0, 2.75, 0), (0.62, 0.36, 1.35)), TEAL)
    for x in (-1, 1):
        s.add(path([(x*.3, 2.75, .25), (x*1.1, 2.8, .1), (x*1.9, 2.72, -.35), (x*2.6, 2.45, -.95)], (.3, .2, .12, .04), 9), TEAL, .3)
        s.add(ball((x*.95, 2.75, -.05), (.95, .13, .72), rot(0, -x*.35, 0)), TEAL, .3)
        s.add(ball((x*.36, 2.97, 1.3), .27), TEAL, .15)
    s.add(ball((0, 2.72, 1.35), (.52, .36, .6)), TEAL, .2).add(ball((0, 2.58, 1.8), (.34, .2, .28)), CREAM, .15)
    s.add(path([(0, 2.75, -1.1), (0, 2.78, -1.9), (0, 3, -2.7)], (.2, .1, .03), 7), TEAL, .2)
    mouth = line(on(s, [(x, 2.6 + .5 * x * x, 1.8) for x in np.linspace(-.24, .24, 13)]), .02)
    body = join(s.mesh((-2.8, 2, -2.9), (2.8, 3.4, 2.2), 3600), pair(eye((.42, 3.03, 1.42), .25, (.75, .15, .7))), mouth)
    big = fin([(0, 2.95, .5), (0, 3, .1), (0, 3, -.35), (0, 2.95, -.8)], [(0, 4.2, .35), (0, 5.3, -.55), (0, 4.6, -1.35), (0, 3.7, -1.75)], RUST, PALE)
    small = fin([(1.2, 2.86, .05), (1.25, 2.86, -.3), (1.3, 2.82, -.6)], [(1.45, 3.7, -.2), (1.55, 3.85, -.85), (1.6, 3.3, -1.15)], RUST, PALE)
    def leg(x, z):
        l = Sculpt(); y = 1.5
        l.add(path([(x*.7, 2.65, z*.7), (x, y, z), (x*1.08, .12, z*1.05)], (.2, .1, .08), 7), RUST * .8, .08)
        l.add(ball((x, y, z), .16), CORAL, .06).add(ball((x*1.1, .08, z*1.05+.1), (.24, .1, .32)), CORAL, .08)
        return l.mesh((x*1.1-.35, -.05, min(z, 0)*1.1-.4), (x*1.1+.35 if x else .35, 2.8, max(z, 0)*1.1+.45), 420, .035) if x == 0 else l.mesh((min(x*.6, x*1.2)-.3, -.05, z-.45), (max(x*.6, x*1.2)+.3, 2.8, z+.5), 420, .035)
    return {"body": (join(body), (0, 2.75, 0)), "sail": (join(big, pair(small)), (0, 2.95, -.2)),
            "legA": (leg(.62, .55), (.45, 2.6, .4)), "legB": (join(leg(-.62, .55), leg(0, -.75)), (0, 2.6, 0))}

def bellcrab():
    from scipy.interpolate import PchipInterpolator
    prof = A((0, 3.32), (.5, 3.28), (.95, 3.05), (1.18, 2.6), (1.27, 2.0), (1.38, 1.6), (1.6, 1.32))
    curve = PchipInterpolator(prof[::-1, 1], prof[::-1, 0])
    def bell(p):
        r, y = np.hypot(p[..., 0], p[..., 2] + .1), p[..., 1]
        R = curve(np.clip(y, 1.3, 3.32)); return np.maximum((r - R) * .8, np.maximum(1.3 - y, y - 3.34))
    b = Sculpt(); b.add(bell, VERD)
    for y, R in ((2.72, 1.14), (1.98, 1.27), (1.4, 1.52)): b.add(ring((0, y, -.1), R, .06), BRASS, .04)
    b.add(ring((0, 3.58, -.1), .24, .085, 2), BRASS, .06).add(ball((0, 3.33, -.1), (.3, .14, .3)), BRASS, .06)
    for a, y, q in ((.5, 2.3, .15), (.68, 2.15, .11), (.42, 2.05, .1), (2.6, 1.75, .16), (2.8, 1.62, .11), (-1.2, 2.4, .13), (-1.05, 2.25, .1)):
        R = curve(y); b.add(ball((np.sin(a) * R, y, np.cos(a) * R - .1), (q, q, q)), CREAM, .03)
    def patina(v, n, c):
        green = np.linalg.norm(c - VERD, axis=1) < .15
        s = mix(c, BRASS * .85, (noise(v, 4, 4) - .15) * 1.8); s = mix(s, hexa("7CC2AC"), (noise(v, 8, 6) - .45) * 2.4)
        drip = noise(v * A(1, .15, 1), 9, 7); s = mix(s, hexa("2F6658"), (drip - .35) * 2)
        return np.where(green[:, None], s, c)
    b.paint = patina
    bellm = b.mesh((-1.8, 1.15, -1.9), (1.8, 4, 1.7), 3600)
    rp = Sculpt()
    for i in range(30):
        t = i / 30 * 2 * np.pi; q = lambda u, y: (np.cos(u) * 1.56, y, np.sin(u) * 1.56 - .1)
        rp.add(limb(q(t, 1.2), q(t + .27, 1.36), .105, .105), ROPE if i % 2 else ROPE * .88, .03)
    rp.add(ball((1.02, 1.2, 1.2), .2), ROPE, .05).add(path([(1.02, 1.15, 1.25), (1.1, .85, 1.36), (1.06, .5, 1.4)], (.1, .1, .15), 5), ROPE, .05)
    rope = rp.mesh((-1.85, .3, -1.95), (1.85, 1.65, 1.75), 1700)
    s = Sculpt(); s.paint = skin(.1)
    s.add(ball((0, .95, .1), (1.3, .52, 1.12)), TEAL).add(ball((0, .84, 1.35), (.8, .44, .6)), TEAL, .25)
    s.add(ball((0, .62, 1.62), (.55, .24, .36)), CREAM, .15)
    for x in (-1, 1): s.add(ball((x*.4, 1.12, 1.78), .27), TEAL, .12)
    mouth = line(on(s, [(x, .72 + .5 * x * x, 1.9) for x in np.linspace(-.28, .28, 13)]), .022)
    body = join(s.mesh((-1.5, .3, -1.2), (1.5, 1.6, 2.4), 2000), pair(eye((.41, 1.16, 1.86), .25, (.35, .12, 1))), mouth, bellm, rope)
    c = Sculpt()
    c.add(path([(1.0, .85, .7), (1.75, .8, 1.1), (1.8, .75, 1.6)], (.2, .2, .26), 6), TEAL, .1)
    c.add(ball((1.72, .72, 2.05), (.42, .36, .5), rot(0, -.25, 0)), TEAL, .12)
    c.add(path([(1.92, .8, 2.3), (1.86, .82, 2.75), (1.42, .74, 2.95)], (.2, .16, .05), 6), RUST, .1)
    c.add(path([(1.42, .62, 2.3), (1.22, .58, 2.6), (1.28, .6, 2.88)], (.15, .11, .04), 6), RUST, .1)
    sk = skin(.3)
    c.paint = lambda v, n, k: mix(sk(v, n, k), CORAL, (noise(v, 6, 8) - .1) * 1.2 * (v[:, 2] > 1.9))
    claw = c.mesh((.7, .1, .4), (2.5, 1.4, 3.2), 1300, .04)
    def legs(zs):
        out = []
        for x, z, a in zs:
            l = Sculpt(); d = lambda r: (x * r * np.cos(a), r * np.sin(a) + z)
            (x0, z0), (x1, z1), (x2, z2) = d(.9), d(1.75), d(2.25)
            l.add(limb((x0, .85, z0), (x1, 1.05, z1), .17, .16), TEAL, .06).add(limb((x1, 1.05, z1), (x2, .05, z2), .17, .04), RUST, .08)
            l.add(ball((x1, 1.07, z1), .19), CORAL, .06); l.paint = skin(.4)
            out.append(l.mesh((min(x0, x2)-.3, -.05, min(z0, z2)-.3), (max(x0, x2)+.3, 1.4, max(z0, z2)+.3), 360, .04))
        return join(*out)
    return {"body": (body, (0, 1, 0)), "claws": (pair(claw), (0, .85, .8)),
            "legA": (legs([(1, .35, .15), (-1, 0, -.15), (1, -.4, -.5)]), (0, .9, 0)), "legB": (legs([(-1, .35, .15), (1, 0, -.15), (-1, -.4, -.5)]), (0, .9, 0))}

def lampfin():
    s = Sculpt()
    spine = [(0, .35, -.1), (0, 1.0, .12), (0, 1.9, .1), (0, 2.8, -.12), (0, 3.55, -.05), (0, 4.15, .15)]
    s.add(path(spine, (.2, .3, .46, .5, .34, .32), 16), TEAL, .12)
    s.add(path([(0, 1.1, .28), (0, 2, .4), (0, 2.8, .26), (0, 3.6, .22)], (.18, .32, .34, .22), 10), CREAM, .1)
    s.add(ball((0, 4.45, .25), (.44, .4, .5)), TEAL, .15).add(ball((0, 4.32, .72), (.28, .2, .36)), TEAL, .15).add(ball((0, 4.2, .72), (.24, .12, .3)), CREAM, .06)
    for x in (-1, 1): s.add(ball((x*.33, 4.58, .48), .26), TEAL, .1)
    s.add(path([(0, .4, -.1), (0, .15, -.45), (0, .22, -.95), (0, .6, -1.25)], (.22, .2, .13, .06), 9), TEAL, .12)
    s.add(path([(0, 4.75, .1), (0, 5.5, .1), (0, 6.0, .55), (0, 5.95, 1.1), (0, 5.75, 1.25)], (.13, .08, .06, .06, .07), 14), WOOD, .08)
    mouth = line(on(s, [(x, 4.24 + .6 * x * x, .9) for x in np.linspace(-.2, .2, 13)]), .018)
    sk = skin(.95, .3); s.paint = lambda v, n, c: mix(sk(v, n, c), PALE, (noise(v, 11, 9) - .55) * 3 * (v[:, 2] < .25))
    body = join(s.mesh((-.9, -.1, -1.5), (.9, 6.2, 1.5), 3600), pair(eye((.36, 4.62, .56), .25, (.75, .1, .65))))
    b = Sculpt(); b.add(ball((0, 5.1, 1.27), (.33, .5, .33)), GLOW)
    lamp = b.mesh((-.5, 4.4, .8), (.5, 5.8, 1.8), 500, .05)[:3]; lamp = (*lamp, np.tile(GLOW, (len(lamp[0]), 1)))
    cage = []
    for i in range(6):
        t = i * np.pi / 3; pts = [A(np.cos(t) * r, y, 1.27 + np.sin(t) * r) for r, y in ((.06, 5.72), (.27, 5.45), (.36, 5.1), (.25, 4.78), (.03, 4.52))]
        cage += [lambda_mesh(pts[k], pts[k+1], .035, .035, RUST * .8, 5) for k in range(4)]
    crest = fin([(0, 4.8, 0), (0, 4.5, -.22), (0, 4.0, -.35), (0, 3.4, -.4), (0, 2.8, -.55)], [(0, 5.45, -.65), (0, 5.1, -1.15), (0, 4.4, -1.3), (0, 3.6, -1.2), (0, 2.7, -1.05)], TEAL, PALE)
    tail = fin([(0, .45, -1.15), (0, .6, -1.22), (0, .72, -1.2)], [(0, .35, -2.1), (0, 1.35, -2.15), (0, 1.75, -1.35)], TEAL, PALE)
    foot = fin([(-.1, .1, -.1), (0, .08, .05), (.1, .1, -.1)], [(-.75, .04, .15), (0, .04, .75), (.75, .04, .15)], TEAL, PALE)
    arm = fin([(.36, 3.3, .1), (.42, 3.05, .02), (.42, 2.8, -.05)], [(1.15, 3.0, -.1), (1.2, 2.3, -.25), (.75, 1.95, -.25)], TEAL, PALE)
    ear = fin([(.36, 4.62, .1), (.4, 4.45, .05), (.36, 4.3, 0)], [(.95, 5.05, -.35), (1.0, 4.5, -.5), (.75, 4.0, -.4)], TEAL, PALE)
    return {"body": (join(body, mouth, crest, foot, pair(ear), *cage), (0, .3, 0)), "glow": (lamp, (0, 5.7, 1.27)),
            "arms": (pair(arm), (0, 3.1, 0)), "tail": (tail, (0, .55, -1.1))}

def mudpup():
    s = Sculpt(); sk = skin(.25, .3)
    s.add(ball((0, 1.1, -.35), (.98, .78, 1.35)), TEAL, .3).add(ball((0, 1.3, 1.15), (1.05, .72, .82)), TEAL, .3)
    s.add(ball((0, 1.05, 1.45), (.92, .42, .66)), CREAM, .12).add(ball((0, .75, -.2), (.75, .55, 1.2)), CREAM, .15)
    s.add(path([(0, 1.1, -1.4), (0, 1.15, -2.0), (0, 1.6, -2.4), (0, 2.1, -2.35)], (.5, .33, .2, .1), 10), TEAL, .25)
    for x in (-1, 1): s.add(ball((x*.62, 1.78, 1.42), .33), TEAL, .15)
    mouth = line(on(s, [(x, 1.04 + .16 * x * x, 1.7) for x in np.linspace(-.72, .72, 25)]), .03, n=20)
    rng = np.random.default_rng(4)
    for i in range(34): # moss blanket
        a, r = rng.uniform(0, 6.3), np.sqrt(rng.uniform(0, 1)); x, z = np.cos(a) * r * .72, np.sin(a) * r * 1.1 - .45
        y = 1.1 + .78 * np.sqrt(max(0, 1 - (x/.98)**2 - ((z+.35)/1.35)**2)); s.add(ball((x, y, z), rng.uniform(.13, .24)), MOSS if i % 3 else LEAF, .05)
    for x, z in ((.45, .15), (-.4, -.6), (.1, -1.0)): s.add([ball((x, 1.98, z), (.17, .15, .17)), ball((x+.08, 2.08, z), .1)], CREAM, .03)
    def paint(v, n, c):
        moss = (c[:, 1] > c[:, 2] * 1.35) & (c[:, 1] > c[:, 0])
        return np.where(moss[:, None], mix(c, LEAF * 1.1, noise(v, 14, 11)), sk(v, n, c))
    s.paint = paint
    body = join(s.mesh((-1.4, .1, -2.7), (1.4, 2.4, 2.3), 4000), pair(eye((.68, 1.86, 1.55), .31, (.45, .15, .9))), mouth)
    g = Sculpt()
    for tip, base in (((1.75, 2.35, .75), (.95, 1.55, .95)), ((2.0, 1.75, .6), (1.0, 1.3, .9)), ((1.75, 1.15, .6), (.95, 1.05, .9))):
        a, b = A(*base), A(*tip); g.add(limb(a, b, .13, .09), CORAL, .06)
        for t, sgn in ((.45, 1), (.65, -1), (.85, 1)):
            m = a + (b - a) * t; g.add(limb(m, m + A(.16, .26 * sgn, .08), .08, .065), CORAL, .05)
        g.add(ball(b, .13), PALE, .05)
    gill = g.mesh((.75, .75, .3), (2.35, 2.75, 1.25), 1100, .04)
    tailf = fin([(0, 1.45, -1.75), (0, 1.75, -2.2), (0, 2.1, -2.35), (0, 1.7, -2.5), (0, 1.3, -2.25)], [(0, 1.9, -1.6), (0, 2.6, -1.95), (0, 2.95, -2.6), (0, 2.1, -3.0), (0, 1.2, -2.75)], TEAL, PALE)
    def foot(x, z):
        l = Sculpt(); l.paint = skin(.6); out = 1 if x > 0 else -1
        l.add(limb((x*.75, 1.0, z), (x*1.05, .4, z+.05), .36, .27), TEAL, .15).add(ball((x*1.08, .24, z+.18), (.36, .24, .42)), TEAL, .12)
        for i in (-1, 0, 1): l.add(ball((x*1.08+i*.22, .14, z+.55-abs(i)*.08), (.13, .13, .17)), PALE, .05)
        return l.mesh((x*1.08-.75, -.05, z-.6), (x*1.08+.75, 1.5, z+.95), 620, .045)
    return {"body": (body, (0, .8, 0)), "gills": (pair(gill), (0, 1.3, .9)), "tail": (tailf, (0, 1.6, -2)),
            "legA": (join(foot(.95, .75), foot(-.9, -1.05)), (0, .95, -.1)), "legB": (join(foot(-.95, .75), foot(.9, -1.05)), (0, .95, -.1))}

def egg():
    s = Sculpt(); R = lambda y: 1.15 * np.sqrt(max(.02, 1 - ((y - 1.7) / 1.55) ** 2)) * (1 - .06 * (y - 1.7))
    s.add(lambda p: np.where(True, (np.hypot(p[..., 0], p[..., 2]) / (1 - .06 * (p[..., 1] - 1.7)) / 1.15) ** 2 + ((p[..., 1] - 1.7) / 1.55) ** 2, 0) ** .5 * 1.15 - 1.15, SKY)
    for i in range(5):  # brass swirls that meet at the crown
        a = i * 1.2566; ys = np.linspace(.35, 3.16, 16)
        s.add(path([(np.cos(a + t * .16) * R(y), y, np.sin(a + t * .16) * R(y)) for t, y in enumerate(ys)], (.075,) * 16, 40), BRASS, .04)
        for t, y in ((4, 1.2), (8, 1.85), (12, 2.5)):  # pearls between them
            b = a + t * .16 + .63; s.add(ball((np.cos(b) * R(y), y, np.sin(b) * R(y)), .17 - t * .006), CREAM, .03)
    s.add(ball((0, 3.24, 0), (.24, .14, .24)), BRASS, .06)
    s.paint = lambda v, n, c: np.where((c[:, 2] > c[:, 0] + .1)[:, None], mix(c, DEEP * 1.3, (1.9 - v[:, 1]) * .6), c)
    shell = s.mesh((-1.4, 0, -1.4), (1.4, 3.6, 1.4), 5200, .04)
    k = Sculpt()
    for i in range(11):
        a = i * .571; r = 1.0 + .1 * (i % 2); k.add(path([(np.cos(a)*r, .2, np.sin(a)*r), (np.cos(a+.3)*1.5, .35 + .2*(i % 3), np.sin(a+.3)*1.5), (np.cos(a+.7)*1.75, .12, np.sin(a+.7)*1.75)], (.16, .2, .06), 6), MOSS if i % 2 else hexa("3F6B4A"), .06)
    return {"body": (join(shell, k.mesh((-2.1, -.05, -2.1), (2.1, 1.1, 2.1), 1600, .05)), (0, 0, 0))}

# ---- boats and plants: built from surfaces, not blobs ----
def quad(a, b, c, d, cols, n=None):
    """one four-sided face, counterclockwise from outside; cols is one colour or four"""
    V = np.stack([a, b, c, d]); 
    if n is None: n = np.cross(c - a, d - b); n = n / max(np.linalg.norm(n), 1e-9)
    C = np.tile(cols, (4, 1)) if np.ndim(cols) == 1 else np.stack(cols)
    return V, np.array([(0, 1, 2), (0, 2, 3)]), np.tile(n, (4, 1)), C
def box(c, size, col, R=np.eye(3)):
    out = []; h = A(*size) / 2; c = A(*c)
    for ax in range(3):
        for sg in (-1, 1):
            n = np.zeros(3); n[ax] = sg; u = np.zeros(3); u[(ax + 1) % 3] = 1; v = np.cross(n, u)
            P = [n * h + u * h * i + v * h * j for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            out.append(quad(*[c + R @ q for q in P], col * (1.06 if ax == 1 and sg > 0 else .9 if ax == 1 else 1), R @ n))
    return join(*out)
def rod(pts, radii, cols, n=10, sides=6):
    t = np.linspace(0, len(pts) - 1, n); P = A(*pts); k = range(len(pts))
    # smooth the bends
    from scipy.interpolate import CubicSpline
    P = CubicSpline(k, P)(t) if len(pts) > 2 else np.stack([np.interp(t, k, P[:, i]) for i in range(3)], 1)
    q = np.interp(t, k, radii); c = np.stack([np.interp(t, k, A(*cols)[:, i]) for i in range(3)], 1) if np.ndim(cols) > 1 else np.tile(cols, (n, 1))
    return join(*[lambda_mesh(P[i], P[i+1], q[i], q[i+1], c[i], sides) for i in range(n - 1)])
def strip(L, Rr, col0, col1, N=None):
    """a ribbon between two edges, soft along its length, drawn on both sides"""
    m = len(L); V = np.vstack([L, Rr]); F = []
    for i in range(m - 1): F += [(i, i + 1, i + m), (i + 1, i + m + 1, i + m)]
    F = np.array(F); n = np.zeros_like(V); fn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for i in range(3): np.add.at(n, F[:, i], fn)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9); n2 = -n
    if N is not None: n = n2 = np.tile(N, (len(V), 1))
    t = np.linspace(0, 1, m)[:, None]; C = np.vstack([col0 * (1 - t) + col1 * t] * 2)
    return np.vstack([V, V]), np.vstack([F, F[:, ::-1] + len(V)]), np.vstack([n, n2]), np.vstack([C, C])

def leaf(base, d, side, L, W, col, tip, N, fold=.25):
    """a folded leaf; N is the soft shading direction shared by the whole plant"""
    d = d / np.linalg.norm(d); side = side - d * (side @ d); side = side / max(np.linalg.norm(side), 1e-9); up = np.cross(side, d)
    m = base + d * L * .45 - up * W * fold; V = np.stack([base, m + side * W / 2 + up * W * fold, base + d * L, m - side * W / 2 + up * W * fold, m])
    C = np.stack([col * .7, col, tip, col, col * .85]); F = np.array([(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)])
    n = np.tile(N / np.linalg.norm(N), (5, 1))
    return np.vstack([V, V]), np.vstack([F, F[:, ::-1] + 5]), np.vstack([n, n]), np.vstack([C, C])

def boat(accent, second, mast=False):
    half, out = 6.6, []; U = np.linspace(-1, 1, 23)
    B = lambda u: 2.3 * max(0, 1 - abs(u) ** 2.5) ** .8 + .07
    top = lambda u: 2.15 + (1.75 if u > 0 else 1.25) * abs(u) ** 2.4
    keel = lambda u: .12 + 1.0 * abs(u) ** 5
    def pt(u, v, sx, off=0):
        x = (B(u) + off) * v ** .5; y = keel(u) + (top(u) - keel(u)) * v ** 1.35
        return A(sx * x, y, u * half * (1 + .05 * v))
    planks = [("4A3A30", 0, .2), ("5A4538", .2, .38), (accent, .38, .54), (accent, .54, .7), ("EFE3C8", .7, .79), (second, .79, 1)]
    for sx in (1, -1):
        for k, (h, v0, v1) in enumerate(planks):
            c = hexa(h)
            for i in range(len(U) - 1):  # each plank laps over the one below
                a, b = U[i], U[i+1]; w = 1 + .05 * np.sin(i * 2.1 + k * 1.7)
                P = [pt(a, v0, sx, .07), pt(b, v0, sx, .07), pt(b, v1, sx), pt(a, v1, sx)]
                if sx < 0: P = [P[1], P[0], P[3], P[2]]
                P = P[::-1] if np.cross(P[2] - P[0], P[3] - P[1])[0] * sx < 0 else P
                low = c * .66 * w; C = [low if abs(q[1] - keel(0)) < 9 and any(np.allclose(q, z) for z in (pt(a, v0, sx, .07), pt(b, v0, sx, .07))) else np.minimum(1, c * w) for q in P]
                out.append(quad(*P, C))
        for i in range(len(U) - 1):  # bare wood inside, with ribs
            a, b = U[i], U[i+1]; vs = np.linspace(.03, 1, 5)
            for j in range(4):
                P = [pt(a, vs[j], sx, -.1), pt(b, vs[j], sx, -.1), pt(b, vs[j+1], sx, -.1), pt(a, vs[j+1], sx, -.1)]
                P = P[::-1] if np.cross(P[2] - P[0], P[3] - P[1])[0] * sx > 0 else P
                out.append(quad(*P, hexa("A9835C") * (.62 + .1 * j + .05 * (i % 2))))
        for u in np.linspace(-.72, .72, 9):
            out.append(rod([pt(u, v, sx, -.13) for v in (.05, .35, .7, .98)], (.07,) * 4, hexa("7C5C40"), 6, 4))
        out.append(rod([pt(u, 1, sx, .03) + A(0, .03, 0) for u in np.linspace(-1, 1, 9)], (.13,) * 9, hexa("8A6546"), 20, 6))
    for e in (1, -1):  # tall curved posts at both ends, capped in the accent colour
        y = top(e); z = e * half * 1.05
        out.append(rod([(0, .1, e * half * .8), (0, .75, e * half * .97), (0, y * .6, z), (0, y + (.9 if e > 0 else .45), z + e * .16)], (.15, .17, .17, .15), hexa("6B4E38"), 10, 6))
        out.append(rod([(0, y + (.62 if e > 0 else .2), z + e * .13), (0, y + (.98 if e > 0 else .53), z + e * .17)], (.2, .17), hexa(second), 2, 6))
    out.append(box((0, .1, 0), (.2, .3, half * 1.6), hexa("4A3A30")))
    vf = lambda u: max(.02, min(1, (.95 - keel(u)) / (top(u) - keel(u)))) ** (1 / 1.35)
    UF = np.linspace(-.84, .84, 15)  # a tight floor, so the sea never shows inside
    for a, b in zip(UF[:-1], UF[1:]):
        wa, wb = B(a) * vf(a) ** .5, B(b) * vf(b) ** .5
        for k in range(6):
            x0, x1 = k / 3 - 1, (k + 1) / 3 - 1
            out.append(quad(A(wa * x0, .95, a * half), A(wb * x0, .95, b * half), A(wb * x1, .95, b * half), A(wa * x1, .95, a * half), hexa("B08C64") * (.92 + .13 * (k % 2)), A(0, 1, 0)))
    for z in (-3.3, -.2, 2.9): out.append(box((0, 1.6, z), (2 * B(z / half) - .1, .16, .95), hexa("B99468")))
    for sx in (1, -1):  # oars, shipped
        out.append(rod([(sx * .75, 1.8, -4), (sx * .95, 1.86, 2.4)], (.075, .075), hexa("C6A377"), 2, 6)); out.append(box((sx * 1.0, 1.88, 3.3), (.5, .08, 1.9), hexa(accent)))
    s = Sculpt()
    for k in range(3): s.add(ring((-.55, 1.08 + k * .17, 1.3), .52 - k * .05, .1), ROPE * (1 - .1 * (k % 2)), .02)
    s.add(ball((.5, 1.22, 1.5), .3), CORAL, .02).add(ball((.72, 1.18, .95), .26), hexa("E9B44C"), .02)
    out.append(s.mesh((-1.4, .8, .4), (1.3, 1.9, 2.1), 900, .05))
    if mast:
        out.append(rod([(0, .5, 1.4), (0, 11.2, 1.0)], (.2, .1), hexa("9C7650"), 6, 8)); out.append(rod([(0, 3.4, 5.6), (0, 12.6, -3.6)], (.1, .07), hexa("9C7650"), 6, 6))
        n, m = 34, 14; a0, a1 = A(0, 3.9, 5.05), A(0, 12.2, -3.2); V, F, C = [], [], []  # the furled sail: one long gathered roll
        for i in range(n + 1):
            t = i / n; pinch = .72 + .28 * abs(np.sin(np.pi * t * 6)) ** .5; r = (.52 - .3 * t) * pinch * min(1, .25 + t * 9, .2 + (1 - t) * 9)
            c = a0 + (a1 - a0) * t + A(0, -.7, -.7) * (r + .06)
            for k in range(m):
                q = k / m * 2 * np.pi; fold = 1 + .1 * np.sin(q * 4 + t * 17); V.append(c + r * fold * (np.cos(q) * A(1, 0, 0) + np.sin(q) * A(0, .707, .707)))
                C.append(hexa("F0E2C2") * (.84 + .16 * np.sin(q * 4 + t * 17)) if pinch > .8 else hexa(accent))
        for i in range(n):
            for k in range(m): a, b = i * m + k, i * m + (k + 1) % m; F += [(a, b, b + m), (a, b + m, a + m)]
        tm = trimesh.Trimesh(np.array(V), np.array(F), process=False); trimesh.repair.fix_normals(tm); out.append((tm.vertices.copy(), tm.faces.copy(), tm.vertex_normals.copy(), np.clip(np.array(C), 0, 1)))
        for a, b in (((0, 11, 1), (0, 4.1, 6.9)), ((0, 11, 1), (0, 3.5, -6.8)), ((0, 11, 1), (2.2, 2.2, 0)), ((0, 11, 1), (-2.2, 2.2, 0))): out.append(lambda_mesh(A(*a), A(*b), .035, .035, ROPE * .8, 4))
        z = np.linspace(0, 1, 7); L = np.stack([.12 * np.sin(z * 7), 12.4 - .1 * z, 1 - z * 2.1], 1); out.append(strip(L, L - np.stack([0 * z, .7 * (1 - z), 0 * z], 1), hexa(second), hexa(accent)))
    return {"body": (join(*out), (0, 0, 0))}

GR = 2.39996
def cypress(n=520, big=.68):
    rng = np.random.default_rng(8); out = [rod([(0, -.4, 0), (.05, 1.2, 0), (0, 3, 0)], (.42, .3, .25), hexa("6A5442"), 4, 7)]
    prof = lambda t: 2.15 * (np.sin(np.pi * min(1, t * .93 + .07) ** .62)) ** .8 + .03
    lo, hi = 1.1, 15.6; dark, mid, tip = hexa("20402E"), hexa("33603C"), hexa("6E9550")
    out.append(rod([(0, lo + (hi - lo) * t, 0) for t in np.linspace(.01, .97, 9)], [prof(t) * .72 for t in np.linspace(.01, .97, 9)], dark, 12, 9))
    for i in range(n):  # upswept sprays, overlapping like flames
        t = (i + .5) / n; t = t ** .92; a = i * GR; rad = A(np.cos(a), 0, np.sin(a)); p = rad * prof(t) * rng.uniform(.68, .86) + A(0, lo + (hi - lo) * t - .5, 0)
        k = rng.uniform(.8, 1.15); L = (2.3 - 1.1 * t) * k * big * 1.15
        out.append(leaf(p, rad * .34 + A(0, 1, 0), np.cross(rad, A(0, 1, 0)), L, .95 * big * k * (1 - .35 * t), mid * rng.uniform(.8, 1.15), tip * rng.uniform(.85, 1.1), rad + A(0, .35, 0), .2))
    return {"body": (join(*out), (0, 0, 0))}

def flower(p, n, s, col, rng):
    """three papery bracts around a cream heart, as bougainvillea has"""
    u = np.cross(n, A(.3, 1, .1)); u /= np.linalg.norm(u); w = np.cross(n, u); a0 = rng.uniform(0, 6); out = []
    for k in range(3):
        d = np.cos(a0 + k * 2.094) * u + np.sin(a0 + k * 2.094) * w
        out.append(leaf(p, d + n * .55, np.cross(n, d), s, s * .95, col * 1.0, np.minimum(1, col * 1.25), n, .12))
    out.append(leaf(p + n * s * .1, n, u, s * .4, s * .22, CREAM, CREAM, n, 0)); return join(*out)

def bush(bloom, seed=5):
    rng = np.random.default_rng(seed); out = []; core = trimesh.creation.icosphere(subdivisions=2, radius=1); n = core.vertices
    out.append((n * A(1.2, 1.0, 1.2) * np.where(n[:, 1:2] < 0, .8, 1) + A(0, .85, 0), core.faces.copy(), n.copy(), np.tile(hexa("254A2E"), (len(n), 1))))
    pink = [hexa("C2356F"), hexa("D9548C"), hexa("B02C74")]
    N = 300
    for i in range(N):
        y = 1 - (i + .5) / N * 1.85; a = i * GR; q = np.sqrt(max(0, 1 - y * y)); d = A(np.cos(a) * q, y, np.sin(a) * q); lump = 1 + .2 * np.sin(a * 3 + y * 5) * q
        p = d * A(1.4, 1.1, 1.4) * lump * rng.uniform(.8, 1.0) + A(0, .85, 0)
        if p[1] < -.1: p[1] = -.1
        t = rng.normal(size=3) * .55
        out.append(leaf(p, d + t + A(0, .15, 0), np.cross(d, rng.normal(size=3)), rng.uniform(.5, .72), .4, hexa("3E6E3B") * rng.uniform(.8, 1.2), hexa("86A957"), d + A(0, .3, 0)))
        if bloom and i % 4 == 0 or bloom and y > .3 and i % 3 == 0: out.append(flower(p + d * .22, d, rng.uniform(.3, .42), pink[i % 3], rng))
    return {"body": (join(*out), (0, 0, 0))}

def posy():
    """a window box: leaves and a few flowers in a row"""
    rng = np.random.default_rng(7); out = []; pink = [hexa("C2356F"), hexa("E58BB0"), hexa("F0E3C4")]
    for i in range(46):
        x = (i / 45 - .5) * 2.7; d = A(rng.uniform(-.5, .5), rng.uniform(.3, 1), rng.uniform(-.2, .9)); p = A(x, rng.uniform(-.05, .25), rng.uniform(-.15, .2))
        out.append(leaf(p, d, A(1, .2, 0), rng.uniform(.4, .65), .34, hexa("3E6E3B") * rng.uniform(.8, 1.2), hexa("86A957"), A(0, .8, .7)))
        if i % 4 == 1: out.append(flower(p + d / np.linalg.norm(d) * .5, A(d[0] * .4, .6, .8), rng.uniform(.26, .36), pink[i // 4 % 3], rng))
    return {"body": (join(*out), (0, 0, 0))}

def trail(bloom):
    rng = np.random.default_rng(6); out = []; pink = [hexa("C2356F"), hexa("D9548C"), hexa("B02C74")]
    for k, (x, long) in enumerate(((-1.3, 3.4), (-.75, 5.2), (-.15, 6.0), (.45, 4.6), (1.0, 5.4), (1.45, 2.9))):
        f = lambda t: A(x + .28 * np.sin(t * 5 + k * 2), .35 - long * t + .35 * np.sin(min(1, t * 6) * np.pi), .22 + .2 * np.sin(t * 9 + k) ** 2 + .3 * max(0, 1 - t * 6))
        out.append(rod([f(t) for t in np.linspace(0, 1, 7)], np.linspace(.07, .02, 7), hexa("6B5238"), 12, 4))
        m = int(long * 7)
        for i in range(m):
            t = (i + .5) / m; p = f(t); sd = 1 if i % 2 else -1; nn = A(sd * .3, .25, 1)
            out.append(leaf(p, A(sd * rng.uniform(.5, 1.1), rng.uniform(-.9, .1), rng.uniform(.2, .8)), A(0, 1, .4), rng.uniform(.42, .62), .36, hexa("3E6E3B") * rng.uniform(.8, 1.2), hexa("86A957"), nn))
            if bloom and i % 2 == 0: out.append(flower(p + A(-sd * .12, 0, .2), A(rng.uniform(-.4, .4), .2, 1), rng.uniform(.28, .4), pink[(i + k) % 3], rng))
    return {"body": (join(*out), (0, 0, 0))}

def ribbon(f, width, c0, c1, n=9, ruffle=.0):
    t = np.linspace(0, 1, n); P = A(*[f(x) for x in t]); T = np.gradient(P, axis=0); S = np.cross(T, A(.15, 1, .1)); S /= np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-9)
    w = (width * np.sin(np.pi * (t * .9 + .08)) ** .6)[:, None]; r = np.sin(t * 26)[:, None] * ruffle * A(0, 1, 0)
    return strip(P + S * w / 2 + r, P - S * w / 2 - r, c0, c1)

def kelp():
    rng = np.random.default_rng(2); out = []; s = Sculpt(); s.add(ball((0, .1, 0), (.34, .25, .34)), hexa("5A5330"))
    for i in range(5): a = i * 1.26; s.add(limb((0, .15, 0), (np.cos(a) * .6, -.05, np.sin(a) * .6), .1, .05), hexa("5A5330"), .08)
    out.append(s.mesh((-.9, -.2, -.9), (.9, .6, .9), 260, .06))
    for i in range(13):  # stranded: it stands a little, then flops over
        a = i * GR; L = rng.uniform(1.7, 3.1); h = rng.uniform(.8, 2.1); d = A(np.cos(a), 0, np.sin(a)); b = A(-d[2], 0, d[0]) * rng.uniform(-.7, .7)
        out.append(ribbon(lambda t: d * L * t ** 1.25 + b * t * t + A(0, .15 + h * np.sin(np.pi * min(1, t * 1.03)) * (1 - .25 * t) + .06, 0), rng.uniform(.38, .62), hexa("5E5A2A"), hexa(("A89A3C", "7F8C3C", "C0A04A")[i % 3]), 10, .06))
        p = d * L * .3 ** 1.25 + A(0, .3 + h * .75, 0)
        if i % 3 == 0: out.append(lambda_mesh(p, p + A(0, .3, 0), .13, .07, hexa("C9A94E"), 6))
    return {"body": (join(*out), (0, 0, 0))}

def weed():
    """hangs from the high-water line, flat against the wall behind it"""
    rng = np.random.default_rng(9); out = []
    for i in range(12):
        x = (i / 11 - .5) * 2.3 + rng.uniform(-.1, .1); L = rng.uniform(1.0, 3.6); k = rng.uniform(0, 6)
        P = A(*[(x + .16 * np.sin(t * 6 + k) * t, .1 - L * t, .12 + .16 * np.sin(np.pi * t)) for t in np.linspace(0, 1, 8)]); w = (.16 * np.sin(np.pi * np.linspace(.12, .97, 8)) ** .6)[:, None] * A(1, 0, .3) * rng.uniform(.8, 1.7)
        out.append(strip(P + w, P - w, hexa("3E4A2C") * rng.uniform(.8, 1.1), hexa(("8A9A45", "6E7F3A", "A3923F")[i % 3])))
    return {"body": (join(*out), (0, 0, 0))}

def coral():
    """pale, so the game can tint it"""
    s = Sculpt(); rng = np.random.default_rng(12); W, T = hexa("D8CFC8"), hexa("FFFFFF")
    s.add(ball((0, .05, 0), (.75, .4, .7)), W * .8)
    def grow(p, d, L, r, depth):
        q = p + d * L; s.add(limb(p, q, r, r * .8), W if depth else T, .09)
        if depth == 0: s.add(ball(q, r * 1.05), T, .05); return
        for k in range(2 + (depth == 2)):
            e = d + rng.normal(size=3) * .5 + A(0, .25, 0); grow(q, e / np.linalg.norm(e), L * rng.uniform(.62, .85), r * .78, depth - 1)
    for i in range(5):
        a = i * 1.257; d = A(np.cos(a) * .55, 1, np.sin(a) * .55); grow(A(np.cos(a) * .3, .2, np.sin(a) * .3), d / np.linalg.norm(d), 1.05, .2, 2)
    return {"body": (s.mesh((-2.8, -.2, -2.8), (2.8, 4.4, 2.8), 3000, .07), (0, 0, 0))}

def fan():
    out = []; rng = np.random.default_rng(4); W, T = hexa("CFC4BC"), hexa("FFFFFF")
    def grow(p, a, L, r, d):
        q = p + A(np.sin(a) * L, np.cos(a) * L, rng.uniform(-.07, .07)); out.append(lambda_mesh(p, q, r, r * .75, mix(W[None], T, np.array([1 - d / 6]))[0], 5))
        if d: [grow(q, a + s + rng.uniform(-.1, .1), L * .83, r * .74, d - 1) for s in ((-.42, .4) if d % 2 or d > 3 else (-.5, 0, .5))]
    grow(A(0, -.1, 0), 0, .8, .17, 5); return {"body": (join(*out), (0, 0, 0))}

PLANTS = {"cypress": lambda: cypress(), "cypressfar": lambda: cypress(130, 1.3), "posy": posy, "bush": lambda: bush(False), "bloom": lambda: bush(True), "trail": lambda: trail(False), "trailbloom": lambda: trail(True), "kelp": kelp, "weed": weed, "coral": coral, "fan": fan,
          "boat": lambda: boat("2F7F8C", "E2A93B"), "boatred": lambda: boat("B8583C", "2F6E7C"), "boatsail": lambda: boat("2B5F86", "D9573F", True)}
# ---- finds: each stands on the sand at y = 0 and reads by outline alone ----
def driftwood():
    s = Sculpt(); a, b, c = hexa("D2BFA0"), hexa("B79F80"), hexa("C6B08E")
    s.add(path([(-1.7, .3, -.1), (-.7, .42, .15), (.3, .38, -.05), (1.2, .62, .1), (1.75, 1.15, .0)], (.2, .3, .32, .24, .09), 14), a, .1)
    s.add(path([(-1.3, .75, .5), (-.3, .62, .3), (.6, .75, -.3), (1.5, .55, -.8)], (.1, .25, .24, .12), 12), b, .06)
    s.add(path([(-1.35, .35, -.75), (-.4, .55, -.35), (.5, .42, .4), (1.2, .28, 1.0)], (.13, .26, .22, .1), 12), c, .06)
    s.add(limb((.8, .5, .05), (1.0, 1.35, -.35), .15, .05), a, .12).add(limb((-.8, .45, .1), (-1.25, 1.2, .25), .16, .05), a, .12).add(limb((-.5, .6, -.35), (-.7, 1.05, -.8), .11, .04), c, .1)
    for i in range(3): s.add(ring((-.08 + i * .13, .55, .0), .6, .075, 0), ROPE * (1 - .12 * (i % 2)), .03)
    s.add(limb((.18, 1.1, .1), (.5, .95, .55), .06, .05), ROPE, .04)
    s.bump = lambda p: .022 * np.sin(p[..., 1] * 34 + p[..., 2] * 22 + 2.5 * np.sin(p[..., 0] * 2.3)) * (p[..., 0] != 9)
    return {"body": (s.mesh((-2.1, -.05, -1.3), (2.1, 1.6, 1.4), 3000, .04), (0, 0, 0))}

def cog(c, R, th, teeth, M):
    c = A(*c)
    def f(p):
        q = (p - c) @ M; r = np.hypot(q[..., 0], q[..., 2]); a = np.arctan2(q[..., 2], q[..., 0]); y = np.abs(q[..., 1])
        edge = R * (.93 + .1 * np.clip(np.sin(a * teeth) * 2.6, -1, 1)); rim = np.maximum(np.maximum(r - edge, R * .66 - r), y - th)
        hub = np.maximum(np.maximum(r - R * .27, R * .11 - r), y - th * 1.5); w = np.abs(((a / (2 * np.pi) * 5) % 1) - .5) * 2 * np.pi / 5 * r
        return np.minimum(np.minimum(rim, hub), np.maximum(np.maximum(w - R * .075, y - th * .6), np.maximum(r - R * .8, R * .2 - r)))
    return f

def brass():
    s = Sculpt(); s.add(cog((-.1, 1.0, 0), 1.3, .17, 12, rot(1.12, .25, .12)), BRASS * 1.12); s.add(cog((1.15, .3, .75), .68, .15, 9, rot(.25, .4, .3)), hexa("C9803E"), .01)
    s.add(limb((-.75, .42, -.95), (.55, .3, .95), .1, .1), BRASS * .9, .03)
    def paint(v, n, c): return mix(mix(c * (1 + .25 * np.clip(n[:, 1:2], 0, 1)), VERD, (noise(v, 4, 4) - .25) * 2.4), hexa("8C7A62"), (.22 - v[:, 1]) * 5)
    s.paint = paint
    return {"metal": (s.mesh((-1.7, -.15, -1.4), (2.1, 2.5, 1.7), 4200, .036), (0, 0, 0))}

def crystal(base, d, r, L, low, high, twist=0):
    """a six-sided crystal with flat faces, clear at the tip and deep at the root"""
    base, d = A(*base), A(*d); d /= np.linalg.norm(d); x = np.cross(d, A(.2, .1, 1)); x /= np.linalg.norm(x); y = np.cross(d, x); out = []
    ring_ = lambda h, q: [base + d * h + q * r * (np.cos(twist + k * np.pi / 3) * x + np.sin(twist + k * np.pi / 3) * y) for k in range(6)]
    a, b, tip = ring_(0, .8), ring_(L * .74, 1), base + d * L + x * r * .25
    for k in range(6):
        j = (k + 1) % 6; g = .82 + .3 * (k % 3) / 2; m = (low + high) / 2 * g
        out.append(quad(a[k], a[j], b[j], b[k], [low * g, low * g, m, m])); n = np.cross(b[j] - b[k], tip - b[k]); n /= np.linalg.norm(n)
        out.append((np.stack([b[k], b[j], tip]), np.array([(0, 1, 2)]), np.tile(n, (3, 1)), np.minimum(1, np.stack([m * 1.1, m * 1.1, high * (.9 + .1 * (k % 2))]))))
    return join(*out)

def saltglass():
    lo, hi = hexa("2E9C98"), hexa("D9FFF6"); rng = np.random.default_rng(4)
    gems = [crystal((0, .15, 0), (.08, 1, .05), .42, 2.6, lo, hi), crystal((.5, .1, .2), (.55, 1, .25), .3, 1.75, lo, hi, .4), crystal((-.5, .1, .1), (-.6, 1, .1), .32, 1.95, lo, hi, .8),
            crystal((.05, .1, .55), (.05, .8, .75), .25, 1.35, lo, hi, .2), crystal((.1, .1, -.5), (.2, .9, -.7), .28, 1.5, lo, hi, .6), crystal((-.55, .1, .55), (-.7, .6, .7), .18, .95, lo, hi), crystal((.75, .05, -.3), (.9, .5, -.35), .17, .95, lo, hi, .3)]
    s = Sculpt()
    for i in range(13): a = i * GR; q = .25 + .75 * (i / 13) ** .5; s.add(ball((np.cos(a) * q, .06, np.sin(a) * q), (rng.uniform(.2, .34), rng.uniform(.14, .3), rng.uniform(.2, .34))), hexa("F2ECE0") if i % 3 else hexa("DCCDB4"), .08)
    return {"gem": (join(*gems), (0, 0, 0)), "body": (s.mesh((-1.5, -.1, -1.5), (1.5, .6, 1.5), 900, .05), (0, 0, 0))}

def twine(P, r, rings, twist=5.5, m=9):
    """laid rope: three strands twisting round each other, dark in the grooves"""
    from scipy.interpolate import CubicSpline
    P = A(*P); u = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]; t = np.linspace(0, u[-1], rings); cs = CubicSpline(u, P); c = cs(t); d = cs(t, 1); d /= np.linalg.norm(d, axis=1, keepdims=True)
    x = np.cross(d, A(.05, 1, .03)); x /= np.linalg.norm(x, axis=1, keepdims=True); y = np.cross(d, x); q = np.arange(m) * 2 * np.pi / m
    lay = np.cos(3 * (q[None] - 0) + t[:, None] * twist); n = np.cos(q)[None, :, None] * x[:, None] + np.sin(q)[None, :, None] * y[:, None]
    V = c[:, None] + n * (r * (1 + .1 * lay))[..., None]; C = np.clip(ROPE * 1.12 * (.74 + .26 * lay)[..., None], 0, 1); a = np.arange((rings - 1) * m).reshape(-1, m); b = np.roll(a, -1, 1)
    F = np.concatenate([np.stack([a, b, b + m], -1), np.stack([a, b + m, a + m], -1)]).reshape(-1, 3); V, n, C = V.reshape(-1, 3), n.reshape(-1, 3), C.reshape(-1, 3)
    if np.sum(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]) * n[F[:, 0]]) < 0: F = F[:, ::-1]
    return join((V, F, n, C), *[(lambda b_: (b_.vertices * r * 1.12 + e, b_.faces, b_.vertices.copy(), np.tile(ROPE * .8, (len(b_.vertices), 1))))(trimesh.creation.icosphere(subdivisions=1)) for e in (c[0], c[-1])])

def rope():
    P = []
    for i in range(49): t = i / 48; a = t * 4 * 2 * np.pi; q = 1.02 - .2 * t + .05 * np.sin(a * 1.7); P.append((np.cos(a) * q, .2 + t * 1.0, np.sin(a) * q))
    P += [(1.1, 1.05, .7), (1.5, .4, .95), (1.75, .2, 1.4), (1.3, .19, 1.75), (.7, .19, 1.6)]
    c = Sculpt(); c.add(ball((-.05, 1.2, 0), (.62, .58, .62)), hexa("D9583C"), .02).add(ring((-.05, 1.2, 0), .61, .06), CREAM, .02).add(ring((-.05, 1.84, 0), .13, .05, 0), hexa("6E5A4B"), .03)  # a net float
    return {"body": (join(twine(P, .19, 230), c.mesh((-.8, .5, -.8), (.8, 2.2, .8), 900, .045)), (0, 0, 0))}

def shell():
    """a big spired sea snail, lying on its side with the pink mouth showing"""
    s = Sculpt(); M = rot(.3, .55, 1.15); turns, n = 5.2, 130; at = lambda p: M @ A(*p) + A(.75, .74, 0); prev = None
    for i in range(n + 1):  # every turn is the last one scaled up, as in a real shell
        t = i / n; a = t * turns * 2 * np.pi; g = .58 ** ((1 - t) * turns); q = (at((np.cos(a) * .5 * g, 2.5 * (1 - g), np.sin(a) * .5 * g)), .6 * g)
        if prev is not None: s.add(limb(prev[0], q[0], prev[1], q[1]), hexa("C4644A") if i % 13 < 4 else CREAM, .04 * g + .004)
        if i % 13 == 2 and t > .5: o = A(np.cos(a), .55, np.sin(a)); o /= np.linalg.norm(o); s.add(ball(q[0] + M @ o * q[1] * .92, .17 * g + .02), hexa("B5533D"), .1 * g)
        prev = q
    a = turns * 2 * np.pi; mouth = at((np.cos(a) * .5, 0, np.sin(a) * .5)); out = M @ A(-np.sin(a), -.2, np.cos(a)); s.carve(ball(mouth + out * .5, (.46, .46, .46)), hexa("F0909A"))
    m = s.mesh((-2.6, -.5, -1.7), (2.6, 2.6, 1.9), 5200, .04); m[0][:, 1] -= m[0][:, 1].min() + .08
    return {"body": (m, (0, 0, 0))}

def tidestone():
    """a sea-smoothed standing stone; the tide is drawn on it in light"""
    s = Sculpt(); s.add(ball((0, 1.1, 0), (.92, 1.45, .6), rot(0, 0, .1)), hexa("5A5474"), .1).add(ball((-.75, .2, .45), (.5, .36, .42)), hexa("4A4660"), .12).add(ball((.7, .14, -.35), (.45, .3, .4)), hexa("4A4660"), .1)
    s.bump = lambda p: .035 * noise(p, 4, 8); s.paint = lambda v, n, c: mix(mix(c, hexa("8E86B4"), (n[:, 1] - .2) * .9), MOSS * .8, (.45 - v[:, 1] + .25 * noise(v, 5, 2)) * 2)
    stone = s.mesh((-1.5, -.3, -1.1), (1.4, 2.8, 1.2), 2600, .045); runes = []
    def lay(pts, sg):
        z = np.linspace(1.2, 0, 500); hit = []
        for x, y in pts:
            d = s.dist(np.stack([np.full(500, x), np.full(500, y), sg * z], 1)); hit.append((x, y, sg * (z[np.argmax(d < 0)] + .015)))
        for i in range(len(hit) - 1): runes.append(lambda_mesh(A(*hit[i]), A(*hit[i + 1]), .055, .055, hexa("FFFFFF"), 6))
    for sg in (1, -1):
        lay([(np.cos(t) * (.05 + .062 * t), 1.62 + np.sin(t) * (.05 + .062 * t)) for t in np.linspace(0, 7.6, 26)], sg)
        for k in range(2): lay([(x, .95 - k * .26 + .07 * np.sin(x * 9 + k)) for x in np.linspace(-.5 + .06 * k, .55 - .06 * k, 16)], sg)
    return {"body": (stone, (0, 0, 0)), "runes": (join(*runes), (0, 0, 0))}

# ---- the wreck: 44 studs, bow toward +Z, her side torn open at +X ----
# World.luau repeats `wide`, `rise` and the breach for the hidden walls players bump into: change both together.
def wreck():
    rng = np.random.default_rng(21); H = 21.0; out, metal, glow = [], [], []
    wide = lambda u: 7.2 * (max(0, 1 - u ** 2.4) ** .8 if u > 0 else 1 - .32 * abs(u) ** 2.2) + .12
    rise = lambda u: 8.2 + (3.4 * u * u if u > 0 else 4.6 * abs(u) ** 2.4); foot = lambda u: 6.0 * u ** 7 if u > 0 else .8 * abs(u) ** 5
    def pt(u, v, sx, off=0.): return A(sx * (wide(u) + off) * v ** .42, foot(u) + (rise(u) - foot(u)) * v ** 1.15, u * H * (1 + .06 * v * (u > 0)))
    old, pale, dark, teal, gold = map(hexa, ("7D6753", "9C856A", "4B3F36", "3C8086", "C79A45")); N = 13
    def tint(base, y, w):
        c = base * w; k = np.clip((3.4 - y) / 3.4, 0, 1); return np.clip(c * (1 - .38 * k) + A(.10, .15, .08) * k * .6, 0, 1)
    def plank(sx, k, us, base):
        """one run of planking, thick enough to have edges, splintered at both ends"""
        v0, v1 = k / N, (k + .95) / N; e0, e1 = rng.uniform(-.02, .02, 2); w = rng.uniform(.84, 1.14); T = .3
        for i in range(len(us) - 1):
            a, b = us[i], us[i + 1]; al = a + (e0 if i == 0 else 0); bl = b + (e1 if i == len(us) - 2 else 0); al, bl = np.clip([al, bl], -1, 1)
            o = [pt(al, v0, sx, .1), pt(bl, v0, sx, .1), pt(b, v1, sx), pt(a, v1, sx)]; q = [pt(al, v0, sx, .1 - T), pt(bl, v0, sx, .1 - T), pt(b, v1, sx, -T), pt(a, v1, sx, -T)]
            ww = w * (1 + .05 * np.sin(i * 2.3 + k)); co = [tint(base, p[1], ww * g) for p, g in zip(o, (.72, .72, 1.05, 1.05))]; ci = [tint(old, p[1], ww * .72) for p in q]
            fs = [(o, co, A(sx, 0, 0)), (q, ci, A(-sx, 0, 0)), ([o[3], o[2], q[2], q[3]], [co[2] * 1.05] * 4, A(0, 1, 0)), ([o[0], o[1], q[1], q[0]], [co[0] * .6] * 4, A(0, -1, 0))]
            if i == 0: fs.append(([o[0], o[3], q[3], q[0]], [pale * .95] * 4, A(0, 0, -1)))
            if i == len(us) - 2: fs.append(([o[1], o[2], q[2], q[1]], [pale * .95] * 4, A(0, 0, 1)))
            for P, C, want in fs:
                if np.cross(P[2] - P[0], P[3] - P[1]) @ want < 0: P, C = P[::-1], C[::-1]
                out.append(quad(*P, C))
    grid = np.linspace(-1, 1, 25)
    def gone(sx, k, u):
        v = k / N
        if sx > 0 and -.36 + .1 * np.sin(k * 2.1) < u < .26 + .1 * np.sin(k * 1.7 + 1): return True  # the great breach
        if sx < 0 and v > .5 and .05 - .12 * np.sin(k * 3) < u < .42 + .1 * np.sin(k * 2): return True
        if v > .84 and u > -.5 and np.sin(k * 5 + u * 17 + sx) > -.2: return True
        return np.sin(k * 12.9 + round(u * 12) * 78.2 + sx * 3.1) > .93
    for sx in (1, -1):
        for k in range(N):
            base = teal if k == 9 else gold * .9 if k == 10 else pale if k > 10 else old; run = []
            for i in range(24):
                if gone(sx, k, (grid[i] + grid[i + 1]) / 2):
                    if len(run) > 1: plank(sx, k, run, base)
                    run = []
                else: run = run or [grid[i]]; run.append(grid[i + 1])
            if len(run) > 1: plank(sx, k, run, base)
        for i, u in enumerate(np.linspace(-.92, .86, 15)):  # ribs, snapped at different heights
            hi = 1.0 if (i * 7 + sx) % 5 else .62; hi = min(hi, rng.uniform(.55, .95)) if sx > 0 and -.36 < u < .26 else hi
            vs = np.linspace(.02, hi, 7); out.append(rod([pt(u, v, sx, -.5) for v in vs], np.linspace(.42, .27, 7), dark * 1.25, 9, 5)); p = pt(u, hi, sx, -.5); out.append(lambda_mesh(p, p + A(sx * .1, .75, .12), .24, .03, pale, 5))
    out.append(rod([(0, .1, -H), (0, 0, 0), (0, .3, H * .7), (0, 3.2, H * .97), (0, 8.4, H * 1.08), (0, 13.2, H * 1.13)], (.6, .6, .6, .55, .5, .36), dark * 1.2, 22, 7))  # keel and stem
    out.append(rod([(0, 10.8, H * 1.02), (0, 14.6, H * 1.42)], (.42, .24), old, 2, 7)); p = A(0, 14.6, H * 1.42); out.append(lambda_mesh(p, p + A(.1, .5, .9), .22, .02, pale, 5))
    # stern: a wide flat back with three windows
    zs = -H; row = np.linspace(.03, 1, 13)
    for i in range(12):
        a, b = pt(-1, row[i], 1), pt(-1, row[i + 1], 1); w = rng.uniform(.85, 1.1); base = teal if i in (6, 10) else old
        for l, r in ([(-1, 1)] if not 7 <= i <= 9 else [(-1, -.74), (-.42, -.16), (.16, .42), (.74, 1)]):
            for z, nz, f in ((zs - .15, -1, 1), (zs + .2, 1, .7)):
                P = [A(a[0] * l, a[1], z), A(a[0] * r, a[1], z), A(b[0] * r, b[1] - .05, z), A(b[0] * l, b[1] - .05, z)]; P = P if nz > 0 else P[::-1]; out.append(quad(*P, tint(base, a[1], w * f), A(0, 0, nz)))
    y7, y10 = pt(-1, row[7], 1), pt(-1, row[10], 1); mx = (y7[0] + y10[0]) / 2
    for x in (-.58, 0, .58):
        h = y10[1] - y7[1]; c = A(x * mx, y7[1] + h / 2, zs - .2)
        for dx in (-.16, 0, .16): out.append(box(c + A(dx * mx, 0, 0), (.22 if dx else .12, h + .3, .3), gold if dx else dark))
        for dy in (-.5, .5): out.append(box(c + A(0, dy * h, 0), (mx * .38, .24, .34), gold))
    out.append(rod([(-pt(-1, 1, 1)[0], pt(-1, 1, 1)[1], zs), (0, pt(-1, 1, 1)[1] + .9, zs - .1), (pt(-1, 1, 1)[0], pt(-1, 1, 1)[1], zs)], (.3, .36, .3), gold, 9, 6))
    # rails that survive on the stern quarter
    for sx in (1, -1): out.append(rod([pt(u, 1, sx, -.1) + A(0, .1, 0) for u in (-1, -.8, -.6, -.44)], (.24,) * 4, dark * 1.4, 8, 6))
    # stern deck, broken off at the front, and the fallen boards that lead up to it
    deck = 6.2; half = lambda z: wide(z / H) * ((deck - foot(z / H)) / (rise(z / H) - foot(z / H))) ** (.42 / 1.15)
    for i in range(15):
        x = -6.3 + i * .9; reach = -9.4 + 1.1 * np.sin(i * 2.7); inside = [z for z in np.linspace(-20.6, reach, 40) if abs(x) + .95 < half(z)]
        if len(inside) > 6: out.append(box((x, deck, (inside[0] + reach) / 2), (.84, .3, reach - inside[0]), old * rng.uniform(.95, 1.25)))
    for z in (-18.5, -14.5, -10.6): out.append(box((0, deck - .45, z), (half(z) * 2 - .7, .6, .6), dark * 1.1))
    a, b = A(0, .55, -1.2), A(0, deck + .1, -9.8); L = np.linalg.norm(b - a); R = rot(np.arctan2(b[1] - a[1], a[2] - b[2]))
    for x in (-1.05, -.05, .95): out.append(box((a + b) / 2 + A(x, 0, 0), (.9, .26, L + rng.uniform(0, .8)), pale * rng.uniform(.85, 1.05), R))
    for t in np.linspace(.12, .9, 6): out.append(box(a + (b - a) * t + A(-.05, .2, 0), (2.8, .14, .3), dark * 1.3, R))
    for z in (1.5, 7.5, 12.5): out.append(rod([(-wide(z / H) * .93, 6.6, z), (0, 6.9, z), (wide(z / H) * (.93 if z > 5 else .25), 6.5 if z > 5 else 6.2, z)], (.32,) * 3, dark * 1.2, 5, 5))
    # mast: snapped, with a yard hanging and what is left of the sail
    m0, m1 = A(0, .2, 3.4), A(-2.6, 22.5, 1.2); out.append(rod([m0, (m0 + m1) / 2 + A(-.15, 0, 0), m1], (.85, .72, .5), old * 1.05, 9, 9))
    for k in range(5): q = k * 1.26; e = m1 + A(np.cos(q), 0, np.sin(q)) * .3; out.append(lambda_mesh(e - A(0, .4, 0), e + A(np.cos(q) * .15, 1.1 + .7 * (k % 2), np.sin(q) * .15), .24, .02, pale * 1.1, 5))
    for t in (.3, .62, .86): c = m0 + (m1 - m0) * t; out.append(lambda_mesh(c, c + A(-.03, .45, 0), .9 - .3 * t, .9 - .3 * t, dark, 9))
    y0, y1 = A(-2.2, 20.6, -7.2), A(-1.5, 16.4, 10.6); out.append(rod([y0, y1], (.26, .3), old, 5, 7)); SAIL, STAIN = hexa("E6D8BA"), hexa("B79E78")
    for i in range(26):  # cloth in torn strips, two of them faded teal
        t0, t1 = i / 26, (i + 1.04) / 26
        if i in (9, 10, 17): continue
        drop = (8.4 - 3 * abs(np.sin(i * 1.3)) - (5 if i in (8, 11, 16, 18) else 0) - abs(i - 13) * .16); s_ = np.linspace(0, 1, 8); belly = 1.7 * np.sin(np.pi * np.clip(s_ * .85, 0, 1))
        def edge(t, sk): return np.stack([y0[0] + (y1[0] - y0[0]) * t + belly * (.7 + .3 * np.sin(np.pi * t)) + .12 * np.sin(s_ * 9 + t * 60), y0[1] + (y1[1] - y0[1]) * t - drop * s_ * sk, y0[2] + (y1[2] - y0[2]) * t + .25 * s_ * np.sin(i)], 1)
        base = hexa("7FAFAE") if 11 <= i <= 15 else SAIL; out.append(strip(edge(t0, 1), edge(t1, 1 - .12 * (i % 3)), base * (.93 + .07 * (i % 2)), STAIN))
    for a, b in ((m1 - A(0, 1.5, 0), pt(-.45, 1, 1)), (m1 - A(0, 1.5, 0), pt(-.55, 1, -1)), (m1 - A(0, 1.5, 0), pt(-.3, .95, -1)), (m1 - A(0, 1, 0), A(0, 14.2, H * 1.38)), (y1, y1 + A(.4, -9, 1.2))):
        mid = (a + b) / 2 - A(0, 1.2, 0); out.append(rod([a, mid, b], (.09,) * 3, ROPE * .75, 8, 4))
    # the top of the mast lies in the sand outside the breach
    out.append(rod([(9.5, .45, -9), (12.5, .55, 2.5), (13.2, .5, 9)], (.5, .45, .3), old, 7, 8)); out.append(rod([(9.6, .7, 3.6), (15.4, .35, 1.2)], (.2, .2), dark * 1.2, 3, 6))
    for i in range(9): z = -9 + i * 2.3; out.append(box((8.6 + 2.4 * np.sin(i * 2.4), .16, z), (.8, .2, rng.uniform(2, 4.5)), pale * rng.uniform(.75, 1), rot(.05, rng.uniform(-1.2, 1.2), .1)))
    for i in range(70):  # barnacles low on the hull
        sx = 1 if i % 2 else -1; u = rng.uniform(-.95, .8); v = rng.uniform(.03, .4)
        if gone(sx, int(v * N), u): continue
        p = pt(u, v, sx, .05); d = A(sx * .8, .3, 0); out.append(lambda_mesh(p, p + d * rng.uniform(.2, .38), rng.uniform(.18, .32), .09, hexa("D8CFBB") * rng.uniform(.85, 1), 6))
    for i in range(46):  # weed hanging off the planks and beams
        sx = 1 if i % 2 else -1; u = rng.uniform(-.98, .9); v = rng.choice([.38, .54, .7, .77]); p = pt(u, v, sx, .22); L = rng.uniform(1, 3)
        if gone(sx, int(v * N), u): continue
        z = np.linspace(0, 1, 6); P = np.stack([p[0] + sx * .12 * np.sin(z * 3) - sx * .3 * z, p[1] - L * z, p[2] + .2 * np.sin(z * 5 + i)], 1); w = (.2 * np.sin(np.pi * np.linspace(.15, .97, 6)) ** .6)[:, None] * A(.1, 0, 1); out.append(strip(P + w, P - w, hexa("4C5A30"), hexa(("8A9A45", "6E7F3A")[i % 2])))
    # an anchor against the bow, and a stern lantern nobody admits to lighting
    a0 = A(6.6, 1.0, 16.5); top = A(4.4, 6.4, 17.4); iron = hexa("5A5148"); metal.append(rod([a0, top], (.26, .2), iron, 4, 8)); cross = A(.4, 0, 1); cross /= np.linalg.norm(cross); up = (top - a0) / np.linalg.norm(top - a0)
    metal.append(rod([a0 + cross * 2.3 + up * 1.7, a0 + cross * 1.3 + up * .3, a0, a0 - cross * 1.3 + up * .3, a0 - cross * 2.3 + up * 1.7], (.1, .26, .32, .26, .1), iron, 13, 8)); sd = np.cross(cross, up); metal.append(rod([top - up * .8 + sd * 1.6, top - up * .8 - sd * 1.6], (.16, .16), iron, 2, 7))
    q = np.linspace(0, 2 * np.pi, 11); metal.append(join(*[lambda_mesh(top + up * .45 + .5 * (np.cos(q[i]) * up + np.sin(q[i]) * cross), top + up * .45 + .5 * (np.cos(q[i + 1]) * up + np.sin(q[i + 1]) * cross), .1, .1, iron, 6) for i in range(10)]))
    L0 = A(0, pt(-1, 1, 1)[1] + 1.0, zs - .1); metal.append(lambda_mesh(L0 - A(0, .2, 0), L0 + A(0, .7, 0), .16, .16, iron, 6)); metal.append(lambda_mesh(L0 + A(0, .7, 0), L0 + A(0, .95, 0), .75, .75, gold, 8)); metal.append(lambda_mesh(L0 + A(0, 2.3, 0), L0 + A(0, 3.1, 0), .85, .1, gold, 8))
    for k in range(4): d = A(np.cos(k * 1.571), 0, np.sin(k * 1.571)) * .62; metal.append(lambda_mesh(L0 + d + A(0, .9, 0), L0 + d + A(0, 2.35, 0), .07, .07, iron, 5))
    glow.append(lambda_mesh(L0 + A(0, .95, 0), L0 + A(0, 2.3, 0), .46, .46, CREAM, 8))
    fix = lambda m: (m[0], m[1], m[2], np.clip(m[3], 0, 1)); return {"body": (fix(join(*out)), (0, 0, 0)), "metal": (fix(join(*metal)), (0, 0, 0)), "glow": (fix(join(*glow)), (0, 0, 0))}

# ---- the drowned temple: seven columns round a great compass ----
# World.luau repeats the beam, the leaning column and the dial for its hidden walls: change both together.
MARBLE, TIDE_T, GOLD = map(hexa, ("E6DABF", "2F8C93", "D3A244"))
def lathe(prof, o=(0, 0, 0), M=np.eye(3), col=MARBLE, flutes=0, m=24, jag=0., cap=True, seed=0):
    """a turned shape: prof is [(radius, height)]; flutes cut grooves; jag breaks the top"""
    m = flutes * 4 if flutes else m; q = np.arange(m) * 2 * np.pi / m; rng = np.random.default_rng(seed); cut = np.cos(q * flutes) if flutes else np.ones(m)
    rough = jag * (np.sin(q * 2 + seed) * .5 + rng.uniform(-.5, .5, m)); V, C = [], []
    for i, (r, y) in enumerate(prof):
        rr = r * (1 - .055 * (1 - cut) / 2 * 2) if flutes else np.full(m, r); yy = np.full(m, float(y)) + (rough if i == len(prof) - 1 else 0)
        V.append(np.stack([np.cos(q) * rr, yy, np.sin(q) * rr], 1)); C.append(col * ((.72 + .28 * (cut * .5 + .5)) if flutes else np.ones(m))[:, None])
    V, C = np.vstack(V), np.vstack(C); a = np.arange((len(prof) - 1) * m).reshape(-1, m); b = np.roll(a, -1, 1)
    F = np.concatenate([np.stack([a, b + m, b], -1), np.stack([a, a + m, b + m], -1)]).reshape(-1, 3)
    N = trimesh.Trimesh(V, F, process=False).vertex_normals.copy(); parts = [(V, F, N, C)]
    if cap:
        for row, up in ((V[-m:], 1), (V[:m], -1)):
            W = np.vstack([row, row.mean(0)]); f = np.array([(m, (k + 1) % m, k) if up > 0 else (m, k, (k + 1) % m) for k in range(m)]); parts.append((W, f, np.tile(A(0, up, 0), (m + 1, 1)), np.tile(col * (.98 if up > 0 else .7), (m + 1, 1))))
    V, F, N, C = join(*parts); V = V @ M.T + A(*o); k = np.clip((3.2 - V[:, 1]) / 3.2, 0, 1)[:, None]; g = np.clip(.5 + noise(V, .8, seed), 0, 1)[:, None]
    C = C * (1 - .32 * k) + A(.02, .09, .04) * k * g; return V, F, N @ M.T, np.clip(C * (.95 + .07 * noise(V, 1.7, 3))[:, None], 0, 1)
def column(o, h, whole, seed, M=np.eye(3), r=1.8, foot=True):
    o = A(*o); at = lambda y: o + M @ A(0, y, 0); out = []
    if foot: out += [lathe([(r * 1.5, 0), (r * 1.5, .5)], at(-.1), M, m=8), lathe([(r * 1.25, 0), (r * 1.42, .22), (r * 1.42, .45), (r * 1.2, .7)], at(.4), M), lathe([(r * 1.12, 0), (r * 1.22, .15), (r * 1.1, .35)], at(1.05), M, GOLD * .9)]
    y0 = 1.3 if foot else 0; top = h - 1.7 if whole else h; ys = np.linspace(y0, top, max(3, int((top - y0) / 2.4) + 2)); taper = lambda y: r * (1.02 - .16 * (y / 13) ** 1.6)
    out.append(lathe([(taper(y), y) for y in ys], o, M, flutes=14, jag=0 if whole else 1.1, seed=seed))
    band = top - .9 if whole else min(4.2, top * .55); out.append(lathe([(taper(band) * 1.03, 0), (taper(band) * 1.05, .3), (taper(band) * 1.03, .6)], at(band), M, TIDE_T, cap=False))
    if whole:  # a capital like a breaking wave: a lip, a scroll at each corner, a square slab
        out.append(lathe([(r * .88, 0), (r * 1.05, .3), (r * 1.42, .8), (r * 1.46, 1.0)], at(top), M)); out.append(box(at(top + 1.35), (r * 3, .7, r * 3), MARBLE * 1.02, M))
        for x in (-1, 1):
            for z in (-1, 1):
                q = np.linspace(0, 5.4, 11); d = A(x, 0, z) / 2 ** .5; P = [at(top + .72) + M @ (d * (r * 1.5 + np.cos(-a) * (.52 - .07 * a)) + A(0, np.sin(-a) * (.52 - .07 * a), 0)) for a in q]
                out.append(join(*[lambda_mesh(P[i], P[i + 1], .16, .15, GOLD * .95, 5) for i in range(10)]))
    return join(*out)

def torus(o, x, y, R, r, col, k, sides):
    a = np.arange(k) / k * 2 * np.pi; b = np.arange(sides) / sides * 2 * np.pi; z = np.cross(x, y); d = np.cos(a)[:, None] * x + np.sin(a)[:, None] * y
    n = np.cos(b)[None, :, None] * d[:, None] + np.sin(b)[None, :, None] * z; V = o + d[:, None] * R + n * r; C = np.stack([np.tile(col(i), (sides, 1)) for i in range(k)])
    g = np.arange(k * sides).reshape(k, sides); e = np.roll(g, -1, 0); f, h = np.roll(g, -1, 1), np.roll(e, -1, 1); F = np.concatenate([np.stack([g, e, h], -1), np.stack([g, h, f], -1)]).reshape(-1, 3)
    return V.reshape(-1, 3), F, n.reshape(-1, 3), C.reshape(-1, 3)

def temple():
    rng = np.random.default_rng(31); out, metal, glow = [], [], []; spot = lambda i, y=0, r=20: A(np.cos(i / 7 * 2 * np.pi) * r, y, np.sin(i / 7 * 2 * np.pi) * r)
    for i, h in enumerate((8.5, 11.5, 11.5, 11.5, 5, 3.4, 9.5)): out.append(column(spot(i, .3), h - .3, h == 11.5, i))
    for i in range(30):  # the round step they stand on, with stones missing
        a = (i + .5) / 30 * 2 * np.pi
        if np.sin(i * 7.3) > .8: continue
        out.append(box((np.cos(a) * 20, .12 + rng.uniform(-.08, .08), np.sin(a) * 20), (4.6, .55, 4.05), MARBLE * rng.uniform(.74, .9), rot(rng.uniform(-.03, .03), -a, rng.uniform(-.03, .03))))
    V = []; tiles = {0: hexa("2C7383"), 1: hexa("EBDDBD"), 2: hexa("5FB3B3"), 3: hexa("EBDDBD"), 4: GOLD}  # mosaic floor: rings of waves
    rad = np.linspace(2.5, 16.6, 19); n = 72
    for j in range(18):
        for i in range(n):
            a0, a1 = (i + .06) / n * 2 * np.pi, (i + .94) / n * 2 * np.pi; r0, r1 = rad[j] + .05, rad[j + 1] - .05; am = (a0 + a1) / 2
            if noise(A([np.cos(am) * r0, 0, np.sin(am) * r0]), .33, 6)[0] + j * .035 > .78 or rng.uniform() < .05: continue
            k = int(np.floor((j + 1.5 * np.sin(am * 9)) / 2)) % 5; y = .16 + rng.uniform(-.03, .03); P = [A(np.cos(a) * r, y, np.sin(a) * r) for a, r in ((a0, r0), (a0, r1), (a1, r1), (a1, r0))]
            out.append(quad(*P[::-1], tiles[k] * rng.uniform(.78, 1.02), A(0, 1, 0)))
    # the beam that still stands, from column 1 over 2 to 3
    for a, b in ((1, 2), (2, 3)):
        p, q = spot(a), spot(b); d = q - p; L = np.linalg.norm(d); R = rot(0, np.arctan2(d[0], d[2]), 0); m = (p + q) / 2; ext = 1.6
        out.append(box(m + A(0, 12.05, 0), (2.7, 1.1, L + ext), MARBLE, R)); out.append(box(m + A(0, 13.0, 0), (2.4, .8, L + ext), TIDE_T, R)); out.append(box(m + A(0, 13.65 + .04 * a, 0), (3.3, .5, L + ext + .5), MARBLE * 1.03, R))
        for t in np.linspace(-.46, .46, 11):  # a running wave in gold along the frieze
            for sx in (1, -1):
                c = m + A(0, 12.98, 0) + R @ A(sx * 1.24, 0, t * L); e = np.linspace(-.3, 4.2, 7); P = [c + R @ A(0, np.sin(x) * .3 * (1 - x * .13), np.cos(x) * .42 * (1 - x * .13)) for x in e]; out.append(join(*[lambda_mesh(P[i], P[i + 1], .09, .08, GOLD, 4) for i in range(6)]))
    # the column that fell outward and left a way up
    foot, top = spot(1, -.6, 36.5), spot(1, 12.35, 21.6); ax = (top - foot) / np.linalg.norm(top - foot); sd = np.cross(ax, A(0, 1, 0)); sd /= np.linalg.norm(sd); M = np.stack([sd, ax, np.cross(sd, ax)], 1)
    out.append(column(foot, np.linalg.norm(top - foot), False, 9, M, 1.5, False))
    for o, yaw, h, r in (((11, 1.55, -10), .5, 4.6, 1.65), ((-13.5, 1.5, 4), 1.9, 3.4, 1.6), ((-7, 1.45, -27), 1.25, 8, 1.6), ((26.5, 1.4, -8), -.4, 3.6, 1.6)):  # drums where they rolled
        M = rot(0, yaw, 0) @ rot(np.pi / 2, 0, 0); out.append(column(A(*o) - M @ A(0, h / 2, 0), h, False, int(h * 10), M, r, False))
    for i in range(24): a = rng.uniform(0, 6.3); q = rng.uniform(14, 28); z = rng.uniform(.5, 1.5); out.append(box((np.cos(a) * q, z * .2, np.sin(a) * q), (z, z * .7, z * .9), MARBLE * rng.uniform(.7, .92), rot(*rng.uniform(-1, 1, 3))))
    for i in range(44):  # weed on the beam and the broken tops
        t = rng.uniform(0, 2); k = 1 + int(t); p = spot(k) * (1 - t % 1) + spot(k + 1) * (t % 1); p = p * (1 + .085 * (1 if i % 2 else -1)); L = rng.uniform(1, 4); z = np.linspace(0, 1, 6)
        P = np.stack([p[0] + .2 * np.sin(z * 5 + i), 13.5 - L * z, p[2] + .2 * np.cos(z * 4 + i)], 1); w = (.22 * np.sin(np.pi * np.linspace(.15, .97, 6)) ** .6)[:, None] * A(-p[2], 0, p[0]) / 20; out.append(strip(P + w, P - w, hexa("4C5A30"), hexa(("8A9A45", "6E7F3A")[i % 2])))
    # the compass, half under the sand, turned toward the harbour
    M = rot(0, -2.7, 0) @ rot(-.42, 0, 0); c = A(0, 5.6, 0); P = lambda x, y, z=0: c + M @ A(x, y, z)
    hoop = lambda R, r, col, z=0, k=56, sides=8: torus(P(0, 0, z), M @ A(1, 0, 0), M @ A(0, 1, 0), R, r, lambda i: col if i % 14 > 2 else VERD, k, sides)
    metal += [hoop(9, .62, BRASS), hoop(9, .3, GOLD, .55, 56, 5), hoop(7.3, .2, VERD * .9, 0, 56, 5), hoop(2.1, .34, GOLD, 0, 28, 6)]
    for i in range(64):  # degree marks
        a = i / 64 * 2 * np.pi; l = 7.4 if i % 8 == 0 else 7.9; metal.append(lambda_mesh(P(np.cos(a) * l, np.sin(a) * l), P(np.cos(a) * 8.5, np.sin(a) * 8.5), .13 if i % 8 == 0 else .07, .07, BRASS * .85, 4))
    for i in range(16):  # a rose of folded points, light on one side and dark on the other
        a = i * np.pi / 8; L = 8.2 if i % 4 == 0 else 6.4 if i % 4 == 2 else 4.2; w = 1.15 if i % 4 == 0 else .9 if i % 4 == 2 else .5; d, e = A(np.cos(a), np.sin(a), 0), A(-np.sin(a), np.cos(a), 0); b0 = d * 1.6
        for z in (1, -1):
            for sd_ in (1, -1):
                tri = np.stack([P(*(b0 + A(0, 0, z * (.5 if i % 2 == 0 else .3)))), P(*(b0 + d * .9 + e * w * sd_)), P(*(d * L))]); nn = np.cross(tri[1] - tri[0], tri[2] - tri[0]); nn /= np.linalg.norm(nn)
                if nn @ (M @ A(0, 0, z)) < 0: tri, nn = tri[[0, 2, 1]], -nn
                col = (GOLD if sd_ > 0 else BRASS * .62) if i % 4 != 2 else (VERD * 1.15 if sd_ > 0 else VERD * .6); metal.append((tri, np.array([(0, 1, 2)]), np.tile(nn, (3, 1)), np.clip(np.tile(col, (3, 1)), 0, 1)))
    b = trimesh.creation.icosphere(subdivisions=2); glow.append((b.vertices * 1.15 + c, b.faces.copy(), b.vertices.copy(), np.ones((len(b.vertices), 3))))
    fix = lambda m: (m[0], m[1], m[2], np.clip(m[3], 0, 1)); return {"body": (fix(join(*out)), (0, 0, 0)), "metal": (fix(join(*metal)), (0, 0, 0)), "tideglow": (fix(join(*glow)), (0, 0, 0))}

# ---- the drowned guardian ----
def weathered(v, n, c):
    stone = np.linalg.norm(c - hexa("AEB29D"), axis=1) < .06; k = noise(v, 3, 4); s = mix(c, hexa("8A9484"), (k - .1) * 1.2); s = mix(s, hexa("D3CDB4"), (noise(v, 6, 9) - .3) * 1.6)
    s = mix(s, MOSS * .85, np.clip(n[:, 1] - .35, 0, 1) * 1.5 * np.clip(noise(v, 2.3, 7) + .55, 0, 1)); s = mix(s, hexa("55604A"), (.55 - v[:, 1]) * 1.1)
    crack = np.abs(noise(v, 2.1, 13)) < .022; s = np.where((crack & (noise(v, 1.4, 17) > .1))[:, None], s * .5, s); return np.where(stone[:, None], s, c)
def grow(m, k): return m[0] * k, m[1], m[2], m[3]

def guardian():
    """a stone sea-god up to the beard in sand; sculpted small, then grown six times"""
    s = Sculpt(); G = hexa("AEB29D"); rng = np.random.default_rng(5); two = lambda f: [f(1), f(-1)]
    s.add(ball((0, 1.7, -.12), (.95, 1.12, 1.0)), G).add(ball((0, 1.2, .3), (.78, .95, .72)), G, .2).add(ball((0, .5, .66), (.36, .3, .32)), G, .2)
    s.add(limb((0, .9, -.2), (0, -.5, -.3), .62, .8), G, .2).add(ball((0, -.75, -.35), (2.15, .85, .95)), G, .3)
    for f in two(lambda x: ball((.46 * x, 1.14, .74), (.25, .2, .2))): s.add(f, G, .18)
    s.add(path([(-.76, 1.62, .55), (-.42, 1.83, .9), (-.1, 1.72, 1.03), (.1, 1.72, 1.03), (.42, 1.83, .9), (.76, 1.62, .55)], (.08, .13, .11, .11, .13, .08), 16), G, .1)
    s.add(limb((0, 1.72, 1.0), (0, 1.2, 1.27), .1, .15), G, .1)
    for x in (1, -1): s.add(ball((.13 * x, 1.14, 1.14), (.1, .085, .12)), G, .06)
    s.add(path([(-.3, .83, .93), (-.12, .89, 1.07), (0, .86, 1.09), (.12, .89, 1.07), (.3, .83, .93)], (.04, .07, .06, .07, .04), 12), G, .04).add(path([(-.24, .74, .94), (0, .7, 1.06), (.24, .74, .94)], (.05, .09, .05), 10), G, .04)
    for x in (1, -1): s.carve(ball((.37 * x, 1.51, 1.03), (.23, .12, .2)), G * .45)
    for x in (1, -1):
        s.add(path([(.13 * x, 1.52, .97), (.37 * x, 1.62, 1.0), (.62 * x, 1.52, .8)], (.045, .06, .045), 9), G, .03).add(path([(.14 * x, 1.46, .97), (.37 * x, 1.385, .98), (.6 * x, 1.46, .8)], (.035, .045, .035), 9), G, .03)
    H = hexa("93A08F")
    for i in range(9):  # beard: waves rolling down into the sand
        x = (i - 4) / 4; z = .82 - .34 * x * x; w = .13 * (1 if i % 2 else -1); s.add(path([(x * .5, .72 - .1 * (1 - abs(x)), z + .06), (x * .62 + w, .3, z + .24), (x * .78 - w, -.12, z + .3), (x * .95 + w, -.5, z + .36), (x * 1.1 + w * 2.4, -.72, z + .5)], (.1, .17, .17, .14, .07), 16), H if i % 2 else H * .88, .035)
    for x in (1, -1):
        s.add(path([(.06 * x, 1.0, 1.1), (.3 * x, .93, 1.03), (.56 * x, .72, .86), (.7 * x, .78, .74)], (.07, .1, .09, .05), 12), H, .04)  # moustache
        for k in range(5):  # hair swept back like current
            y = 2.02 - k * .32; s.add(path([(.62 * x, y + .1, .55 - k * .06), (.93 * x, y, .15), (1.04 * x, y - .22, -.3), (1.0 * x + .16 * x * (k % 2), y - .5, -.68), (1.25 * x, y - .62, -.95)], (.12, .17, .18, .15, .06), 14), H if k % 2 else H * .88, .04)
    for k in range(7): a = -1.2 + k * .4; s.add(path([(np.sin(a) * .5, 2.6, -np.cos(a) * .6), (np.sin(a) * .95, 1.9, -.2 - np.cos(a) * .85), (np.sin(a) * 1.02, 1.0, -.25 - np.cos(a) * .9), (np.sin(a) * 1.25, .2, -.3 - np.cos(a) * 1.0)], (.12, .2, .2, .08), 12), H if k % 2 else H * .88, .05)
    s.bump = lambda p: .012 * noise(p, 11, 3); s.paint = weathered
    m = s.mesh((-2.3, -1.0, -1.75), (2.3, 3.1, 1.6), 15000, .043); K = Sculpt(); tilt = lambda a, r, y: (np.cos(a) * r, y + .13 * np.sin(a) * -1, np.sin(a) * r - .08)  # crown
    q = np.linspace(0, 2 * np.pi, 30)
    for y, r, c in ((2.13, .07, GOLD), (2.32, .05, BRASS)): K.add([limb(tilt(q[i], .97 + .02, y), tilt(q[i + 1], .97 + .02, y), r, r) for i in range(29)], c, .02)
    for i in range(13):  # tall wave-crests, some snapped off
        a = i / 13 * 2 * np.pi + .24; h = (.62 if i % 2 else .42) * (.3 if i in (2, 9) else 1); p, e = A(*tilt(a, .98, 2.32)), A(*tilt(a, 1.1, 2.36 + h)); t = A(*tilt(a + .16, 1.04, 2.36 + h * .93)); K.add(limb(p, e, .13, .06), GOLD if i % 2 else VERD, .03)
        if i not in (2, 9): K.add(limb(e, t, .06, .025), GOLD if i % 2 else VERD, .03)
        if i % 2: K.add(ball(tilt(a, 1.06, 2.22), .085), TIDE_T, .01)
    K.paint = lambda v, n, c: mix(c, VERD * .9, (noise(v, 4, 2) - .35) * 1.8); crown = K.mesh((-1.35, 1.8, -1.45), (1.35, 3.25, 1.3), 5200, .034)
    eyes = []; b = trimesh.creation.icosphere(subdivisions=2)
    for x in (1, -1): eyes.append((b.vertices * A(.185, .1, .12) + A(.37 * x, 1.51, .89), b.faces.copy(), b.vertices.copy(), np.ones((len(b.vertices), 3))))
    shells = []
    for i in range(60):
        a = rng.uniform(-1.2, 4.3); y = rng.uniform(-.35, .5); d = A(np.cos(a), 0, np.sin(a)); r = np.linspace(2.4, .3, 200); w = s.dist(A(0, y, -.2) + d * r[:, None]); k = np.argmax(w < 0)
        if k: p = A(0, y, -.2) + d * r[k]; shells.append(lambda_mesh(p - d * .02, p + d * rng.uniform(.03, .06), rng.uniform(.035, .06), .018, hexa("D8CFBB"), 6))
    return {"body": (grow(join(m, *shells), 6), (0, 0, 0)), "metal": (grow(crown, 6), (0, 0, 0)), "tideglow": (grow(join(*eyes), 6), (0, 0, 0))}

def hand():
    """his open hand, reaching out of the sand; the arm is the way up. Grown three times"""
    s = Sculpt(); G = hexa("AEB29D")
    s.add(limb((0, -.75, -3.85), (0, 1.3, -.7), .8, .56), G).add(ball((0, 1.42, .25), (1.0, .4, 1.05)), G, .3).add(ball((-.62, 1.5, -.1), (.42, .38, .62)), G, .15).add(ball((.7, 1.5, .0), (.35, .34, .7)), G, .15)
    for i, (x, L, bend) in enumerate(((-.72, .95, .1), (-.25, 1.1, 0), (.24, 1.05, .05), (.7, .85, .16))):
        z = 1.1 + .1 * (i in (1, 2)); P = [(x, 1.5, z - .3), (x * 1.1, 1.55, z + .35), (x * 1.18, 1.95, z + .35 + .45 * L), (x * 1.16, 2.5 * (.75 + .25 * L), z + .5 + .45 * L), (x * 1.08, 2.95 * (.7 + .3 * L), z + .3 + .3 * L - bend)]
        s.add(path(P, (.27, .27, .24, .22, .16), 14), G, .06)
        for j in (2, 3): s.add(ball(P[j], .245 - .015 * j), G, .05)  # knuckles
    s.add(path([(-.8, 1.4, -.35), (-1.35, 1.6, .15), (-1.62, 2.05, .5), (-1.55, 2.6, .72)], (.32, .3, .25, .17), 12), G, .12)
    s.carve(ball((0, 2.75, .3), (.95, 1.0, 1.0)), G * .97)
    s.bump = lambda p: .012 * noise(p, 8, 3); s.paint = weathered; m = s.mesh((-2.1, -.35, -4.4), (1.4, 3.5, 2.7), 6500, .05)
    ax = A(0, 2.05, 3.15); ax /= np.linalg.norm(ax); u = np.cross(ax, A(1, 0, 0)); out = []
    for t, r, c in ((.74, .74, GOLD), (.8, .77, VERD), (.86, .72, GOLD)):  # bracelet
        out.append(torus(A(0, -.75, -3.85) + A(0, 2.05, 3.15) * t, A(1, 0, 0), u, r, .085, lambda i: c, 28, 7))
    return {"body": (grow(m, 3), (0, 0, 0)), "metal": (grow(join(*out), 3), (0, 0, 0))}

# ---- rocks: layered sea stone. Drawn one stud in radius, then scaled where they stand ----
SAND_R, OCHRE, SHADE, BLEACH = map(hexa, ("CDBB97", "CB9A62", "968A75", "F0E4C6"))
def chunk(c, r, seed, sides=11, flat=.0):
    """a block split along flat faces"""
    rng = np.random.default_rng(seed); c, r = A(*c), A(*r); q = np.arange(sides) * GR + seed; y = np.linspace(-.75, .8, sides); N = np.stack([np.cos(q) * np.sqrt(1 - y * y), y, np.sin(q) * np.sqrt(1 - y * y)], 1)
    N = np.vstack([N, [(.08, 1, .05), (0, -1, 0)]]); N /= np.linalg.norm(N, axis=1, keepdims=True); D = np.r_[rng.uniform(.74, .95, sides), .9 - flat, 1]
    def f(p):
        q = (p - c) / r; d = np.full(q.shape[:-1], -9.)
        for n, k in zip(N, D):
            e = q @ n - k; h = np.clip(.5 + .5 * (e - d) / .05, 0, 1); d = d * (1 - h) + e * h + .05 * h * (1 - h)
        return d * r.min()
    return f
def bed(p, seed, layers):  # the slightly tilted height that the layers follow
    return (p[..., 1] + .13 * p[..., 0] - .07 * p[..., 2] + .035 * noise(p, 2.2, seed)) * layers
def stone(chunks, lo, hi, faces, step, seed, layers=4.2, shells=15, top=1.2, holes=()):
    s = Sculpt()
    for i, (c, r, *fl) in enumerate(chunks): s.add(chunk(c, r, seed * 10 + i, 11, *fl), SAND_R, .05)
    for h in holes: s.carve(h, SAND_R * .8)
    def bump(p):
        b = bed(p, seed, layers); k = b - np.floor(b); n = np.floor(b)
        fade = np.clip((max(c[1] + r[1] * .75 for c, r, *_ in chunks) - p[..., 1]) / .3, 0, 1)
        return fade * (.045 * np.exp(-((k - .5) / .09) ** 2) * np.clip(noise(p, 1.6, seed + 6) * 1.3 + .35, 0, 1) + .035 * np.sin(n * 12.9 + seed)) + .02 * noise(p, 4, seed + 1)
    s.bump = bump
    def paint(v, n, c):
        b = bed(v, seed, layers); k = np.floor(b); g = b - k; C = mix(np.tile(SAND_R, (len(v), 1)), OCHRE, (np.sin(k * 7.7 + seed) > .35) * .55); C = mix(C, SHADE, (np.sin(k * 5.1 + seed * 2) > .55) * .5)
        C = mix(C, SHADE * .8, np.exp(-((g - .5) / .1) ** 2) * .6 * np.clip(noise(v, 1.6, seed + 6) * 1.3 + .35, 0, 1)); C = mix(C, BLEACH, np.clip(n[:, 1] - .3, 0, 1) * 1.1)
        C = mix(C, MOSS * .9, np.clip(n[:, 1] - .55, 0, 1) * 1.7 * np.clip(noise(v, 2.4, seed + 4) + .05, 0, 1)); C = mix(C, hexa("4B5540"), (.26 + .1 * noise(v, 5, 2) - v[:, 1]) * 2.6)
        return C * (.95 + .07 * noise(v, 13, 8))[:, None]
    s.paint = paint; m = s.mesh(lo, hi, faces, step); rng = np.random.default_rng(seed); V, F, N, C = m; from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    tag = connected_components(coo_matrix((np.ones(len(F) * 2), (F[:, [0, 1]].T.ravel(), F[:, [1, 2]].T.ravel())), (len(V),) * 2), False)[1]; F = F[tag[F[:, 0]] == np.bincount(tag).argmax()]  # drop loose chips
    T = V[F]; fn = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-9)
    n3 = np.repeat(fn, 3, 0) * .8 + N[F].reshape(-1, 3) * .2; c3 = C[F].reshape(-1, 3) * .45 + np.repeat(C[F].mean(1), 3, 0) * .55  # chiselled: every face keeps its own light
    c3 = c3 * (.94 + .16 * np.clip(np.repeat(fn[:, 1:2], 3, 0), -.6, 1)); out = [(T.reshape(-1, 3), np.arange(len(T) * 3).reshape(-1, 3), n3 / np.linalg.norm(n3, axis=1, keepdims=True), c3)]
    low = np.flatnonzero((V[:, 1] > .08) & (V[:, 1] < .62) & (N[:, 1] < .7) & np.isin(np.arange(len(V)), F)); homes = V[rng.choice(low, 5)] if shells else []
    for i in range(shells):  # barnacles live in crowds
        d = np.linalg.norm(V[low] - homes[i % 5], axis=1); j = low[np.argsort(d)[min(len(low) - 1, int(rng.exponential(5)))]]; p, q = V[j] + rng.normal(size=3) * .015, N[j]; r = rng.uniform(.022, .045)
        out.append(lambda_mesh(p - q * .02, p + q * r * 1.1, r, r * .45, BLEACH * rng.uniform(.95, 1.1), 5))
    m = join(*out); return {"body": ((m[0], m[1], m[2], np.clip(m[3], 0, 1)), (0, 0, 0))}
def rocka(): return stone([((0, .28, 0), (.98, .92, .92)), ((-.42, .1, .38), (.6, .62, .55), .1), ((.5, .05, .35), (.5, .5, .5))], (-1.35, -.35, -1.25), (1.35, 1.4, 1.25), 560, .05, 3, 2.6)
def rockb(): return stone([((-.12, .2, -.05), (.95, .95, .9)), ((.5, .1, -.2), (.6, .72, .7), .1), ((.1, 0, .62), (.55, .42, .45))], (-1.35, -.35, -1.25), (1.35, 1.4, 1.25), 560, .05, 8, 2.2)
def rockc(): return stone([((0, .1, 0), (1.12, .74, .95), .12), ((.15, .55, -.1), (.68, .56, .62), .05), ((-.62, 0, .3), (.52, .5, .6))], (-1.4, -.35, -1.25), (1.4, 1.4, 1.25), 560, .05, 14, 3)
def craga(): return stone([((0, .3, 0), (1.1, 1.0, 1.0)), ((-.05, 1.1, -.05), (.82, .95, .78)), ((.12, 1.85, 0), (.6, .8, .56), .1), ((-.6, .3, .5), (.6, .9, .55), .15), ((.72, .1, .4), (.5, .6, .5))], (-1.6, -.35, -1.4), (1.6, 2.85, 1.4), 900, .06, 5, 2, 9)
def cragb(): return stone([((0, .3, 0), (1.15, .9, .98)), ((.3, .95, 0), (.72, 1.0, .7), .1), ((-.45, .75, -.1), (.66, 1.5, .66), .16), ((-.2, .1, .7), (.7, .55, .45), .1)], (-1.6, -.35, -1.4), (1.6, 2.5, 1.4), 900, .06, 11, 1.8, 9)
def seaarch(): return stone([((-1.25, .7, 0), (.72, 1.6, .8)), ((1.3, .5, 0), (.62, 1.5, .7)), ((-.5, 2.05, 0), (1.35, .62, .72), .05), ((.7, 1.95, 0), (1.15, .6, .66), .1), ((-1.35, 2.5, -.05), (.62, .6, .55), .1), ((-1.7, .1, .4), (.7, .6, .6)), ((1.8, .1, -.3), (.6, .5, .6))], (-2.7, -.35, -1.3), (2.7, 3.3, 1.3), 1500, .07, 21, 1.9, 0, holes=[ball((.05, .55, 0), (.78, 1.15, 3))])
ROCKS = {"rocka": rocka, "rockb": rockb, "rockc": rockc, "craga": craga, "cragb": cragb, "seaarch": seaarch}

# ---- the maker's forge ----
IRON, COPPER, LEATHER, OAK = map(hexa, ("474C52", "C27A48", "8A4A36", "8A6A4C"))
def loft(rings, cols, cap=True):
    """a skin over a stack of loops, each an array of points running the same way"""
    m = len(rings[0]); V = np.vstack(rings); C = np.vstack([np.tile(c, (m, 1)) for c in cols]); a = np.arange((len(rings) - 1) * m).reshape(-1, m); b = np.roll(a, -1, 1)
    F = np.concatenate([np.stack([a, b, b + m], -1), np.stack([a, b + m, a + m], -1)]).reshape(-1, 3); mid = V[F].mean(1) - np.repeat([r.mean(0) for r in rings], m, 0)[F].mean(1)
    if np.sum(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]) * mid) < 0: F = F[:, ::-1]
    out = [(V, F, trimesh.Trimesh(V, F, process=False).vertex_normals.copy(), C)]
    if cap:
        for r, o, c in ((rings[0], rings[1], cols[0]), (rings[-1], rings[-2], cols[-1])):
            W = np.vstack([r, r.mean(0)]); n = r.mean(0) - o.mean(0); n = n / np.linalg.norm(n); f = np.array([(m, k, (k + 1) % m) for k in range(m)])
            if np.cross(W[0] - W[m], W[1] - W[m]) @ n < 0: f = f[:, ::-1]
            out.append((W, f, np.tile(n, (m + 1, 1)), np.tile(c * 1.04, (m + 1, 1))))
    return join(*out)
def slab(c, a, b, u, v, m=20, k=5):  # a loop: a rounded rectangle, half-sizes a and b along u and v
    q = np.arange(m) / m * 2 * np.pi + .01; x, y = np.cos(q), np.sin(q); s = (np.abs(x) ** k + np.abs(y) ** k) ** (-1 / k); return A(*c) + (x * s * a)[:, None] * A(*u) + (y * s * b)[:, None] * A(*v)
def tube(P, r, cols, m=8):  # one unbroken round moulding along points
    P = A(*P); r = np.broadcast_to(r, len(P)); d = np.gradient(P, axis=0); d /= np.linalg.norm(d, axis=1, keepdims=True); x = np.cross(d[0], A(.05, .1, 1)); q = np.arange(m) / m * 2 * np.pi; R = []
    for p, e, k in zip(P, d, r): x = x - e * (x @ e); x = x / np.linalg.norm(x); y = np.cross(e, x); R.append(p + k * (np.cos(q)[:, None] * x + np.sin(q)[:, None] * y))
    return loft(R, cols if np.ndim(cols) > 1 else [cols] * len(P))
def scallop(n, bulge, R, half, back, hot=False, seg=6):
    """a fan shell: apex at 0, opening down, belly toward +Z. Returns shell and gilded lip"""
    a = np.linspace(-half, half, n * seg + 1); t = np.linspace(.09, 1, 11); G = np.cos(np.linspace(-n, n, len(a)) * np.pi); lobe = np.abs(np.cos(np.linspace(-n, n, len(a)) * np.pi / 2)); P = np.zeros((len(t), len(a), 3)); C = np.zeros_like(P)
    for i, u in enumerate(t):
        r = R * u * (1 + .05 * lobe * u ** 3); side = np.cos(a / half * np.pi / 2) ** .55; P[i] = np.stack([np.sin(a) * r, -np.cos(a) * r, back + bulge * np.sin(u ** .8 * np.pi * .56) * side + .075 * R / 2.4 * u * G * side ** .3], 1)
        c = mix(np.tile(VERD * 1.05, (len(a), 1)), COPPER * 1.1, np.full(len(a), .25 + .75 * u if hot else .15 + .4 * u) + .3 * np.sin(a * 9 + u * 7)); c = mix(c, GOLD * 1.05, (G * .5 + .5) ** 3 * .75); C[i] = c * (.62 + .38 * (G * .5 + .5))[:, None] * (.93 + .09 * np.sin(u * 40))
        if hot: C[i] = mix(C[i], hexa("4A3B38"), np.full(len(a), (u - .86) * 3.2) * (.7 + .3 * np.sin(a * 13)))
    m = len(a); V, C = P.reshape(-1, 3), C.reshape(-1, 3); g = np.arange((len(t) - 1) * m).reshape(-1, m)[:, :-1]; F = np.concatenate([np.stack([g, g + m, g + m + 1], -1), np.stack([g, g + m + 1, g + 1], -1)]).reshape(-1, 3)
    if np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])[:, 2].sum() < 0: F = F[:, ::-1]
    N = trimesh.Trimesh(V, F, process=False).vertex_normals.copy(); inner = (V - N * .07, F[:, ::-1], -N, C * (.55 if hot else .9)); e = P[-1]
    lip = tube(e, .019 * R + .02, GOLD, 6); return join((V, F, N, np.clip(C, 0, 1)), inner, lip)
def flame(c, h, r, lean, seed):
    y = np.linspace(0, 1, 7); w = np.sin(np.pi * np.clip(y * .8 + .2, 0, 1)) ** .8 * r + .015; q = np.arange(7) / 7 * 2 * np.pi
    return loft([A(c[0] + lean * u * u + .12 * np.sin(u * 5 + seed) * u, c[1] + u * h, c[2] + .1 * np.cos(u * 4 + seed) * u) + k * np.stack([np.cos(q + u), 0 * q, np.sin(q + u)], 1) for u, k in zip(y, w)], [A(1, 1, 1)] * 7, False)
def lump(c, r, col, seed):
    b = trimesh.creation.icosphere(subdivisions=1); k = np.random.default_rng(seed).uniform(.75, 1.15, len(b.vertices))[:, None]; V = b.vertices * k * r; T = V[b.faces]; n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); n /= np.linalg.norm(n, axis=1, keepdims=True)
    return T.reshape(-1, 3) + A(*c), np.arange(len(T) * 3).reshape(-1, 3), np.repeat(n, 3, 0), np.tile(col, (len(T) * 3, 1))
def brick(c, size, col, seed, yaw=0.):  # a dressed stone with worn edges
    rng = np.random.default_rng(seed); R = rot(0, yaw, 0); h = A(*size) / 2; z = min(h) * .22; f = lambda k, y: A(*c) + (slab((0, y, 0), h[0] - k, h[2] - k, (1, 0, 0), (0, 0, 1), 16, 9)) @ R.T
    col = col * rng.uniform(.84, 1.1); return loft([f(z, -h[1]), f(0, -h[1] + z), f(0, h[1] - z), f(z, h[1])], [col * .74, col * .96, col, col * 1.08])
def tidy(d): return {k: ((m[0], m[1], m[2], np.clip(m[3], 0, 1)), (0, 0, 0)) for k, m in d.items()}

def hearth():
    rng = np.random.default_rng(4); out, metal, ember, fire = [], [], [], []; n = 0
    for row in range(3):  # stone table with an arched wood store in front
        y = .48 + row * .88; w = 8.2 - row * .16; k = 6 if row % 2 else 5
        for i in range(k):
            x = (i + .5) / k * w - w / 2; n += 1
            if abs(x) < 1.6 and row < 2: continue
            out.append(brick((x, y, 1.72 - row * .05), (w / k - .07, .82, 1.0), STONE * .92, n))
        for sx in (-1, 1):
            for j in range(3): n += 1; out.append(brick((sx * (w / 2 - .5), y, .72 - j * 1.02), (1.0, .82, .96), STONE * .88, n))
    for i in range(7):  # arch stones
        a = np.pi * (i + .5) / 7; R = rot(0, 0, a - np.pi / 2); b = brick((0, 0, 0), (.72, .62, 1.1), STONE * 1.04, 60 + i); out.append((b[0] @ R.T + A(np.cos(a) * 1.55, .55 + np.sin(a) * 1.32, 1.76), b[1], b[2] @ R.T, b[3]))
    out.append(box((0, 1.2, .45), (6.4, 2.3, .3), hexa("2B2521")))
    for x, y, r in ((-.75, .42, .36), (0, .4, .38), (.74, .42, .34), (-.38, .98, .33), (.36, 1.0, .35)):
        z = np.linspace(.62, 1.95, 3); out.append(loft([slab((x, y, q), r, r, (1, 0, 0), (0, 1, 0), 9, 2) for q in z], [hexa("8C735B")] * 3)); out.append(loft([slab((x, y, q), r * .72, r * .72, (1, 0, 0), (0, 1, 0), 9, 2) for q in (1.93, 1.97)], [PALE * .85] * 2))
    out.append(loft([slab((0, y, .1), 4.35 - k, 2.32 - k, (1, 0, 0), (0, 0, 1), 28, 9) for y, k in ((2.88, .1), (2.98, 0), (3.2, 0), (3.3, .1))], [STONE * .8, STONE, STONE * 1.05, STONE * 1.1]))
    for sx in (-1, 1):  # cheeks: two stone sea-snails carry the hood
        for j in range(3): n += 1; out.append(brick((sx * 3.55, 3.75 + j * .86, -.55), (1.15 - j * .08, .82, 2.3 - j * .2), STONE * .94, 90 + n))
        q = np.linspace(0, 11.5, 46); r = .92 * np.exp(-q * .15); P = np.stack([sx * 3.55 + sx * np.cos(q) * r * .9, 4.35 + np.sin(q) * r * .9, np.full(46, .68) + q * .018], 1); out.append(tube(P, .3 * r / .92 + .03, [mix(np.array([STONE * 1.12]), CORAL * .9, np.array([i / 60]))[0] * (.82 if i % 3 == 0 else 1.04) for i in range(46)], 9))
    out.append(box((0, 5.2, -1.86), (6.6, 4.2, .25), hexa("3A2C27")))  # sooty back
    b = scallop(9, 3.35, 6.9, .72, -1.75, True); metal.append((b[0] + A(0, 11.55, 0), *b[1:]))
    metal.append(lathe([(1.02, 10.55), (.98, 10.9), (.78, 11.15), (.76, 12.6)], (0, 0, -1.0), col=COPPER * .9, m=16)); metal += [torus(A(0, y, -1.0), A(1, 0, 0), A(0, 0, -1), r, .11, lambda i: GOLD, 18, 6) for y, r in ((10.6, 1.0), (11.2, .8), (11.95, .78))]
    metal.append(loft([slab((0, y, .15), 2.95 - k, 1.75 - k, (1, 0, 0), (0, 0, 1), 24, 4) for y, k in ((3.25, .25), (3.75, 0), (3.85, .06))], [IRON, IRON * 1.2, GOLD * .8]))  # fire pan
    for i in range(46):
        a, r = i * GR, np.sqrt((i + .5) / 46); p = (np.cos(a) * r * 2.6, 3.8 + .55 * (1 - r) + rng.uniform(0, .12), .15 + np.sin(a) * r * 1.4); (ember if i % 3 else out).append(lump(p, rng.uniform(.28, .46), A(1, 1, 1) if i % 3 else hexa("2A2322"), i))
    for i, (x, z, h) in enumerate(((0, .1, 2.5), (-.85, .2, 1.9), (.9, .05, 2.0), (-1.6, 0, 1.2), (1.65, .2, 1.3), (.35, .8, 1.2), (-.45, .85, 1.35))): fire.append(flame((x, 4.0, z), h, .2 + h * .13, -.25 * x, i * 2.1))
    return tidy({"body": join(*out), "metal": join(*metal), "ember": join(*ember), "flame": join(*fire)})

def anvil():
    rng = np.random.default_rng(9); out, metal = [], []; q = np.arange(44) / 44 * 2 * np.pi
    def ringy(y, r, w): return A(0, y, 0) + (r * (1 + w * np.sin(q * 5 + 1) + w * .3 * np.sin(q * 11)))[:, None] * np.stack([np.cos(q), 0 * q, np.sin(q)], 1)
    out.append(loft([ringy(y, r, w) for y, r, w in ((-.05, 1.75, .14), (.25, 1.45, .08), (.7, 1.3, .035), (1.75, 1.26, .03), (1.95, 1.2, .02))], [WOOD * .7, WOOD * .85, OAK * .95, OAK, OAK * 1.1]))
    for r, c in ((1.08, PALE * .82), (.8, OAK * 1.15), (.55, PALE * .82), (.3, OAK * 1.15)): out.append(loft([ringy(y, r, .02) for y in (1.94, 1.96 + (1.1 - r) * .02)], [c, c]))
    for y in (.72, 1.5): metal.append(torus(A(0, y, 0), A(1, 0, 0), A(0, 0, -1), 1.32, .1, lambda i: IRON * .9, 26, 6))
    t = np.linspace(0, 4 * np.pi, 40); out.append(twine(np.stack([np.cos(t) * 1.36, .95 + t * .028, np.sin(t) * 1.36], 1), .1, 110, 9, 6))
    S = lambda y, a, b, x=0.: slab((x, y, 0), a, b, (1, 0, 0), (0, 0, 1), 24, 7); I = IRON
    metal.append(loft([S(1.97, 1.25, .8), S(2.2, 1.22, .78), S(2.36, .85, .58), S(2.62, .62, .46), S(2.85, .72, .5), S(3.02, 1.28, .62, -.1), S(3.12, 1.42, .66, -.15), S(3.46, 1.42, .66, -.15), S(3.5, 1.38, .62, -.15)], [I * .75, I * .85, I * .85, I * .8, I * .9, I, I * 1.1, I * 1.3, hexa("A9B0B4")]))
    x = np.linspace(0, 1, 9); metal.append(loft([slab((1.2 + u * 1.75, 3.24 + .2 * u, 0), .24 * (1 - u ** 1.7) + .035, .5 * (1 - u ** 1.5) + .035, (0, 1, 0), (0, 0, 1), 16, 2.3) for u in x], [mix(np.array([I * 1.15]), hexa("A9B0B4"), np.array([.2 + u * .5]))[0] for u in x]))
    metal.append(box((-1.2, 3.51, .2), (.24, .02, .24), INK)); b = scallop(5, .12, .52, .75, 0, False, 4); metal.append((b[0] + A(-.1, 3.36, .66), *b[1:]))  # maker's mark on the side
    # hammer resting on the face, and a blade still hot
    R = rot(0, .7, 0); T = lambda m, o: (m[0] @ R.T + A(*o), m[1], m[2] @ R.T, m[3]); out.append(T(rod([(-.1, 0, 0), (1.0, -.02, 0), (2.0, .02, 0)], (.075, .07, .095), OAK * 1.2, 7), (-.95, 3.78, .3)))
    metal.append(T(loft([slab((0, 0, z), a, a, (1, 0, 0), (0, 1, 0), 12, 4) for z, a in ((-.52, .2), (-.42, .26), (-.2, .2), (.2, .2), (.42, .26), (.52, .22))], [hexa("A9B0B4"), I * 1.2, I, I, I * 1.2, hexa("A9B0B4")]), (-.95, 3.78, .3)))
    z = np.linspace(-1.5, 1.15, 9); hot = loft([slab((.55 + .1 * np.sin(k * 2), 3.55, k), .19 * min(1, (1.25 - k) * 1.6) + .01, .045, (1, 0, 0), (0, 1, 0), 8, 2) for k in z], [A(1, 1, 1)] * 9); metal.append(loft([slab((.55 + .1 * np.sin(k * 2), 3.55, k), .1, .07, (1, 0, 0), (0, 1, 0), 8, 2) for k in (-2.4, -1.45)], [I, I * 1.1]))
    return tidy({"body": join(*out), "metal": join(*metal), "ember": hot})

def smithy():
    """bellows, quench tub, bench and tool rack; measured from the middle of the forge floor"""
    rng = np.random.default_rng(6); out, metal = [], []
    # bellows, blowing into the hearth
    c = A(-7.6, 2.5, -3.9)
    for y, dy in ((-.9, 0), (.95, .32)):  # two paddle boards
        q = np.linspace(-1.45, 1.75, 9); w = .95 * np.sqrt(np.clip(1 - ((q + .35) / 2.2) ** 2, .02, 1)); lo = np.r_[np.stack([q, 0 * q, w], 1), np.stack([q, 0 * q, -w], 1)[::-1]]; up = A(0, 1, 0); tilt = rot(0, 0, -dy * .8); out.append(loft([lo @ tilt.T + c + A(0, y + k, 0) for k in (-.08, .08)], [OAK * .85, OAK * 1.1]))
    rings = []
    for i, y in enumerate(np.linspace(-.85, .85, 11)):
        q = np.arange(24) / 24 * 2 * np.pi; r = (.92 if i % 2 else 1.08); k = (y + .85) / 1.7; rings.append(np.stack([c[0] + np.cos(q) * 1.45 * r + .05, c[1] + y - np.cos(q) * .26 * k, c[2] + np.sin(q) * .84 * r], 1))
    out.append(loft(rings, [LEATHER * (.7 if i % 2 else 1.12) for i in range(11)], False)); metal.append(rod([(-5.95, 2.55, -3.9), (-5.3, 2.75, -3.9), (-4.7, 3.3, -3.8)], (.3, .2, .14), COPPER, 7, 8)); metal.append(rod([(-9.0, 3.7, -3.9), (-9.1, 4.9, -3.4), (-8.6, 5.6, -2.4)], (.06, .06, .06), IRON, 8)); out.append(rod([(-8.6, 5.6, -2.4), (-7.7, 5.75, -1.9)], (.13, .13), OAK, 2, 8))
    for x in (-8.6, -6.7):
        for z in (-4.55, -3.25): out.append(box((x, .75, z), (.28, 1.55, .28), WOOD))
        out.append(box((x, 1.45, -3.9), (.3, .22, 1.7), WOOD * 1.1))
    # quench tub
    o = A(4.75, 0, -3.9); k = 16; tone = [rng.uniform(.82, 1.12) for _ in range(k)]
    for i in range(k):
        a, b = i / k * 2 * np.pi + .02, (i + 1) / k * 2 * np.pi - .02; r = [(0, 1.0), (1.1, 1.16), (2.3, 1.06)]
        for (y0, r0), (y1, r1) in zip(r, r[1:]): out.append(quad(*[o + A(np.cos(t) * q, y, np.sin(t) * q) for t, q, y in ((a, r0, y0), (a, r1, y1), (b, r1, y1), (b, r0, y0))], OAK * tone[i])); out.append(quad(*[o + A(np.cos(t) * (q - .12), y, np.sin(t) * (q - .12)) for t, q, y in ((b, r0, y0), (b, r1, y1), (a, r1, y1), (a, r0, y0))], OAK * tone[i] * .6))
        out.append(quad(*[o + A(np.cos(t) * q, 2.3, np.sin(t) * q) for t, q in ((a, 1.06), (a, .94), (b, .94), (b, 1.06))], OAK * tone[i] * 1.15))
    metal += [torus(o + A(0, y, 0), A(1, 0, 0), A(0, 0, -1), r, .07, lambda i: IRON, 24, 6) for y, r in ((.45, 1.1), (1.85, 1.13))]; out.append(loft([slab(o + A(0, y, 0), .98, .98, (1, 0, 0), (0, 0, 1), 20, 2) for y in (1.9, 1.95)], [TIDE_T] * 2)); metal.append(rod([o + A(.1, 1.3, .1), o + A(.75, 3.3, .3)], (.07, .06), IRON * 1.1, 2)); metal.append(rod([o + A(.2, 1.3, .2), o + A(.6, 3.35, .55)], (.07, .06), IRON * 1.1, 2))
    # bench along the side wall
    for i in range(3): out.append(brick((7.08 + i * .54, 3.02, -1.9), (.52, .26, 5.4 + .15 * np.sin(i * 4)), OAK * 1.12, 200 + i))
    for x in (6.95, 8.2):
        for z in (-4.2, .4): out.append(box((x, 1.45, z), (.34, 2.9, .34), WOOD))
    out += [box((7.6, .8, -1.9), (1.5, .16, 4.8), OAK * .8), box((6.95, 2.6, -1.9), (.18, .4, 4.6), WOOD * 1.05)]
    def gear(c, R, teeth, col, tilt=0.):
        M = rot(tilt, .3, 0); m = teeth * 4; q = np.arange(m) / m * 2 * np.pi; r = np.where(np.arange(m) % 4 < 2, R, R * .8); L = lambda y: A(*c) + (np.stack([np.cos(q) * r, 0 * q + y, np.sin(q) * r], 1)) @ M.T
        g = [loft([L(-.07), L(.07)], [col * .8, col])]; g.append(loft([A(*c) + slab((0, y, 0), R * .3, R * .3, (1, 0, 0), (0, 0, 1), 10, 2) @ M.T for y in (.06, .12)], [col * .7, col * 1.1])); return join(*g)
    metal += [gear((7.45, 3.24, -3.6), .62, 10, GOLD), gear((8.0, 3.4, -3.2), .42, 8, VERD * 1.1, .25), gear((7.7, 1.0, -3.4), .7, 11, COPPER)]
    for i, (x, z, h) in enumerate(((8.05, -1.9, .85), (7.75, -1.45, .6), (8.1, -1.2, .7))): out.append(lathe([(.2, 0), (.3, h * .35), (.26, h * .7), (.13, h * .85), (.17, h)], (x, 3.15, z), col=(TIDE_T, RUST, CREAM)[i], m=12))
    for i in range(5): metal.append(loft([slab((7.35 + .26 * (i % 3) - .1 * (i > 2), 3.24 + .2 * (i > 2), .1), (.11 - .02 * k), .55 - .03 * k, (1, 0, 0), (0, 0, 1), 8, 8) + A(0, y, 0) for y, k in ((-.08, 0), (.1, 1))], [GOLD * .85, GOLD * 1.05]))  # ingots
    metal.append(loft([slab((6.75, y, -.6), a, b, (1, 0, 0), (0, 0, 1), 12, 6) for y, a, b in ((2.6, .16, .2), (3.0, .2, .3), (3.5, .24, .42), (3.62, .22, .4))], [IRON * .8, IRON, IRON * 1.1, IRON * 1.4])); metal.append(rod([(6.45, 3.15, -1.1), (6.45, 3.15, -.1)], (.05, .05), IRON * 1.4, 2))
    # tool rack on the back wall
    z = -5.4; out += [box((5.6, 8.6, z), (4.6, .42, .22), OAK), box((5.6, 5.6, z), (4.6, .3, .2), OAK * .85)]
    for i, x in enumerate((3.8, 4.7, 5.6, 6.5, 7.4)):
        metal.append(rod([(x, 8.6, z + .1), (x, 8.62, z + .42), (x, 8.8, z + .46)], (.05, .05, .05), GOLD * .8, 5)); zz = z + .32
        if i in (0, 3):  # hammers, one broad and one crossed
            out.append(rod([(x, 5.7, zz), (x, 8.3, zz)], (.09, .07), OAK * 1.25, 2)); s = 1.25 if i else .95; metal.append(loft([slab((x + u * s, 8.45, zz), k * s, k * s, (0, 1, 0), (0, 0, 1), 10, 4) for u, k in ((-.5, .2), (-.38, .27), (-.12, .2), (.15, .2), (.55, .05 if i == 0 else .24))], [IRON * 1.5, IRON * 1.2, IRON, IRON, IRON * 1.5]))
        elif i in (1, 4):  # tongs
            for s in (1, -1): metal.append(rod([(x + s * .26, 5.8, zz), (x + s * .13, 7.2, zz), (x, 7.9, zz), (x - s * .22, 8.35, zz), (x - s * .04, 8.8, zz)], (.05, .055, .08, .055, .05), IRON * (1.25 if i == 1 else .95), 10))
        else:  # a finished tide-blade, the thing you came for
            Y = np.linspace(5.7, 8.05, 9); metal.append(loft([slab((x + .16 * np.sin((8 - y) * 1.3), y, zz), .24 * min(1, (y - 5.62) * 1.6) + .01, .05, (1, 0, 0), (0, 0, 1), 8, 2) for y in Y], [mix(np.array([hexa("C9D4D4")]), TIDE_T, np.array([(y - 5.7) / 3]))[0] for y in Y])); metal.append(rod([(x - .42, 8.02, zz), (x, 8.12, zz), (x + .42, 8.02, zz)], (.05, .1, .05), GOLD, 7)); out.append(rod([(x, 8.1, zz), (x, 8.75, zz)], (.09, .09), LEATHER, 2)); metal.append(lump((x, 8.86, zz), .15, GOLD, 3))
    return tidy({"body": join(*out), "metal": join(*metal)})

def shellsign():
    """the maker's sign, hung from its top"""
    b = scallop(7, .42, 2.5, .8, -.1, False, 4); f = (b[0] * A(1, 1, -1), b[1][:, ::-1], b[2] * A(1, 1, -1), b[3]); metal = [(m[0] - A(0, .55, 0), *m[1:]) for m in (b, f)]; metal += [torus(A(0, -.3, 0), A(1, 0, 0), A(0, 1, 0), .3, .07, lambda i: IRON, 14, 6), box((0, -.62, 0), (.75, .3, .3), GOLD)]
    return tidy({"metal": join(*metal)})
FORGE = {"hearth": hearth, "anvil": anvil, "smithy": smithy, "shellsign": shellsign}

LANDMARKS = {"temple": temple, "guardian": guardian, "hand": hand}
FINDS = {"driftwood": driftwood, "brass": brass, "saltglass": saltglass, "rope": rope, "shell": shell, "tidestone": tidestone, "wreck": wreck}
ALL = {"skimmer": skimmer, "bellcrab": bellcrab, "lampfin": lampfin, "mudpup": mudpup, "egg": egg, **PLANTS, **FINDS, **LANDMARKS, **ROCKS, **FORGE}

def pack(m):
    v, f, n, c = m; lo, hi = v.min(0), v.max(0); assert len(v) < 65536
    raw = (np.round((v - lo) / np.maximum(hi - lo, 1e-6) * 65535).astype("<u2").tobytes() + np.round(n * 127).astype("i1").tobytes()
           + np.round(c * 255).astype("u1").tobytes() + f.astype("<u2").tobytes())
    return lo, hi, base64.b64encode(raw).decode()

def main():
    out = f"{ROOT}/src/shared/Sculpts"; os.makedirs(out, exist_ok=True); os.makedirs(f"{ROOT}/assets", exist_ok=True)
    for name in sys.argv[1:] or ALL:
        pieces = ALL[name](); scene = trimesh.Scene(); total = 0; t = "--!strict\n-- Made by art/sculpt.py. Do not edit by hand.\nreturn {\n"
        for key, (m, pivot) in pieces.items():
            lo, hi, data = pack(m); total += len(m[1]); n = lambda a: ", ".join(f"{x:.4f}" for x in a)
            t += f'\t{{ name = "{key}", verts = {len(m[0])}, faces = {len(m[1])}, low = {{ {n(lo)} }}, high = {{ {n(hi)} }}, pivot = {{ {n(pivot)} }}, data = "{data}" }},\n'
            tm = trimesh.Trimesh(m[0], m[1], vertex_normals=m[2], vertex_colors=np.c_[m[3], np.ones(len(m[3]))], process=False); scene.add_geometry(tm, node_name=key, geom_name=key)
        t += "}\n"; open(f"{out}/{name}.luau", "w").write(t); scene.export(f"{ROOT}/assets/{name}.glb")
        print(name, total, "triangles", len(t) // 1000, "KB")
main()
