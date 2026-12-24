"""Fast preview of one building module, without the town. Rough colours and shapes only; not an in-engine picture.
The module returns { build = function(parent: Instance, cf: CFrame) }. Writes three views and prints real counts.
Usage: python tools/piece.py <luau binary> <src path without .luau, or a folder: server/Buildings> <out dir> [max parts]"""
import os, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = open(f"{HERE}/tools/preview.py").read()
exec(SRC[:SRC.index("luau, out, layout, view = ")].replace("os.path.abspath(__file__)", repr(os.path.abspath(__file__))))
luau, path, out = sys.argv[1:4]
if os.path.isdir(f"{HERE}/src/{path}"):  # a folder means its most recently changed module
    files = [f for f in os.listdir(f"{HERE}/src/{path}") if f.endswith(".luau")]
    if not files: sys.exit("No module there yet.")
    path += "/" + max(files, key=lambda f: os.path.getmtime(f"{HERE}/src/{path}/{f}"))[:-5]
limit = int(sys.argv[4]) if len(sys.argv) > 4 else 900
piece_name = name = path.split("/")[-1]
start, end = TAIL.index("for id in {"), TAIL.index("local function n(x)")
TAIL = f'require("{name}").build(Instance.new("Folder"), CFrame.new(0, 0, 0))\n' + TAIL[end:]
src = MOCK
for mod, p in (("Kit", "shared/Kit"), (name, path)):
    src += f"MODS.{mod} = function()\n" + open(f"{HERE}/src/{p}.luau").read().replace("export type", "type") + "\nend\n"
with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False) as f: f.write(src + TAIL)
r = subprocess.run([luau, f.name], capture_output=True, text=True)
if r.returncode or "stacktrace" in r.stderr + r.stdout: sys.exit(r.stdout[-300:] + r.stderr[-2000:])
rows = [l.split("|") for l in r.stdout.splitlines()]
parts = [x for x in rows if x[0] == "P"]
if not parts: sys.exit("The module built no parts.")
if len(parts) > limit: sys.exit(f"{len(parts)} parts is over the limit of {limit}.")
view = "piece"
exec(SRC[SRC.index("import bpy, bmesh"):SRC.index("# sculpted boats")])
lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
bpy.context.view_layer.update()
for o in scene.objects:
    for c in o.bound_box:
        p = o.matrix_world @ Vector(c); lo = Vector(map(min, lo, p)); hi = Vector(map(max, hi, p))
size = hi - lo; mid = (hi + lo) / 2; far = max(size) * 1.25
print(f"{len(parts)} parts, {size.x:.1f} wide, {size.z:.1f} high, {size.y:.1f} deep, lowest point {lo.z:.1f}")
bm = bmesh.new(); bmesh.ops.create_grid(bm, size=400); me = bpy.data.meshes.new("g"); bm.to_mesh(me); me.materials.append(mat("CDB48A", "Sand", 0.0))
g = bpy.data.objects.new("g", me); g.location = (0, 0, min(lo.z, 0) - .02); scene.collection.objects.link(g)
s = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); s.data.energy = 4; s.data.angle = .02; s.data.color = (1, .9, .74); s.rotation_euler = (math.radians(48), 0, math.radians(38)); scene.collection.objects.link(s)
w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = rgb("B9D6E2"); w.node_tree.nodes["Background"].inputs[1].default_value = .75
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); scene.collection.objects.link(cam); scene.camera = cam; cam.data.lens = 32; cam.data.clip_end = 2000
scene.render.engine = "CYCLES"; scene.cycles.samples = 12; scene.cycles.use_denoising = True; scene.cycles.max_bounces = 3
scene.view_settings.view_transform = "AgX"; scene.view_settings.look = "AgX - Medium High Contrast"
scene.render.resolution_x, scene.render.resolution_y = 960, 640
os.makedirs(out, exist_ok=True)
# Roblox +Z is Blender -Y, so "front" looks at the module's +Z side
for label, d in (("front", (.55, -1, .32)), ("back", (-.8, 1, .4)), ("street", (.25, -.75, .02))):
    cam.location = mid + Vector(d) * far
    if label == "street": cam.location.z = max(lo.z, 0) + 5.5
    cam.rotation_euler = (mid - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = os.path.join(os.path.abspath(out), f"{piece_name}-{label}.png"); bpy.ops.render.render(write_still=True)
print("piece ok")
