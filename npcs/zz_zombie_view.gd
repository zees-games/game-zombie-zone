extends "zz_zombie_view_hits.gd"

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
	_hunch = float(_look.get("hunch", 0.0))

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
	_floor = null
	for item: StringName in _look.get("wear", []):
		_wear(item)

	_clip = &""
	_play(&"idle", 1.0)


## Looks up the bones the animation and the hit reactions drive, and the shapes a look bends.
func _index_bones() -> void:
	_bones.clear()
	for bone in [&"Abdomen", &"Torso", &"Neck", &"Head", &"Hips", &"Tongue1", &"Tongue2", &"Tongue3", &"BottomMouth"]:
		_bones[bone] = _skeleton.find_bone(String(bone))

	_limbs.clear()
	_legs.clear()
	_arm_joints.clear()
	_forget_native_feet()
	_plant.reset()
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

	_note_limb(limb)
	var joint := GSNpcGibs.sever(_skeleton, _model, "%s/%s" % [body_id, limb], limb, d, impulse)
	_fade_new_parts(limb, joint)
	_spray_walls(joint, impulse)
	return joint


## A limb that was gone before this machine saw the zombie: the stump alone.
func stump_limb(limb: StringName, d: Dictionary) -> Vector3:
	if _skeleton == null or _model == null:
		return Vector3.INF

	_note_limb(limb)
	var joint := GSNpcGibs.sever(_skeleton, _model, "%s/%s" % [body_id, limb], limb, d, Vector3.ZERO, true)
	_fade_new_parts(limb, joint)
	return joint


func _trail(at: Vector3) -> void:
	if _speed < 0.25 or not is_inside_tree():
		return
	if _trail_from == Vector3.INF or at.distance_to(_trail_from) > 0.8:
		_trail_from = at
		var _pool := GSNpcGibs.add_pool(get_tree(), at, 0.2)


func _note_limb(limb: StringName) -> void:
	if String(limb).begins_with("leg"):
		_legs_gone += 1


## A wet mark on the body where a shot landed (client only, pooled and capped by GSNpcGore.max_wounds).
func wound_at(world_point: Vector3, size := 0.09) -> void:
	if _skeleton != null and kind != &"":
		var _mark := GSNpcGibs.add_wound(_skeleton, world_point, size)


func restore_limbs() -> void:
	_legs_gone = 0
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
			_shield = ZzRiotGear.new(_skeleton, maxf(_scale, 0.01), self, float(_look["height"]))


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

## The locomotion style for a body moving at [param speed] m/s that was last in [param prior]; a
## look's [param gait] overrides [constant GAIT]. Hysteresis keeps a body at the edge from flickering.
static func gait_for(speed: float, prior: StringName, gait: Dictionary = {}) -> StringName:
	var below := float(gait.get("shamble_below", GAIT["shamble_below"]))
	var from := float(gait.get("run_from", GAIT["run_from"]))

	if speed < below:
		return GAIT_SHAMBLE
	if speed >= from:
		return GAIT_RUN

	return prior


## Per second, how fast the kneel of a ground strike comes on.
const ZzMeshCut := preload("zz_mesh_cut.gd")
const ZzClipTurns := preload("zz_clip_turns.gd")
const KNEEL_RATE := 4.0
## Seconds presented: what the looping poses swing on, so a pose is the same on every box.
var _shown := 0.0

## One frame: the clip for [param anim], the pose over it, and the flags drawn.
func present(delta: float, anim: int, flags: int) -> void:
	if _model == null:
		return

	_frame += 1
	_shown += delta
	var at := global_position
	_track_motion(at, delta)

	if anim == ZzZombieBody.Anim.DEAD and _death.is_empty():
		die(&"limp", Vector3.ZERO, variant)

	var striking := anim == ZzZombieBody.Anim.ATTACK or anim == ZzZombieBody.Anim.STRIKE_DOWN
	var prior := _strike_phase
	_kneel = move_toward(_kneel, 1.0, delta * KNEEL_RATE) if anim == ZzZombieBody.Anim.STRIKE_DOWN or anim == ZzZombieBody.Anim.PIN else 0.0
	_pick_base_clip(anim)
	_advance_strike(striking, delta)

	var overrides: Dictionary = _look.get("clips", {})
	_want_clip = overrides.get(_want_clip, _want_clip)

	# No legs: it drags itself on its arms and leaves a trail.
	if _legs_gone >= 2 and anim != ZzZombieBody.Anim.DEAD and (_want_clip == &"walk" or _want_clip == &"run" or _want_clip == &"run_arms" or _want_clip == &"idle" or _want_clip == &"ual_idle"):
		_want_clip = &"crawl"
		_trail(at)

	# A new swing starts its clip over, so the swing's frames follow the brain's swing.
	# A downed-survivor strike is posed by hand over whatever clip is playing: restarting that clip each swing popped the bones.
	if striking and anim != ZzZombieBody.Anim.STRIKE_DOWN and _strike_phase < prior and _anim != null and _anim.has_animation(_qualified(_want_clip)):
		_clip = &""

	_pace_to_ground()
	var shambling := _want_clip == &"walk" and _gait == GAIT_SHAMBLE and anim != ZzZombieBody.Anim.IDLE
	_shamble = move_toward(_shamble, 1.0 if shambling else 0.0, delta * 3.0)
	# The legs take hold at once when the body sets off (a foot half on the clip, half on the floor, skates through the blend)
	# and let go with the shamble.
	_swap_for_real_clip(anim, striking, overrides)
	_pick_reaction_clip(delta, anim, striking)
	_carry_legs(shambling, delta)
	_prior_anim = anim

	var clip := _want_clip
	var rate := _want_rate
	_rate = rate
	_play(clip, rate)

	var every := _lod_every(at)
	_owed += delta
	_flinch = maxf(_flinch - delta * 4.0, 0.0)

	# Before the pose: a body is put on the floor for where it is this frame, not where its fall had it last.
	if anim == ZzZombieBody.Anim.DEAD:
		_dead_for = maxf(_dead_for, 0.0) + delta
		_present_death(delta)

	# The bones are written only on a frame the clip was evaluated: the overrides go on top of
	# the clip's pose, so writing them again over last frame's result would stack them.
	if (_frame + (variant & 3)) % every == 0:
		_advance_clip(clip, rate)
		_owed = 0.0
		_pose(anim)

	_draw_flags(flags)


## Speed, velocity and climb rate of the body, smoothed, from where it stood last frame.
func _track_motion(at: Vector3, delta: float) -> void:
	if _last_at != Vector3.INF and delta > 0.0:
		var moved := Vector2(at.x - _last_at.x, at.z - _last_at.z).length() / delta
		var along := Vector3(at.x - _last_at.x, 0.0, at.z - _last_at.z) / delta
		# A body that starts to move from rest takes its measured velocity at once: easing up from zero made the planted
		# feet's stride too short for the first few frames and they skated.
		var ease_in := 1.0 if _speed < START_SPEED and moved > START_SPEED else clampf(delta * 8.0, 0.0, 1.0)
		_speed = lerpf(_speed, moved, ease_in)
		_velocity = _velocity.lerp(along, ease_in)
		_stride_phase += moved * delta / _cycle_metres()
		_climb = lerpf(_climb, (at.y - _last_y) / delta, clampf(delta * 10.0, 0.0, 1.0))
		var rising := _climb > LADDER_RISE_MIN and _climb < LADDER_RISE_MAX and _speed < LADDER_FLAT_MAX
		_rising_for = _rising_for + delta if rising else 0.0
		var airborne := not rising and absf(_climb) > maxf(JUMP_RATE, JUMP_SLOPE * _speed)
		_airborne_for = _airborne_for + delta if airborne else 0.0
	_last_at = at
	_last_y = at.y


## The clip and rate the brain's state asks for, adjusted by how the body really moves.
func _pick_base_clip(anim: int) -> void:
	var wanted: Array = CLIPS.get(anim, CLIPS[ZzZombieBody.Anim.IDLE])
	_want_clip = wanted[0]
	_want_rate = float(wanted[1])
	var moving := false

	# A moving zombie whose state says idle (a mirror between states) walks rather than slides.
	if (anim == ZzZombieBody.Anim.IDLE or anim == ZzZombieBody.Anim.RAGE) and _speed > 0.6:
		_want_clip = &"walk"
		_want_rate = 1.0
		moving = true

	# Walking, shambling and running are told apart by how fast the body really moves, not by the
	# brain's state: a chase at 2 m/s is still a shamble, and a run cycle slowed to fit is the
	# "weird running" the players saw.
	if moving or anim == ZzZombieBody.Anim.WALK or anim == ZzZombieBody.Anim.RUN or anim == ZzZombieBody.Anim.SHAMBLE:
		if _speed > 0.2:
			_gait = gait_for(_speed, _gait, _look.get("gait", {}))
			_want_clip = &"walk" if _gait == GAIT_SHAMBLE else &"run_arms"
		elif anim == ZzZombieBody.Anim.RUN:
			_want_clip = &"walk"
			_gait = GAIT_SHAMBLE

	# Off the ground and going up or falling fast: a leap, a drop from a ledge.
	if anim != ZzZombieBody.Anim.DEAD and anim != ZzZombieBody.Anim.LEAP and _airborne_for > JUMP_AFTER:
		_want_clip = &"jump_idle"

	# A common lunging while it runs swings on the move.
	if anim == ZzZombieBody.Anim.ATTACK and _speed > 1.5:
		_want_clip = &"attack_run"
	elif anim == ZzZombieBody.Anim.ATTACK and kind == &"common" and (attack_anim == 2 or (attack_anim == 0 and (variant & 8) != 0)):
		_want_clip = &"attack_idle"

	# On a ladder the legs and arms are posed by hand ([method _pose_climb]) over the idle clip.
	if _on_ladder(anim):
		_want_clip = &"idle"
		_want_rate = 1.0
		_shamble = 0.0


func _on_ladder(anim: int) -> bool:
	return _rising_for > LADDER_AFTER and anim != ZzZombieBody.Anim.DEAD and anim != ZzZombieBody.Anim.LEAP


## Runs the swing's clock while striking and gives each body its own tempo.
func _advance_strike(striking: bool, delta: float) -> void:
	if striking:
		_strike_t += delta
		_strike_phase = fposmod(_strike_t / SWING_PERIOD, 1.0)
		# Attack variety: a body's own tempo, so a crowd does not swing in step.
		_want_rate *= 0.9 + 0.1 * float(variant & 7) / 3.5
	else:
		_strike_t = 0.0
		_strike_phase = 0.0


## Sets the playback rate of a walk or run from the ground speed, so a planted foot stands still.
func _pace_to_ground() -> void:
	var clip := _want_clip
	_paced = false
	if clip == &"walk" or clip == &"run" or clip == &"run_arms" or clip == &"crawl":
		var natural := float(NATURAL_PACE[clip])
		natural *= float(_look["height"]) / 1.75
		if _speed > 0.2 and _want_rate > 0.0:
			if clip == &"walk" and _gait == GAIT_SHAMBLE:
				var sh := _shamble_of()
				# A planted foot must stand still on the ground, so stride times rate equals the ground speed:
				# short steps are taken quicker, and the stride lengthens where the rate would pass its cap.
				natural = 1.8 * float(_look["height"]) / 1.75 if _ual else natural
				var real := _anim != null and _anim.has_animation(_qualified(&"ual_zombie_walk"))
				# The real walk reads small below a 0.6 stride, so it takes a lower floor and a lower rate cap.
				var cap := float(sh["cadence"]) * (1.3 if real else (1.6 if kind == &"common" else 1.0))
				_stride = 1.0 if real else clampf(_speed / (natural * cap), float(sh["swing"]), 1.0)
				_want_rate = clampf(_speed / (natural * _stride), 0.35, cap)
			else:
				_want_rate = clampf(_speed / natural, 0.7, 1.8)
			_paced = true


## Swaps a generic clip for the real animation-library one when the body has it.
func _swap_for_real_clip(anim: int, striking: bool, overrides: Dictionary) -> void:
	_ual = false

	# The free scratch bows to the floor (its hand works the ground): right over a body that is down, a hunch on a
	# standing target, which gets the upright made swing instead.
	var upright := STAND_FOR.has(_want_clip) and anim != ZzZombieBody.Anim.PIN and anim != ZzZombieBody.Anim.STRIKE_DOWN \
		and _legs_gone < 2

	if UAL_FOR.has(_want_clip) and _has(UAL_FOR[_want_clip]) and not upright:
		_want_clip = UAL_FOR[_want_clip]
		# Each body keeps its own tempo (plus or minus 15%) so a crowd does not sway together, but not on a walk or run
		# paced to the ground: there the rate is what keeps a planted foot still, and the body's own start phase
		# already keeps a crowd out of step.
		if not _paced:
			_want_rate *= 0.85 + 0.3 * float((variant >> 3) & 15) / 15.0
		_ual = true

		if striking and _want_clip == &"ual_zombie_scratch":
			# The free scratch clip is 1.8 s: played at this rate one swing is one whole windup, strike and recovery.
			_want_rate = 1.8 / SWING_PERIOD

		# A slow run is the jog: the sprint clip's stride at 3 m/s is a skid.
		var jog_below := JOG_BELOW * (JOG_KEEP if _clip == &"ual_jog" else 1.0) * float(_look["height"]) / 1.75
		if _want_clip == &"ual_sprint" and _speed > 0.2 and _speed < jog_below and _has(&"ual_jog"):
			_want_clip = &"ual_jog"
			_want_rate = clampf(_speed / (JOG_NATURAL * float(_look["height"]) / 1.75), 0.7, 1.5)

	if upright and _has(STAND_FOR[_want_clip]):
		_want_clip = STAND_FOR[_want_clip]

	# A stalking crouch (not a crawler's or a leaper's, which crawl all the time) is the real squat walk.
	if anim == ZzZombieBody.Anim.CROUCH and _want_clip == &"crawl" and overrides.get(&"walk", &"") != &"crawl" and _has(&"ual_crouch_walk"):
		_want_clip = &"ual_crouch_walk"
		_want_rate = clampf(_speed / (CROUCH_NATURAL * float(_look["height"]) / 1.75), 0.5, 1.6) if _speed > 0.2 else 1.0


## A bullet's flinch and a rise from the ground take over the clip for a moment.
func _pick_reaction_clip(delta: float, anim: int, striking: bool) -> void:
	_hit_left = maxf(_hit_left - delta, 0.0)
	_rise_left = maxf(_rise_left - delta, 0.0)

	# A shot leg knocks a standing body down: the fall plays quick and holds, then the same get-up as a sitter's.
	if _down_left > 0.0:
		_down_left = maxf(_down_left - delta, 0.0)
		if anim != ZzZombieBody.Anim.DEAD and _has(&"death"):
			_want_clip = &"death"
			_want_rate = 2.0
			if _down_left <= 0.0 and _has(&"ual_lay_to_idle"):
				_rise_left = _anim.get_animation(_qualified(&"ual_lay_to_idle")).length

	# A bullet's flinch on a standing body is a short hit clip.
	if _hit_left > 0.0 and _down_left <= 0.0 and _speed < 0.6 and anim != ZzZombieBody.Anim.DEAD and not striking \
			and _has(&"ual_hit_head") and _has(&"ual_hit_chest"):
		var pick := hit_variant(_hit_head, _hit_count + variant)
		_want_clip = pick[0] if _has(pick[0]) else &"ual_hit_chest"
		_want_rate = float(pick[1])

	# A killed body falls by one of the clips (the kit's, the library's death or its knockback), by the death's own seed.
	if anim == ZzZombieBody.Anim.DEAD and not _death.is_empty():
		var fall := death_clip(StringName(_death.get("reaction", &"limp")), int(_death.get("seed", 0)), int(_death.get("region", 0)))
		if _has(fall):
			_want_clip = fall
			# The library's death starts slowly: at its own rate a shot body stands there for half a second.
			_want_rate = 1.6 if fall == &"ual_death" else 1.0

	# Getting up from sitting, feeding or lying: the lay-to-idle clip, if it stands still while it plays.
	if _rise_left > 0.0 and _speed < 0.6 and _has(&"ual_lay_to_idle") and not striking and anim != ZzZombieBody.Anim.DEAD:
		_want_clip = &"ual_lay_to_idle"
		_want_rate = 1.0

	if (_prior_anim == ZzZombieBody.Anim.SIT or _prior_anim == ZzZombieBody.Anim.FEED or _prior_anim == ZzZombieBody.Anim.CRY) \
			and anim != _prior_anim and _has(&"ual_lay_to_idle"):
		_rise_left = _anim.get_animation(_qualified(&"ual_lay_to_idle")).length


## Level of detail: how often this one is advanced, by where it is from the camera.
func _lod_every(at: Vector3) -> int:
	var every := 1

	if _death.is_empty():
		if lod_code >= 0 and lod != null and not _own_lod:
			var lit := lod.shadowed_coded(lod_code)
			if _mesh != null and lit != _shadowed:
				_shadowed = lit
				_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lit \
						else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			return lod.every_coded(lod_code)
		if lod == null or _own_lod:
			_own_lod = true
			lod = lod if lod != null else ZzZombieLod.new()
			lod.refresh(get_viewport().get_camera_3d() if is_inside_tree() else null)
		every = lod.every(at)
		if _mesh != null:
			var shadowed := lod.shadowed(at)
			if shadowed != _shadowed:
				_shadowed = shadowed
				_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadowed \
						else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return every


## Steps the clip by the time owed, holding a one-shot clip's last frame.
func _advance_clip(clip: StringName, rate: float) -> void:
	if _anim == null or not _anim.has_animation(_qualified(clip)):
		return

	var length := _anim.current_animation_length
	var looping := LOOPING.has(clip)

	if not looping and _anim.current_animation_position + _owed * rate >= length - 0.01:
		# A one-shot clip holds its last frame; evaluated there rather than stepped past
		# the end, where the player stops and nothing writes the pose again.
		_anim.seek(maxf(length - 0.01, 0.0), true)
	else:
		# A lunge swings its arms in its own time, whatever its legs do.
		_anim.advance(_stride_advance(length) if _running and clip != &"attack_run" else _owed * rate)


func _play(clip: StringName, _rate: float) -> void:
	if _anim == null or clip == _clip:
		return

	var name := _qualified(clip)

	if not _anim.has_animation(name):
		return

	# A hit clip keys no legs, so they stay as the clip before it left them: that clip picks up from the phase it left, not from its own.
	var hit_ends := String(_clip).begins_with("ual_hit") and LOOPING.has(clip)
	var leaving := _anim.current_animation_position / maxf(_anim.current_animation_length, 0.01) if String(clip).begins_with("ual_hit") else _resume_phase
	_resume_phase = leaving
	_clip = clip
	_anim.play(name, 0.15)

	# play() leaves the position where the last clip ended until the next evaluation, so a repeated swing was read as already over and held its last frame.
	if not LOOPING.has(clip):
		_anim.seek(0.0, true)

	# A looping real clip starts at this body's own phase, not at frame zero with its neighbours.
	if LOOPING.has(clip) and String(clip).begins_with("ual_"):
		_anim.seek(fposmod(float(variant) * 0.618034, 1.0) * _anim.current_animation_length, true)
	if hit_ends:
		_anim.seek(_resume_phase * _anim.current_animation_length, true)
	if _running and clip != &"attack_run":
		_anim.seek(_clip_phase() * _anim.current_animation_length, true)


## The kind's shape and stance over whatever the clip is doing: its bones' scales, a hunch, the
## tongue, a scream's open jaw, and a flinch when it is hit. Written straight onto the bones.
func _pose(anim: int) -> void:
	if _skeleton == null:
		return

	var shapes := _dead_bones if anim == ZzZombieBody.Anim.DEAD else _shape_bones

	for index: int in shapes:
		_skeleton.set_bone_pose_scale(index, shapes[index])

	var hunch := _hunch

	if anim == ZzZombieBody.Anim.DEAD:
		hunch = 0.0

	# A severed limb's collapsed bone: the clip wrote its scale back this frame.
	for gone: int in _skeleton.get_meta(GSNpcGibs.COLLAPSED, []):
		_skeleton.set_bone_pose_scale(gone, Vector3.ONE * 0.001)

	var spine: int = _bones.get(&"Torso", -1)

	if hunch > 0.0 and spine >= 0:
		_skeleton.set_bone_pose_rotation(spine, Quaternion(Vector3.RIGHT, hunch * 0.6) * _skeleton.get_bone_pose_rotation(spine))

	var head: int = _bones.get(&"Head", -1)

	if (_shamble > 0.01 or _legs_held > 0.01) and anim != ZzZombieBody.Anim.DEAD:
		_gait_over_clip(anim == ZzZombieBody.Anim.WALK or anim == ZzZombieBody.Anim.RUN or anim == ZzZombieBody.Anim.SHAMBLE)
		_step_legs()
	else:
		_stand_legs(anim in STANDING_ANIMS and _clip != &"crawl")

	if anim == ZzZombieBody.Anim.STRIKE_DOWN:
		_pose_ground_strike()
	elif anim == ZzZombieBody.Anim.ATTACK and _look.get("clips", {}).get(&"attack", &"") == &"crawl":
		_pose_lunge()
	elif anim == ZzZombieBody.Anim.PIN:
		_pose_held()
	elif anim == ZzZombieBody.Anim.LEAP:
		_pose_leap()
	elif anim == ZzZombieBody.Anim.TONGUE:
		_pose_reel()
	elif anim == ZzZombieBody.Anim.GRAB:
		_pose_reach()

	if _on_ladder(anim):
		_pose_climb()

	if head >= 0 and anim != ZzZombieBody.Anim.DEAD:
		var loll := 0.18 * sin(_shown * 1.3 + float(variant))
		_skeleton.set_bone_pose_rotation(head, Quaternion(Vector3.FORWARD, loll) * _skeleton.get_bone_pose_rotation(head))

	_open_jaw(anim)

	# A flinch: the chest snaps back from the hit and comes back over a quarter of a second.
	if _flinch > 0.0:
		var snap := sin(_flinch * PI) * 0.45

		if spine >= 0:
			_skeleton.set_bone_pose_rotation(spine, Quaternion(Vector3(-1.0, 0.0, _flinch_side * 0.4).normalized(), snap) * _skeleton.get_bone_pose_rotation(spine))
		if head >= 0:
			# Only a head hit throws the head: on any other it nods against the chest's snap, or the two read alike.
			var whip := 1.7 if _flinch_region == 1 else -0.5
			_skeleton.set_bone_pose_rotation(head, Quaternion(Vector3.RIGHT, -snap * whip) * _skeleton.get_bone_pose_rotation(head))
		_flinch_limb(snap)

	_hands_to_floor(anim)

	_settle_gear(anim == ZzZombieBody.Anim.DEAD)


## The shamble, the run's lean and ([param tucked]) the arms at the ribs, over the clip's pose.
# native-twin: GSSimZombieLegs.gait
func _gait_over_clip(tucked: bool) -> void:
	if _gait_native():
		_native_gait(tucked)
		return
	if _shamble > 0.01:
		_pose_shamble()
	if _running:
		_lean_run()
	if tucked:
		_tuck_arms()


## Pulls a limb bone's pose back toward its rest by [param keep] (1 leaves the clip's swing alone).
func _damp(bone: String, keep: float) -> void:
	var index: int = _limbs.get(bone, -1)

	if index >= 0:
		var rest := _skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
		_skeleton.set_bone_pose_rotation(index, rest.slerp(_skeleton.get_bone_pose_rotation(index), keep))


## The shamble over the walk clip: stooped, head hung and lolling, short uneven steps with one foot
## dragged, the torso and hips rolling with each step. Numbers are per look ([constant SHAMBLE]).
var _ual := false
## Metres a second each paced clip covers at rate 1 for a 1.75 m body.
const NATURAL_PACE := {&"walk": 1.3, &"run": 5.0, &"run_arms": 5.0, &"crawl": 1.2}
## The clip's rate was set from the ground speed this frame (_pace_to_ground), so a planted foot stands still.
var _paced := false
var _prior_anim := -1


func _pose_shamble() -> void:
	var k := _shamble
	var n := _shamble_of()
	var length := maxf(_anim.current_animation_length, 0.01) if _anim != null else 1.0
	var phase := (_anim.current_animation_position / length) if _anim != null else 0.0
	var roll := sin(phase * TAU)
	var drag := ".L" if (variant & 2) != 0 else ".R"
	var reach := (variant & 1) != 0
	var swing := lerpf(1.0, _stride, k)

	# Legs first: the stride matched to the ground speed, so a planted foot holds still.
	for side in [".L", ".R"]:
		_damp("UpperLeg" + side, swing)
		_damp("LowerLeg" + side, 1.6)

	_pitch(&"Abdomen", 0.8 * float(n["stoop"]) * k)
	_pitch(&"Torso", float(n["stoop"]) * k)
	_pitch(&"Head", float(n["head"]) * k)

	var torso: int = _bones.get(&"Torso", -1)

	if torso >= 0:
		_roll_index(torso, roll * float(n["sway"]) * k)

	var hips: int = _bones.get(&"Hips", -1)

	if hips >= 0:
		# Weight drops onto the good leg: a roll twice as fast as the stride's, off-centre toward it.
		var dip := float(n["hip"]) * (sin(phase * TAU + float(n["lurch"])) * 0.7 + 0.5 * (1.0 if drag == ".R" else -1.0)) * k
		# The clip does not key the hips, so a roll on the current pose would pile up every frame.
		_skeleton.set_bone_pose_rotation(hips, _skeleton.get_bone_rest(hips).basis.get_rotation_quaternion())
		_roll_index(hips, dip)

	var head: int = _bones.get(&"Head", -1)

	if head >= 0:
		_skeleton.set_bone_pose_rotation(head, Quaternion(Vector3.FORWARD, (0.3 * k) * sin(phase * TAU * 0.5 + float(variant))) * _skeleton.get_bone_pose_rotation(head))

	for side in [".L", ".R"]:
		_pitch_limb("UpperArm" + side, float(n["arms"] if reach else n["hang"]) * k)
		_pitch_limb("LowerArm" + side, (0.3 if reach else 0.1) * k)

	# The dragged leg: thigh trailing behind the body, shin hanging, toe scuffing.
	_pitch_limb("UpperLeg" + drag, -0.2 * k)
	_pitch_limb("LowerLeg" + drag, float(n["trail"]) * k * (0.75 + 0.25 * roll))
	_pitch_limb("Foot" + drag, 0.3 * k)


## A crawler's swing: a lunge of the chest and both arms onto the landing frame.
func _pose_lunge() -> void:
	var hit := _strike_curve()
	_pitch(&"Torso", 0.35 * hit)

	for side in [&".L", &".R"]:
		_pitch(StringName("UpperArm" + side), 0.9 * hit)


## A special holding a survivor, posed from the rest stance and eased in from what the clip was doing.
func _pose_held() -> void:
	var before := _snapshot_pose() if _kneel < 1.0 else []
	_all_to_rest()
	_pose_hold()

	if not before.is_empty():
		_ease_pose(before, _kneel)


## A special holding a survivor: the rider grips the head with its legs wrapped and rocks, the ram
## slams both fists down, the strangler squeezes, every other (the leaper's pounce) claws.
func _pose_hold() -> void:
	var t := _shown + float(variant)

	if kind == &"rider":
		_pitch(&"Torso", 0.25 + 0.12 * sin(t * 5.0))

		for side in [&".L", &".R"]:
			_pitch(StringName("UpperLeg" + side), 1.2)
			_pitch(StringName("LowerLeg" + side), -1.0)
			_pitch(StringName("UpperArm" + side), 2.5 + 0.25 * sin(t * 9.0))
	elif kind == &"strangler":
		_pitch(&"Torso", 0.2)

		for side in [&".L", &".R"]:
			_pitch(StringName("UpperArm" + side), 1.5 + 0.1 * sin(t * 7.0))
	elif kind == &"ram":
		var slam := maxf(sin(t * 6.0), 0.0)
		_pitch(&"Torso", 0.7 * slam)

		# Fists up over the head and down onto the survivor's shoulders (1.1 is forward and down), not
		# down at its own sides, which the rendered hold showed as arms that never touched anybody.
		for side in [&".L", &".R"]:
			_pitch(StringName("UpperArm" + side), 2.4 - 1.3 * slam)
	else:
		_pitch(&"Torso", 0.6)

		# Claws raking the shoulders and neck it is clinging to: arms forward and a little down,
		# not reaching on past the survivor to the ground (1.9 - 1.3 swung them there; the leaper's arms are long).
		for i in 2:
			var swipe := maxf(sin(t * 11.0 + float(i) * PI), 0.0)
			_pitch(StringName("UpperArm" + (&".L" if i == 0 else &".R")), 1.2 - 0.6 * swipe)


## The strangler's tongue out: hands over hands hauling the line in.
func _pose_reel() -> void:
	var t := _shown + float(variant)
	_pitch(&"Torso", -0.12)

	for i in 2:
		var pull := 0.5 + 0.5 * sin(t * 6.0 + float(i) * PI)
		_pitch(StringName("UpperArm" + (&".L" if i == 0 else &".R")), 0.8 + 0.8 * pull)


## Airborne: arms thrown forward, knees tucked, chest leaning in.
func _pose_leap() -> void:
	_pitch(&"Torso", 0.3)

	for side in [&".L", &".R"]:
		_pitch(StringName("UpperArm" + side), 2.0)
		_pitch(StringName("UpperLeg" + side), 0.7)
		_pitch(StringName("LowerLeg" + side), -1.0)


## Hand over hand up a ladder, paced by the height climbed: one arm reaches overhead as the other pulls down, and the
## leg opposite the reaching arm comes up.
func _pose_climb() -> void:
	var phase := fposmod(_last_y / LADDER_CYCLE, 1.0) * TAU
	_pitch(&"Torso", 0.15)

	for side: String in [".L", ".R"]:
		var reach := sin(phase if side == ".L" else phase + PI)
		_pitch(StringName("UpperArm" + side), 2.3 + 0.5 * reach)
		_pitch(StringName("LowerArm" + side), 0.35 - 0.3 * reach)
		_pitch(StringName("UpperLeg" + side), 0.75 - 0.55 * reach)
		_pitch(StringName("LowerLeg" + side), -1.1 + 0.6 * reach)


## A crawler holding an ankle: the near arm hooked out and pulling, the other clawing.
func _pose_reach() -> void:
	var t := _shown + float(variant)
	_pitch(&"Torso", 0.25)
	_pitch(&"UpperArm.L", 1.6 + 0.4 * sin(t * 4.0))
	_pitch(&"UpperArm.R", 1.0 + 0.5 * sin(t * 4.0 + PI))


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
## death's own number. Animated, not physical: see [method _present_death].
func die(reaction: StringName, push: Vector3, seed: int) -> void:
	if not _death.is_empty():
		return

	_death = {"reaction": reaction, "push": push, "seed": seed, "t": 0.0, "region": _last_region}
	_death_from = transform
	var flat := Vector3(push.x, 0.0, push.z)

	# The kit's death clip falls backwards, so it is turned to have its back to where the shot
	# was going: every reaction falls away from the gun. They differ in how: thrown, stepped
	# back, slid, folded (see [method _present_death]). The kit has no fall onto the face, so
	# a face plant is the backward fall, quick and short.
	if flat.length() > 0.05:
		var away := flat.normalized()
		# A shot leg gives way under it: it folds toward the gun.
		_death["yaw_to"] = atan2(away.x, away.z) + (PI if _last_region == 4 else 0.0)
	else:
		_death["yaw_to"] = rotation.y

	if _drip != null:
		_drip.emitting = false

	_flinch = 0.0
	_down_left = 0.0

	# A heavy blast to the chest at full gore tears the upper body off at the waist: head, arms and ribs go as one gib.
	if _last_region == 2 and reaction == &"power_launch" and GSNpcGore.level >= 3 and push.length() > 0.05:
		sever_limb(&"torso", TORSO_GIB, push.normalized() * clampf(push.length(), 1.5, 4.0))


## The death's motion over the clip: a launch is an arc, a headshot a step back, a crumple a
## slow fold, and every one ends lying where the clip leaves it.
func _present_death(delta: float) -> void:
	var t := float(_death.get("t", 0.0)) + delta
	_death["t"] = t
	var reaction: StringName = _death.get("reaction", &"limp")
	var push: Vector3 = _death.get("push", Vector3.ZERO)
	var flat := Vector3(push.x, 0.0, push.z)
	var strength := clampf(flat.length(), 0.0, 3.0)
	var dir := flat.normalized() if flat.length() > 0.01 else Vector3.ZERO

	# Turn to fall the right way over the first fifth of a second.
	var turn := clampf(t / 0.2, 0.0, 1.0)
	var from_yaw := _death_from.basis.get_euler().y
	rotation.y = lerp_angle(from_yaw, float(_death["yaw_to"]), turn)

	match reaction:
		&"power_launch", &"headshot_launch":
			var air := 0.55 if reaction == &"power_launch" else 0.3
			var reach := (2.6 if reaction == &"power_launch" else 1.1) * maxf(strength, 0.6)
			var f := clampf(t / air, 0.0, 1.0)
			position = _death_from.origin + dir * reach * (1.0 - (1.0 - f) * (1.0 - f)) \
				+ Vector3(0.0, 4.0 * (0.9 if reaction == &"power_launch" else 0.35) * f * (1.0 - f), 0.0)
		&"crumple":
			position = _death_from.origin + dir * 0.15 * clampf(t / 0.4, 0.0, 1.0)
			if _anim != null:
				# A slow fold: only the kit's quick fall is slowed, the library's is slow enough to begin with.
				_anim.speed_scale = 0.75 if _clip == &"death" else 1.0
		&"face_plant":
			position = _death_from.origin + dir * 0.5 * clampf(t / 0.35, 0.0, 1.0)
			if _anim != null:
				_anim.speed_scale = 1.5
		_:
			position = _death_from.origin + dir * 0.35 * clampf(t / 0.3, 0.0, 1.0)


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
	return _dead_for


## The clip playing now, without the library's prefix; for a suite and a contact sheet.
func clip() -> StringName:
	return _clip


func describe() -> Dictionary:
	return {
		"kind": String(kind), "body": String(body_id), "variant": variant, "clip": String(_clip),
		"height": float(_look.get("height", 0.0)), "dead": _dead_for,
		"death": String(_death.get("reaction", "")),
	}
