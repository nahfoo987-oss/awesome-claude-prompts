"""Throwaway style test: renders one Ebb Run scene. Usage: python style_test.py out.png [samples] [dusk|bright]"""
import math, random, sys
import bpy, bmesh
from mathutils import Vector, noise

random.seed(11)
MOOD = sys.argv[3] if len(sys.argv) > 3 else "dusk"
BRIGHT = MOOD == "bright"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def rgb(h):
    return tuple(lin(int(h[i:i+2], 16) / 255) for i in (0, 2, 4)) + (1,)

CACHE = {}
def mat(h, rough=0.8, glow=0.0):
    key = (h, rough, glow)
    if key not in CACHE:
        m = bpy.data.materials.new(h); m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = rgb(h)
        b.inputs["Roughness"].default_value = rough
        if glow:
            b.inputs["Emission Color"].default_value = rgb(h)
            b.inputs["Emission Strength"].default_value = glow
        CACHE[key] = m
    return CACHE[key]

def add(bm, m, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.05, scale=(1, 1, 1)):
    me = bpy.data.meshes.new("m"); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new("o", me); me.materials.append(m)
    o.location, o.rotation_euler, o.scale = loc, rot, scale
    scene.collection.objects.link(o)
    if bevel:
        md = o.modifiers.new("b", "BEVEL"); md.width = bevel; md.segments = 2
    return o

def box(size, m, loc, rot=(0, 0, 0), bevel=0.05):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    return add(bm, m, loc, rot, bevel)

def cone(r1, r2, h, m, loc, seg=8, rot=(0, 0, 0), bevel=0.04):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r1, radius2=r2, depth=h)
    return add(bm, m, loc, rot, bevel)

def blob(r, m, loc, scale=(1, 1, 1), sub=2, jag=0.22, bevel=0.0):
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    for v in bm.verts:
        v.co *= 1 + random.uniform(-jag, jag)
    return add(bm, m, loc, (0, 0, random.uniform(0, 6.3)), bevel, scale)

def beam(a, b, r, m, seg=6):
    a, b = Vector(a), Vector(b); d = b - a
    o = cone(r, r * 0.85, d.length, m, (a + b) / 2, seg, bevel=0.02)
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()

def height(x, y):
    """Beach slopes from the village down to the flat, with soft ripples."""
    shore = max(0.0, min(1.0, (-y - 3) / 6))
    n = noise.noise(Vector((x * 0.16, y * 0.22, 0)))
    ripple = 0.035 * math.sin(y * 3.1 + 2.5 * noise.noise(Vector((x * 0.3, y * 0.3, 5))))
    return shore * 1.6 + n * 0.32 + ripple * (1 - shore)

# terrain with vertex-blended wet and dry sand
def terrain():
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=240, y_segments=170, size=1)
    bmesh.ops.scale(bm, vec=(45, 30, 1), verts=bm.verts)
    bmesh.ops.translate(bm, vec=(0, 8, 0), verts=bm.verts)
    for v in bm.verts:
        v.co.z = height(v.co.x, v.co.y)
    o = add(bm, mat("D9C29A"), bevel=0)
    m = bpy.data.materials.new("sand"); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]
    at = nt.nodes.new("ShaderNodeAttribute"); at.attribute_name = "col"
    nt.links.new(at.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(at.outputs["Alpha"], b.inputs["Roughness"])
    me = o.data; me.materials[0] = m
    col = me.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    wet, dry, pool = (Vector(rgb(c)) for c in (("C79E6B", "F6DA9C", "35C4C0") if BRIGHT else ("7E6A55", "DDC08F", "3F9C9A")))
    for i, v in enumerate(me.vertices):
        x, y, z = v.co
        t = max(0.0, min(1.0, (z - 0.05) / 0.7))
        c = wet.lerp(dry, t); rough = 0.4 + 0.55 * t
        if t < 0.1 and noise.noise(Vector((x * 0.16, y * 0.22, 0))) < -0.22:
            c = pool; rough = 0.04
        col.data[i].color = (c[0], c[1], c[2], rough)

terrain()

# the returning tide: a curling wall of water with foam on the crest
def wave(y0, high, colour):
    bm = bmesh.new(); xs, rows = 160, 12; grid = []
    for i in range(xs + 1):
        x = -55 + 110 * i / xs
        h = high * (0.8 + 0.45 * noise.noise(Vector((x * 0.09, y0, 0))))
        col = []
        for j in range(rows + 1):
            t = j / rows
            col.append(bm.verts.new((x, y0 + 3.0 * (1 - t) ** 2 - 1.2 * max(0, t - 0.8) * 4, h * math.sin(t * math.pi / 2) - 0.2)))
        grid.append(col)
    for i in range(xs):
        for j in range(rows):
            bm.faces.new((grid[i][j], grid[i+1][j], grid[i+1][j+1], grid[i][j+1]))
    tops = [c[-1].co.copy() for c in grid]
    add(bm, mat(colour, 0.12), bevel=0)
    for a, b in zip(tops, tops[1:]):
        beam(a, b, .2, mat("EAF7F4", .9, .25))
        for _ in range(2):
            blob(random.uniform(.06, .16), mat("F4FBF8", .9, .2), a.lerp(b, random.random()) + Vector((0, random.uniform(-.5, .1), random.uniform(-.4, .25))), sub=1)

wave(24, 3.0, "17B3C4" if BRIGHT else "2FA39F")
wave(19.5, .7, "5FD8D0" if BRIGHT else "4FBBB0")
box((140, 80, 1), mat("1C86B8" if BRIGHT else "2C5868", 0.15), (0, 67, -0.15), bevel=0)

# dock with rails and rope
for i in range(30):
    y = -10 + i * 0.5
    box((3.0, 0.44, 0.14), mat(random.choice(("8A6A4F", "7A5C45", "96765A")), 0.75), (-6 + random.uniform(-.07, .07), y, 1.85), (0, 0, random.uniform(-.04, .04)))
for y in (-10, -7, -4, -1, 2, 4.5):
    for x in (-7.55, -4.45):
        cone(0.2, 0.17, 3.2, mat("5B4636"), (x, y, 1.2))
        cone(0.23, 0.23, 0.18, mat("C9A66B"), (x, y, 2.55))
for x in (-7.55, -4.45):
    ys = (-10, -7, -4, -1, 2, 4.5)
    for a, b in zip(ys, ys[1:]):
        mid = (x, (a + b) / 2, 2.35)
        beam((x, a, 2.72), mid, 0.04, mat("C9A66B")); beam(mid, (x, b, 2.72), 0.04, mat("C9A66B"))
for x, y in ((-4.45, 4.5), (-7.55, -4)):
    beam((x, y, 2.6), (x, y, 3.9), 0.07, mat("3B3330"))
    box((0.34, 0.34, 0.42), mat("FFC45A", glow=6), (x, y, 4.1))
    cone(0.36, 0.04, 0.28, mat("3B3330"), (x, y, 4.45), seg=4, rot=(0, 0, math.pi / 4))

def house(x, y, w, d, h, roof):
    z = height(x, y) - 0.1
    box((w + .2, d + .2, .5), mat("8E8A83"), (x, y, z + .25), bevel=.1)
    box((w, d, h), mat("F0E4CB"), (x, y, z + .5 + h / 2), bevel=.08)
    top = z + .5 + h
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((.2, .2, h), mat("5B4636"), (x + sx * w / 2, y + sy * d / 2, z + .5 + h / 2))
    for sy in (-1, 1):
        box((w + .1, .14, .18), mat("5B4636"), (x, y + sy * d / 2, top - .1))
        box((w + .1, .14, .14), mat("5B4636"), (x, y + sy * d / 2, z + .5 + h * .55))
    bm = bmesh.new(); rh = h * .75; ov = .45
    p = [bm.verts.new(v) for v in ((-w/2-ov, -d/2-ov, 0), (w/2+ov, -d/2-ov, 0), (w/2+ov, d/2+ov, 0), (-w/2-ov, d/2+ov, 0), (-w/2-ov, 0, rh), (w/2+ov, 0, rh))]
    for f in ((0, 1, 5, 4), (2, 3, 4, 5), (1, 2, 5), (3, 0, 4), (0, 3, 2, 1)):
        bm.faces.new([p[i] for i in f])
    add(bm, mat(roof, .7), (x, y, top), bevel=.08)
    for sy in (-1, 1):
        for k in range(1, 5):
            t = k / 5
            box((w + 2 * ov + .06, .09, .09), mat("8F4230"), (x, y + sy * (d/2 + ov) * (1 - t), top + rh * t + .03))
    box((.45, .45, 1.1), mat("8E8A83"), (x + w * .28, y + .3, top + rh * .75))
    f = y + d / 2 + .05
    box((.85, .1, 1.5), mat("2F6F73"), (x - w * .22, f, z + 1.25))
    for wx, wz in ((w * .22, 1.4), (w * .22, h * .9), (-w * .22, h * .9 + .35)):
        box((.8, .08, .75), mat("5B4636"), (x + wx, f, z + wz))
        box((.62, .06, .57), mat("FFD277", .2, 1.6), (x + wx, f + .05, z + wz))
        box((.06, .04, .57), mat("5B4636"), (x + wx, f + .1, z + wz))
        box((.95, .24, .1), mat("8A6A4F"), (x + wx, f + .08, z + wz - .46))

house(-13.5, -8.5, 4.6, 3.6, 3.0, "B8583C")
house(-19, -2.5, 3.6, 3.2, 2.6, "3E6E7A")
house(11.5, -10, 3.8, 3.2, 2.7, "B8583C")

def barrel(x, y, z=None):
    z = height(x, y) if z is None else z
    cone(.34, .44, .45, mat("8A5E3C"), (x, y, z + .22), 10); cone(.44, .34, .45, mat("8A5E3C"), (x, y, z + .67), 10)
    for dz, r in ((.12, .39), (.45, .46), (.78, .39)):
        cone(r, r, .07, mat("3B3330", .4), (x, y, z + dz), 10)

def crate(x, y, s=.85):
    z = height(x, y) + s / 2; a = random.uniform(0, 1.5)
    box((s, s, s), mat("B98F5C"), (x, y, z), (0, 0, a))
    for dz in (-s/2 + .05, s/2 - .05):
        box((s * 1.06, s * 1.06, .11), mat("6E5A4B"), (x, y, z + dz), (0, 0, a))

for p in ((-10.6, -6.4), (-10, -7.1), (9, -8), (-16, -5.8)): barrel(*p)
barrel(-5, -6.4, 1.92)
for p in ((8.2, -7), (-9.2, -5.8), (1.8, .4), (2.7, -.5), (-.8, 4.2)): crate(*p)

# broken ship: curved ribs, keel, leaning mast, torn sail
kx, ky = 7.5, 7.5
beam((kx, ky - 5, .25), (kx, ky + 5, .35), .32, mat("4A372B"))
beam((kx, ky + 5, .35), (kx, ky + 6.6, 2.8), .26, mat("4A372B"))
for i in range(7):
    y = ky - 4 + i * 1.35; s = 1 - abs(i - 3) * .09
    for side in (-1, 1):
        pts = [(kx, y, .2), (kx + side * 1.5 * s, y, .55), (kx + side * 2.2 * s, y, 1.55), (kx + side * 2.15 * s, y, 2.6 * s + random.uniform(-.5, .4))]
        for a, b in zip(pts, pts[1:]):
            beam(a, b, .15, mat("5E4636"))
    if i < 5:
        for side in (-1, 1):
            box((.12, 1.4, .34), mat("6E5240"), (kx + side * 2.05 * s, y + .6, 1.05), (0, side * .45, 0))
beam((kx, ky, .3), (kx - 2.2, ky + .8, 7.2), .22, mat("5E4636"))
beam((kx - 3.6, ky + .5, 5.4), (kx - .2, ky + 1.0, 6.3), .1, mat("5E4636"))
bm = bmesh.new()
sv = [bm.verts.new(v) for v in ((-3.4, .5, 5.3), (-.4, 1.0, 6.1), (-.3, 1.5, 3.9), (-1.3, 1.3, 4.3), (-1.8, 1.4, 3.2), (-2.7, .9, 4.0))]
bm.faces.new(sv)
add(bm, mat("E4D6B8", .9), (kx, ky, 0), bevel=0)

# rocks, weed, shells, coral
for _ in range(46):
    x, y = random.uniform(-24, 24), random.uniform(-2, 20)
    if -8.6 < x < -3.4 or (4.5 < x < 10.5 and 2 < y < 14) or (-1.5 < x < 3.5 and -3 < y < 1):
        continue
    r = random.uniform(.2, .75)
    c = random.choice(("55636A", "6C767A", "465259"))
    blob(r, mat(c, .55), (x, y, height(x, y) + r * .2), (1, 1, .6), sub=1, jag=.3, bevel=.04)
    if r > .45:
        blob(r * .65, mat("6F8A4E"), (x, y, height(x, y) + r * .55), (1, 1, .3), sub=1)
def tuft(x, y, colour, tall, n=9):
    z = height(x, y)
    for _ in range(n):
        a = random.uniform(0, math.tau); l = random.uniform(.2, .55)
        beam((x + math.cos(a) * .08, y + math.sin(a) * .08, z), (x + math.cos(a) * l, y + math.sin(a) * l, z + random.uniform(.5, 1) * tall), .045, mat(colour), 4)
for _ in range(90):
    x = random.uniform(-24, 22); y = random.uniform(-11, -5)
    if not (-8.6 < x < -3.4): tuft(x, y, random.choice(("7E9B4F", "A0AE5A", "5F8148")), .9)
for _ in range(45):
    x, y = random.uniform(-20, 20), random.uniform(0, 19)
    if not -8.6 < x < -3.4: tuft(x, y, random.choice(("3F6B4F", "B8583C", "D9826A")), .55, 6)
for _ in range(120):
    x, y = random.uniform(-16, 16), random.uniform(-5, 12)
    blob(random.uniform(.05, .13), mat(random.choice(("F3E7D3", "E7A98F", "BFD8D2")), .4), (x, y, height(x, y) + .03), (1, 1.3, .45), sub=1)

# the egg in its nest, the hero object
ex, ey = 1.0, -1.8; ez = height(ex, ey)
for k in range(16):
    a = k / 16 * math.tau
    beam((ex + math.cos(a) * 1.0, ey + math.sin(a) * 1.0, ez + .1), (ex + math.cos(a + 1.1) * 1.0, ey + math.sin(a + 1.1) * 1.0, ez + .3), .09, mat("6E5240"))
blob(.62, mat("F2A52A", .25, .55), (ex, ey, ez + .9), (1, 1, 1.38), sub=3, jag=0)
for a, h_ in ((.4, .9), (2.0, 1.2), (3.5, .7), (5.0, 1.0)):
    blob(.14, mat("FFE9A8", .2, 1.0), (ex + math.cos(a) * .66, ey + math.sin(a) * .66, ez + h_), sub=2, jag=0)

# a player and a helper creature, for scale
px, py = -.6, -3.2; pz = height(px, py)
for s in (-.18, .18):
    box((.28, .3, .7), mat("34495A"), (px + s, py, pz + .35))
box((.78, .46, .8), mat("2F8C86"), (px, py, pz + 1.1), bevel=.12)
for s in (-.52, .52):
    box((.22, .28, .75), mat("E8B48C"), (px + s, py, pz + 1.1), bevel=.08)
box((.6, .55, .55), mat("E8B48C"), (px, py, pz + 1.8), bevel=.16)
cone(.62, .5, .1, mat("C9A66B"), (px, py, pz + 2.08), 12); cone(.36, .2, .32, mat("C9A66B"), (px, py, pz + 2.25), 12)
box((.6, .3, .65), mat("8A5E3C"), (px, py - .36, pz + 1.15), bevel=.12)
cx, cy = 2.6, -3.0; cz = height(cx, cy)
blob(.42, mat("5FC7C0", .4), (cx, cy, cz + .55), (1, 1, .9), sub=3, jag=0)
for s in (-.16, .16):
    blob(.09, mat("FFFFFF", .3), (cx + s - .12, cy - .34, cz + .7), sub=2, jag=0)
    blob(.045, mat("12202A", .2), (cx + s - .13, cy - .42, cz + .7), sub=2, jag=0)
    cone(.12, .0, .42, mat("F2846B"), (cx + s * 1.6, cy, cz + .98), 6, rot=(0, s * 2.2, 0))

# headlands with a lighthouse
def mound(x, y, r, h):
    for k in range(5):
        t = k / 5
        blob(r * (1 - t * .55), mat("7C7468" if k < 3 else "6F8A4E", .9), (x + random.uniform(-1, 1), y + random.uniform(-1, 1), h * t), (1, 1, .5), sub=2, jag=.28, bevel=.1)
mound(-30, 25, 10, 7); mound(33, 31, 11, 8)
for i, c in enumerate(("F0E4CB", "B8583C", "F0E4CB", "B8583C", "F0E4CB")):
    cone(1.5 - i * .14, 1.36 - i * .14, 1.6, mat(c), (-29, 24, 7.0 + i * 1.6), 12)
box((1.3, 1.3, 1.1), mat("FFD277", glow=5), (-29, 24, 14.8))
cone(1.2, .05, 1.0, mat("3B3330"), (-29, 24, 15.9), 12)

# gulls and clouds
for _ in range(7):
    p = Vector((random.uniform(-10, 18), random.uniform(10, 30), random.uniform(7, 11)))
    for s in (-1, 1):
        beam(p, p + Vector((s * .55, 0, .22)), .05, mat("F4FBF8"), 4)
for cx_, cz_ in ((-34, 17), (-6, 23), (22, 16), (44, 22)):
    for _ in range(9):
        blob(random.uniform(1.6, 3.4), mat("FFEBDD", 1.0, .35), (cx_ + random.uniform(-6, 6), 95 + random.uniform(-3, 3), cz_ + random.uniform(-1, 1.2)), (1.3, 1, .6), sub=2, jag=.08)


# depth: pines on the headlands, hazy far coast, visible sun
def pine(x, y, z, h):
    cone(h * .07, h * .05, h * .3, mat("5B4636"), (x, y, z + h * .15), 6)
    green = random.choice(("3E8A4C", "57A04A", "2F7350") if BRIGHT else ("31463A", "3D5540", "8A4A2E"))
    for k in range(3):
        cone(h * (.3 - k * .06), 0.0, h * .38, mat(green), (x, y, z + h * (.38 + k * .22)), 7)
for mx, my, mr, mh, n in ((-30, 25, 9, 5.5, 26), (33, 31, 10, 6.5, 40)):
    for _ in range(n):
        a = random.uniform(0, math.tau); r = random.uniform(.15, .8) * mr
        if mx < 0 and math.hypot(math.cos(a) * r - 1, math.sin(a) * r + 1) < 3.2:
            continue
        pine(mx + math.cos(a) * r, my + math.sin(a) * r, mh * (1 - r / mr) + 1.2, random.uniform(2.2, 4.0))
for y_, colour, lift in ((105, "5C8FA0" if BRIGHT else "7E6673", .25), (130, "8DB8C8" if BRIGHT else "A98889", .45)):
    for _ in range(16):
        x = random.uniform(-110, 110)
        if -12 < x < 34:
            continue
        blob(random.uniform(7, 14), mat(colour, 1.0, lift), (x, y_ + random.uniform(-4, 4), -1), (1.5, 1, random.uniform(.35, .6)), sub=2, jag=.18)
if not BRIGHT:
    blob(5.0, mat("FFE2A8", 1.0, 5), (14, 150, 9.5), sub=4, jag=0)

# warm low sun, gradient sky, low camera near player height
sun = bpy.data.lights.new("sun", "SUN"); sun.energy = 4.2; sun.color = (1.0, 0.72, 0.46); sun.angle = 0.05
so = bpy.data.objects.new("sun", sun); so.rotation_euler = (math.radians(64), 0, math.radians(-55)); scene.collection.objects.link(so)
w = bpy.data.worlds.new("sky"); scene.world = w; w.use_nodes = True
nt = w.node_tree; bg = nt.nodes["Background"]
tc = nt.nodes.new("ShaderNodeTexCoord"); sep = nt.nodes.new("ShaderNodeSeparateXYZ")
ramp = nt.nodes.new("ShaderNodeValToRGB")
nt.links.new(tc.outputs["Generated"], sep.inputs[0]); nt.links.new(sep.outputs["Z"], ramp.inputs[0])
els = ramp.color_ramp.elements
els[0].position, els[0].color = 0.0, rgb("D4F0FA" if BRIGHT else "FFBE86"); els[1].position, els[1].color = 0.38, rgb("2F8FE0" if BRIGHT else "55618C")
els.new(0.11).color = rgb("8FD3F5" if BRIGHT else "E5A8A0")
nt.links.new(ramp.outputs[0], bg.inputs["Color"]); bg.inputs["Strength"].default_value = 0.85
cam = bpy.data.cameras.new("cam"); cam.lens = 30
cam.dof.use_dof = True; cam.dof.aperture_fstop = 1.2; cam.dof.focus_distance = 14.5
co = bpy.data.objects.new("cam", cam); scene.collection.objects.link(co); scene.camera = co
if BRIGHT:
    sun.color = (1.0, 0.93, 0.82); sun.energy = 4.6; so.rotation_euler = (math.radians(42), 0, math.radians(-35))
co.location = Vector((5.0, -15.5, 6.0))
co.rotation_euler = (Vector((-0.8, 3.0, 2.5)) - co.location).to_track_quat("-Z", "Y").to_euler()

scene.render.engine = "CYCLES"; scene.cycles.samples = int(sys.argv[2]) if len(sys.argv) > 2 else 96
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 1600, 900
scene.view_settings.view_transform = "AgX"; scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = 0.55
scene.render.filepath = sys.argv[1]
bpy.ops.render.render(write_still=True)
