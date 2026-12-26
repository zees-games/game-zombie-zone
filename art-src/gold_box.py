"""Builds assets/boxes/gold_box.glb: the gold chest a box is, on the floor and in the hands.

    blender -b --factory-startup -Y --python art-src/gold_box.py -- <out dir> [--open]

Faces Blender +Y (Godot -Z), origin on the floor, 0.55 wide, 0.45 high, 0.50 deep. Three nodes:
`Base`, `Lid` (origin on the hinge line, so the game opens it by turning it about X) and `Glow`
(the light inside, shown while open). The `accent` material is the gem the game tints.
--open writes gold_box_open.glb with the lid up, only to look at.
"""
import bpy, math, os, sys
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
OUT = args[0]
OPEN = "--open" in args

W, D = 0.55, 0.50
SEAM, TOP = 0.30, 0.45
HINGE = Vector((0.0, -D / 2, SEAM))


def material(name, colour, rough, metal, glow=0.0):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	b = m.node_tree.nodes["Principled BSDF"]
	b.inputs["Base Color"].default_value = (*colour, 1.0)
	b.inputs["Roughness"].default_value = rough
	b.inputs["Metallic"].default_value = metal
	if glow:
		b.inputs["Emission Color"].default_value = (*colour, 1.0)
		b.inputs["Emission Strength"].default_value = glow
	return m


def mesh_object(name, verts, faces, mat, bevel=0.0):
	mesh = bpy.data.meshes.new(name)
	mesh.from_pydata(verts, [], faces)
	mesh.materials.append(mat)
	o = bpy.data.objects.new(name, mesh)
	bpy.context.scene.collection.objects.link(o)
	bpy.context.view_layer.objects.active = o
	bpy.ops.object.select_all(action="DESELECT")
	o.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	bpy.ops.mesh.select_all(action="SELECT")
	bpy.ops.mesh.normals_make_consistent(inside=False)
	bpy.ops.object.mode_set(mode="OBJECT")
	if bevel:
		mod = o.modifiers.new("bevel", "BEVEL")
		mod.width = bevel
		mod.segments = 1
		mod.limit_method = "ANGLE"
		bpy.ops.object.modifier_apply(modifier=mod.name)
	return o


def box(lo, hi, mat, bevel=0.006):
	x0, y0, z0 = lo
	x1, y1, z1 = hi
	v = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
	f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
	return mesh_object("b", v, f, mat, bevel)


def cylinder_x(x0, x1, y, z, r, mat, sides=8):
	v, f = [], []
	for x in (x0, x1):
		for s in range(sides):
			a = math.tau * s / sides
			v.append((x, y + math.cos(a) * r, z + math.sin(a) * r))
	for s in range(sides):
		n = (s + 1) % sides
		f.append((s, n, n + sides, s + sides))
	f.append(tuple(range(sides)))
	f.append(tuple(range(sides, 2 * sides)))
	return mesh_object("c", v, f, mat)


def stud(at, axis, mat, r=0.011, h=0.008):
	"""A rivet head: a flat four-sided point standing out along `axis`."""
	at, n = Vector(at), Vector(axis)
	a = n.orthogonal().normalized()
	b = n.cross(a)
	v = [at + a * r, at + b * r, at - a * r, at - b * r, at + n * h]
	return mesh_object("s", v, [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], mat)


def arch(x0, x1, grow, mat, bevel=0.005):
	"""The domed lid's section, run from x0 to x1; `grow` stands a strap proud of the lid."""
	half = D / 2 + grow
	section = [(-half, SEAM + 0.006), (-half, SEAM + 0.055 + grow * 0.5)]
	rise = TOP - SEAM - 0.055
	for i in range(1, 8):
		a = math.pi * (1.0 - i / 8.0)
		section.append((math.cos(a) * half, SEAM + 0.055 + math.sin(a) * rise + grow))
	section += [(half, SEAM + 0.055 + grow * 0.5), (half, SEAM + 0.006)]
	n = len(section)
	v = [(x0, y, z) for y, z in section] + [(x1, y, z) for y, z in section]
	f = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
	f += [tuple(range(n)), tuple(range(n, 2 * n))]
	return mesh_object("a", v, f, mat, bevel)


def join(name, parts, origin):
	bpy.ops.object.select_all(action="DESELECT")
	for o in parts:
		o.select_set(True)
	bpy.context.view_layer.objects.active = parts[0]
	bpy.ops.object.join()
	o = bpy.context.view_layer.objects.active
	o.name = name
	o.data.name = name
	bpy.context.scene.cursor.location = origin
	bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
	return o


bpy.ops.wm.read_factory_settings(use_empty=True)
gold = material("gold", (0.83, 0.52, 0.09), 0.32, 0.75, 0.06)
trim = material("trim", (0.33, 0.17, 0.025), 0.42, 0.8, 0.03)
steel = material("steel", (0.16, 0.15, 0.14), 0.38, 0.85)
inside = material("inside", (0.035, 0.018, 0.008), 0.9, 0.0)
accent = material("accent", (0.9, 0.62, 0.12), 0.18, 0.4, 1.2)
light = material("glow", (1.0, 0.8, 0.35), 1.0, 0.0, 4.0)

hx, hy, wall = W / 2 - 0.012, D / 2 - 0.012, 0.028
base = [
	box((-hx, -hy, 0.025), (hx, hy, 0.055), inside),
	box((-hx, hy - wall, 0.03), (hx, hy, SEAM - 0.006), gold),
	box((-hx, -hy, 0.03), (hx, -hy + wall, SEAM - 0.006), gold),
	box((-hx, -hy + wall, 0.03), (-hx + wall, hy - wall, SEAM - 0.006), gold),
	box((hx - wall, -hy + wall, 0.03), (hx, hy - wall, SEAM - 0.006), gold),
]
# Plinth and rim as frames, so the open chest is hollow.
for z0, z1 in ((0.012, 0.05), (SEAM - 0.04, SEAM - 0.006)):
	base += [box((-W / 2, D / 2 - 0.03, z0), (W / 2, D / 2, z1), trim), box((-W / 2, -D / 2, z0), (W / 2, -D / 2 + 0.03, z1), trim),
			box((-W / 2, -D / 2 + 0.03, z0), (-W / 2 + 0.03, D / 2 - 0.03, z1), trim), box((W / 2 - 0.03, -D / 2 + 0.03, z0), (W / 2, D / 2 - 0.03, z1), trim)]
for sx in (-1, 1):
	for sy in (-1, 1):
		x, y = sx * (W / 2 - 0.022), sy * (D / 2 - 0.022)
		base.append(box((x - 0.022, y - 0.022, 0.0), (x + 0.022, y + 0.022, SEAM - 0.006), trim))
		for z in (0.09, 0.2):
			base.append(stud((x, sy * D / 2, z), (0, sy, 0), steel))
			base.append(stud((sx * W / 2, y, z), (sx, 0, 0), steel))
for x in (-0.15, 0.15):
	base.append(box((x - 0.022, -D / 2 + 0.002, 0.04), (x + 0.022, D / 2 - 0.002 - 0.02, 0.05), trim))
	for sy in (-1, 1):
		base.append(box((x - 0.022, sy * (hy + 0.006) - 0.006, 0.05), (x + 0.022, sy * (hy + 0.006) + 0.006, SEAM - 0.04), trim, 0.003))
		for z in (0.08, 0.23):
			base.append(stud((x, sy * (hy + 0.012), z), (0, sy, 0), steel))
# Lock plate and the staple the hasp drops over.
base.append(box((-0.055, D / 2 - 0.012, 0.15), (0.055, D / 2 + 0.008, 0.262), steel, 0.01))
base.append(box((-0.008, D / 2 + 0.006, 0.168), (0.008, D / 2 + 0.012, 0.2), inside, 0.0))
base.append(cylinder_x(-0.016, 0.016, D / 2 + 0.008, 0.205, 0.012, inside))
# Side carry handles.
for sx in (-1, 1):
	x = sx * (W / 2 + 0.012)
	for y in (-0.07, 0.07):
		base.append(box((min(sx * hx, x), y - 0.012, 0.19), (max(sx * hx, x), y + 0.012, 0.215), steel, 0.003))
	base.append(box((x - 0.009, -0.085, 0.15), (x + 0.009, 0.085, 0.172), steel, 0.005))
	for y in (-0.074, 0.074):
		base.append(box((x - 0.007, y - 0.009, 0.165), (x + 0.007, y + 0.009, 0.2), steel, 0.003))
# Hinge knuckles that stay on the box.
for x in (-0.15, 0.15):
	for dx in (-0.045, 0.025):
		base.append(cylinder_x(x + dx, x + dx + 0.02, -D / 2 - 0.004, SEAM, 0.016, steel))
	base.append(box((x - 0.045, -D / 2 - 0.006, SEAM - 0.075), (x + 0.045, -D / 2 + 0.014, SEAM - 0.012), steel, 0.003))

lid = [arch(-W / 2 + 0.012, W / 2 - 0.012, -0.008, gold)]
lid.append(box((-hx + 0.02, -hy + 0.02, SEAM + 0.002), (hx - 0.02, hy - 0.02, SEAM + 0.008), inside, 0.0))
for x0, x1 in ((-W / 2, -W / 2 + 0.035), (W / 2 - 0.035, W / 2), (-0.172, -0.128), (0.128, 0.172)):
	lid.append(arch(x0, x1, 0.0, trim, 0.003))
for sy in (-1, 1):
	lid.append(box((-W / 2 + 0.03, sy * (D / 2 - 0.012) - 0.011, SEAM + 0.006), (W / 2 - 0.03, sy * (D / 2 - 0.012) + 0.011, SEAM + 0.036), trim, 0.004))
for x in (-0.15, 0.15):
	lid.append(cylinder_x(x - 0.024, x + 0.024, -D / 2 - 0.004, SEAM, 0.016, steel))
	lid.append(box((x - 0.03, -D / 2 - 0.006, SEAM + 0.008), (x + 0.03, -D / 2 + 0.01, SEAM + 0.05), steel, 0.003))
	for y in (-0.11, 0.0, 0.11):
		z = SEAM + 0.055 + math.sin(math.acos(y / (D / 2))) * (TOP - SEAM - 0.055)
		lid.append(stud((x, y, z - 0.004), (0, y * 2.2, 1), steel))
# The hasp: hinged on the lid, lying over the seam and onto the lock plate.
lid.append(box((-0.032, D / 2 + 0.004, 0.214), (0.032, D / 2 + 0.02, 0.362), steel, 0.007))
lid.append(cylinder_x(-0.036, 0.036, D / 2 + 0.006, 0.362, 0.012, steel))
lid.append(stud((0.0, D / 2 + 0.02, 0.242), (0, 1, 0), accent, 0.024, 0.016))

glow = box((-hx + wall, -hy + wall, 0.2), (hx - wall, hy - wall, 0.204), light, 0.0)
glow.name = "Glow"

b = join("Base", base, (0, 0, 0))
l = join("Lid", lid, HINGE)
name = "gold_box"
if OPEN:
	l.rotation_euler.x = math.radians(112)
	name = "gold_box_open"
else:
	glow.location.z = 0.0
path = os.path.join(OUT, name + ".glb")
bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
		export_animations=False)
print("MADE", path, os.path.getsize(path))
