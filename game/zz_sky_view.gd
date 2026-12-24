extends Node3D

## Draws what [ZzSkyField] sends: planes, missiles, bombs and meteors on their paths. Placeholder shapes
## (box planes, capsule ordnance, lumpy rocks) until the real models land.

const ZzSkyField := preload("zz_sky_field.gd")
const ZzBoxSfx := preload("zz_box_sfx.gd")

const ROCKS := 5
## Drawn at once, oldest dropped first.
const MAX_LIVE := 160
const SPARK := Color(1.0, 0.55, 0.15)

var _live: Array[Dictionary] = []
var _rocks: Array[ArrayMesh] = []
var _plane_parts: Array[Array] = []
var _ordnance: CapsuleMesh = null
var _impact_sound: AudioStream = null


## Puts a view under [param world] that draws whatever [param source] (a [code]shot[/code] signal) sends.
static func see(world: Node, source: Signal) -> void:
	var view: Node3D = new()
	view.name = "Sky"
	world.add_child(view)
	var draw := Callable(view, &"shot")  # perf-lint: allow all drawn only while a sky box is live
	if not source.is_connected(draw):
		source.connect(draw)


func _ready() -> void:
	_impact_sound = load(ZzBoxSfx.path("meteor")) as AudioStream


func shot(kind: int, from: Vector3, to: Vector3, seconds: float, size: float) -> void:
	var node := Node3D.new()
	add_child(node)
	node.position = from

	match kind:
		ZzSkyField.PLANE:
			_build_plane(node)
		ZzSkyField.METEOR:
			_build_rock(node, size)
		_:
			_build_ordnance(node, size, kind == ZzSkyField.MISSILE)

	if _live.size() >= MAX_LIVE:
		_live[0]["node"].queue_free()
		_live.remove_at(0)

	_live.append({"node": node, "kind": kind, "from": from, "to": to, "age": 0.0, "seconds": maxf(seconds, 0.01),  # perf-lint: allow all drawn only while a sky box is live
		"size": size, "spin": Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0))})


func _process(delta: float) -> void:
	for i in range(_live.size() - 1, -1, -1):
		var item: Dictionary = _live[i]  # perf-lint: allow all drawn only while a sky box is live
		var node: Node3D = item["node"]
		var from: Vector3 = item["from"]
		var to: Vector3 = item["to"]
		var kind: int = item["kind"]
		item["age"] = float(item["age"]) + delta
		var t := float(item["age"]) / float(item["seconds"])

		if t >= 1.0:
			if kind == ZzSkyField.METEOR:
				_land(to, float(item["size"]))

			node.queue_free()
			_live.remove_at(i)
			continue

		var at := from.lerp(to, t)

		# A bomb leaves level with its plane and falls away.
		if kind == ZzSkyField.BOMB:
			at.y = lerpf(from.y, to.y, t * t)

		var ahead := at - node.position
		node.position = at

		if kind == ZzSkyField.METEOR:
			node.rotation += (item["spin"] as Vector3) * delta
		elif ahead.length_squared() > 0.0001 and absf(ahead.normalized().y) < 0.99:
			node.look_at(node.global_position + ahead, Vector3.UP)


func _land(at: Vector3, size: float) -> void:
	GSFxSparks.burst(self, to_local(at) + Vector3.UP * 0.2, SPARK, clampi(roundi(size * 30.0), 8, 60))
	var player := AudioStreamPlayer3D.new()  # perf-lint: allow all once per impact
	player.stream = _impact_sound
	player.bus = &"SFX"
	player.max_distance = 60.0 + size * 40.0
	player.unit_size = 6.0 + size * 8.0
	player.pitch_scale = clampf(1.4 - size * 0.4, 0.6, 1.3)
	if not player.finished.is_connected(player.queue_free):
		player.finished.connect(player.queue_free)
	add_child(player)
	player.position = to_local(at)
	player.play()


func _build_rock(node: Node3D, size: float) -> void:
	if _rocks.is_empty():
		var stone := StandardMaterial3D.new()
		stone.albedo_color = Color(0.16, 0.11, 0.09)
		stone.emission_enabled = true
		stone.emission = Color(0.9, 0.25, 0.05)
		stone.emission_energy_multiplier = 0.35
		stone.roughness = 1.0

		for i in ROCKS:
			_rocks.append(_rock_mesh(i, stone))

	var body := MeshInstance3D.new()
	body.mesh = _rocks[randi() % _rocks.size()]
	body.scale = Vector3(size, size, size) * Vector3(randf_range(0.8, 1.2), randf_range(0.7, 1.1), randf_range(0.8, 1.2))
	node.add_child(body)
	node.add_child(GSFxFire.trail(size * 0.6))


## A lumpy ball about 1 m across. The push depends on the vertex's place, so seam vertices stay together.
func _rock_mesh(variant: int, material: Material) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 10
	sphere.rings = 6
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)

	for index: int in arrays[Mesh.ARRAY_INDEX]:
		var v := verts[index]
		var lump := float(hash(Vector3i((v * 100.0).round()) + Vector3i(variant * 977, 0, 0)) % 1000) / 1000.0
		tool.add_vertex(v * (0.65 + lump * 0.7))

	tool.generate_normals()
	tool.set_material(material)
	return tool.commit()


func _build_plane(node: Node3D) -> void:
	if _plane_parts.is_empty():
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color(0.3, 0.33, 0.27)

		# Size and place: fuselage, wings, tailplane, fin. Nose is -Z.
		for part: Array in [[Vector3(1.4, 1.4, 11.0), Vector3.ZERO], [Vector3(12.0, 0.25, 2.4), Vector3(0.0, 0.0, 0.4)],
				[Vector3(4.6, 0.2, 1.2), Vector3(0.0, 0.0, 4.9)], [Vector3(0.2, 2.2, 1.6), Vector3(0.0, 1.4, 4.8)]]:
			var box := BoxMesh.new()
			box.size = part[0]
			box.material = paint
			_plane_parts.append([box, part[1]])

	for part: Array in _plane_parts:
		var mesh := MeshInstance3D.new()
		mesh.mesh = part[0]
		mesh.position = part[1]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mesh)


func _build_ordnance(node: Node3D, size: float, missile: bool) -> void:
	if _ordnance == null:
		var steel := StandardMaterial3D.new()
		steel.albedo_color = Color(0.22, 0.24, 0.22)
		_ordnance = CapsuleMesh.new()
		_ordnance.radius = 0.22
		_ordnance.height = 1.6
		_ordnance.material = steel

	var body := MeshInstance3D.new()
	body.mesh = _ordnance
	body.rotation.x = PI * 0.5
	body.scale = Vector3.ONE * size
	node.add_child(body)

	if missile:
		var flame := GSFxFire.trail(0.18)
		flame.position.z = 0.6
		node.add_child(flame)
