extends "zz_suite.gd"

const ZzMechanics := preload("../game/zz_mechanics.gd")
const ZzNpcs := preload("../game/zz_npcs.gd")
const Lane := preload("../game/zz_mechanics_lane.gd")
const FakeWorld := preload("headless_mechanics_base.gd").FakeWorld

## A map's doors, triggers and hurt or push volumes with gs-sim's `GSSimVolumes` saying who is near
## ([member ZzConfig.native_mechanics]) do what they do with the script asking everybody, over seeded movement of survivors
## and zombies. Without the library the lane stays off; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

const SECTIONS := 4
const CHECKS := 17
const STEPS := 1600
const DOORS := 12
const TRIGGERS := 16
const HAZARDS := 16


## A map script that says itself whether a door is occupied.
class OwnDoors extends ZzMechanics:
	var asked := 0

	func _occupied(_zone: AABB) -> bool:
		asked += 1
		return true


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	load("res://game/zz_packs.gd").root = "res://addons"
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native mechanics")
	print("")
	_section("the lane is on by default where the library is")
	var native := Lane.available()
	_check(ZzConfig.new().native_mechanics, "ZzConfig.native_mechanics is on by default")
	_check(native or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
	_finished()

	var game := await _crowd()
	await _test_parity(game, native)
	_test_fallback(game)
	_test_overrides(game, native)

	for world in _worlds.duplicate():
		await _dispose(world)
	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


func _crowd() -> ZzGame:
	var game := await _world(func(c: ZzConfig) -> void: _quiet(c))
	for i in 4:
		var p := game.add_player(StringName("u%d" % (100 + i)), "Survivor%d" % i)
		p.health.invulnerable = true
	game.start()
	await _sim(game, 0.25)
	for i in 12:
		var npc := game.horde.spawner.spawn(ZzNpcs.COMMON, Vector3(float(i), 0.1, 3.0), &"test")
		if npc != null:
			npc.health = 1.0e9
	await _sim(game, 0.1)
	return game


static func _centre(i: int) -> Vector3:
	return Vector3(float(i % 8) * 6.0 - 21.0, 0.0, floorf(float(i) / 8.0) * 6.0 - 15.0)


static func _box(at: Vector3, half: float) -> Array:
	return [[[1.0, 0.0, 0.0, at.x + half], [-1.0, 0.0, 0.0, half - at.x], [0.0, 1.0, 0.0, 3.0], [0.0, -1.0, 0.0, 1.0],
			[0.0, 0.0, 1.0, at.z + half], [0.0, 0.0, -1.0, half - at.z]]]


## Doors that open to walkers, triggers (once, repeating, waiting) that shut or lock them, hurts and pushes, on a grid.
func _fixture() -> Dictionary:
	var movers: Array = []
	var volumes: Array = []
	var links: Array = []
	for i in DOORS:
		var at := _centre(i)
		movers.append({"entity": i + 1, "model": i + 1, "kind": "slide", "classname": "func_door", "targetname": "door%d" % i,
			"origin": [at.x, 0.0, at.z], "mins": [at.x - 0.5, 0.0, at.z - 1.0], "maxs": [at.x + 0.5, 3.0, at.z + 1.0],
			"direction": [0.0, 1.0, 0.0], "distance": 3.0, "travel_time": 0.5, "speed": 6.0, "wait": 0.5 if i % 2 == 0 else -1.0,
			"locked": false, "toggle": false, "start_open": i % 5 == 4, "use": false, "touch": true, "solid": true})
	for i in TRIGGERS:
		var entity := 100 + i
		volumes.append({"entity": entity, "model": entity, "kind": "once" if i % 8 == 7 else "multiple", "classname": "trigger_multiple",
			"targetname": "t%d" % i, "wait": [0.0, 0.5, 1.0][i % 3], "disabled": i % 7 == 6, "brushes": _box(_centre(DOORS + i), 1.0), "outputs": []})
		for output: String in ["OnTrigger", "OnEndTouch"]:
			links.append({"from": entity, "from_name": "", "output": output, "target": "door%d" % (i % DOORS),
				"input": "Open" if output == "OnTrigger" else "Close", "param": "", "delay": 0.1 * float(i % 3), "times": -1,
				"special": false, "to": [i % DOORS + 1]})
	for i in HAZARDS:
		var entity := 200 + i
		var push := i % 4 == 3
		volumes.append({"entity": entity, "model": entity, "kind": "push" if push else "hurt",
			"classname": "trigger_push" if push else "trigger_hurt", "targetname": "h%d" % i, "wait": 0.0, "disabled": i % 6 == 5,
			"damage": 10.0 + float(i), "speed": 100.0, "direction": [1.0, 0.0, 0.0], "spawnflags": 1,
			"brushes": _box(_centre(DOORS + TRIGGERS + i), 1.0), "outputs": []})
	return {"movers": movers, "volumes": volumes, "entities": [], "links": links}


## The fixture's mechanics on the game's own callables; what its volumes do goes to [param log] and touches nobody.
func _mechanics(game: ZzGame, mech: ZzMechanics, on: bool, log: PackedStringArray) -> ZzMechanics:
	var said: Array[PackedStringArray] = [log]
	mech.tick_rate = TICK_RATE
	mech.authoritative = true
	mech.occupants_fn = game._mechanics_occupied
	mech.points_fn = game._mechanics_points
	mech.bodies_fn = game._volume_bodies
	mech.damage_fn = func(body: Variant, amount: float, _kind: String, entity: int) -> void:
		var _a := said[0].append("hurt %d %.3f %d" % [(body as Object).get_instance_id(), amount, entity])
	mech.move_fn = func(body: Variant, motion: Variant) -> void:
		var _a := said[0].append("move %d %s" % [(body as Object).get_instance_id(), str(motion)])
	mech.set_meta(&"said", said)
	mech.lane = game.map_bodies.lane(game._mechanics_occupied, game._mechanics_points, game._volume_bodies)
	if not on:
		mech.lane.enabled_fn = func() -> bool: return false
	add_child(mech)
	mech.build(FakeWorld.new(_fixture()), Callable(), true)
	return mech


static func _said(mech: ZzMechanics) -> PackedStringArray:
	return (mech.get_meta(&"said") as Array[PackedStringArray])[0]


static func _state(mech: ZzMechanics) -> String:
	var out := PackedStringArray()
	for m in mech._movers:
		var _a := out.append("%s %s %s %s %s" % [m["dir"], m["from"], m["start"], m.get("last_near", 0), m["locked"]])
	for v in mech._volumes:
		var _b := out.append("%s %s %s" % [v["inside"], v["ready"], v["enabled"]])
	return "|".join(out)


## Puts every survivor and zombie on or beside a random box's edge, or anywhere.
static func _scatter(game: ZzGame, rng: RandomNumberGenerator) -> void:
	for p in game.survivors():
		p.controller.state.position = _spot(rng)
	for npc in game.horde.spawner.all_npcs():
		if npc.is_alive():
			(npc.node as Node3D).global_position = _spot(rng)


static func _spot(rng: RandomNumberGenerator) -> Vector3:
	var at := _centre(rng.randi_range(0, DOORS + TRIGGERS + HAZARDS - 1))
	var reach := 1.2 if rng.randf() < 0.6 else 6.0
	return at + Vector3(rng.randf_range(-reach, reach), rng.randf_range(-2.0, 3.0), rng.randf_range(-reach, reach))


func _test_parity(game: ZzGame, native: bool) -> void:
	_section("doors, triggers and hurts do the same with the lane as without, over seeded movement")
	var fast := _mechanics(game, ZzMechanics.new(), true, PackedStringArray())
	var slow := _mechanics(game, ZzMechanics.new(), false, PackedStringArray())
	_check(fast.mover_count() == DOORS and fast._volumes.size() == TRIGGERS and fast._toggles.size() == HAZARDS, "the fixture reads",
		"%d doors, %d triggers, %d hazards" % [fast.mover_count(), fast._volumes.size(), fast._toggles.size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 1223
	var split := -1
	var opened := 0
	var inside := 0
	for t in range(1, STEPS + 1):
		if t % 24 == 1:
			_scatter(game, rng)
		game.simulate(TICK)
		fast.step(t)
		slow.step(t)
		if split < 0 and _state(fast) != _state(slow):
			split = t
		opened += 1 if int(slow._movers[t % DOORS]["dir"]) > 0 else 0
		inside += 1 if bool(slow._volumes[t % TRIGGERS]["inside"]) else 0
		if t % 64 == 0:
			await get_tree().physics_frame
	_check(split < 0, "every door and trigger has the same state every tick", "first difference at tick %d" % split)
	_check(_said(fast) == _said(slow), "the same hits and pushes on the same bodies in the same order", "%d and %d" % [_said(fast).size(), _said(slow).size()])
	_check(opened > 0 and inside > 0 and _said(slow).size() > 20, "and something happened (doors, triggers, hits)",
		"%d, %d, %d" % [opened, inside, _said(slow).size()])
	print("    %s" % fast.lane.describe())
	var saved := [fast.lane.volumes_skipped, fast.lane.doors_skipped, fast.lane.bodies_skipped]
	_check(saved.min() > 0 if native else saved.max() == 0, "the lane spared volumes, doors and bodies where the library is", str(saved))
	_check(slow.lane.calls == 0, "switched off, it is not called", "%d" % slow.lane.calls)
	fast.free()
	slow.free()
	_finished()


func _test_fallback(game: ZzGame) -> void:
	_section("callables the lane does not stand for are asked as before")
	var mech := _mechanics(game, ZzMechanics.new(), true, PackedStringArray())
	var asked := [0, 0]
	mech.occupants_fn = func(_zone: AABB) -> bool:
		asked[0] += 1
		return false
	mech.bodies_fn = func() -> Array:
		asked[1] += 1
		return []
	for t in range(1, 65):
		mech.step(t)
	_check(asked[0] == 16 * DOORS and mech.lane.doors_skipped == 0, "another door test is asked for every door", str(asked))
	_check(asked[1] == 32 and mech.lane.bodies_skipped == 0, "another body list is read whole", str(asked))
	mech.free()
	game.config.native_mechanics = false
	mech = _mechanics(game, ZzMechanics.new(), true, PackedStringArray())
	for t in range(1, 65):
		mech.step(t)
	_check(mech.lane.calls == 0, "zz_native_mechanics 0 keeps the script", "%d" % mech.lane.calls)
	game.config.native_mechanics = true
	for t in range(65, 129):
		mech.step(t)
	_check((mech.lane.calls > 0) == Lane.available(), "and 1 takes it up again in a running match", "%d" % mech.lane.calls)
	mech.free()
	_finished()


func _test_overrides(game: ZzGame, native: bool) -> void:
	_section("a script that overrides a test is asked")
	var own := OwnDoors.new()
	var _m := _mechanics(game, own, true, PackedStringArray())
	for t in range(1, 65):
		own.step(t)
	_check(own.asked == 16 * DOORS and own.lane.doors_skipped == 0, "a mechanics script's own _occupied answers for every door", "%d" % own.asked)
	_check((own.lane.volumes_skipped > 0) == native, "its triggers still use the lane", "%d" % own.lane.volumes_skipped)
	own.free()

	var mod := GDScript.new()
	mod.source_code = "extends \"res://game/zz_game.gd\"\nfunc _mechanics_occupied(_zone: AABB) -> bool:\n\treturn true\n"
	_check(mod.reload() == OK, "a game script with its own _mechanics_occupied compiles")
	var modded: ZzGame = mod.new()
	var lane: Lane = modded.map_bodies.lane(modded._mechanics_occupied, modded._mechanics_points, modded._volume_bodies)
	_check(not lane.occupants_for.is_valid(), "the lane does not answer for its doors")
	_check(lane.bodies_for.is_valid(), "and still does for the bodies it left alone")
	modded.free()
	_finished()
