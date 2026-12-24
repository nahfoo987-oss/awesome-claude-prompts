"""Sculpts the four tidal creatures, the egg, the boats and the plants from smooth shapes, paints them, and writes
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
ALL = {"skimmer": skimmer, "bellcrab": bellcrab, "lampfin": lampfin, "mudpup": mudpup, "egg": egg, **PLANTS}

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
