extends GSGameCheckSuite

const ZzConfig := preload("../game/zz_config.gd")
const ZzController := preload("../game/zz_controller.gd")
const ZzPlayer := preload("../game/zz_player.gd")
const ZzMotorRows := preload("../game/zz_motor_rows.gd")

## A survivor's motor in gs-sim ([member GSFpsMotor.native_tick], on by default) and the loop's motor batch (`zz_motor_batch`,
## game/zz_motor_rows.gd) move as the script motor: same seeded inputs and modifiers, same bytes every tick, whole or halved.
## Without the library the native half is skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

const SECTIONS := 4
const CHECKS := 9
const TICK_RATE := 64
const TICKS := 2400

## [tick, on, modifier]: what the game adds and removes during a round, on a fixed schedule.
var _schedule: Array[Array] = []
var _batch: GSFpsMotorBatch = null
var _aimed := 0
var _entered := 0
var _finished := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native motor")
	print("")
	_entered += 1
	print("the motor is native by default, and the library is there")
	_check(GSFpsMotor.native_tick, "GSFpsMotor.native_tick is on without the game turning it on")
	var loaded := GSFpsPhysicsBody.native_full_available()
	if not loaded:
		print("  gs-sim's motor module is not loaded: the native half is skipped")
		_check(OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_finished += 1
		_report_sections(_entered, _finished, 1, 2)
		return
	_check(true, "the library has the whole tick")
	_finished += 1

	_build_world()
	_build_schedule()
	var stream := _stream(7, TICKS)

	_entered += 1
	print("the whole tick in one native call against the script")
	var before := GSFpsPhysicsBody.native_ticks
	var script_run: Array[PackedByteArray] = await _replay(0, stream)
	var full_run: Array[PackedByteArray] = await _replay(2, stream)
	var native_calls := GSFpsPhysicsBody.native_ticks - before
	_check(native_calls > TICKS / 2, "most ticks ran in gs-sim", "%d native calls in %d ticks" % [native_calls, TICKS])
	var first := _first_difference(script_run, full_run)
	_check(first < 0, "every tick's state is the same bytes", "first differs at tick %d" % first)
	_check(_spread(script_run) > 20.0, "the run went somewhere (not a body stood still)", "%.1f m" % _spread(script_run))
	_finished += 1

	_entered += 1
	print("the tick's two halves native against the script")
	first = _first_difference(script_run, await _replay(1, stream))
	_check(first < 0, "every tick's state is the same bytes", "first differs at tick %d" % first)
	_finished += 1

	_entered += 1
	print("the players' loop's motor batch against the script")
	_batch = GSFpsMotorBatch.new()
	var walked_before := _walked_ticks()
	var batch_run: Array[PackedByteArray] = await _replay(3, stream)
	# With the addon's roster walk the rows run on its batch, not on the one passed in.
	var batched := _batch.rows + _walked_ticks() - walked_before
	_check(batched > TICKS / 2, "most ticks ran as batch rows", "%d rows in %d ticks" % [batched, TICKS])
	first = _first_difference(script_run, batch_run)
	_check(first < 0, "every tick's state is the same bytes", "first differs at tick %d" % first)
	_check(_aimed > TICKS / 8, "some ticks ran at the aimed pace", "%d ticks" % _aimed)
	_finished += 1

	GSFpsMotor.native_tick = true
	GSFpsMotor.native_full = true
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


## A floor, a ramp, a step, a wall and a pillar: ground, slope, step-up, slide and corner.
func _build_world() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(80, 1, 80), Vector3.ZERO)
	_box(Vector3(6, 0.6, -8), Vector3(6, 0.4, 8), Vector3(deg_to_rad(18), 0, 0))
	_box(Vector3(-6, 0.15, -6), Vector3(4, 0.3, 4), Vector3.ZERO)
	_box(Vector3(0, 1.5, -18), Vector3(30, 3, 1), Vector3.ZERO)
	_box(Vector3(-3, 1.5, -10), Vector3(1, 3, 1), Vector3(0, deg_to_rad(30), 0))


func _box(at: Vector3, size: Vector3, rotation: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = at
	body.rotation = rotation
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)


func _build_schedule() -> void:
	var ids: Array[StringName] = [
		ZzController.LIMP, ZzController.TAGGED, ZzController.HASTE, ZzController.LOW_GRAVITY, ZzController.HEAVY,
		ZzController.MOVE_BOOST, ZzController.DOWN, ZzController.BUSY,
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var tick := 40
	while tick < TICKS:
		var id: StringName = ids[rng.randi_range(0, ids.size() - 1)]
		var hold := rng.randi_range(20, 160)
		_schedule.append([tick, true, id])
		_schedule.append([tick + hold, false, id])
		if rng.randf() < 0.4:
			_schedule.append([tick + 5, true, ZzController.knock_toward(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)))])
		tick += rng.randi_range(30, 120)


## Seeded inputs that change every few ticks: any move, sprint, crouch, jump, and a turning view.
func _stream(seed: int, ticks: int) -> Array[GSFpsCommand]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out: Array[GSFpsCommand] = []
	var move := Vector2.ZERO
	var buttons := 0
	var yaw := 0.0
	for tick in range(ticks):
		if tick % 8 == 0 or rng.randf() < 0.06:
			move = Vector2(rng.randi_range(-1, 1), -1.0 if rng.randf() < 0.6 else float(rng.randi_range(-1, 1)))
			buttons = 0
			if rng.randf() < 0.5:
				buttons |= GSFpsCommand.BUTTON_SPRINT
			if rng.randf() < 0.15:
				buttons |= GSFpsCommand.BUTTON_CROUCH
			if rng.randf() < 0.2:
				buttons |= GSFpsCommand.BUTTON_JUMP
		yaw = wrapf(yaw + rng.randf_range(-0.15, 0.15), -PI, PI)
		var c := GSFpsCommand.new()
		c.move = move
		c.buttons = buttons
		c.yaw = yaw
		out.append(c)
	return out


## Ticks [member ZzMotorRows.walk] has put through its own batch; 0 before it is loaded or on an older addon.
func _walked_ticks() -> int:
	return 0 if ZzMotorRows.walk == null else int(ZzMotorRows.walk.get(&"walked"))


## [param way] 0 all script, 1 the native halves, 2 the whole tick native, 3 the motor batch: each tick's state as bytes.
## Every way runs some stretches at an aimed pace ([member GSFpsMotor.max_speed_scale], as [method ZzPlayer.step_controller]).
func _replay(way: int, stream: Array[GSFpsCommand]) -> Array[PackedByteArray]:
	GSFpsMotor.native_tick = way > 0
	GSFpsMotor.native_full = way >= 2
	_aimed = 0
	var controller := ZzController.new()
	controller.tick_rate = TICK_RATE
	controller.drive = GSFpsController.Drive.EXTERNAL
	controller.tunables = ZzPlayer.tunables_for(ZzConfig.new())
	# A survivor's body, as in the game: the controller moves the CharacterBody3D it sits under.
	var host := CharacterBody3D.new()
	host.position = Vector3(0, 0.05, 4)
	add_child(host)
	host.add_child(controller)
	controller.teleport(host.position, 0.0, 0.0)
	await get_tree().physics_frame
	var delta := 1.0 / float(TICK_RATE)
	var out: Array[PackedByteArray] = []
	var next := 0
	for tick in range(stream.size()):
		while next < _schedule.size() and int(_schedule[next][0]) <= tick:
			var e: Array = _schedule[next]
			var _changed := controller.add_modifier(e[2]) if e[1] else controller.remove_modifier(e[2])
			next += 1
		var c := GSFpsCommand.new()
		c.move = stream[tick].move
		c.buttons = stream[tick].buttons
		c.yaw = stream[tick].yaw
		controller.apply_command(c)
		var aimed := tick % 270 >= 90 and tick % 270 < 180
		if aimed:
			controller.motor.max_speed_scale = 0.6
			_aimed += 1
		var batch: GSFpsMotorBatch = _batch if way == 3 and _batch.start(delta) else null
		ZzMotorRows.tick(controller, tick, delta, batch)
		controller.motor.max_speed_scale = 1.0
		var s := controller.state
		out.append(var_to_bytes([
			s.position, s.velocity, s.mode, s.ground_normal, s.ground_id, s.crouch_fraction, s.sprinting, s.stamina,
			s.modifiers, s.ground_ticks, s.time_since_jump, s.time_since_grounded, s.time_since_jump_pressed,
			s.slide_time, s.slide_cooldown_left, s.airborne_time, s.previous_buttons,
		]))
	host.queue_free()
	await get_tree().process_frame
	return out


func _first_difference(a: Array[PackedByteArray], b: Array[PackedByteArray]) -> int:
	if a.size() != b.size():
		return mini(a.size(), b.size())
	for i in range(a.size()):
		if a[i] != b[i]:
			return i
	return -1


## The farthest the body got from its start, in metres.
func _spread(run: Array[PackedByteArray]) -> float:
	if run.is_empty():
		return 0.0
	var start: Vector3 = (bytes_to_var(run[0]) as Array)[0]
	var far := 0.0
	for b in run:
		far = maxf(far, ((bytes_to_var(b) as Array)[0] as Vector3).distance_to(start))
	return far
