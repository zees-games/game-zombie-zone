extends "zz_player_state.gd"

func _ready() -> void:
	controller = ZzController.new()
	controller.name = "Controller"
	controller.tick_rate = tick_rate
	# EXTERNAL even offline: the world owns the tick, which is the shape a dedicated server
	# needs and the one a predicting client replays.
	controller.drive = GSFpsController.Drive.EXTERNAL
	controller.tunables = tunables_for(config, null, slide_rules)
	controller.admin_abilities = true
	controller.extra_modes = [swim, ladder]
	add_child(controller)
	controller.simulated.connect(_on_simulated)
	controller.before_fn = _before_tick

	if samples_input:
		sampler = make_sampler(controller.tunables)
		register_actions(sampler)


## The sampler a screen's player is read through: touch (stick, look drag, buttons) on a phone.
static func make_sampler(p_tunables: GSFpsTunables) -> GSFpsSampler:
	return GSFpsTouchSampler.new(p_tunables) if GSPlatform.has_touch() else GSFpsSampler.new(p_tunables)


## Hands over the map's water, [param boxes] (empty: none), and the rules that tune it.
func set_water(boxes: Array[AABB], rules: ZzWaterRules) -> void:
	water = boxes
	water_native = null
	swim.volumes = boxes
	swim.swim_speed = rules.swim_speed if rules != null else 4.4

	if controller != null:
		controller.set_wade_scale(rules.wade_scale if rules != null else 0.8)

		if boxes.is_empty() and controller.motor != null and controller.state != null \
				and controller.state.mode == swim.mode_id:
			controller.motor.set_mode(controller.state, GSFpsState.Mode.AIR)

	air = rules.drown_seconds if rules != null else 12.0


func _before_tick(tick: int) -> void:
	var mech: Variant = mechanics_fn.call() if mechanics_fn.is_valid() else null

	if mech != null:
		mech.pose_at(tick)


## What the ground does to somebody standing on it: a lift or a swinging door carries them, in
## the state, because the next tick starts from `state.position`.
func _ride(tick: int, state: GSFpsState, mech: Object) -> void:
	if mech == null or state.mode != GSFpsState.Mode.GROUND or state.ground_id == 0:
		return

	var moved: Vector3 = mech.carry(state.ground_id, state.position, tick)

	if moved != Vector3.ZERO:
		state.position += moved
		global_position = state.position


## A map's push and gravity volumes, in the state so a replayed tick gives the server's answer. A push lifts the velocity along
## its direction to its speed (standing in it adds no more), a gravity volume scales the fall that tick's gravity took.
func _volume_forces(state: GSFpsState, mech: Object) -> void:
	if mech == null or state.mode == GSFpsState.Mode.NOCLIP:
		return

	var tunables := controller.tunables
	var push: Vector3 = mech.push_at(state.position, tunables.stand_height)

	if push != Vector3.ZERO:
		var dir := push.normalized()
		var along := state.velocity.dot(dir)

		if along < push.length():
			state.velocity += dir * (push.length() - along)

			if state.velocity.y > 0.0 and state.mode == GSFpsState.Mode.GROUND:
				controller.motor.set_mode(state, GSFpsState.Mode.AIR)

	var scale: float = mech.gravity_at(state.position, tunables.stand_height)

	if scale != 1.0 and state.mode == GSFpsState.Mode.AIR:
		state.velocity.y += tunables.gravity * (1.0 - scale) / float(maxi(tick_rate, 1))


## Once per simulated tick, after the move, a replay's included: into the water at the waist,
## and the wading slowdown while the feet are wet and the waist is not.
func _on_simulated(tick: int, state: GSFpsState) -> void:
	if controller.motor == null:
		return

	# The map's mechanics once per tick for the ride, the volumes and the ladders (was a Callable call each).
	var mech: Object = mechanics_fn.call() if mechanics_fn.is_valid() else null
	_ride(tick, state, mech)
	if mech != null:
		ladder.volumes = mech.ladder_boxes()
	# Without the lane every volume is asked, as if all were near.
	var near: int = after_move.near(mech, state.position, controller.tunables, swim, ladder) if after_move != null else AfterMove.ALL
	if near & AfterMove.FORCES:
		_volume_forces(state, mech)
	_downed_tick(state)
	if near & AfterMove.WATER:
		swim.update(controller.motor, state)
	var cmd := controller.current_command
	if cmd != null and near & AfterMove.LADDERS:
		var view := GSFpsMotor._view_basis(state.yaw, 0.0)
		var intent: Vector3 = view.right * cmd.move.x + view.forward * cmd.move.y
		ladder.wish = Vector3(intent.x, 0.0, intent.z).normalized()
	ladder.update(controller.motor, state)
	water_level = level_at(state.position, eye_position()) if near & AfterMove.WATER else WaterLevel.NONE
	submerged = water_level == WaterLevel.EYES
	# Waist-deep water too shallow to float in is waded too (GSFpsSwimMode.has_room_to_float).
	var wading := water_level != WaterLevel.NONE and state.mode != swim.mode_id
	var has := controller.motor.has_modifier(state, ZzController.WADING)

	if wading and not has:
		var _on := controller.motor.add_modifier(state, ZzController.WADING)
	elif not wading and has:
		var _off := controller.motor.remove_modifier(state, ZzController.WADING)


## A downed survivor who may not crawl with what they hold is rooted (BUSY: no move, no jump), on
## every end that simulates them; the modifier is taken off again once they may, or are up.
func _downed_tick(state: GSFpsState) -> void:
	var speed := Vector2(state.velocity.x, state.velocity.z).length()
	_crawl_ticks = CRAWL_HOLD_TICKS if is_down() and speed > CRAWL_SPEED_MIN else maxi(_crawl_ticks - 1, 0)
	var root := is_down() and not can_crawl_now()
	var has := controller.motor.has_modifier(state, ZzController.BUSY)

	if root and not has:
		_rooted = controller.motor.add_modifier(state, ZzController.BUSY)
	elif _rooted and not root:
		_rooted = false

		if has:
			var _free := controller.motor.remove_modifier(state, ZzController.BUSY)


## One tick of breath, from the level the last tick ended at. Returns the damage owed, in health
## per second times [param delta]: 0 while there is air. [param rules] says how long a breath is.
func breathe(delta: float, rules: ZzWaterRules) -> float:
	var full := maxf(rules.drown_seconds, 0.001)

	if not submerged or rules.drown_seconds <= 0.0:
		air = minf(full, air + delta * rules.air_refill)
		return 0.0

	air = maxf(air - delta, 0.0)
	return rules.drown_damage * delta if air <= 0.0 else 0.0


## How a survivor moves. Static: a connected client builds a sampler before it has a player, and
## the two must agree.
static func tunables_for(p_config: ZzConfig, p_class: GSPlayerClassDef = null, p_slide: ZzSlideRules = null, p_mask: int = 1) -> GSFpsTunables:
	var t := GSFpsTunables.with_profile("legacy")
	t.collision_mask = p_mask
	t.max_speed = p_config.run_speed if p_config != null else 6.2
	t.gravity = p_config.gravity if p_config != null else 20.0
	t.jump_height = p_config.jump_height if p_config != null else 1.1
	t.walk_speed_scale = p_config.walk_speed_scale if p_config != null else 0.45
	t.can_walk = true
	apply_sprint(t, p_config)
	apply_slide(t, p_config, p_slide)
	t.can_crouch = true
	t.crouch_speed_scale = 0.45
	t.accelerate = 10.0
	t.friction = 6.0
	t.stop_speed = 2.5
	t.air_accelerate = p_config.air_accelerate if p_config != null else 12.0
	t.max_air_wish_speed = 1.2
	t.coyote_time = 0.1
	t.jump_buffer_time = 0.12
	t.max_slope_angle = 46.0
	t.radius = BODY_RADIUS
	t.stand_height = BODY_HEIGHT
	t.crouch_height = BODY_CROUCH
	t.step_height = BODY_STEP
	var _classed := GSPlayerClassApply.to_movement(p_class if p_class != null else ZzClasses.survivor(), t)
	return t


## Copies the sprint and stamina numbers of [param p_config] onto [param t] (also on a live cvar change).
static func apply_sprint(t: GSFpsTunables, p_config: ZzConfig) -> void:
	if p_config == null:
		t.can_sprint = false
		return
	t.can_sprint = p_config.sprint_enabled
	t.sprint_speed_scale = p_config.sprint_speed_scale
	t.stamina_enabled = p_config.stamina_enabled
	t.stamina_drain = p_config.stamina_drain
	t.stamina_recover = p_config.stamina_recover
	t.stamina_resume_at = p_config.stamina_resume_at
	t.stamina_exhaust_delay = p_config.stamina_exhaust_delay
	t.sprint_load_speed = p_config.sprint_load_speed
	t.sprint_load_drain = p_config.sprint_load_drain
	t.sprint_blocks_aim = p_config.sprint_blocks_aim
	t.sprint_toggle = p_config.sprint_toggle


## Slide, ZZ's way: only a sprinter holding C slides (see [ZzSlideRules]). A walk, a plain run or a
## crouch alone never does, because [code]slide_requires_sprint[/code] wants the sprint button and the
## minimum speed sits above a plain run. Fatal Contact leaves both at the addon default, so it is unchanged.
static func apply_slide(t: GSFpsTunables, p_config: ZzConfig, p_slide: ZzSlideRules = null) -> void:
	var rules := p_slide if p_slide != null else ZzSlideRules.new()
	rules.apply(t, p_config.slide_max_speed if p_config != null else t.slide_max_speed, p_config != null and p_config.sprint_enabled)


## The movement actions. Shift is sprint; the slow walk stays on Alt.
static func register_actions(p_sampler: GSFpsSampler = null) -> void:
	var _added := GSFpsSampler.register_default_actions(p_sampler)
	var crouch := &"gs_fps_crouch"

	# C beside Ctrl: Ctrl is a browser shortcut and a window manager's on some desktops.
	if InputMap.has_action(crouch) and not _has_key(crouch, KEY_C):
		var c := InputEventKey.new()
		c.physical_keycode = KEY_C
		InputMap.action_add_event(crouch, c)

	var walk := &"gs_fps_walk"

	if not InputMap.has_action(walk):
		return

	for event in InputMap.action_get_events(walk):
		var key := event as InputEventKey
		if key != null and key.physical_keycode == KEY_SHIFT:
			InputMap.action_erase_event(walk, event)


static func _has_key(action: StringName, keycode: Key) -> bool:
	for event in InputMap.action_get_events(action):
		var key := event as InputEventKey
		if key != null and key.physical_keycode == keycode:
			return true

	return false


## One simulated tick. On the server and offline; a client predicts through its behaviour.
func simulate(tick: int, delta: float, batch: GSFpsMotorBatch = null) -> void:
	# The world calls this by name, so a body the load gate froze is skipped here.
	if is_inside_tree() and not can_process():
		return

	if sampler != null:
		# Settling under the cover runs the body with its input off (falls, lands, no keys).
		var gate := GSLoadGate.of(self) if is_inside_tree() else null
		var sampled := sampler.sample(delta) if gate == null or gate.is_open() else GSFpsCommand.new()

		if command_stamp.is_valid():
			command_stamp.call(sampled)

		controller.apply_command(sampled)

	step_controller(tick, delta, batch)
	global_position = controller.state.position


## The motor's tick at the weapon's ADS pace while the rig says it is aimed. Server, offline and a
## predicting client all come through here and read the same rig rule, so the prediction agrees.
## The top speed is scaled for the one tick on the motor's [code]max_speed_scale[/code] and put back
## (every motor modifier slot is taken: gs-player-controller's admin set fills the 32).
func step_controller(tick: int, delta: float, batch: GSFpsMotorBatch = null) -> void:
	var rig := weapons if weapons != null else view_rig
	var scale := rig.ads_move_scale() if rig != null else 1.0

	if controller.tunables == null or scale >= 1.0:
		ZzMotorRows.tick(controller, tick, delta, batch)
		return

	# The aim pace on the motor (gs-player-controller API 66): the same bits as max_speed set to the product, with no
	# tunables revision bump, so the native caches and a batch's slot keep. Back to 1.0 after, as the replays expect.
	var motor := controller.motor
	motor.max_speed_scale = clampf(scale, 0.05, 1.0)
	ZzMotorRows.tick(controller, tick, delta, batch)
	motor.max_speed_scale = 1.0


func delta_for_tick() -> float:
	return 1.0 / float(maxi(tick_rate, 1))


# Life

## Not dead. Down counts as alive: they are still in the map, and still a target.
func is_alive() -> bool:
	return life != Life.DEAD and (health == null or health.alive)


## [method is_alive] inlined: UP is never DEAD, and this is asked thousands of times a frame.
func is_up() -> bool:
	return life == Life.UP and (health == null or health.alive)


func is_down() -> bool:
	return life == Life.DOWN


func is_pinned() -> bool:
	return pinned_by != 0


## The weapon in hand, from the server's rig or the drawn one.
func held_id() -> StringName:
	var rig := _rig()

	if rig != null and rig.arsenal != null:
		var def := rig.arsenal.current_def()
		return def.id if def != null else &""

	return &""


## Pistol or primary, by the weapon in hand (a mirrored body has no rig: its remembered id).
func downed_kind() -> StringName:
	return ZzWeapons.downed_kind_of(held_id() if _rig() != null else held_by_slot(dealt, mirror_slot))


## Whether a downed survivor may crawl with what they hold.
func can_crawl_now() -> bool:
	return downed_rules == null or downed_rules.can_crawl(downed_kind())


## Down, able to crawl and moving (or just stopped): the crawl pose.
func is_crawling() -> bool:
	return is_down() and (_crawl_ticks > 0 or Time.get_ticks_msec() < _seen_moving_until) and can_crawl_now()


## Crawling with the gun put away.
func is_holstered() -> bool:
	return downed_rules != null and is_crawling() and downed_rules.holstered(GSDownedRules.POSE_CRAWL)


## The pose a downed body is drawn in, [constant GSDownedRules.POSE_PROPPED] or POSE_CRAWL.
func downed_pose() -> StringName:
	return GSDownedRules.POSE_CRAWL if is_crawling() else GSDownedRules.POSE_PROPPED


## Pinned, using something with both hands, or a box in them: the gun does nothing (down, you
## still shoot; and grabbed by the ankle, too, which is the one pin you fight your own way out of).
func is_held() -> bool:
	return is_holstered() or (is_pinned() and pin_kind != &"grab") or using != &"" or (box_out and carried_count > 0)


## gs-sim's hands for the drawn gun. Loaded here: zz_hands.gd reads scripts that preload this one.
func _load_view_hands() -> RefCounted:
	if _view_hands == null:
		_view_hands = (load("res://game/zz_hands.gd") as GDScript).call(&"create")
	return _view_hands

## One tick of [member view_rig] from the client's own buttons, by the same rule the server's rig
## follows (`ZzWeapons.command_for`). [param delta] is the tick's simulated length.
func drive_view_rig(fire: bool, reload: bool, slot: int, tick: int, delta: float, aim: bool = false) -> GSWeaponOutcome:
	if view_rig == null or view_rig.arsenal == null:
		return GSWeaponOutcome.nothing("No drawn rig.")

	var state := controller.state if controller != null else null

	if is_down() and downed_rules != null:
		if _view_down_slot == 0:
			_view_down_slot = ZzWeapons.downed_slot(view_rig.arsenal, downed_rules, downed_default)

		slot = _view_down_slot
	else:
		_view_down_slot = 0

	var command := ZzWeapons.command_for(fire, reload, is_held(), state.yaw if state != null else 0.0,
		state.pitch if state != null else 0.0, slot, view_rig.arsenal, aim)
	var outcome: GSWeaponOutcome = _load_view_hands().drive(view_rig, command, tick)
	var arsenal := view_rig.arsenal

	if command.is_pressed(GSWeaponCommand.BUTTON_ATTACK) or command.is_pressed(GSWeaponCommand.BUTTON_RELOAD) \
			or arsenal.is_reloading() or arsenal.is_switching():
		_view_rig_quiet = 0.0
	else:
		_view_rig_quiet += maxf(delta, 0.0)

	return outcome


## Brings [member view_rig]'s count to the server's, once the drawn gun has been quiet long
## enough that the server has heard every shot it fired. True when it changed anything.
##
## [b]The drawn gun predicts, so it can be wrong, and nothing used to put it right.[/b] Shots
## the server refused, an ammo pile, a box, a map's fresh rig: each left the counter on the drawn
## gun's own sum for the rest of the map. Correcting on every snapshot instead would undo the
## shots still in flight and make the counter flicker up while you fire.
func correct_view_rig(magazine: int, reserve: int, slot: int, server_busy: bool) -> bool:
	if view_rig == null or view_rig.arsenal == null or server_busy:
		return false

	var arsenal := view_rig.arsenal
	var held := arsenal.current()

	if held == null or slot != arsenal.current_slot() or _view_rig_quiet < VIEW_RIG_SETTLE_SEC:
		return false

	var changed := false

	if held.def.uses_magazine() and held.magazine != magazine:
		held.magazine = clampi(magazine, 0, held.def.magazine)
		changed = true

	if held.def.ammo_type != &"" and not held.def.infinite_reserve and arsenal.ammo().count(held.def.ammo_type) != reserve:
		arsenal.ammo().set_count(held.def.ammo_type, reserve)
		changed = true

	return changed


## Up, free, and not holding E on anything: able to do things with their hands.
func can_act() -> bool:
	return is_up() and not is_pinned() and not watching


## Whether the next down is death: what the black-and-white screen says.
func on_last_life() -> bool:
	return config != null and incaps >= config.max_incaps


## Real health: what is left once the borrowed part is taken out.
func real_health() -> float:
	return maxf((health.health if health != null else 0.0) - temp_health, 0.0)


## Health as the HUD shows it, 0..1 of the maximum, real and borrowed together.
func health_fraction() -> float:
	if health == null:
		return 0.0

	return clampf(health.health / maxf(health.max_health, 1.0), 0.0, 1.0)


## Adds borrowed health, up to the maximum. Returns what landed.
func grant_temp(amount: float) -> float:
	if health == null or not is_up() or amount <= 0.0:
		return 0.0

	var landed := minf(amount, maxf(health.max_health - health.health, 0.0))

	if landed <= 0.0:
		return 0.0

	health.health += landed
	temp_health += landed
	return landed


## Heals real health: borrowed health it would push past the maximum is given back.
func heal_real(amount: float) -> float:
	if health == null or not is_up() or amount <= 0.0:
		return 0.0

	var room := health.max_health - real_health()
	var landed := minf(amount, maxf(room, 0.0))
	var total := real_health() + landed
	temp_health = minf(temp_health, maxf(health.max_health - total, 0.0))
	health.health = total + temp_health
	return landed


## A hit landed: the borrowed health goes first.
func absorb_temp(lost: float) -> void:
	temp_health = maxf(temp_health - lost, 0.0)

	if health != null:
		temp_health = minf(temp_health, health.health)


## Borrowed health drains with time. Every tick on the authority.
func decay_temp(amount: float) -> void:
	if temp_health <= 0.0 or health == null or not is_up():
		return

	var drained := minf(amount, temp_health)
	temp_health -= drained
	health.health = maxf(health.health - drained, 1.0)


# Bodies

## Where this player's eyes are: standing, crouched, or on the floor.
## The weapons' arsenal, under the name gs-weapon's [GSWeaponKnives] reads a player by.
var arsenal: GSWeaponArsenal:
	get:
		return weapons.arsenal if weapons != null else null


## The server rig's [member GSWeaponArsenal.idle_still]: true only when the posture the rig's idle tick reads
## ([method GSWeaponPlayerBridge.posture_for], from [method GSFpsController.motion]) is the settled one, so an idle
## weapon at rest skips its tick. Read off the state directly; erring towards false only costs that tick.
func weapon_still() -> bool:
	if controller == null:
		return false
	var s := controller.state
	return s.velocity.x == 0.0 and s.velocity.z == 0.0 and s.mode == GSFpsState.Mode.GROUND \
		and s.crouch_fraction <= 0.5 and not s.sprinting and not s.is_sliding()


## Where a thrown thing leaves the hand: the eye.
func muzzle_position() -> Vector3:
	return eye_position()


func eye_position() -> Vector3:
	var state := controller.state
	if life == Life.DOWN:
		return state.position + Vector3(0.0, EYE_DOWN, 0.0)

	return state.position + Vector3(0.0, lerpf(EYE_HEIGHT, BODY_CROUCH - 0.15, state.crouch_fraction), 0.0)


## Which way they are looking, as a unit vector. From yaw and pitch, never a camera.
func aim_direction() -> Vector3:
	var view := Basis.from_euler(Vector3(
		deg_to_rad(controller.state.pitch), deg_to_rad(controller.state.yaw), 0.0
	))
	return -view.z


## Where they stand.
func feet() -> Vector3:
	return controller.state.position if controller != null else global_position


## The hitboxes: a capsule and a head. A survivor on the floor is the same boxes, lowered.
func build_hitboxes(combat: GSCombatManager) -> void:
	hitboxes = GSHitboxSet.new()
	hitboxes.name = "Hitboxes"
	hitboxes.owner_ref = GSNodeRef.of_path(^"..")
	hitboxes.bounds_offset = Vector3(0.0, 0.9, 0.0)
	hitboxes.bounds_radius = 1.5
	add_child(hitboxes)

	var chest := GSHitbox.new()
	chest.name = "Chest"
	chest.group = GSHitGroup.CHEST
	chest.shape = GSHitbox.Shape.CAPSULE
	chest.radius = BODY_RADIUS - 0.0064  # the 0.4 m torso of the 72-unit body
	chest.height = 1.25
	chest.position = Vector3(0.0, 0.78, 0.0)
	hitboxes.add_child(chest)

	var head := GSHitbox.new()
	head.name = "Head"
	head.group = GSHitGroup.HEAD
	head.shape = GSHitbox.Shape.SPHERE
	head.radius = 0.19
	head.position = Vector3(0.0, EYE_HEIGHT + 0.06, 0.0)
	head.damage_scale = 2.0
	head.precedence = 10
	hitboxes.add_child(head)

	hitboxes.refresh()
	hitboxes.register_with(combat, entity_id)


## Lowers the hitboxes onto the floor for a downed survivor and back up again.
func fit_hitboxes() -> void:
	if hitboxes == null or not is_instance_valid(hitboxes):
		return

	var down := is_down()
	var chest := hitboxes.get_node_or_null(^"Chest") as GSHitbox
	var head := hitboxes.get_node_or_null(^"Head") as GSHitbox

	if chest != null:
		chest.position = Vector3(0.0, 0.3 if down else 0.78, 0.0)
		chest.height = 0.7 if down else 1.25
	if head != null:
		head.position = Vector3(0.0, 0.4 if down else EYE_HEIGHT + 0.06, 0.0)


## The duck-typed lookup gs-weapon's player bridge asks a carrier for.
func component(type_name: StringName) -> Object:
	match String(type_name):
		"GSPlayerController", "GSFpsController":
			return controller
		"GSHealth":
			return health
		"ZeeWeaponRig":
			return weapons
		_:
			return null


## Puts a player somewhere, facing somewhere, with nothing carried over.
func place_at(at: Vector3, yaw_degrees: float) -> void:
	warps += 1
	all_warps += 1
	global_position = at
	controller.teleport(at, yaw_degrees, 0.0)

	if sampler != null:
		sampler.look_at_angles(yaw_degrees, 0.0)

	var facing := GSFpsCommand.new()
	facing.yaw = yaw_degrees
	controller.apply_command(facing)


## Back to the start of a map: up, unhurt, nothing borrowed, nothing holding them.
func reset_map() -> void:
	watching = false
	life = Life.UP
	incaps = 0
	temp_health = 0.0
	pinned_by = 0
	pin_kind = &""
	using = &""
	use_target = -1
	use_fraction = 0.0
	helped_fraction = 0.0
	shove_streak = 0
	shove_ready_at = 0.0
	biled_until = -1.0
	burning_until = -1.0
	zapped_until = -1.0
	plague_until = -1.0
	zapped = false
	plagued = false
	goo_stacks = 0
	goo_until = -1.0
	biled = false
	burning = false
	died_at = -1.0
	respawn_at = -1.0
	protected_until = -1.0
	in_end_area = false
	commons_killed = 0
	specials_killed = 0
	revives_done = 0
	defib_ready_at = 0.0
	shield_until = -1.0
	damage_taken_map = 0.0
	friendly_damage = 0.0
	air = 12.0
	submerged = false
	water_level = WaterLevel.NONE

	if controller != null:
		for id in [ZzController.PINNED, ZzController.DOWN, ZzController.LIMP, ZzController.BUSY,
				ZzController.HASTE, ZzController.LOW_GRAVITY, ZzController.HEAVY,
				ZzController.MOVE_BOOST, ZzController.CRAWL_BOOST, ZzController.WADING, ZzController.GOO_SLOW, &"zz_goo_slow_1", &"zz_goo_slow_2", &"zz_goo_slow_3",
				&"zz_upgrade_0", &"zz_upgrade_1"]:
			var _off := controller.remove_modifier(id)

	fit_hitboxes()


## Becomes [param id] with [param skin] on and [param def]'s movement; both ends run it (the server
## when it deals the class, a client when CLASSED arrives), so what they predict agrees.
func apply_class(id: StringName, skin: StringName, def: GSPlayerClassDef) -> void:
	class_id = id
	class_skin = skin
	class_def = def
	retune()


func retune() -> void:
	if controller == null:
		return

	# The mask is carried over: a fresh one is the world alone, and a classed player falls through clips.
	controller.tunables = tunables_for(config, class_def, slide_rules, controller.tunables.collision_mask)

	if sampler != null:
		sampler.tunables = controller.tunables


## Puts the slide cvars on the live tunables in place (the combat feel and the sampler hold them).
func retune_slide() -> void:
	if controller != null and controller.tunables != null:
		apply_slide(controller.tunables, config, slide_rules)


# Drawing (client side)

## Draws the beacon at [param at], from an admin's flag. Returns whether it pinged.
func present_beacon(delta: float, at: Vector3, local_view: bool, period: float) -> bool:
	if not beacon or not is_alive():
		if beacon_marker != null:
			beacon_marker.queue_free()
			beacon_marker = null
		return false

	if beacon_marker == null:
		beacon_marker = GSFxBeacon.new()
		beacon_marker.name = "Beacon"
		beacon_marker.period = period
		beacon_marker.colour = Color(0.98, 0.22, 0.86)
		beacon_marker.column_base = BODY_HEIGHT + 0.4
		add_child(beacon_marker)

	beacon_marker.local_view = local_view
	beacon_marker.global_position = at
	return beacon_marker.advance(delta)


## Draws this player for one frame at [param at]: standing, crouched, or on the floor. Returns
## whether anything was shown. With [param batch] the figure is queued on it for the caller's `flush` (`ZzClient.present_frame`).
func present_body(hidden: bool, at: Vector3, team_colour: Color, own_legs: bool = false, batch: GSHumanoidFigureBatch = null) -> bool:
	var shown := not hidden and is_alive() and not watching

	if figure == null:
		if not shown:
			return false
		figure = ZzFigure.new()
		figure.name = "Figure"
		add_child(figure)

	var atlas := _atlas()

	if figure.atlas != atlas or not figure.team_colour.is_equal_approx(team_colour):
		figure.look_seed = hash(player_id)
		figure.build(BODY_HEIGHT, atlas, team_colour)

	figure.visible = shown

	if shown:
		# Your own legs in first person (cl_legs): the figure shrinks head and torso away and trails back from the eye itself.
		figure.person.first_person = GSHumanoidOwnView.LEGS if own_legs else GSHumanoidOwnView.THIRD
		_present_held()
		if own_legs and figure.held != null:
			figure.held.visible = false
		var state := controller.state

		# A body nobody simulates here (another player's) shows its crawl from the speed it is drawn at.
		if is_down() and Vector2(state.velocity.x, state.velocity.z).length() > CRAWL_SPEED_MIN:
			_seen_moving_until = Time.get_ticks_msec() + 250

		# Down is on the floor, crawling: the person's crawl clip (the zombies' own, same rig),
		# slowed to the crawling pace. It used to be the standing figure tipped onto its back,
		# which slid along the ground lying flat (the first play test, 1:44).
		var down := is_down()
		_motion["on_floor"] = state.mode == GSFpsState.Mode.GROUND
		_motion["vertical"] = state.velocity.y
		_motion["crouched"] = state.crouch_fraction > 0.5
		_motion["sliding"] = state.is_sliding() and not down
		_motion["downed"] = down
		_motion["propped"] = down and not is_crawling()
		_motion["sprinting"] = state.sprinting and not down
		# The view's pitch bends the figure's spine and gun arm (gs-player-char people.md).
		_motion["aim"] = deg_to_rad(state.pitch)
		figure.set_motion(_motion)
		figure.pose(at, deg_to_rad(state.yaw), Vector2(state.velocity.x, state.velocity.z).length(), batch)
		figure.show_defib(using == &"defib")
		figure.show_box(carried_count, use_fraction if using == &"deploy" else 0.0, box_out)

	return shown


## Floats this survivor's name and health pill over the drawn body for [param camera]'s owner:
## shown for a living team-mate that is drawn, hidden otherwise. Presentation only.
func present_tag(shown: bool, at: Vector3, camera: Camera3D, delta: float) -> void:
	if not shown or camera == null:
		if _tag != null:
			_tag.visible = false
		return

	if _tag == null:
		_tag = GSHealthTag.new()
		_tag.name = "HealthTag"
		add_child(_tag)

	_tag.global_position = at + Vector3(0.0, BODY_HEIGHT + 0.35, 0.0)
	_tag.face(camera)
	_tag.update(real_health() / maxf(health.max_health, 1.0), true, true, display_name, true, delta)


## Breaks this player's body apart: torn up by a brute. Client side.
func break_body(break_rules: GSPlayerBreakRules, direction: Vector3, seed_value: int) -> GSPlayerBodyBreak:
	if figure == null or not figure.visible or break_rules == null:
		return null

	var model := figure.body_node()

	if model == null:
		return null

	return GSPlayerBodyBreak.break_apart(
		model, get_parent(), break_rules, figure.global_position, direction, seed_value, true, true
	)


func note_dealt(weapon_id: StringName, round_number: int) -> void:
	if round_number != dealt_round:
		dealt.clear()
		dealt_round = round_number

	if not dealt.has(weapon_id):
		dealt.append(weapon_id)


func _present_held() -> void:
	var rig := _rig()
	var id := &""
	var switching := false
	var fired := 0
	var kind := 0
	var fitted := 0
	if rig != null and rig.arsenal != null:
		var def := rig.arsenal.current_def()
		id = def.id if def != null else &""
		switching = rig.arsenal.is_switching()
		fitted = _fitted_code(rig.arsenal, id)
		var seq := rig.fire_seq % ZeeWeaponNet.FIRE_SEQ_WRAP
		fired = ZeeWeaponNet.uses_between(_seen_fire_seq, seq) if _seen_fire_seq >= 0 else 0
		_seen_fire_seq = seq
		kind = rig.fire_kind
	elif mirrored:
		id = held_by_slot(dealt, mirror_slot)
		switching = mirror_switching
		fired = mirror_fired
		kind = mirror_fire_kind
		fitted = mirror_fitted

	mirror_fired = 0
	figure.hold(&"" if is_holstered() else id, switching,
		rig.arsenal.is_reloading() if rig != null and rig.arsenal != null else mirrored and mirror_reloading)
	figure.fitted(fitted)
	figure.fired(fired, kind)


## The held gun's fitting as `net_fitted` carries it, for a rig this machine runs.
## Catalogue, weapon and fitting -> the replicated code, for [method _fitted_code].
static var _fit_codes: Dictionary = {}


static func _fitted_code(arsenal: GSWeaponArsenal, id: StringName) -> int:
	var base := ZzWeapons.def_of(id) if id != &"" and arsenal.attachments != null else null

	if base == null:
		return 0

	# Every frame for every player: a bare gun costs nothing, a fitted one a lookup.
	var fitting := arsenal.fitting_at(arsenal.current_slot())

	if fitting.is_empty():
		return 0

	var key := "%d|%s|%s" % [arsenal.attachments.get_instance_id(), String(id), fitting.key()]

	if not _fit_codes.has(key):
		if _fit_codes.size() > 256:
			_fit_codes.clear()
		_fit_codes[key] = arsenal.attachments.encode(base, fitting)

	return _fit_codes[key]


static func held_by_slot(ids: Array[StringName], slot: int) -> StringName:
	if slot <= 0 or ids.is_empty():
		return &""

	if _slots.is_empty():
		for def in ZzWeapons.all_defs():
			_slots[def.id] = def.slot

	for id in ids:
		if int(_slots.get(id, -1)) == slot:
			return id

	return &""


func _rig() -> ZeeWeaponRig:
	if weapons != null:
		return weapons

	return get_node_or_null(^"Weapons") as ZeeWeaponRig


## The drawn person's look, for the first-person arms (the figure is never built for your own eyes).
func view_look(team_colour: Color) -> GSHumanoidLook:
	return ZzFigure.look_for(_atlas(), team_colour, hash(player_id))


func _atlas() -> String:
	var index := ZzAvatars.SKINS.find(class_skin) if class_skin != &"" else ZzAvatars.skin_index(avatar)

	if index < 0:
		index = ZzAvatars.stock_index(player_id)

	return ZzAvatars.SKIN_ATLASES[index]


func describe() -> Dictionary:
	return {
		"id": String(player_id),
		"life": Life.keys()[life],
		"health": "%.0f (+%.0f temp)" % [real_health(), temp_health],
		"incaps": incaps,
		"pinned": "%s by %d" % [pin_kind, pinned_by] if is_pinned() else "-",
		"using": "%s %.0f%%" % [using, use_fraction * 100.0] if using != &"" else "-",
		"kits": "%d medkit, %d pills" % [medkits, pills],
		"watching": watching,
		"armed": weapons != null,
		"points": points,
		"kills": "%d commons, %d specials" % [commons_killed, specials_killed],
	}
