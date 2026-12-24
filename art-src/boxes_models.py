"""Builds assets/boxes/*.glb: the revamped boxes' planes, aerial bomb, missile, crate bomb, med kit and
pill bottle.

    blender -b --factory-startup -Y --python art-src/boxes_models.py -- <src dir> <out dir> [--preview]

<src dir> holds (none of it is kept in the repo):
  fighters.blend  opengameart.org/content/fighter-jets by Captain_Ahab_62, CC0
                  (basic_replacements.blend)
  medical_box/    polyhaven.com/a/medical_box, CC0 (the 1k glTF)
  kenney/         bomb.glb and Textures/ from kenney.nl/assets/platformer-kit, CC0
The aerial bomb, the missile and the pill bottle are our own, built here.

Every model faces Blender +Y (Godot -Z), sits centred on its origin and is in metres, so the game
needs no per-model turn or scale.
"""
import bpy, math, os, sys
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = args[0], args[1]
PREVIEW = "--preview" in args
os.makedirs(OUT, exist_ok=True)

PLANES = {"plane_f15": ("f15_eagle", 12.0), "plane_f4": ("f4_phantom_II", 12.0), "plane_a6": ("a6e_intruder", 11.0)}
PLANE_PAINT = {"gray": (0.17, 0.19, 0.21), "dark_gray": (0.06, 0.065, 0.075), "black": (0.012, 0.012, 0.014), "glass": (0.02, 0.07, 0.11)}


def material(name, colour, rough=0.55, metal=0.2):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes["Principled BSDF"]
	bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
	bsdf.inputs["Roughness"].default_value = rough
	bsdf.inputs["Metallic"].default_value = metal
	return m


def bake(objects, turn=Matrix.Identity(4), length=0.0):
	"""Joins `objects`, applies their transforms and `turn`, centres them and, given a `length`,
	scales the Y extent to it."""
	bpy.ops.object.select_all(action="DESELECT")
	for o in objects:
		o.hide_set(False)
		o.select_set(True)
	bpy.context.view_layer.objects.active = objects[0]
	if len(objects) > 1:
		bpy.ops.object.join()
	o = bpy.context.view_layer.objects.active
	mesh = o.data.copy()
	mesh.transform(turn @ o.matrix_world)
	o.parent = None
	o.data = mesh
	o.matrix_world = Matrix.Identity(4)
	lo = Vector([min(v.co[i] for v in mesh.vertices) for i in range(3)])
	hi = Vector([max(v.co[i] for v in mesh.vertices) for i in range(3)])
	scale = length / (hi.y - lo.y) if length else 1.0
	mesh.transform(Matrix.Scale(scale, 4) @ Matrix.Translation(-(lo + hi) / 2))
	return o


def export(name, obj):
	obj.name = name
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	path = os.path.join(OUT, name + ".glb")
	bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
			export_animations=False, export_image_format="JPEG", export_image_quality=80)
	d = obj.dimensions
	print("MADE %s %.2f x %.2f x %.2f tris=%d bytes=%d" % (name, d.x, d.y, d.z,
			sum(len(p.vertices) - 2 for p in obj.data.polygons), os.path.getsize(path)))
	if PREVIEW:
		preview(name, obj)


def preview(name, obj):
	"""A side-on-and-above Cycles thumbnail: enough to see which way a model faces."""
	scene = bpy.context.scene
	for o in scene.objects:
		o.hide_render = o != obj
	reach = max(obj.dimensions)
	cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
	cam.location = Vector((1.1, 0.7, 0.8)) * reach
	cam.rotation_euler = (-cam.location).to_track_quat("-Z", "Y").to_euler()
	sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
	sun.data.energy = 4.0
	sun.rotation_euler = (0.6, 0.4, 0.3)
	world = bpy.data.worlds.new("w")
	world.use_nodes = True
	world.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.55, 0.7, 1.0)
	scene.world = world
	for o in (cam, sun):
		scene.collection.objects.link(o)
	scene.camera = cam
	scene.render.engine = "CYCLES"
	scene.cycles.samples = 8
	scene.cycles.use_denoising = False
	bpy.context.view_layer.cycles.use_denoising = False
	scene.render.resolution_x, scene.render.resolution_y = 480, 360
	scene.render.filepath = os.path.join(OUT, name + ".png")
	bpy.ops.render.render(write_still=True)
	bpy.data.objects.remove(cam)
	bpy.data.objects.remove(sun)


def planes():
	for name, (source, length) in PLANES.items():
		bpy.ops.wm.open_mainfile(filepath=os.path.join(SRC, "fighters.blend"), use_scripts=False)
		parts = [o for o in bpy.data.objects if o.type == "MESH" and (o.name == source or o.name.startswith(source + "_"))]
		body = max(parts, key=lambda o: len(o.data.vertices))
		points = [body.matrix_world @ v.co for v in body.data.vertices]
		mid = (min(p.x for p in points) + max(p.x for p in points)) / 2
		# The fin is the highest point and it is at the tail, so the nose is at the other end.
		tail_x = max(points, key=lambda p: p.z).x - mid
		turn = Matrix.Rotation(math.radians(-90 if tail_x > 0 else 90), 4, "Z")
		# Nose must end up on +Y: a tail on +X turns to -Y by -90, a tail on -X by +90.
		obj = bake(parts, turn, length)
		for slot in obj.material_slots:
			base = slot.material.name.split(".")[0]
			slot.material = material("zz_" + base, PLANE_PAINT.get(base, PLANE_PAINT["gray"]),
					0.15 if base == "glass" else 0.5, 0.35)
		export(name, obj)


def lathe(name, profile, mat, sides=16):
	"""A solid of revolution about Y from (radius, y) pairs, tail first."""
	verts, faces = [], []
	for r, y in profile:
		for s in range(sides):
			a = math.tau * s / sides
			verts.append((math.cos(a) * r, y, math.sin(a) * r))
	for i in range(len(profile) - 1):
		for s in range(sides):
			a, b = i * sides + s, i * sides + (s + 1) % sides
			faces.append((a, a + sides, b + sides, b))
	mesh = bpy.data.meshes.new(name)
	mesh.from_pydata(verts, [], faces)
	mesh.materials.append(mat)
	for p in mesh.polygons:
		p.use_smooth = True
	o = bpy.data.objects.new(name, mesh)
	bpy.context.scene.collection.objects.link(o)
	return o


def box(size, at, mat, turn=0.0):
	bpy.ops.mesh.primitive_cube_add(size=1.0)
	o = bpy.context.active_object
	o.data.transform(Matrix.Rotation(turn, 4, "Y") @ Matrix.Translation(at) @ Matrix.Diagonal((*size, 1.0)))
	o.data.materials.append(mat)
	return o


def aerial_bomb():
	bpy.ops.wm.read_factory_settings(use_empty=True)
	olive = material("olive", (0.045, 0.065, 0.02), 0.5, 0.3)
	steel = material("steel", (0.12, 0.12, 0.13), 0.35, 0.8)
	yellow = material("yellow", (0.8, 0.5, 0.02), 0.5, 0.0)
	parts = [
		lathe("body", [(0.0, -0.62), (0.07, -0.62), (0.12, -0.42), (0.19, -0.18), (0.22, 0.05), (0.22, 0.3),
				(0.19, 0.52), (0.12, 0.7), (0.05, 0.78)], olive),
		lathe("band", [(0.222, 0.2), (0.226, 0.22), (0.226, 0.29), (0.222, 0.31)], yellow),
		lathe("fuze", [(0.05, 0.78), (0.045, 0.84), (0.0, 0.88)], steel),
		lathe("shroud", [(0.235, -0.88), (0.235, -0.66)], steel),
		lathe("shroud_in", [(0.225, -0.66), (0.225, -0.88)], steel),
	]
	for i in range(4):
		parts.append(box((0.02, 0.4, 0.2), (0.0, -0.68, 0.135), olive, math.tau * i / 4 + math.pi / 4))
	export("bomb_aerial", bake(parts))


def missile():
	bpy.ops.wm.read_factory_settings(use_empty=True)
	white = material("white", (0.62, 0.64, 0.66), 0.4, 0.3)
	dark = material("dark", (0.03, 0.03, 0.035), 0.3, 0.5)
	red = material("red", (0.45, 0.03, 0.02), 0.5, 0.1)
	parts = [
		lathe("nozzle", [(0.0, -1.13), (0.07, -1.2), (0.085, -1.1)], dark),
		lathe("body", [(0.085, -1.1), (0.11, -1.08), (0.11, 0.9)], white),
		lathe("band", [(0.112, 0.6), (0.112, 0.68)], red),
		lathe("seeker", [(0.11, 0.9), (0.095, 1.03), (0.06, 1.14), (0.0, 1.2)], dark),
	]
	for i in range(4):
		turn = math.tau * i / 4 + math.pi / 4
		parts.append(box((0.012, 0.34, 0.2), (0.0, -0.9, 0.2), white, turn))
		parts.append(box((0.012, 0.18, 0.11), (0.0, 0.35, 0.16), white, turn))
	export("missile", bake(parts))


def crate_bomb():
	"""Kenney platformer-kit bomb.glb (CC0), repainted iron black: its own colours read as a potion."""
	bpy.ops.wm.read_factory_settings(use_empty=True)
	bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "kenney", "bomb.glb"))
	parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
	obj = bake(parts)
	mesh = obj.data
	height = max(obj.dimensions.z, 0.001)
	mesh.materials.clear()
	for m in (material("iron", (0.015, 0.015, 0.018), 0.35, 0.6), material("collar", (0.16, 0.16, 0.17), 0.35, 0.8),
			material("fuse", (0.9, 0.3, 0.02), 0.6, 0.0)):
		mesh.materials.append(m)
	low = min(v.co.z for v in mesh.vertices)
	for face in mesh.polygons:
		up = (face.center.z - low) / height
		face.material_index = 2 if up > 0.82 else 1 if up > 0.68 else 0
	# Stood on its base, 0.3 m across (the crate's bomb size).
	mesh.transform(Matrix.Scale(0.6, 4) @ Matrix.Translation((0.0, 0.0, -low)))
	mesh.update()
	export("bomb_ball", obj)


def pill_bottle():
	bpy.ops.wm.read_factory_settings(use_empty=True)
	amber = material("amber", (0.75, 0.22, 0.01), 0.2, 0.0)
	white = material("white", (0.8, 0.8, 0.78), 0.45, 0.0)
	green = material("green", (0.02, 0.35, 0.1), 0.5, 0.0)
	parts = [
		lathe("body", [(0.0, -0.11), (0.052, -0.11), (0.06, -0.1), (0.06, 0.055), (0.045, 0.072), (0.045, 0.08)], amber),
		lathe("label", [(0.0605, -0.075), (0.0612, -0.072), (0.0612, 0.025), (0.0605, 0.028)], white),
		lathe("cap", [(0.051, 0.075), (0.052, 0.078), (0.052, 0.108), (0.046, 0.112), (0.0, 0.112)], white),
	]
	for size in ((0.044, 0.004, 0.015), (0.015, 0.004, 0.044)):
		for side in (-1.0, 1.0):
			# The lathes' axis is Y; the cross goes on the label's two faces.
			parts.append(box((size[0], size[2], size[1]), (0.0, -0.022, side * 0.0615), green))
	# Stand it up: built along Y, a bottle's axis is Blender's Z.
	export("pills", bake(parts, Matrix.Scale(0.75, 4) @ Matrix.Rotation(math.pi / 2, 4, "X")))


def med_kit():
	bpy.ops.wm.read_factory_settings(use_empty=True)
	bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "medical_box", "medical_box.gltf"))
	parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
	for image in bpy.data.images:
		if image.size[0] > 512:
			image.scale(512, 512)
			image.pack()
	obj = bake(parts)
	longest = max(obj.dimensions)
	obj.data.transform(Matrix.Scale(0.45 / longest, 4))
	obj.data.update()
	export("medkit", obj)


planes()
aerial_bomb()
missile()
crate_bomb()
pill_bottle()
med_kit()
