extends "zz_zombie_view_hits.gd"

const ZzMeshCut := preload("zz_mesh_cut.gd")
const ZzClipTurns := preload("zz_clip_turns.gd")
const ZzZombieHitboxes := preload("../game/zz_zombie_hitboxes.gd")
## The riot zombie's body radius, as it is registered (ZzRoster).
const RIOT_RADIUS := 0.36

## Builds the picture for [param p_kind], with [param p_variant] picking among the commons.
func build(p_kind: StringName, p_variant: int) -> void:
	GSSimZombieView.build_model(self, p_kind, p_variant)


## Looks up the bones the animation and the hit reactions drive, and the shapes a look bends.
func _index_bones() -> void:
	_bones.clear()
	for bone in [&"Abdomen", &"Torso", &"Neck", &"Head", &"Hips", &"Tongue1", &"Tongue2", &"Tongue3", &"BottomMouth"]:
		_bones[bone] = _skeleton.find_bone(String(bone))

	_limbs.clear()
	for bone in ["UpperArm", "LowerArm", "UpperLeg", "LowerLeg", "Foot", "Shoe"]:
		for side in [".L", ".R"]:
			_limbs[bone + side] = _skeleton.find_bone(bone + side)

	_shape_bones = shape_scales(_skeleton, _look.get("bones", {}))
	# Dead, a tongue is not held out: the strangler's otherwise stands straight up off the corpse.
	var limp: Dictionary = (_look.get("bones", {}) as Dictionary).duplicate()
	for key: String in limp.keys():
		if key.begins_with("Tongue"):
			limp.erase(key)
	_dead_bones = shape_scales(_skeleton, limp)


## [GSNpcLimbs]' view seam: takes a limb off the drawn body, and returns where it was cut.
func sever_limb(limb: StringName, d: Dictionary, impulse: Vector3) -> Vector3:
	return GSSimZombieView.cut_limb(self, limb, d, impulse, false)


## A limb that was gone before this machine saw the zombie: the stump alone.
func stump_limb(limb: StringName, d: Dictionary) -> Vector3:
	return GSSimZombieView.cut_limb(self, limb, d, Vector3.ZERO, true)


## A pool where a crawler drags itself along; the drawing core says where and how often.
func _trail(at: Vector3) -> void:
	GSSimZombieView.trail(self, at)


## A wet mark on the body where a shot landed (client only, pooled and capped by GSNpcGore.max_wounds).
func wound_at(world_point: Vector3, size := 0.09) -> void:
	GSSimZzHandsWatch.wound(self, world_point, size)


func restore_limbs() -> void:
	_core.call(&"set_legs_gone", 0)
	if _skeleton != null:
		GSNpcGibs.restore(_skeleton, _model)


func _capsule() -> Node3D:
	var mesh := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.32
	capsule.height = float(_look.get("height", 1.75))
	mesh.mesh = capsule
	mesh.position.y = capsule.height * 0.5
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.5, 0.6, 0.5)
	mesh.material_override = material
	return mesh


# What a kind wears

## Puts [param item] on the model, hung off the bone it moves with. Simple shapes in the atlas's
## flat-shaded style; each is one more draw call, which is why only specials wear anything.
func _wear(item: StringName) -> void:
	GSSimZombieView.wear_item(self, item)


## Hangs [param item] off [param bone]: [param offset] is in metres from the bone's joint, in the
## body's own axes (+Y up, +Z the way it faces, at rest), and [param turn] likewise. The kit's
## bones point every which way (the torso bone leans forward along the chest), so an offset in
## the bone's own axes put the riot shield flat under its chin.
func _attach(bone: StringName, item: Node3D, offset: Vector3, turn: Vector3 = Vector3.ZERO) -> void:
	var index := _skeleton.find_bone(String(bone)) if _skeleton != null else -1

	if index < 0:
		item.free()
		return

	var mount := BoneAttachment3D.new()
	mount.bone_name = String(bone)
	_skeleton.add_child(mount)
	var unit := maxf(_scale, 0.01)
	var rest := _skeleton.get_bone_global_rest(index)
	var placed := Transform3D(Basis.from_euler(turn).scaled(item.scale / unit), rest.origin + offset / unit)
	item.transform = rest.affine_inverse() * placed
	mount.add_child(item)


func _sphere(radius: float, colour: Color, emit: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	mesh.mesh = sphere
	mesh.material_override = _flat(colour, emit)
	return mesh


func _cone(radius: float, length: float, colour: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius
	cone.height = length
	cone.radial_segments = 6
	mesh.mesh = cone
	mesh.material_override = _flat(colour, Color.BLACK)
	return mesh


func _box(size: Vector3, colour: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _flat(colour, Color.BLACK)
	return mesh


static func _flat(colour: Color, emit: Color) -> StandardMaterial3D:
	var key := "flat|%s|%s" % [colour.to_html(), emit.to_html()]

	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = colour
		material.roughness = 0.6
		if emit != Color.BLACK:
			material.emission_enabled = true
			material.emission = emit
		_materials[key] = material

	return _materials[key]


func _make_drip() -> CPUParticles3D:
	var drip := CPUParticles3D.new()
	drip.name = "Drip"
	drip.amount = 8
	drip.lifetime = 0.8
	drip.direction = Vector3.DOWN
	drip.spread = 10.0
	drip.initial_velocity_min = 0.2
	drip.initial_velocity_max = 0.5
	drip.gravity = Vector3(0.0, -6.0, 0.0)
	drip.scale_amount_min = 0.03
	drip.scale_amount_max = 0.06
	drip.local_coords = false
	var quad := SphereMesh.new()
	quad.radius = 0.5
	quad.height = 1.0
	quad.radial_segments = 4
	quad.rings = 2
	quad.material = _flat(Color("9cff3a"), Color("5cc010"))
	drip.mesh = quad
	return drip


# The frame

## Draws one frame: [param anim] and [param flags] as the server sent them. The whole frame (clip, stride, pose, feet,
## flinch and death) is gs-sim's `GSSimZombieView`; it calls back [method _trail] and
## [method _draw_flags]. A pack's view that keeps a `GSSimPackView` in `native_pose` is drawn by that instead. A class that
## overrides this is asked every frame.
func present(delta: float, anim: int, flags: int) -> void:
	GSSimZombieViews.present_view(self, delta, anim, flags)


func _draw_flags(flags: int) -> void:
	GSSimZombieView.draw_flags(self, flags)


# Dying

## Starts the fall: [param reaction] is a gs-player-char reaction id the server picked
## (`GSPlayerDeath`), [param push] the shot's direction scaled by its strength, [param seed] the
## death's own number. Animated by the drawing core, not physical.
func die(reaction: StringName, push: Vector3, seed: int) -> void:
	GSSimZombieView.fall_event(self, reaction, push, seed)


func _make_fire() -> CPUParticles3D:
	return GSSimZombieView.fire(self)


## Where the mouth is in the world (a tongue starts here), or the top of the body without a skeleton.
func mouth() -> Vector3:
	var head: int = _bones.get(&"Head", -1)

	if _skeleton != null and head >= 0:
		return _skeleton.global_transform * _skeleton.get_bone_global_pose(head) * (Vector3(0.0, 0.1, 0.16) / maxf(_scale, 0.01))

	return global_position + Vector3(0.0, float(_look.get("height", 1.75)) * 0.88, 0.0)


## Hides or shows the model: a holder at the lens of the person it holds is drawn from its arms only.
func set_drawn(on: bool) -> void:
	if _model != null:
		_model.visible = on


## Seconds this one has been dead, or -1.
func dead_for() -> float:
	return float(_core.call(&"read", &"dead_for"))


## The clip playing now, without the library's prefix; for a suite and a contact sheet.
# native-twin: GSSimZombieView.read
func clip() -> StringName:
	return StringName(_core.call(&"read", &"clip"))


func describe() -> Dictionary:
	return {
		"kind": String(kind), "body": String(body_id), "variant": variant, "clip": String(clip()),
		"height": float(_look.get("height", 0.0)), "dead": dead_for(),
		"death": String(_death.get("reaction", "")),
	}
