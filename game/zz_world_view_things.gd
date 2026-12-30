extends "zz_world_view_base.gd"

## The world view's small makers (boxes, shared materials) and the sentries it draws: the first layer under zz_world_view.gd.

## Everything here that moves between two of the server's messages (sentries, crates, thrown things, tongues,
## flashes, pools): gs-sim holds the nodes and moves them all in one call a frame.
var _scene: RefCounted = ClassDB.instantiate(&"GSSimZombieScene")

var _materials: Dictionary = {}

# Turrets

const TURRET_MODEL := "res://assets/turret/turret.glb"

func add_turret(id: int, at: Vector3, yaw: float, _seconds: float) -> void:
	remove_turret(id)
	var scene := load(ZzPaths.rebase(TURRET_MODEL)) as PackedScene
	var node: Node3D = scene.instantiate() if scene != null else _box(Vector3(0.5, 1.0, 0.5), Color(0.3, 0.4, 0.45))
	node.name = "Turret_%d" % id
	add_child(node)
	node.global_position = at
	var head := node.find_child("Head", true, false) as Node3D
	var gun := node.find_child("Gun", true, false) as Node3D
	var muzzle := node.find_child("Muzzle", true, false) as Node3D
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.8, 0.45)
	flash.omni_range = 5.0
	flash.light_energy = 0.0
	(muzzle if muzzle != null else node).add_child(flash)

	if head != null:
		head.rotation.y = yaw

	_scene.call(&"add_turret", id, node, head, gun, muzzle, flash, yaw)  # perf-lint: allow dynamic_call a native class reached by name

## The server told it fired at [param target]: turn the barrel there, flash, and draw the line.
# native-twin: GSSimZombieScene.fire_turret
func fire_turret(id: int, target: Vector3) -> void:
	var from: Variant = _scene.call(&"fire_turret", id, target)  # perf-lint: allow dynamic_call a native class reached by name

	if from != null:
		_tracer(from, target)

# native-twin: GSSimZombieScene.remove_turret
func remove_turret(id: int) -> void:
	_scene.call(&"remove_turret", id)  # perf-lint: allow dynamic_call a native class reached by name

func _tracer(from: Vector3, to: Vector3) -> void:
	var line := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	var length := from.distance_to(to)
	mesh.size = Vector3(0.025, 0.025, length)
	line.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.55, 0.95, 1.0)
	line.material_override = material
	add_child(line)
	line.global_position = (from + to) * 0.5
	line.look_at(to)
	var tween := line.create_tween()
	tween.tween_callback(line.queue_free).set_delay(0.05)

func _box(size: Vector3, colour: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position.y = size.y * 0.5
	mesh.material_override = _material(colour)
	return mesh

func _material(colour: Color) -> StandardMaterial3D:
	var key := colour.to_html()

	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.roughness = 0.6
		_materials[key] = m

	return _materials[key]
