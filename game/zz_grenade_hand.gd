extends RefCounted

## What shows that somebody holds an armed grenade: the pin coming out, and a molotov's burning rag until it leaves
## the hand. Presentation only, built when the server says so and freed when it says otherwise.

const ZzThrowables := preload("zz_throwables.gd")

const FLAME := "ZzGrenadeFlame"
## Where the hand is, on a body and in the first-person view.
const BODY := Vector3(0.3, 1.3, -0.25)
const VIEW := Vector3(0.24, -0.16, -0.5)


## Puts the armed (or not) grenade [param weapon_id] on [param holder], a body or the camera, at [param at].
# hot-script: once per grenade armed or let go of
static func show_on(holder: Node3D, weapon_id: StringName, armed: bool, at: Vector3) -> void:
	var old := holder.get_node_or_null(FLAME) # perf-lint: allow node_lookup once per grenade armed or let go of
	if old != null:
		holder.remove_child(old)
		old.queue_free()
	if not armed:
		return
	var voice := AudioStreamPlayer3D.new()
	voice.stream = GSWeaponSound.pick(&"pin_pull", randi())
	voice.position = at
	voice.max_distance = 24.0
	voice.autoplay = true
	voice.finished.connect(voice.queue_free)
	holder.add_child(voice)
	if weapon_id == ZzThrowables.MOLOTOV:
		holder.add_child(_flame(at))


static func _flame(at: Vector3) -> Node3D: # hot-script: built once per lit molotov
	var root := Node3D.new()
	root.name = FLAME
	root.position = at + Vector3.UP * 0.12
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.albedo_color = Color(1.0, 0.55, 0.12)
	var tongue := CylinderMesh.new()
	tongue.top_radius = 0.0
	tongue.bottom_radius = 0.022
	tongue.height = 0.09
	tongue.radial_segments = 6
	tongue.material = skin
	var mesh := MeshInstance3D.new()
	mesh.mesh = tongue
	root.add_child(mesh)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 0.8
	light.omni_range = 4.0
	root.add_child(light)
	return root
