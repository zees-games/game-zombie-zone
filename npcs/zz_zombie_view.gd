extends "zz_zombie_view_hits.gd"

const ZzMeshCut := preload("zz_mesh_cut.gd")
const ZzClipTurns := preload("zz_clip_turns.gd")
const ZzZombieHitboxes := preload("../game/zz_zombie_hitboxes.gd")
## The riot zombie's body radius, as it is registered (ZzRoster).
const RIOT_RADIUS := 0.36

## Builds the picture for [param p_kind], with [param p_variant] picking among the commons.
func build(p_kind: StringName, p_variant: int) -> void:
	if p_kind == kind and p_variant == variant and _model != null:
		return

	kind = p_kind
	variant = p_variant

	if _model != null:
		_model.queue_free()
		_model = null

	_look = look_for(kind, variant)
	body_id = _look["body"]
	var scene := _scene(BODIES.get(body_id, ""))

	if scene == null:
		GSLog.warn(CHANNEL, "no zombie model; drawing a capsule", {"kind": String(kind), "body": String(body_id)})
		_model = _capsule()
		add_child(_model)
		_core.call(&"unbind_model")
		return

	_model = scene.instantiate() as Node3D
	add_child(_model)

	_skeleton = _model.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	_mesh = _model.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer

	if _anim == null:
		_anim = AnimationPlayer.new()
		_anim.name = "AnimationPlayer"
		_model.add_child(_anim)

	var own := _with_ual(body_id, _skeleton, _library_for(body_id, _skeleton))
	var library := ZzClipTurns.baked(kind, own, _look.get("clip_turns", {}))

	if library != null and not _anim.has_animation_library(&"zz"):
		var _added := _anim.add_animation_library(&"zz", library)

	_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

	# The kit faces +Z; this family's forward is -Z.
	var raw := _measure(_skeleton, _model, float(HEAD_TOP.get(body_id, 1.22)))
	_scale = float(_look["height"]) / maxf(raw, 0.01)
	var girth := float(_look["girth"])
	_model.basis = Basis(Vector3.UP, PI).scaled(Vector3(_scale * girth, _scale, _scale * girth))

	_index_bones()

	_mesh.mesh = ZzMeshCut.without_bones(_mesh.mesh as ArrayMesh, _mesh.skin, _skeleton, _look.get("cut", []))

	_mesh.material_override = _material_for(_look)
	_material = _mesh.material_override as ShaderMaterial
	# A zombie a long way off is not drawn at all: the far end of a street is where a horde
	# is thickest and where nobody can make one out.
	_mesh.visibility_range_end = lod.draw_range() if lod != null else 120.0
	_mesh.lod_bias = LOD_BIAS
	_mesh.visibility_range_end_margin = 10.0

	_shield = null
	for item: StringName in _look.get("wear", []):
		_wear(item)

	_core.call(&"bind_model", self, _skeleton, _anim, _mesh, _look, kind, variant, _scale, _shape_bones, _dead_bones)
	if _shield != null:
		_core.call(&"set_shield", _shield, ZzZombieHitboxes.shield_centre(RIOT_RADIUS, float(_look["height"])))
	_core.call(&"set_attack_anim", attack_anim)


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
	if _skeleton == null or _model == null:
		return Vector3.INF

	_core.call(&"limb_gone", limb)
	var joint := GSNpcGibs.sever(_skeleton, _model, "%s/%s" % [body_id, limb], limb, d, impulse)
	_fade_new_parts(limb, joint)
	_spray_walls(joint, impulse)
	return joint


## A limb that was gone before this machine saw the zombie: the stump alone.
func stump_limb(limb: StringName, d: Dictionary) -> Vector3:
	if _skeleton == null or _model == null:
		return Vector3.INF

	_core.call(&"limb_gone", limb)
	var joint := GSNpcGibs.sever(_skeleton, _model, "%s/%s" % [body_id, limb], limb, d, Vector3.ZERO, true)
	_fade_new_parts(limb, joint)
	return joint


## A pool where a crawler drags itself along; the drawing core says where and how often.
func _trail(at: Vector3) -> void:
	if is_inside_tree():
		var _pool := GSNpcGibs.add_pool(get_tree(), at, 0.2)


## A wet mark on the body where a shot landed (client only, pooled and capped by GSNpcGore.max_wounds).
func wound_at(world_point: Vector3, size := 0.09) -> void:
	if _skeleton != null and kind != &"":
		var _mark := GSNpcGibs.add_wound(_skeleton, world_point, size)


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
	match item:
		&"boils":
			for spot: Array in [[&"Abdomen", Vector3(0.14, 0.05, 0.18), 0.17], [&"Abdomen", Vector3(-0.2, 0.12, 0.12), 0.14],
					[&"Torso", Vector3(0.08, 0.12, 0.2), 0.15], [&"Torso", Vector3(-0.3, 0.24, -0.1), 0.15],
					[&"Abdomen", Vector3(0.22, -0.05, -0.12), 0.15], [&"Torso", Vector3(0.26, 0.12, -0.06), 0.11]]:
				_attach(spot[0], _sphere(float(spot[2]), Color("c4bf5a"), Color("2a2a00")), spot[1])
		&"neck_growth":
			_attach(&"Neck", _sphere(0.16, Color("b9a55a"), Color.BLACK), Vector3(0.17, 0.08, 0.02))
			_attach(&"Neck", _sphere(0.12, Color("a3904a"), Color.BLACK), Vector3(0.22, 0.22, -0.06))
			_attach(&"Torso", _sphere(0.15, Color("b9a55a"), Color.BLACK), Vector3(0.3, 0.26, -0.02))
		&"acid_mouth":
			# A throat swollen with what it spits, lit from inside: the one green light on a street.
			var sac := _sphere(0.15, Color("8fdc3a"), Color("3f8a0c"))
			sac.scale = Vector3(1.1, 0.9, 1.0)
			_attach(&"Neck", sac, Vector3(0.0, 0.0, 0.1))
			var mouth := _sphere(0.06, Color("b6ff5a"), Color("6cd018"))
			_attach(&"Head", mouth, Vector3(0.0, 0.12, 0.3))
			_drip = _make_drip()
			mouth.add_child(_drip)
		&"spikes":
			for i in 5:
				# Long and fanned wide: the leaper is met head on, crawling, so they must clear its head and shoulders.
				var cone := _cone(0.1, 0.62, Color("d8cdb0"))
				_attach(&"Torso", cone, Vector3(lerpf(-0.34, 0.34, float(i) / 4.0), 0.3 + 0.08 * float(i % 2), -0.3),
					Vector3(deg_to_rad(-45.0), 0.0, deg_to_rad(lerpf(55.0, -55.0, float(i) / 4.0))))
		&"red_eyes":
			_attach(&"Head", _sphere(0.04, Color("ff2010"), Color("ff1008")), Vector3(0.09, 0.26, 0.3))
			_attach(&"Head", _sphere(0.04, Color("ff2010"), Color("ff1008")), Vector3(-0.09, 0.26, 0.3))
		&"hood":
			var hood := _sphere(0.2, Color("262d3d"), Color.BLACK)
			hood.scale = Vector3(1.05, 1.0, 1.1)
			_attach(&"Head", hood, Vector3(0.0, 0.14, -0.05))
		&"gore":
			_attach(&"Hips", _sphere(0.13, Color("5a1010"), Color("1a0000")), Vector3(0.0, -0.05, 0.0))
		&"helmet":
			_attach(&"Head", ZzRiotGear.helmet(), Vector3(0.0, 0.32, -0.03))
		&"shield":
			_shield = ZzRiotGear.hang_shield(_skeleton)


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
## [method _draw_flags]. A pack's view overrides this and calls super.
func present(delta: float, anim: int, flags: int) -> void:
	_core.call(&"present", delta, anim, flags, lod_code, lod.offscreen_every if lod != null else 1)


func _draw_flags(flags: int) -> void:
	var burning := (flags & ZzZombieBody.FLAG_BURNING) != 0

	if burning and _fire == null:
		_fire = _make_fire()
		add_child(_fire)
	if _fire != null:
		_fire.emitting = burning

	var startled := (flags & ZzZombieBody.FLAG_STARTLED) != 0 or (flags & ZzZombieBody.FLAG_ENRAGED) != 0

	if startled and _eyes == null:
		_eyes = OmniLight3D.new()
		_eyes.light_color = Color(1.0, 0.15, 0.1)
		_eyes.omni_range = 2.5
		_eyes.light_energy = 1.2
		_eyes.position = Vector3(0.0, float(_look["height"]) * 0.92, -0.2)
		add_child(_eyes)
	if _eyes != null:
		_eyes.visible = startled

	var worn := _mesh.material_override as ShaderMaterial if _mesh != null else null

	if worn != null and kind == &"brute":
		var enraged := (flags & ZzZombieBody.FLAG_ENRAGED) != 0
		worn.set_shader_parameter(&"flash", 0.6 if enraged else 0.0)


# Dying

## Starts the fall: [param reaction] is a gs-player-char reaction id the server picked
## (`GSPlayerDeath`), [param push] the shot's direction scaled by its strength, [param seed] the
## death's own number. Animated by the drawing core, not physical.
func die(reaction: StringName, push: Vector3, seed: int) -> void:
	if not _death.is_empty():
		return

	var region := int(_core.call(&"read", &"last_region"))
	_death = {"reaction": reaction, "push": push, "seed": seed, "region": region}
	_death_from = transform

	# The kit's death clip falls backwards, so it is turned to have its back to where the shot was going: every
	# reaction falls away from the gun. A shot leg gives way under it: that one folds toward the gun.
	var yaw_to := rotation.y
	var away := Vector3(push.x, 0.0, push.z)
	if away.length() > 0.05:
		yaw_to = atan2(away.x, away.z) + (PI if region == 4 else 0.0)

	if _drip != null:
		_drip.emitting = false

	# A heavy blast to the chest at full gore tears the upper body off at the waist: head, arms and ribs go as one gib.
	if region == 2 and reaction == &"power_launch" and GSNpcGore.level >= 3 and push.length() > 0.05:
		sever_limb(&"torso", TORSO_GIB, push.normalized() * clampf(push.length(), 1.5, 4.0))

	_core.call(&"die", reaction, push, seed, _death_from, yaw_to)


func _make_fire() -> CPUParticles3D:
	var fire := CPUParticles3D.new()
	fire.name = "Fire"
	fire.amount = 24
	fire.lifetime = 0.6
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fire.emission_box_extents = Vector3(0.25, float(_look["height"]) * 0.4, 0.25)
	fire.position = Vector3(0.0, float(_look["height"]) * 0.5, 0.0)
	fire.direction = Vector3.UP
	fire.spread = 15.0
	fire.initial_velocity_min = 1.0
	fire.initial_velocity_max = 2.5
	fire.gravity = Vector3(0.0, 2.0, 0.0)
	fire.scale_amount_min = 0.15
	fire.scale_amount_max = 0.35
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.4)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.albedo_color = Color(1.0, 0.55, 0.12, 0.85)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	quad.material = material
	fire.mesh = quad
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.8, 0.3, 1.0))
	gradient.set_color(1, Color(0.6, 0.1, 0.0, 0.0))
	fire.color_ramp = gradient
	return fire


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
