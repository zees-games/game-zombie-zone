extends "zz_suite.gd"

const ZzLoot := preload("../game/zz_loot.gd")
const ZzBots := preload("../game/zz_bots.gd")
const ZzMapDoc := preload("../game/zz_map_doc.gd")
const Lane := preload("../game/zz_survivors_lane.gd")
const AfterMove := preload("../game/zz_after_move_lane.gd")

## The team questions gs-sim answers ([member ZzConfig.native_team]) come out as the script loops do, over seeded places:
## puddles, projectiles, the stand-ins' searches, water and a sentry's order. Without the library the lane stays off, and
## the parity section only says so: the published library is pinned, and may be older than the lane.

const SECTIONS := 4
const CHECKS := 18
const ROUNDS := 300
const TEAM := 10

## False once a stand-in used the lane while it was switched off.
var _expect_off := true


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	load("res://game/zz_packs.gd").root = "res://addons"
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native survivors")
	print("")
	_section("the lane is on by default where the library is")
	var native := Lane.available()
	_check(ZzConfig.new().native_team, "ZzConfig.native_team is on by default")
	var game := await _crowd()
	_check(game.survivors_lane.live == native, "a match takes the lane up exactly where the library has it", str(native))
	if not native:
		print("    the library has no %s here: script against script" % Lane.NATIVE)
	_finished()

	_test_parity(game, native)
	_test_fallback(game, native)
	_test_near(game)

	for world in _worlds.duplicate():
		await _dispose(world)
	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


func _crowd() -> ZzGame:
	var game := await _world(func(c: ZzConfig) -> void: _quiet(c))
	for i in TEAM:
		var p := game.add_player(StringName("u%d" % (100 + i)), "Survivor%d" % i)
		p.health.invulnerable = true
	game.start()
	await _sim(game, 0.25)
	game.map_doc["mode"] = ZzMapDoc.SURVIVAL
	game.config.bot_helpers = 3
	return game


static func _spot(rng: RandomNumberGenerator, reach: float) -> Vector3:
	return Vector3(rng.randf_range(-reach, reach), rng.randf_range(-1.5, 1.5), rng.randf_range(-reach, reach))


## Everything the lane answers, asked once with it and once without: the two rows must be the same text.
func _ask(game: ZzGame, on: bool, seed_value: int, loot: ZzLoot) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var lane: Lane = game.survivors_lane
	var _changed := lane.refresh(on)
	var team := game.survivors()
	var out := {}

	lane.open()
	var puddles := PackedStringArray()
	var paths := PackedStringArray()
	for i in 6:
		var ids := PackedStringArray()
		for p in game.survivors_within(_spot(rng, 8.0), rng.randf_range(0.5, 6.0)):
			var _a := ids.append(p.player_id)
		var _b := puddles.append(",".join(ids))
		var _c := paths.append(game.survivor_near_segment(_spot(rng, 8.0), _spot(rng, 8.0), rng.randf_range(0.2, 1.5)))
	lane.close()
	out["puddles"] = "|".join(puddles)
	out["paths"] = "|".join(paths)

	var bots: ZzBots = game.bots
	bots._take_roster()
	out["native"] = bots._native_team
	var answers := PackedStringArray()
	var lines := PackedStringArray()
	var picks := PackedStringArray()
	for p in team:
		var friend: ZzPlayer = team[rng.randi_range(0, team.size() - 1)]
		var _d := answers.append(str(bots._answers(p, friend)))
		var _e := lines.append(str(bots._friend_in_the_way(p, _spot(rng, 12.0))))
		var ids := loot.entries.keys()
		var kept: int = ids[rng.randi_range(0, ids.size() - 1)] if rng.randf() < 0.4 else -1
		var ignored: int = ids[rng.randi_range(0, ids.size() - 1)] if rng.randf() < 0.3 else -1
		var ignored_at := _spot(rng, 8.0) if ignored >= 0 else Vector3.INF
		var _f := picks.append(str(bots._best_pick(p, loot, rng.randf_range(3.0, 20.0), kept, ignored, ignored_at)))
	bots._roster_live = false
	bots._native_team = false
	out["answers"] = "|".join(answers)
	out["lines"] = "|".join(lines)
	out["picks"] = "|".join(picks)

	var boxes: Array[AABB] = [AABB(Vector3(-4, -2, -4), Vector3(5, 2.4, 5)), AABB(Vector3(-1, -2, -1), Vector3(6, 3.2, 6))]
	var levels := PackedStringArray()
	for p in team:
		p.water = boxes
		p.water_native = lane.water_for(boxes)
		var _g := levels.append(str(p.level_at(p.feet(), p.eye_position())))
		p.water_native = null
	out["water"] = "".join(levels)
	return out


func _test_parity(game: ZzGame, native: bool) -> void:
	_section("puddles, paths, stand-ins and water answer the same with the lane as without")
	var loot: ZzLoot = game.loot
	var rng := RandomNumberGenerator.new()
	rng.seed = 1223
	for i in 24:
		var _id := loot.add([ZzLoot.MEDKIT, ZzLoot.PILLS, ZzLoot.AMMO][i % 3], &"", _spot(rng, 10.0), -1.0, 50 if i % 5 == 0 else 0)
	var differs := {}
	var seen := {"puddles": {}, "paths": {}, "answers": {}, "lines": {}, "picks": {}, "water": {}}
	var native_rounds := 0
	for step in ROUNDS:
		for p in game.survivors():
			p.place_at(_spot(rng, 8.0), rng.randf_range(-180.0, 180.0))
			p.watching = rng.randf() < 0.1
			p.medkits = rng.randi_range(0, 1)
			p.pills = rng.randi_range(0, 1)
			p.points = rng.randi_range(0, 100)
		var fast := _ask(game, true, step, loot)
		var slow := _ask(game, false, step, loot)
		native_rounds += 1 if fast["native"] else 0
		_expect_off = _expect_off and not bool(slow["native"])
		for key: String in seen:
			seen[key][slow[key]] = true
			if fast[key] != slow[key] and not differs.has(key):
				differs[key] = "round %d: %s, script %s" % [step, fast[key], slow[key]]
	for key: String in seen:
		_check(not differs.has(key) and (seen[key] as Dictionary).size() > 1, "%s: the same, and not always one answer" % key, str(differs.get(key, "")))
	_check(native_rounds == (ROUNDS if native else 0) and _expect_off, "the lane answered where the library is, and never switched off", "%d" % native_rounds)
	print("    %s" % game.survivors_lane.describe())

	var points := PackedVector3Array()
	for i in 40:
		var _p := points.append(_spot(rng, 12.0))
	var from := Vector3(0.5, 0.7, -0.5)
	var ordered := true
	if native:
		var order: PackedInt32Array = game.survivors_lane.nearest_first(points, from, 2.0, 9.0)
		var wanted := Array(range(points.size())).filter(func(i: int) -> bool:
			return points[i].distance_to(from) >= 2.0 and points[i].distance_to(from) <= 9.0)
		wanted.sort_custom(func(a: int, b: int) -> bool: return points[a].distance_to(from) < points[b].distance_to(from))
		ordered = Array(order) == wanted
	_check(ordered, "a sentry's zombies come nearest first, those out of its range left out")
	_finished()


func _test_fallback(game: ZzGame, native: bool) -> void:
	_section("a bots script with its own idea of the team is asked, and the tunable switches the lane")
	var lane: Lane = game.survivors_lane
	var _on := lane.refresh(true)
	var team := game.survivors()
	var feet := PackedVector3Array()
	for p in team:
		var _f := feet.append(p.feet())
	_check(lane.take_roster(game.bots, team, feet) == native, "the stock stand-ins use the lane where the library is")
	var mod := GDScript.new()
	mod.source_code = "extends \"res://game/zz_bots.gd\"\nfunc _team() -> Array[ZzPlayer]:\n\treturn []\n"
	_check(mod.reload() == OK, "a bots script with its own _team compiles")
	var own: Object = mod.new(game)
	_check(not lane.take_roster(own, team, feet), "its searches stay script")
	if own is Node:
		(own as Node).free()

	game.config.native_team = false
	game.simulate(TICK)
	_check(not lane.live, "zz_native_team 0 keeps the script in a running match")
	_finished()


## A kind of volume the lane calls far must be one the script rules find nothing of, at every place asked.
func _test_near(game: ZzGame) -> void:
	_section("a volume the lane leaves out is one the script rules do not touch")
	var player: ZzPlayer = game.survivors()[0]
	var water: Array[AABB] = [AABB(Vector3(-4, -2, -4), Vector3(3, 2.4, 3)), AABB(Vector3(9, 0, 9), Vector3(2, 3, 2))]
	var ladders: Array[AABB] = [AABB(Vector3(2, 0, 2), Vector3(0.2, 4, 1)), AABB(Vector3(-9, 1, 3), Vector3(1, 3, 0.1))]
	player.water = water
	_check(player.after_move == null, "new water takes the lane off until the game shares it again")
	if not AfterMove.available():
		print("    the library has no near_bits here: every volume is asked")
		_check(true, "skipped: missed")
		_check(true, "skipped: left out")
		_check(true, "skipped: own rules")
		_finished()
		return
	var lane := AfterMove.new()
	lane.use_water(water)
	var tunables := player.controller.tunables
	var ladder := player.ladder
	ladder.volumes = ladders
	var rng := RandomNumberGenerator.new()
	rng.seed = 1224
	var missed := 0
	var left_out := 0
	for i in 4000:
		var feet := Vector3(rng.randf_range(-12, 12), rng.randf_range(-4, 5), rng.randf_range(-12, 12))
		var near := lane.near(null, feet, tunables, player.swim, ladder)
		var wet := player.level_at(feet, feet + Vector3.UP * tunables.stand_height) != ZzPlayer.WaterLevel.NONE
		var climbs := ladder.touching(feet, tunables.radius, tunables.stand_height).size != Vector3.ZERO
		if (wet and not near & AfterMove.WATER) or (climbs and not near & AfterMove.LADDERS):
			missed += 1
		if near == 0:
			left_out += 1
	_check(missed == 0, "nothing wet or climbable is left out", "%d missed" % missed)
	_check(left_out > 1000, "most places are near nothing", str(left_out))

	var mod := GDScript.new()
	mod.source_code = "extends \"res://game/zz_mechanics.gd\"\nfunc push_at(_f: Vector3, _h: float) -> Vector3:\n\treturn Vector3.UP\n"
	var compiled := mod.reload() == OK
	var own: Object = mod.new()
	_check(compiled and lane.near(own, Vector3(50, 0, 50), tunables, player.swim, ladder) == AfterMove.ALL, "mechanics with a push_at of their own are asked everywhere")
	if own is Node:
		(own as Node).free()
	_finished()
