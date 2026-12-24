"""Builds one creature from its sculpt script and photographs it. Concept render, not an in-engine picture.
The script defines NAME and make() -> {piece: (mesh, pivot)} using the helpers in art/sculpt.py.
Writes assets/creatures/<NAME>.glb and three views. To ship one, add it to ALL in art/sculpt.py.
Usage: python tools/turntable.py <art/creatures/x.py, or the folder> <out dir>"""
import importlib.util, math, os, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
script, out = sys.argv[1:3]
if os.path.isdir(script):  # a folder means its most recently changed creature
    files = [os.path.join(script, f) for f in os.listdir(script) if f.endswith(".py")]
    if not files: sys.exit("No creature script there yet.")
    script = max(files, key=os.path.getmtime)
SRC = open(f"{HERE}/art/sculpt.py").read()
sculpt = type(sys)("sculpt"); sculpt.__file__ = f"{HERE}/art/sculpt.py"; sys.modules["sculpt"] = sculpt
exec(compile(SRC[:SRC.rindex("\nmain()")], sculpt.__file__, "exec"), sculpt.__dict__)
spec = importlib.util.spec_from_file_location("creature", script); mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
name = mod.NAME
if not name.isalpha() or name in ("skimmer", "bellcrab", "lampfin", "mudpup", "egg") or os.path.basename(script) != name + ".py": sys.exit("NAME must be a new word matching the file name.")
import shutil, tempfile  # a concept creature stays out of the folders the game ships
sculpt.ROOT = tempfile.mkdtemp(); sculpt.ALL[name] = mod.make; sys.argv = ["sculpt.py", name]; sculpt.main()
os.makedirs(f"{HERE}/assets/creatures", exist_ok=True); shutil.copy(f"{sculpt.ROOT}/assets/{name}.glb", f"{HERE}/assets/creatures/{name}.glb")
import numpy as np
pieces = sculpt.ALL[name](); V = np.vstack([m[0] for m, _ in pieces.values()]); faces = sum(len(m[1]) for m, _ in pieces.values())
if faces > 20000: sys.exit(f"{faces} triangles is over 20000.")
if abs(V[:, 1].min()) > .15: sys.exit(f"Lowest point is {V[:, 1].min():.2f}; it must stand on y = 0.")
import bpy
from mathutils import Vector
bpy.ops.wm.read_factory_settings(use_empty=True); scene = bpy.context.scene
for key, (m, _) in pieces.items():
    v, f, n, c = m; me = bpy.data.meshes.new(key); me.from_pydata([(a[0], -a[2], a[1]) for a in v], [], f.tolist())
    at = me.color_attributes.new("c", "FLOAT_COLOR", "POINT"); lin = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    at.data.foreach_set("color", np.c_[lin, np.ones(len(v))].ravel()); me.shade_smooth()
    mt = bpy.data.materials.new(key); mt.use_nodes = True; b = mt.node_tree.nodes["Principled BSDF"]; a = mt.node_tree.nodes.new("ShaderNodeVertexColor")
    mt.node_tree.links.new(a.outputs[0], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = .35 if key in ("metal", "eyes") else .6
    if key in ("glow", "runes"): mt.node_tree.links.new(a.outputs[0], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = 2
    me.materials.append(mt); o = bpy.data.objects.new(key, me); scene.collection.objects.link(o)
bpy.ops.mesh.primitive_plane_add(size=200); g = bpy.context.object; gm = bpy.data.materials.new("g"); gm.use_nodes = True; gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.50, .40, .26, 1); g.data.materials.append(gm)
lo, hi = V.min(0), V.max(0); size = float(max(hi - lo)); mid = Vector((0, 0, float(hi[1] + lo[1]) / 2))
for e, rot, col in ((4, (48, 0, 38), (1, .9, .74)), (1.2, (60, 0, -130), (.6, .8, 1))):
    s = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); s.data.energy = e; s.data.angle = .1; s.data.color = col; s.rotation_euler = [math.radians(x) for x in rot]; scene.collection.objects.link(s)
w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.45, .62, .72, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .6
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); scene.collection.objects.link(cam); scene.camera = cam; cam.data.lens = 50
scene.render.engine = "CYCLES"; scene.cycles.samples = 16; scene.cycles.use_denoising = True; scene.cycles.max_bounces = 3; scene.view_settings.view_transform = "AgX"; scene.view_settings.look = "AgX - Medium High Contrast"
scene.render.resolution_x, scene.render.resolution_y = 900, 700
os.makedirs(out, exist_ok=True)
for label, d in (("front", (.5, -1, .3)), ("side", (1, -.05, .15)), ("back", (-.6, 1, .5))):
    cam.location = mid + Vector(d).normalized() * size * 2.1; cam.rotation_euler = (mid - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = os.path.join(os.path.abspath(out), f"{name}-{label}.png"); bpy.ops.render.render(write_still=True)
print(f"{faces} triangles in {len(pieces)} piece(s), {hi[0]-lo[0]:.1f} x {hi[1]-lo[1]:.1f} x {hi[2]-lo[2]:.1f} studs\ncreature ok")
