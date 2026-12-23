"""Throwaway style test: renders one Ebb Run scene. Usage: python style_test.py out.png"""
import math, random, sys
import bpy, bmesh
from mathutils import Vector

random.seed(7)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def mat(hex_, rough=0.85, glow=0.0, alpha=1.0):
    m = bpy.data.materials.new(hex_)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    col = tuple(lin(int(hex_[i:i+2], 16) / 255) for i in (0, 2, 4)) + (1,)
    b.inputs["Base Color"].default_value = col
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    if glow:
        b.inputs["Emission Color"].default_value = col
        b.inputs["Emission Strength"].default_value = glow
    return m

DEEP, SHALLOW = mat("1F4E5F", 0.2), mat("5FB3B3", 0.15)
WET, DRY = mat("8C7A62", 0.35), mat("D9C29A")
PLASTER, ROOF = mat("EFE6D2"), mat("B8583C")
WOOD, MOSS = mat("6E5A4B"), mat("6F8A4E")
LANTERN, EGG = mat("F2B441", glow=4), mat("F2B441", 0.3, glow=1.2)

def obj(name, bm, m, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.06):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me)
    o.location, o.rotation_euler = loc, rot
    me.materials.append(m)
    scene.collection.objects.link(o)
    if bevel:
        mod = o.modifiers.new("bevel", "BEVEL"); mod.width = bevel; mod.segments = 1
    return o

def box(size, m, loc, rot=(0, 0, 0), bevel=0.06):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    return obj("box", bm, m, loc, rot, bevel)

def cone(r1, r2, h, m, loc, seg=7, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r1, radius2=r2, depth=h)
    return obj("cone", bm, m, loc, rot)

def rock(r, m, loc, squash=0.65):
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r)
    for v in bm.verts:
        v.co *= random.uniform(0.75, 1.25)
        v.co.z *= squash
    return obj("rock", bm, m, loc, (0, 0, random.uniform(0, 6.3)), 0.04)

# ground: dry shore, wet flat, then the sea pulled back
box((60, 14, 1), DRY, (0, -13, -0.3))
box((60, 22, 1), WET, (0, 5, -0.65))
box((60, 40, 1), DEEP, (0, 36, -0.55), bevel=0)
box((60, 3, 1), SHALLOW, (0, 16.5, -0.5), bevel=0)
for _ in range(14):  # tide pools
    cone(random.uniform(0.5, 1.6), 0.4, 0.03, SHALLOW,
         (random.uniform(-14, 14), random.uniform(-4, 12), -0.14), seg=9)

# dock
for i in range(22):
    box((3.4, 0.62, 0.18), WOOD, (-6 + random.uniform(-0.05, 0.05), -9 + i * 0.68, 1.0),
        (0, 0, random.uniform(-0.03, 0.03)))
for y in range(-8, 7, 3):
    for x in (-7.6, -4.4):
        cone(0.24, 0.2, 2.4, WOOD, (x, y, 0.4))
cone(0.09, 0.09, 1.6, WOOD, (-4.4, 5.4, 2.1))
box((0.38, 0.38, 0.5), LANTERN, (-4.4, 5.4, 3.0))

# houses
for x, y, w, h in ((-13, -9, 4.2, 3.0), (-1, -10.5, 3.2, 2.4), (8, -9.5, 3.6, 2.6)):
    box((w, w * 0.8, h), PLASTER, (x, y, h / 2), bevel=0.12)
    cone(w * 0.82, 0.05, h * 0.75, ROOF, (x, y, h + h * 0.37), seg=4, rot=(0, 0, math.pi / 4))
    box((0.8, 0.1, 1.4), WOOD, (x, y + w * 0.4 + 0.02, 0.9))

# wreck ribs
for i in range(6):
    y = 4 + i * 1.1
    for side in (-1, 1):
        box((0.28, 0.3, 3.0 - abs(i - 2.5) * 0.35), WOOD, (6 + side * 1.5, y, 0.8), (0, side * 0.6, 0))
box((0.5, 7.5, 0.4), WOOD, (6, 6.7, 0.0))

# rocks, weeds, salvage, egg
for _ in range(34):
    x, y = random.uniform(-16, 16), random.uniform(-4, 14)
    if -8.5 < x < -3.5:
        continue
    rock(random.uniform(0.25, 0.9), WOOD if random.random() < 0.3 else DEEP, (x, y, 0))
for _ in range(60):
    cone(0.09, 0.0, random.uniform(0.4, 1.1), MOSS,
         (random.uniform(-16, 16), random.uniform(-6, 12), 0.1), seg=4,
         rot=(random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3), 0))
for x, y in ((1.5, 0), (2.4, -0.9), (-1, 4)):
    box((0.9, 0.9, 0.8), DRY, (x, y, 0.25), (0, 0, random.uniform(0, 1)))
bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=2, radius=0.6)
bmesh.ops.scale(bm, vec=(1, 1, 1.35), verts=bm.verts)
obj("egg", bm, EGG, (1.0, -2.0, 0.65), bevel=0)
for k in range(7):
    a = k / 7 * math.tau
    rock(0.3, WOOD, (1.0 + math.cos(a) * 0.85, -2.0 + math.sin(a) * 0.85, 0.0), 0.5)

# light, sky, camera
sun = bpy.data.lights.new("sun", "SUN"); sun.energy = 3.5; sun.color = (1.0, 0.82, 0.62); sun.angle = 0.03
so = bpy.data.objects.new("sun", sun); so.rotation_euler = (math.radians(55), 0, math.radians(-50)); scene.collection.objects.link(so)
w = bpy.data.worlds.new("sky"); scene.world = w; w.use_nodes = True
bg = w.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.35, 0.55, 0.75, 1); bg.inputs["Strength"].default_value = 0.75
cam = bpy.data.cameras.new("cam"); cam.lens = 28
co = bpy.data.objects.new("cam", cam); scene.collection.objects.link(co); scene.camera = co
co.location = Vector((13, -23, 13))
co.rotation_euler = (Vector((-1.5, 0, 0)) - co.location).to_track_quat("-Z", "Y").to_euler()

scene.render.engine = "CYCLES"; scene.cycles.samples = 64; scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 1600, 900
scene.view_settings.view_transform = "Standard"
scene.render.filepath = sys.argv[1]
bpy.ops.render.render(write_still=True)
