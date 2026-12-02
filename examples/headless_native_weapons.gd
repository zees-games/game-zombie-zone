extends "zz_suite.gd"

const ZzWeapons := preload("../game/zz_weapons.gd")
const IdleLane := preload("../game/zz_weapon_idle_lane.gd")

## The server's idle weapon ticks joined to gs-sim's `GSSimWeaponIdleBatch` ([member ZzConfig.native_weapon_idle], on by
## default): the posture row read from the controller state is gs-weapon's bridge's to the bit, and a survivor ticked
## through the lane keeps the same weapon state as one ticked plainly over a seeded stream of commands and postures.
## Without the library the lane stays off (the plain tick); [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

const SECTIONS := 4
const CHECKS := 12
const NATIVE := &"GSSimWeaponIdleBatch"
const TICKS := 1500
const POSTURES := 400


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	load("res://game/zz_packs.gd").root = "res://addons"
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native weapons")
	print("")
	_section("the idle lane is on by default where the library is")
	var native := ClassDB.class_exists(NATIVE)
	_check(ZzConfig.new().native_weapon_idle, "ZzConfig.native_weapon_idle is on by default")
	_check(IdleLane.new().available() == native, "the lane is available exactly when the library is")
	if not native:
		print("  gs-sim's weapon idle batch is not loaded: the lane keeps the plain tick")
	_check(native or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
	_finished()

	var game := await _pair(true)
	await _test_postures(game)
	await _test_parity(game, native)
	await _test_wiring(native)

	for world in _worlds.duplicate():
		await _dispose(world)
	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


## A quiet world with two human survivors holding the same primary, [member ZzConfig.native_weapon_idle] set to [param on].
func _pair(on: bool) -> ZzGame:
	var game := await _world(func(c: ZzConfig) -> void:
		_quiet(c)
		c.weight_enabled = false
		c.native_weapon_idle = on)
	for i in 2:
		var _p := game.add_player(StringName("u%d" % (100 + i)), "Survivor%d" % i)
	game.start()
	await _sim(game, 0.25)
	var primary := ZzWeapons.ids_of(&"primary")
	for p in game.survivors():
		var _armed := game.arm(p, primary[0])
	await _sim(game, 1.5)
	return game


## Sets [param s] to the seeded posture of [param phase]: still, walking, sprinting, crouched, in the air or sliding.
static func _pose(s: GSFpsState, phase: int, rng: RandomNumberGenerator) -> void:
	var speed := [0.0, rng.randf_range(0.5, 4.0), 7.0, 0.0, 3.0, 2.0][phase] as float
	var heading := rng.randf() * TAU
	s.velocity = Vector3(cos(heading) * speed, rng.randf_range(-2.0, 2.0) if phase == 4 else 0.0, sin(heading) * speed)
	s.mode = GSFpsState.Mode.AIR if phase == 4 else GSFpsState.Mode.GROUND
	s.crouch_fraction = rng.randf_range(0.6, 1.0) if phase == 3 else rng.randf_range(0.0, 0.4)
	s.sprinting = phase == 2
	s.slide_time = rng.randf_range(0.0, 0.5) if phase == 5 and rng.randf() < 0.5 else -1.0


func _test_postures(game: ZzGame) -> void:
	_section("the lane's posture row is gs-weapon's bridge's, over seeded controller states")
	var p := game.survivors()[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 4401
	var row := PackedFloat64Array()
	row.resize(IdleLane.ROW)
	var bad := 0
	var stills := 0
	for i in POSTURES:
		_pose(p.controller.state, i % 6, rng)
		IdleLane.posture_into(p, row, 0, i)
		var want := GSWeaponPlayerBridge.posture_for(p, i)
		var got := PackedFloat64Array([want.speed, float(want.airborne), float(want.crouched), 0.0, float(want.sliding),
			float(want.sprinting), float(want.wall_running), float(i), -1.0, float(p.weapon_still())])
		stills += 1 if row[9] > 0.5 else 0
		if row != got or (row[9] > 0.5) != GSWeaponPlayerBridge.still_for(p):
			bad += 1
			if bad == 1:
				print("   differs at %d: %s vs %s" % [i, row, got])
	_check(bad == 0, "every row and still flag agree", "%d of %d differ" % [bad, POSTURES])
	_check(stills > 20 and stills < POSTURES - 20, "the states were both still and moving", "%d still" % stills)
	_finished()


func _test_parity(game: ZzGame, native: bool) -> void:
	_section("a survivor ticked through the lane against one ticked plainly, on one seeded stream")
	var a := game.survivors()[0]
	var b := game.survivors()[1]
	_check(var_to_str(a.weapons.snapshot()) == var_to_str(b.weapons.snapshot()), "the two start with the same weapon state")
	var lane := IdleLane.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 14444
	var first_bad := -1
	var tick := game.current_tick() + 1
	for t in TICKS:
		var phase := (t / 30) % 6
		var pose_seed := rng.randi()
		for p: ZzPlayer in [a, b]:
			var r := RandomNumberGenerator.new()
			r.seed = pose_seed
			_pose(p.controller.state, phase, r)
		var command := GSWeaponCommand.new()
		if (t / 45) % 3 == 0:
			command.set_button(GSWeaponCommand.BUTTON_ATTACK, rng.randf() < 0.7)
			command.set_button(GSWeaponCommand.BUTTON_RELOAD, rng.randf() < 0.03)
			command.slot = rng.randi_range(1, 4) if rng.randf() < 0.04 else 0
		lane.begin(true)
		var by_lane := command.duplicate_command()
		if not lane.took(a, by_lane, tick + t):
			var _out := a.weapons.simulate_tick(by_lane, tick + t)
		lane.finish()
		var _plain := b.weapons.simulate_tick(command, tick + t)
		if first_bad < 0 and (var_to_str(a.weapons.snapshot()) != var_to_str(b.weapons.snapshot())
				or a.weapons.arsenal.spread_now() != b.weapons.arsenal.spread_now()):
			first_bad = t
			print("   differs at tick %d: %s vs %s" % [t, a.weapons.snapshot(), b.weapons.snapshot()])
	_check(first_bad < 0, "the same weapon state and spread on every tick", "first differs at %d" % first_bad)
	if native:
		_check(lane.taken > TICKS / 4, "the lane took much of the stream", "%d of %d ticks" % [lane.taken, TICKS])
		_check(lane.joined * 2 > lane.taken, "most taken ticks joined the batch", "%d of %d" % [lane.joined, lane.taken])
	else:
		_check(lane.taken == 0, "without the library the lane takes nothing (the plain tick)", "%d" % lane.taken)
		_check(lane.joined == 0, "and joins nothing", "%d" % lane.joined)
	_finished()


func _test_wiring(native: bool) -> void:
	_section("the game's weapon pass takes idle ticks through the lane, and zz_native_weapon_idle 0 keeps the plain tick")
	var on := await _pair(true)
	var on_taken := on.weapon_idle.taken
	_check(on_taken > 0 if native else on_taken == 0, "with it on, idle ticks are taken where the library is", "%d" % on_taken)
	_check(on.weapon_idle.joined * 2 > on_taken if native else on.weapon_idle.joined == 0,
		"and most joined the batch (a weapon's timed phases take the row lane)", "%d of %d" % [on.weapon_idle.joined, on_taken])
	var off := await _pair(false)
	_check(off.weapon_idle.taken == 0, "with it off, none are", "%d" % off.weapon_idle.taken)
	_finished()
