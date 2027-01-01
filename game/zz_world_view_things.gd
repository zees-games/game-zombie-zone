extends "zz_world_view_base.gd"

## The world view's small makers (boxes, shared materials) and the sentries it draws: the first layer under zz_world_view.gd.

## Everything here that moves between two of the server's messages (sentries, crates, thrown things, tongues,
## flashes, pools): gs-sim holds the nodes and moves them all in one call a frame.
var _scene: RefCounted = ClassDB.instantiate(&"GSSimZombieScene")

var _materials: Dictionary = {}

# Turrets

const TURRET_MODEL := "res://assets/turret/turret.glb"

func add_turret(id: int, at: Vector3, yaw: float, _seconds: float) -> void:
	GSSimZzFrame.sentry_placed(id, at, yaw, _seconds, self)


# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
func fire_turret(id: int, target: Vector3) -> void:
	GSSimZzFrame.sentry_fired(id, target, self)


# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
func remove_turret(id: int) -> void:
	GSSimZzFrame.sentry_ended(id, self)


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
