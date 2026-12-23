"""Three Saltmere art directions, same camera and layout.
Usage: python directions.py out.png harbour|drowned|stilts [samples]"""
import math, random, sys
import bpy, bmesh
from mathutils import Vector, noise

OUT, KIND = sys.argv[1], sys.argv[2]
SAMPLES = int(sys.argv[3]) if len(sys.argv) > 3 else 96
random.seed(5)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def rgb(h):
    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(lin(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4)) + (1,)


CACHE = {}


def mat(h, rough=0.8, glow=0.0):
    key = (h, rough, glow)
    if key not in CACHE:
        m = bpy.data.materials.new(h)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = rgb(h)
        b.inputs["Roughness"].default_value = rough
        if glow:
            b.inputs["Emission Color"].default_value = rgb(h)
            b.inputs["Emission Strength"].default_value = glow
        CACHE[key] = m
    return CACHE[key]


def add(bm, m, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.05, scale=(1, 1, 1)):
    me = bpy.data.meshes.new("m")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("o", me)
    me.materials.append(m)
    o.location, o.rotation_euler, o.scale = loc, rot, scale
    scene.collection.objects.link(o)
    if bevel:
        md = o.modifiers.new("b", "BEVEL")
        md.width, md.segments = bevel, 2
    return o


def box(size, m, loc, rot=(0, 0, 0), bevel=0.06):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    return add(bm, m, loc, rot, bevel)


def cone(r1, r2, h, m, loc, seg=12, rot=(0, 0, 0), bevel=0.04, scale=(1, 1, 1)):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r1, radius2=r2, depth=h)
    return add(bm, m, loc, rot, bevel, scale)


def blob(r, m, loc, scale=(1, 1, 1), sub=2, jag=0.2):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    for v in bm.verts:
        v.co *= 1 + random.uniform(-jag, jag)
    return add(bm, m, loc, (0, 0, random.uniform(0, 6.3)), 0, scale)


def beam(a, b, r, m, seg=6):
    a, b = Vector(a), Vector(b)
    d = b - a
    o = cone(r, r * 0.85, d.length, m, (a + b) / 2, seg, bevel=0.02)
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()


def prism(w, d, h, m, loc, lean=0.0):
    """Gable roof; lean shifts the ridge for a crooked silhouette."""
    bm = bmesh.new()
    p = [bm.verts.new(v) for v in (
        (-w / 2, -d / 2, 0), (w / 2, -d / 2, 0), (w / 2, d / 2, 0), (-w / 2, d / 2, 0),
        (lean, -d / 2, h), (lean, d / 2, h))]
    for f in ((0, 1, 4), (1, 2, 5, 4), (2, 3, 5), (3, 0, 4, 5), (0, 3, 2, 1)):
        bm.faces.new([p[i] for i in f])
    add(bm, m, loc, bevel=0.08)


def arch(x, y, z, w, h, t, depth, m, steps=10):
    r = w / 2
    for s in (-1, 1):
        box((t, depth, h), m, (x + s * r, y, z + h / 2))
    for i in range(steps):
        a = math.pi * (i + 0.5) / steps
        box((math.pi * r / steps * 1.15, depth, t), m,
            (x + math.cos(a) * r, y, z + h + math.sin(a) * r), (0, math.pi / 2 - a, 0), 0.03)


def window(x, y, z, frame, lit, w=0.7, h=0.95):
    box((w + 0.18, 0.12, h + 0.18), mat(frame), (x, y, z))
    box((w, 0.08, h), mat(lit, 0.2, 1.8), (x, y - 0.05, z))
    box((0.07, 0.04, h), mat(frame), (x, y - 0.11, z))


def bell(x, y, z, s, colour="C9973F"):
    m = mat(colour, 0.25)
    cone(1.0 * s, 0.62 * s, 1.1 * s, m, (x, y, z), 20)
    blob(0.62 * s, m, (x, y, z + 0.55 * s), (1, 1, 0.8), 3, 0)
    cone(1.14 * s, 1.0 * s, 0.22 * s, m, (x, y, z - 0.62 * s), 20)
    blob(0.2 * s, mat("5A4526", 0.4), (x, y, z - 0.85 * s), sub=2, jag=0)


PAL = {
    "harbour": dict(dry="E7C78F", wet="B08A62", pool="2FA9AE", sea="14789C", wave="1FA7B4",
                    sky=("FFE3BC", "BFE3EE", "4A93D6"), sun=("FFDDAC", 4.6, 48, -40), expo=0.25),
    "drowned": dict(dry="7D7466", wet="3E4446", pool="1E6E72", sea="173F4C", wave="1D6B6C",
                    sky=("E89B6C", "5C6E86", "1C2A48"), sun=("FFB07A", 4.2, 66, -38), expo=1.0),
    "stilts": dict(dry="CDBB9C", wet="8F8273", pool="6FA9A6", sea="6D97A0", wave="7DB3B2",
                   sky=("F6E7D6", "D6E3E2", "93B4C4"), sun=("FFE9CF", 3.4, 62, -45), expo=0.3),
}[KIND]


def height(x, y):
    n = noise.noise(Vector((x * 0.17, y * 0.22, 2)))
    ripple = 0.04 * math.sin(y * 3 + 3 * noise.noise(Vector((x * 0.3, y * 0.3, 5))))
    return n * 0.35 + ripple


def terrain():
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=260, y_segments=200, size=1)
    bmesh.ops.scale(bm, vec=(55, 40, 1), verts=bm.verts)
    bmesh.ops.translate(bm, vec=(0, 16, 0), verts=bm.verts)
    for v in bm.verts:
        v.co.z = height(v.co.x, v.co.y)
    o = add(bm, mat("000000"), bevel=0)
    m = bpy.data.materials.new("ground")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    at = nt.nodes.new("ShaderNodeAttribute")
    at.attribute_name = "col"
    nt.links.new(at.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(at.outputs["Alpha"], b.inputs["Roughness"])
    me = o.data
    me.materials[0] = m
    col = me.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    wet, dry, pool = (Vector(rgb(PAL[k])) for k in ("wet", "dry", "pool"))
    for i, v in enumerate(me.vertices):
        x, y, z = v.co
        t = max(0.0, min(1.0, (z + 0.05) / 0.3))
        c, rough = wet.lerp(dry, t), 0.35 + 0.55 * t
        if noise.noise(Vector((x * 0.17, y * 0.22, 2))) < -0.2:
            c, rough = pool, 0.05
        col.data[i].color = (c[0], c[1], c[2], rough)


terrain()


def quay(stone, cap, mark):
    """Raised town edge with the painted high-water line: the tidemark."""
    for i in range(-22, 9):
        x = i * 1.0
        for k in range(5):
            box((0.98, 0.8, 0.58), mat(random.choice(stone)),
                (x + (0.5 if k % 2 else 0), 13 + random.uniform(-0.06, 0.06), 0.25 + k * 0.6))
    box((31, 9, 0.35), mat(cap), (-7, 17, 3.1))
    box((31, 8.4, 3.0), mat(stone[0]), (-7, 17.6, 1.45))
    box((30.6, 0.08, 0.22), mat(mark, 0.5, 0.5), (-7, 12.55, 2.25))
    for _ in range(90):
        x = random.uniform(-22, 8)
        blob(random.uniform(0.1, 0.32), mat(random.choice(("4F7F52", "6F8A4E", "35655A"))),
             (x, 12.6, random.uniform(0.1, 1.3)), (1, 0.4, 1.3), 1)


def stairs(x, m):
    for k in range(10):
        box((2.6, 0.45, 0.32), m, (x, 8.6 + k * 0.45, 0.16 + k * 0.31))


Z = 3.25  # town floor


def harbour():
    quay(("CDB896", "BFA783", "D8C6A6"), "D9C29A", "1F6E78")
    stairs(-3, mat("D8C6A6"))

    def house(x, y, w, h, dome):
        box((w, 3.2, h), mat("F4ECDC"), (x, y, Z + h / 2), bevel=0.2)
        if dome:
            blob(w * 0.42, mat(dome, 0.5), (x, y, Z + h), (1, 0.9, 0.8), 3, 0)
            cone(0.1, 0.0, 0.7, mat("C9973F", 0.3), (x, y, Z + h + w * 0.34 + 0.2))
        else:
            cone(1.6, 1.6, w + 0.2, mat("B8583C"), (x, y, Z + h), 16, (0, math.pi / 2, 0), scale=(0.75, 1, 1))
        f = y - 1.65
        arch(x - w * 0.2, f, Z, 1.0, 1.1, 0.2, 0.2, mat("B8583C"))
        box((0.9, 0.1, 1.5), mat("1F6E78"), (x - w * 0.2, f + 0.02, Z + 0.75))
        for wx, wz in ((w * 0.24, 1.3), (-w * 0.2, h - 0.6), (w * 0.24, h - 0.6)):
            window(x + wx, f, Z + wz, "1F6E78", "FFD58A")

    house(-16.5, 16.5, 4.4, 3.4, None)
    house(-10.8, 17.5, 4.0, 4.6, "2E7F95")
    house(4.6, 16.5, 4.2, 3.0, None)
    # bell tower
    tx, ty = -4.6, 17.5
    box((3.2, 3.2, 7), mat("F4ECDC"), (tx, ty, Z + 3.5), bevel=0.2)
    box((3.7, 3.7, 0.35), mat("B8583C"), (tx, ty, Z + 7.1))
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((0.45, 0.45, 2.6), mat("F4ECDC"), (tx + sx * 1.35, ty + sy * 1.35, Z + 8.5))
    bell(tx, ty, Z + 8.5, 0.85)
    box((3.6, 3.6, 0.4), mat("F4ECDC"), (tx, ty, Z + 9.9))
    blob(1.7, mat("2E7F95", 0.4), (tx, ty, Z + 10.9), (1, 1, 0.7), 3, 0)
    cone(0.14, 0.0, 1.4, mat("C9973F", 0.3), (tx, ty, Z + 12.6))
    window(tx, ty - 1.65, Z + 4.6, "1F6E78", "FFD58A", 0.8, 1.3)
    # forge: open terracotta arches with a glowing hearth
    for k in (-1.5, 0, 1.5):
        arch(0.2 + k, 14.6, Z, 1.4, 1.5, 0.22, 2.2, mat("B8583C"))
    box((5, 2.6, 0.3), mat("B8583C"), (0.2, 14.8, Z + 2.5))
    box((1.4, 0.5, 1.0), mat("FF7A2A", 0.3, 6), (0.2, 15.6, Z + 0.6))
    box((0.8, 0.8, 3.4), mat("CDB896"), (1.4, 15.8, Z + 3.4))
    for _ in range(26):  # bougainvillea
        x = random.choice((-16.5, -10.8, 4.6)) + random.uniform(-2, 2)
        blob(random.uniform(0.2, 0.55), mat(random.choice(("C8447E", "E06A97", "6F8A4E"))),
             (x, 14.75, Z + random.uniform(2.2, 3.4)), (1, 0.5, 0.8), 1)


def drowned():
    stone = ("56605F", "4A5355", "646B66")
    quay(stone, "6A6F69", "57E0C8")
    stairs(-3, mat("646B66"))

    def house(x, y, w, h):
        box((w, 3.2, h), mat("6B6F68"), (x, y, Z + h / 2), bevel=0.1)
        cone(w * 0.78, 0.0, h * 0.95, mat("3F8575", 0.45), (x, y, Z + h + h * 0.47), 8)
        for s in (-1, 1):
            box((0.45, 0.5, h + 0.5), mat("4A5355"), (x + s * w / 2, y - 1.5, Z + h / 2))
        for wx, wz in ((-w * 0.22, 1.1), (w * 0.22, 1.1), (0, h - 0.6)):
            arch(x + wx, y - 1.68, Z + wz - 0.35, 0.7, 0.55, 0.14, 0.14, mat("8A8D82"), 7)
            window(x + wx, y - 1.62, Z + wz, "22282B", "FFB154", 0.5, 0.75)

    house(-16.5, 16.5, 4.2, 3.2)
    house(-10.8, 17.5, 3.8, 4.4)
    house(4.6, 16.5, 4.0, 3.0)
    # the great bell, hung in a broken stone ring far taller than the town
    tx, ty, cz, R = -4.0, 19, Z + 7.4, 5.6
    for i in range(34):
        a = -0.35 + i / 34 * (math.pi * 2 - 0.55)
        if 1.95 < a < 2.3:
            continue
        box((1.15, 1.7, 1.25), mat(random.choice(stone)),
            (tx + math.cos(a) * R, ty, cz + math.sin(a) * R), (0, -a, 0), 0.14)
        if i % 4 == 0:
            box((0.14, 0.1, 0.8), mat("57E0C8", 0.3, 4),
                (tx + math.cos(a) * R, ty - 0.9, cz + math.sin(a) * R), (0, math.pi / 2 - a, 0))
    beam((tx, ty, cz + R - 0.4), (tx, ty, cz + 2.2), 0.14, mat("2D2A26"))
    bell(tx, ty, cz + 0.4, 2.1, "9A7A38")
    # forge: a brass furnace under a half-shell
    cone(1.9, 1.3, 2.0, mat("4A5355"), (0.4, 15, Z + 1.0), 10)
    blob(1.5, mat("9A7A38", 0.3), (0.4, 15, Z + 2.1), (1, 1, 0.75), 2, 0.04)
    box((1.3, 0.3, 0.8), mat("FF6A1E", 0.3, 9), (0.4, 13.45, Z + 0.9))
    cone(0.35, 0.3, 2.6, mat("7A5F30", 0.35), (1.2, 15.4, Z + 3.6))
    # drowned colossus: a great stone head in the seabed
    hx, hy = -13, 4.5
    blob(2.5, mat("5E6A66", 0.7), (hx, hy, 0.9), (1, 0.95, 1.15), 2, 0.04)
    box((0.55, 0.8, 1.5), mat("6E7A74"), (hx + 0.3, hy - 2.35, 1.2), (0.12, 0, 0))
    for s in (-1, 1):
        box((0.95, 0.5, 0.3), mat("394644"), (hx + 0.3 + s * 0.95, hy - 2.2, 2.0), (0, s * 0.12, 0))
        box((0.5, 0.2, 0.12), mat("57E0C8", 0.3, 3), (hx + 0.3 + s * 0.95, hy - 2.48, 1.8))
    for k in range(9):
        a = k / 9 * math.tau
        box((0.6, 0.6, 1.1), mat("9A7A38", 0.35), (hx + math.cos(a) * 1.9, hy + math.sin(a) * 1.8, 3.4), (0, 0, a))
    for x, h in ((15.0, 4.2), (17.5, 2.6), (20.0, 5.0)):
        cone(0.62, 0.55, h, mat("646B66"), (x, 8, h / 2), 10)
        box((1.6, 1.6, 0.4), mat("56605F"), (x, 8, h + 0.1), (random.uniform(-.1, .1), 0, 0.3))


def stilts():
    # no stone wall: the town stands on tall timber legs
    for x in range(-21, 9, 3):
        for y in (13, 17, 20):
            cone(0.3, 0.24, 3.6, mat("6E5A4B"), (x + random.uniform(-.2, .2), y, 1.6), 8)
            cone(0.34, 0.34, 0.22, mat("D9D2C4"), (x, y, 2.25), 8)  # tidemark band
            blob(0.38, mat("5C7F5A"), (x, y, 0.35), (1, 1, 1.5), 1)
        beam((x, 13, 0.6), (x + 3, 13, 2.9), 0.09, mat("6E5A4B"))
    for i in range(62):
        box((0.48, 9.2, 0.22), mat(random.choice(("9A7C62", "8A6E57", "A98B6E"))), (-22 + i * 0.5, 16.5, 3.22))
    stairs(-3, mat("8A6E57"))

    def house(x, y, w, h, roof, lean):
        box((w, 3.0, h), mat("B79A78"), (x, y, Z + h / 2))
        for i in range(int(w / 0.5) + 1):
            box((0.05, 0.05, h), mat("7A6250"), (x - w / 2 + i * 0.5, y - 1.52, Z + h / 2), bevel=0)
        prism(w + 0.9, 3.8, h * 1.15, mat(roof), (x, y, Z + h), lean)
        arch(x - w * 0.2, y - 1.58, Z, 0.9, 1.1, 0.18, 0.16, mat("4E3F35"), 7)
        box((0.8, 0.1, 1.4), mat("2F6F73"), (x - w * 0.2, y - 1.54, Z + 0.7))
        window(x + w * 0.24, y - 1.56, Z + 1.3, "4E3F35", "FFCE85")

    house(-16.8, 16.8, 3.8, 2.8, "B8583C", 1.1)
    house(-11.2, 17.6, 3.4, 3.8, "3E6E7A", -0.9)
    house(4.6, 16.6, 3.6, 2.6, "C9973F", 0.9)
    # bell tower made from a wrecked ship's mast and ribs
    tx, ty = -5.0, 17.5
    for s in (-1, 1):
        beam((tx + s * 2.2, ty, Z), (tx + s * 0.7, ty, Z + 8.4), 0.28, mat("5B4636"), 8)
        beam((tx + s * 2.2, ty, Z + 2.6), (tx - s * 1.4, ty, Z + 5.4), 0.12, mat("5B4636"))
    beam((tx, ty + 0.4, Z), (tx, ty + 0.4, Z + 12.5), 0.24, mat("5B4636"), 8)
    beam((tx - 2.6, ty, Z + 8.4), (tx + 2.6, ty, Z + 8.4), 0.22, mat("5B4636"), 8)
    bell(tx, ty, Z + 6.9, 0.95)
    prism(3.6, 2.2, 1.3, mat("B8583C"), (tx, ty, Z + 8.6))

    def sail(pts, colour):
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in pts]
        bm.faces.new(vs)
        add(bm, mat(colour, 0.95), bevel=0)

    sail([(tx + 0.2, ty + 0.4, Z + 12.2), (tx + 4.6, ty, Z + 8.9), (tx + 0.2, ty + 0.4, Z + 9.4)], "E4D6B8")
    sail([(-14.6, 14.0, Z + 3.9), (-8.9, 14.0, Z + 4.4), (-9.4, 12.4, Z + 2.5), (-14.0, 12.4, Z + 2.2)], "C9684A")
    sail([(2.4, 14.6, Z + 3.3), (7.2, 14.6, Z + 3.6), (6.6, 12.4, Z + 2.1), (3.0, 12.4, Z + 2.0)], "3E8C8A")
    # forge: kiln of stacked clay jars under a canvas roof
    blob(1.3, mat("B8683F", 0.8), (0.3, 15.4, Z + 0.9), (1, 1, 0.9), 2, 0.03)
    box((0.9, 0.3, 0.7), mat("FF7A2A", 0.3, 7), (0.3, 14.2, Z + 0.7))
    cone(0.4, 0.3, 2.4, mat("8F5236"), (0.3, 15.8, Z + 2.8))
    for x in (-1.9, 2.3):
        beam((x, 14, Z), (x, 14, Z + 3.2), 0.12, mat("5B4636"))
    sail([(-2.2, 16.6, Z + 4.2), (2.6, 16.6, Z + 4.2), (2.3, 14, Z + 3.2), (-1.9, 14, Z + 3.2)], "D8C49A")
    for _ in range(14):
        x, y = random.uniform(-20, 7), random.uniform(12.6, 13.6)
        blob(random.uniform(0.25, 0.42), mat(random.choice(("B8683F", "2F6F73", "D9C29A")), 0.35),
             (x, y, Z + 0.4), (1, 1, 1.25), 3, 0)


{"harbour": harbour, "drowned": drowned, "stilts": stilts}[KIND]()

# shared: open sea to the right with the tide coming back
box((36, 60, 1), mat(PAL["sea"], 0.12), (31, 52, -0.25), bevel=0)
box((160, 80, 1), mat(PAL["sea"], 0.12), (0, 74, -0.3), bevel=0)


def wave(y0, x0, x1, high):
    bm = bmesh.new()
    xs, rows, grid = 90, 10, []
    for i in range(xs + 1):
        x = x0 + (x1 - x0) * i / xs
        h = high * (0.8 + 0.5 * noise.noise(Vector((x * 0.12, y0, 0)))) * min(1, i / 14 + 0.05)
        grid.append([bm.verts.new((x, y0 + 2.6 * (1 - j / rows) ** 2, h * math.sin(j / rows * math.pi / 2) - 0.2))
                     for j in range(rows + 1)])
    for i in range(xs):
        for j in range(rows):
            bm.faces.new((grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]))
    tops = [c[-1].co.copy() for c in grid]
    add(bm, mat(PAL["wave"], 0.12), bevel=0)
    for a, b in zip(tops, tops[1:]):
        beam(a, b, 0.16, mat("EAF7F4", 0.9, 0.2))


wave(27, 9, 55, 1.7)

# harbour dock out onto the seabed, with a tidemark band on every post
for i in range(30):
    box((2.6, 0.44, 0.16), mat(random.choice(("8A6A4F", "7A5C45"))), (11.5, -1 + i * 0.5, 1.5), (0, 0, random.uniform(-.04, .04)))
for y in (-1, 2.5, 6, 9.5, 13):
    for x in (10.2, 12.8):
        cone(0.2, 0.17, 2.4, mat("5B4636"), (x, y, 0.9), 8)
        cone(0.23, 0.23, 0.18, mat("EFE6D2"), (x, y, 1.15), 8)
beam((10.2, -1, 1.5), (10.2, -1, 3.2), 0.07, mat("3B3330"))
box((0.34, 0.34, 0.42), mat("FFC45A", glow=6), (10.2, -1, 3.4))

# seabed: rocks, coral, shells
for _ in range(60):
    x, y = random.uniform(-22, 24), random.uniform(-6, 11)
    if (-5 < x < 4 and -8 < y < 3) or (KIND == "drowned" and x < -9 and y > 0):
        continue
    r = random.uniform(0.15, 0.6)
    blob(r, mat(random.choice(("55636A", "6C767A", "465259")), 0.5), (x, y, height(x, y) + r * 0.15), (1, 1, 0.55), 1, 0.3)
    if random.random() < 0.6:
        for _ in range(6):
            a = random.uniform(0, math.tau)
            beam((x, y, height(x, y)), (x + math.cos(a) * 0.45, y + math.sin(a) * 0.45, height(x, y) + random.uniform(.3, .8)),
                 0.05, mat(random.choice(("B8583C", "D9826A", "3F6B4F"))), 4)

# player, egg, helper: same in all three for scale
px, py = -2.0, -5.0
for s in (-0.18, 0.18):
    box((0.28, 0.3, 0.75), mat("34495A"), (px + s, py, 0.4))
box((0.78, 0.46, 0.85), mat("2F8C86"), (px, py, 1.2), bevel=0.14)
for s in (-0.52, 0.52):
    box((0.22, 0.28, 0.78), mat("E8B48C"), (px + s, py, 1.2), bevel=0.1)
box((0.6, 0.55, 0.55), mat("E8B48C"), (px, py, 1.93), bevel=0.18)
cone(0.64, 0.5, 0.1, mat("C9A66B"), (px, py, 2.22))
cone(0.36, 0.2, 0.34, mat("C9A66B"), (px, py, 2.4))
box((0.6, 0.3, 0.68), mat("8A5E3C"), (px, py - 0.37, 1.22), bevel=0.14)
ex, ey = 0.4, -3.6
blob(0.55, mat("F2A52A", 0.25, 0.7), (ex, ey, 0.75), (1, 1, 1.38), 3, 0)
for k in range(14):
    a = k / 14 * math.tau
    beam((ex + math.cos(a) * .9, ey + math.sin(a) * .9, .08), (ex + math.cos(a + 1.1) * .9, ey + math.sin(a + 1.1) * .9, .28), .08, mat("6E5240"))
blob(0.38, mat("5FC7C0", 0.4), (1.8, -4.8, 0.5), (1, 1, 0.9), 3, 0)
for s in (-0.14, 0.14):
    blob(0.085, mat("FFFFFF", 0.3), (1.8 + s, -5.12, 0.65), sub=2, jag=0)
    blob(0.042, mat("12202A", 0.2), (1.8 + s, -5.2, 0.65), sub=2, jag=0)

# far coast and gulls
haze = {"harbour": "8FB6CB", "drowned": "4C5A74", "stilts": "B4C6CA"}[KIND]
for _ in range(22):
    x = random.uniform(-90, 100)
    blob(random.uniform(6, 13), mat(haze, 1.0, 0.25), (x, random.uniform(100, 112), -1), (1.5, 1, random.uniform(.3, .55)), 2, 0.18)
for _ in range(9):
    p = Vector((random.uniform(-14, 20), random.uniform(18, 34), random.uniform(11, 17)))
    for s in (-1, 1):
        beam(p, p + Vector((s * 0.55, 0, 0.22)), 0.05, mat("F4FBF8"), 4)

colour, energy, tilt, turn = PAL["sun"]
sun = bpy.data.lights.new("sun", "SUN")
sun.energy, sun.color, sun.angle = energy, rgb(colour)[:3], 0.05
so = bpy.data.objects.new("sun", sun)
so.rotation_euler = (math.radians(tilt), 0, math.radians(turn))
scene.collection.objects.link(so)
w = bpy.data.worlds.new("sky")
scene.world = w
w.use_nodes = True
nt = w.node_tree
bg = nt.nodes["Background"]
tc = nt.nodes.new("ShaderNodeTexCoord")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
ramp = nt.nodes.new("ShaderNodeValToRGB")
nt.links.new(tc.outputs["Generated"], sep.inputs[0])
nt.links.new(sep.outputs["Z"], ramp.inputs[0])
low, mid, high = PAL["sky"]
els = ramp.color_ramp.elements
els[0].position, els[0].color = 0.0, rgb(low)
els[1].position, els[1].color = 0.45, rgb(high)
els.new(0.14).color = rgb(mid)
nt.links.new(ramp.outputs[0], bg.inputs["Color"])
bg.inputs["Strength"].default_value = 0.9

cam = bpy.data.cameras.new("cam")
cam.lens = 28
cam.dof.use_dof, cam.dof.aperture_fstop, cam.dof.focus_distance = True, 2.0, 18
co = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(co)
scene.camera = co
co.location = Vector((2.0, -18.0, 5.0))
co.rotation_euler = (Vector((-1.2, 12.0, 4.7)) - co.location).to_track_quat("-Z", "Y").to_euler()

scene.render.engine = "CYCLES"
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 1600, 900
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = PAL["expo"]
scene.render.filepath = OUT
bpy.ops.render.render(write_still=True)
