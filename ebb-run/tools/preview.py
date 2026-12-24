"""Rough preview of the built world without Studio: runs the real Luau with stand-in Roblox types, renders in Blender.
Colours and shapes are true; Roblox's own materials, terrain, sky and light will look different.
Usage: python tools/preview.py <luau binary> <out.png> <layout 1-3> <view name> [samples]
Set HIDDEN=1 to see the invisible walls and paths in red."""
import json, math, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOCK = r'''
local V, Vm = {}, {}
Vm.__index = function(s, k)
	if k == "Magnitude" then return math.sqrt(s.X^2 + s.Y^2 + s.Z^2) end
	return nil
end
function V.new(x, y, z) return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vm) end
Vm.__add = function(a, b) return V.new(a.X+b.X, a.Y+b.Y, a.Z+b.Z) end
Vm.__sub = function(a, b) return V.new(a.X-b.X, a.Y-b.Y, a.Z-b.Z) end
Vm.__mul = function(a, b)
	if type(a) == "number" then a, b = b, a end
	return V.new(a.X*b, a.Y*b, a.Z*b)
end
local CF, Cm = {}, {}
local function make(p, r) return setmetatable({ p = p, r = r, Position = V.new(p[1],p[2],p[3]), X = p[1], Y = p[2], Z = p[3] }, Cm) end
function CF.new(x, y, z)
	if type(x) == "table" then x, y, z = x.X, x.Y, x.Z end
	return make({ x or 0, y or 0, z or 0 }, { 1,0,0, 0,1,0, 0,0,1 })
end
local function mm(a, b)
	local o = {}
	for i = 0, 2 do for j = 0, 2 do
		o[i*3+j+1] = a[i*3+1]*b[j+1] + a[i*3+2]*b[3+j+1] + a[i*3+3]*b[6+j+1]
	end end
	return o
end
function CF.Angles(x, y, z)
	local cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
	return make({ 0,0,0 }, mm(mm({ 1,0,0, 0,cx,-sx, 0,sx,cx }, { cy,0,sy, 0,1,0, -sy,0,cy }), { cz,-sz,0, sz,cz,0, 0,0,1 }))
end
Cm.__mul = function(a, b)
	local r, p = a.r, b.p
	return make({ a.p[1]+r[1]*p[1]+r[2]*p[2]+r[3]*p[3], a.p[2]+r[4]*p[1]+r[5]*p[2]+r[6]*p[3], a.p[3]+r[7]*p[1]+r[8]*p[2]+r[9]*p[3] }, mm(r, b.r))
end
local Vector3, CFrame = V, CF
local Color3 = { fromHex = function(h) return h end }
local ColorSequence = { new = function() return 0 end }
local NumberSequence, NumberRange = ColorSequence, ColorSequence
local Enum = setmetatable({}, { __index = function(_, k) return setmetatable({}, { __index = function(_, n) return n end }) end })
local seedState
local Random = { new = function(seed)
	local s = (seed * 48271 + 11) % 2147483647
	local function nextValue() s = s * 48271 % 2147483647; return s / 2147483647 end
	for _ = 1, 5 do nextValue() end
	return { NextNumber = function(_, a, b) a, b = a or 0, b or 1; return a + (b - a) * nextValue() end,
		NextInteger = function(_, a, b) return a + math.floor(nextValue() * (b - a + 1)) end }
end }
local OUT = {}
local Instance = { new = function(class)
	local o = { ClassName = class, Transparency = 0, GetChildren = function() return {} end, SetAttribute = function(s, k, v) rawset(s, "at" .. k, v) end, AddTag = function(s, k) rawset(s, "tag", k) end }
	table.insert(OUT, o)
	return setmetatable(o, { __newindex = function(t, k, v)
		rawset(t, k, v)
		if k == "Parent" and class == "SpecialMesh" then rawset(v, "ball", true) end
	end })
end }
local FILLS = {}
local Terrain = { SetMaterialColor = function() end,
	FillBall = function(_, c, r, m) table.insert(FILLS, { c.X, c.Y, c.Z, r, m }) end,
	FillBlock = function() end }
local services = { Workspace = { Terrain = Terrain }, Lighting = {}, ReplicatedStorage = { Shared = { Layout = "Layout", Tide = "Tide", Kit = "Kit" } } }
local game = { GetService = function(_, n) return services[n] end }
local script = { Parent = { Kit = "Kit", Town = "Town", World = "World" } }
local MODS, LOADED = {}, {}
local function require(n)
	if not LOADED[n] then LOADED[n] = MODS[n]() end
	return LOADED[n]
end
'''
TAIL = r'''
for id in { skimmer = 1, bellcrab = 1, lampfin = 1, mudpup = 1 } do end
if SHOW_BEASTS then
	for i, id in { "skimmer", "bellcrab", "lampfin", "mudpup" } do
		local from = #OUT
		require("Beasts").make(id)
		for k = from + 1, #OUT do
			if OUT[k].CFrame then OUT[k].CFrame = CFrame.new(i * 7, 0, 0) * OUT[k].CFrame end
		end
	end
else
	require("World").build()
	require("World").layout(LAYOUT, { "driftwood", "brass", "saltglass", "rope", "shell", "tidestone" })
end
local function n(x) return string.format("%.3f", x) end
for _, o in OUT do
	if o.CFrame and o.Size and (o.Transparency < 1 or SHOW_HIDDEN and o.CanCollide ~= false and o.Size.Y < 40) then
		if o.Transparency >= 1 then o.Transparency, o.Color, o.Material = 0.45, "FF2020", "SmoothPlastic" end
		local r, p, s = o.CFrame.r, o.CFrame.p, o.Size
		local shape = if o.ball or o.Shape == "Ball" then "ball" elseif o.ClassName == "WedgePart" then "wedge" elseif o.Shape == "Cylinder" then "cyl" else "box"
		local t = { shape, o.Color, o.Material or "SmoothPlastic", o.Transparency, o.Name or "" }
		for _, v in { p[1],p[2],p[3], s.X,s.Y,s.Z } do table.insert(t, n(v)) end
		for _, v in r do table.insert(t, n(v)) end
		print("P|" .. table.concat(t, "|"))
	end
end
for _, o in OUT do
	if o.tag == "Scenery" then
		local t = { o.atKind, n(o.atScale), o.Color }
		for _, v in o.CFrame.p do table.insert(t, n(v)) end
		for _, v in o.CFrame.r do table.insert(t, n(v)) end
		print("S|" .. table.concat(t, "|"))
	end
end
for _, o in OUT do
	if o.ClassName == "PointLight" then local p = o.Parent.CFrame.p; print("L|" .. o.Color .. "|" .. p[1] .. "|" .. p[2] .. "|" .. p[3] .. "|" .. o.Range) end
end
for _, f in FILLS do print("T|" .. table.concat(f, "|")) end
'''

def world(luau, layout, beasts):
    src = MOCK
    for name, path in (("Layout", "shared/Layout"), ("Kit", "shared/Kit"), ("Town", "server/Town"), ("World", "server/World"), ("Beasts", "shared/Beasts")):
        body = open(f"{HERE}/src/{path}.luau").read().replace("export type", "type")
        src += f"MODS.{name} = function()\n{body}\nend\n"
    src += TAIL.replace("LAYOUT", str(layout)).replace("SHOW_BEASTS", "true" if beasts else "false").replace("SHOW_HIDDEN", "true" if os.environ.get("HIDDEN") else "false")
    with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False) as f:
        f.write(src)
    r = subprocess.run([luau, f.name], capture_output=True, text=True)
    if r.returncode or "stacktrace" in r.stderr + r.stdout:
        sys.exit(r.stdout[-500:] + r.stderr[-1500:])
    return [l.split("|") for l in r.stdout.splitlines()]

luau, out, layout, view = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
samples = int(sys.argv[5]) if len(sys.argv) > 5 else 48
rows = world(luau, layout, view == "beasts")
parts = [r for r in rows if r[0] == "P"]
print(len(parts), "parts,", len(rows) - len(parts), "terrain balls")

import bpy, bmesh
from mathutils import Matrix, Vector, noise
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
SWAP = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox Y-up to Blender Z-up

def lin(c): return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
def rgb(h): return tuple(lin(int(h[i:i+2], 16) / 255) for i in (0, 2, 4)) + (1,)
MATS = {}
def mat(hexa, kind, trans):
    k = (hexa, kind, trans)
    if k in MATS: return MATS[k]
    m = bpy.data.materials.new(hexa + kind); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]; c = rgb(hexa)
    b.inputs["Roughness"].default_value = {"Metal": 0.35, "Glass": 0.05, "CeramicTiles": 0.25}.get(kind, 0.85)
    b.inputs["Metallic"].default_value = 0.8 if kind == "Metal" else 0
    if kind == "Neon":
        b.inputs["Emission Color"].default_value = c; b.inputs["Emission Strength"].default_value = 2.5
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 0.35 if kind in ("Plaster", "Sand", "Grass") else 0.9
    n.inputs["Detail"].default_value = 6
    g = nt.nodes.new("ShaderNodeNewGeometry"); nt.links.new(g.outputs["Position"], n.inputs["Vector"])
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
    mix.inputs["A"].default_value = tuple(x * 0.72 for x in c[:3]) + (1,); mix.inputs["B"].default_value = tuple(min(1, x * 1.18) for x in c[:3]) + (1,)
    nt.links.new(n.outputs["Fac"], mix.inputs["Factor"]); nt.links.new(mix.outputs["Result"], b.inputs["Base Color"])
    def bump(node, out, strength):
        bp = nt.nodes.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = strength; bp.inputs["Distance"].default_value = 0.25
        nt.links.new(node.outputs[out], bp.inputs["Height"]); nt.links.new(bp.outputs[0], b.inputs["Normal"])
    if kind in ("Cobblestone", "Limestone", "Slate", "Brick", "Pavement"):
        v = nt.nodes.new("ShaderNodeTexVoronoi"); v.feature = "DISTANCE_TO_EDGE"; v.inputs["Scale"].default_value = {"Cobblestone": .75, "Pavement": .4}.get(kind, .5)
        nt.links.new(g.outputs["Position"], v.inputs["Vector"]); rp = nt.nodes.new("ShaderNodeValToRGB"); rp.color_ramp.elements[1].position = .1
        rp.color_ramp.elements[0].color = (.45, .45, .45, 1) if kind in ("Cobblestone", "Pavement") else (.8, .8, .8, 1)
        nt.links.new(v.outputs["Distance"], rp.inputs[0]); mu = nt.nodes.new("ShaderNodeMix"); mu.data_type = "RGBA"; mu.blend_type = "MULTIPLY"; mu.inputs["Factor"].default_value = 1
        nt.links.new(mix.outputs["Result"], mu.inputs["A"]); nt.links.new(rp.outputs[0], mu.inputs["B"]); nt.links.new(mu.outputs["Result"], b.inputs["Base Color"]); bump(rp, 0, .6)
    elif kind in ("Wood", "WoodPlanks"):
        tc = nt.nodes.new("ShaderNodeTexCoord"); wv = nt.nodes.new("ShaderNodeTexWave"); wv.inputs["Scale"].default_value = .35; wv.inputs["Distortion"].default_value = 3
        nt.links.new(g.outputs["Position"], wv.inputs["Vector"]); nt.links.new(wv.outputs["Fac"], mix.inputs["Factor"]); bump(wv, "Fac", .3)
    elif kind in ("Plaster", "Sand", "Grass"): n.inputs["Detail"].default_value = 12; bump(n, "Fac", .5)
    if trans: b.inputs["Alpha"].default_value = 1 - trans
    MATS[k] = m
    return m

def unit(shape):
    bm = bmesh.new()
    if shape == "ball": bmesh.ops.create_icosphere(bm, subdivisions=3, radius=0.5)
    elif shape == "cyl":
        bmesh.ops.create_cone(bm, cap_ends=True, segments=20, radius1=0.5, radius2=0.5, depth=1, matrix=Matrix.Rotation(math.pi / 2, 4, "Y"))
    elif shape == "wedge":
        v = [bm.verts.new(p) for p in ((-.5,-.5,-.5),(.5,-.5,-.5),(.5,-.5,.5),(-.5,-.5,.5),(-.5,.5,.5),(.5,.5,.5))]
        for f in ((0,1,2,3),(3,2,5,4),(0,4,5,1),(0,3,4),(1,5,2)): bm.faces.new([v[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    else: bmesh.ops.create_cube(bm, size=1)
    if shape in ("ball", "cyl"):
        for f in bm.faces: f.smooth = shape == "ball" or len(f.verts) == 4
    return bm
UNITS = {s: unit(s) for s in ("box", "ball", "cyl", "wedge")}
MESH = {}
for r in parts:
    _, shape, hexa, kind, trans, name = r[:6]
    if name in ("Water", "Foam1", "Foam2", "Foam3") and view != "tide": continue
    p, s, q = [float(x) for x in r[6:9]], [float(x) for x in r[9:12]], [float(x) for x in r[12:21]]
    key = (shape, hexa, kind, trans)
    if key not in MESH:
        me = bpy.data.meshes.new("m"); UNITS[shape].to_mesh(me); me.materials.append(mat(hexa, kind, float(trans))); MESH[key] = me
    o = bpy.data.objects.new(name or shape, MESH[key]); scene.collection.objects.link(o)
    M = Matrix(((q[0], q[1], q[2], p[0]), (q[3], q[4], q[5], p[1]), (q[6], q[7], q[8], p[2]), (0, 0, 0, 1)))
    if name == "Water" and view == "tide": M.translation = Vector((0, 1, 392))
    o.matrix_world = SWAP @ M @ Matrix.Diagonal((*s, 1))
# sculpted boats and plants, from the same data the game reads
import re, base64, numpy as np
SC, SM = {}, {}
def tinted(h, piece):
    if (h, piece) not in SM:
        m = bpy.data.materials.new("sculpt" + h); m.use_nodes = True; nt = m.node_tree; pb = nt.nodes["Principled BSDF"]
        pb.inputs["Roughness"].default_value = {"metal": .35, "gem": .1}.get(piece, .7); pb.inputs["Metallic"].default_value = .5 if piece == "metal" else 0
        if piece in ("glow", "runes", "tideglow", "ember", "flame"):
            pb.inputs["Emission Color"].default_value = rgb({"glow": "FFC45E", "tideglow": "7BF0DC", "ember": "FF6A1E", "flame": "FFB53D"}.get(piece, "B08CFF")); pb.inputs["Emission Strength"].default_value = 3
        a = nt.nodes.new("ShaderNodeVertexColor"); mu = nt.nodes.new("ShaderNodeMix"); mu.data_type = "RGBA"; mu.blend_type = "MULTIPLY"; mu.inputs["Factor"].default_value = 1
        mu.inputs["B"].default_value = rgb(h); nt.links.new(a.outputs[0], mu.inputs["A"]); nt.links.new(mu.outputs["Result"], pb.inputs["Base Color"]); SM[h, piece] = m
    return SM[h, piece]
def sculpt(kind, h):
    if (kind, h) in SC: return SC[kind, h]
    SC[kind, h] = []
    for g in re.finditer(r'name = "(\w+)", verts = (\d+), faces = (\d+), low = \{ ([^}]*) \}, high = \{ ([^}]*) \}.*?data = "([^"]*)"', open(f"{HERE}/src/shared/Sculpts/{kind}.luau").read()):
        nv, nf = int(g[2]), int(g[3]); lo, hi = (np.array([float(x) for x in g[k].split(",")]) for k in (4, 5)); raw = base64.b64decode(g[6])
        v = np.frombuffer(raw, "<u2", nv * 3).reshape(-1, 3) / 65535 * (hi - lo) + lo; n = np.frombuffer(raw, "i1", nv * 3, nv * 6).reshape(-1, 3) / 127
        c = np.frombuffer(raw, "u1", nv * 3, nv * 9).reshape(-1, 3) / 255; f = np.frombuffer(raw, "<u2", nf * 3, nv * 12).reshape(-1, 3)
        me = bpy.data.meshes.new(kind); me.from_pydata(v.tolist(), [], f.tolist()); at = me.color_attributes.new("c", "BYTE_COLOR", "POINT")
        at.data.foreach_set("color", np.c_[np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4), np.ones(nv)].ravel())
        me.shade_smooth(); me.normals_split_custom_set_from_vertices(n.tolist()); me.materials.append(tinted(h, g[1])); SC[kind, h].append(me)
    return SC[kind, h]
tris = 0
for r in rows:
    if r[0] != "S": continue
    kind, scale, h = r[1], float(r[2]), r[3]; p = [float(x) for x in r[4:7]]; q = [float(x) for x in r[7:16]]
    M = Matrix(((q[0], q[1], q[2], p[0]), (q[3], q[4], q[5], p[1]), (q[6], q[7], q[8], p[2]), (0, 0, 0, 1)))
    if view in ("high", "boats") and kind.startswith("boat"):  # afloat and level
        M = Matrix.Translation((p[0], 7.2, p[2])) @ Matrix.Rotation(math.atan2(q[2], q[8]), 4, "Y")
    for me in sculpt(kind, h):
        tris += len(me.polygons); o = bpy.data.objects.new(kind, me); scene.collection.objects.link(o); o.matrix_world = SWAP @ M @ Matrix.Scale(scale, 4)
print(sum(r[0] == "S" for r in rows), "sculpted pieces,", tris, "triangles")
for r in rows:
    if r[0] != "T": continue
    x, y, z, rad = map(float, r[1:5])
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=5 if rad > 40 else 4, radius=rad)
    for v in bm.verts: v.co += v.co.normalized() * noise.noise((v.co + Vector((x, y, z))) * 0.14) * min(2.2, rad * 0.22)
    me = bpy.data.meshes.new("t"); bm.to_mesh(me); bm.free()
    me.materials.append(mat({"Grass": "7C8F4C", "Limestone": "B7A98B"}.get(r[5], "8E8471"), "Grass", 0.0))
    o = bpy.data.objects.new("t", me); scene.collection.objects.link(o); o.matrix_world = SWAP @ Matrix.Translation((x, y, z))
if view in ("forge", "smith"):
    l = bpy.data.lights.new("l", "POINT"); l.color = (1, .35, .1); l.energy = 2600; l.shadow_soft_size = .8
    o = bpy.data.objects.new("l", l); o.location = (25, 16.2, 17.9); scene.collection.objects.link(o)
if view == "inside":  # stands in for Roblox's lamps and its indoor base light
    for r in rows:
        if r[0] == "L" and abs(float(r[2]) + 60) < 12 and abs(float(r[4]) + 24) < 9:
            l = bpy.data.lights.new("l", "POINT"); l.color = rgb(r[1])[:3]; l.energy = 1500; l.shadow_soft_size = 1.2
            o = bpy.data.objects.new("l", l); o.location = (float(r[2]), -float(r[4]), float(r[3]) - 1.6); scene.collection.objects.link(o)
def plane(size, loc, m):
    bm = bmesh.new(); bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size); me = bpy.data.meshes.new("p"); bm.to_mesh(me)
    me.materials.append(m); o = bpy.data.objects.new("p", me); o.location = loc; scene.collection.objects.link(o)
if view != "beasts":
    plane(1500, (0, -1500, 0), mat("CDB48A", "Sand", 0.0))
    plane(1500, (0, -1500 - (1 if view in ("high", "boats") else 228), 8 if view in ("high", "boats") else 2), mat("2A8C97", "Glass", 0.15 if view in ("high", "boats") else 0.0))
else: plane(200, (0, 0, 0), mat("EFE6D2", "Plaster", 0.0))

VIEWS = {  # camera, target, lens; in Roblox coordinates
    "flat": ((26, 6, 96), (-6, 21, -20), 26), "square": ((-2, 19, -6), (-26, 26, -50), 20), "forge": ((20.5, 18, -3), (26, 16.6, -19), 17), "smith": ((31.5, 17.2, -4.5), (27, 14.6, -18), 15), "rocks": ((84, 7, 62), (112, 7, 100), 22), "stacks": ((40, 24, 20), (190, 40, 400), 40),
    "dock": ((-34, 7, 46), (4, 15, -8), 24), "sea": ((0, 22, -30), (0, 8, 60), 24), "wide": ((70, 70, 170), (0, 12, -20), 28),
    "high": ((40, 24, 80), (-4, 20, -30), 26), "landmark": ((0, 8, 62), (({1: -48, 2: 44, 3: 0})[layout], 8, 112), 24),
    "boats": ((-6, 15, 44), (-48, 9, 4), 24), "beach": ((-34, 7, 40), (-60, 5, 8), 24), "seabed": ((-4, 6, 52), (-30, 2, 90), 24), "terrace": ((-30, 20, -22), (-62, 20, -52), 24),
    "wreck": ((-20, 9, 74), (-47, 8, 104), 24), "hold": ((-33, 6.5, 97), (-54, 7, 98), 18),
    "beam": ((82, 22, 146), (40, 9, 104), 24), "palm": ((33, 11, 98), (12, 7, 128), 22),
    "house": ((-42, 18, -3), (-63, 18.5, -21), 22), "inside": ((-52.4, 18.2, -20.5), (-65, 14.5, -26), 15), "beasts": ((17.5, 6, 26), (17.5, 2.6, 0), 34), "tide": ((40, 24, 80), (0, 6, 200), 24)}
cam_at, target, lens = VIEWS[view]
def b(v): return Vector((v[0], -v[2], v[1]))
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); scene.collection.objects.link(cam); scene.camera = cam
cam.data.lens = lens; cam.data.clip_end = 4000; cam.location = b(cam_at); cam.rotation_euler = (b(target) - b(cam_at)).to_track_quat("-Z", "Y").to_euler()
sun = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); scene.collection.objects.link(sun)
sun.data.energy = 4; sun.data.angle = 0.01; sun.data.color = (1, 0.9, 0.74); sun.rotation_euler = (math.radians(48), 0, math.radians(38))
w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; nt = w.node_tree
tc = nt.nodes.new("ShaderNodeTexCoord"); sep = nt.nodes.new("ShaderNodeSeparateXYZ"); ramp = nt.nodes.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].color = rgb("DCEBEE"); ramp.color_ramp.elements[1].color = rgb("3E8FD0"); ramp.color_ramp.elements[1].position = 0.55
nt.links.new(tc.outputs["Generated"], sep.inputs[0]); nt.links.new(sep.outputs[2], ramp.inputs[0]); nt.links.new(ramp.outputs[0], nt.nodes["Background"].inputs[0])
nt.nodes["Background"].inputs[1].default_value = 0.75
scene.render.engine = "CYCLES"; scene.cycles.samples = samples; scene.cycles.use_denoising = True; scene.cycles.max_bounces = 5
scene.view_settings.view_transform = "AgX"; scene.view_settings.look = "AgX - Medium High Contrast"
scene.render.resolution_x, scene.render.resolution_y = 1280, 720
scene.render.filepath = os.path.abspath(out)
bpy.ops.render.render(write_still=True)
