extends "zz_suite.gd"

const ZzMapDoc := preload("../game/zz_map_doc.gd")
const Lane := preload("../game/zz_survivors_lane.gd")
const AfterMove := preload("../game/zz_after_move_lane.gd")

## The team questions gs-sim answers, over seeded places: puddles, projectiles, a sentry's order, a bots script with its own
## idea of the team, and the volumes near a survivor after a move.

const SECTIONS := 3
const CHECKS := 10
const ROUNDS := 300
const TEAM := 10



func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	load("res://game/zz_packs.gd").root = "res://addons"
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native survivors")
	print("")
	var game := await _crowd()
	_test_answers(game)
	_test_hooks(game)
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


func _test_answers(game: ZzGame) -> void:
	_section("puddles, paths and a sentry's order are what the places say")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1223
	var puddles := 0
	var paths := 0
	var found := 0
	for step in ROUNDS:
		for p in game.survivors():
			p.place_at(_spot(rng, 8.0), 0.0)
			p.watching = rng.randf() < 0.1
		var at := _spot(rng, 8.0)
		var radius := rng.randf_range(0.5, 6.0)
		var to := _spot(rng, 8.0)
		var wanted: Array[StringName] = []
		var first := &""
		for p in game.survivors():
			if p.watching:
				continue
			var feet := p.feet()
			if absf(feet.y - at.y) <= 1.5 and Vector2(feet.x - at.x, feet.z - at.z).length() <= radius:
				wanted.append(p.player_id)
			var middle := feet + Vector3(0.0, 0.9, 0.0)
			if first == &"" and Geometry3D.get_closest_point_to_segment(middle, at, to).distance_to(middle) <= 1.0:
				first = p.player_id
		var got: Array[StringName] = []
		for p in game.survivors_within(at, radius):
			got.append(p.player_id)
		puddles += int(got != wanted)
		paths += int(game.survivor_near_segment(at, to, 1.0) != first)
		found += wanted.size()
	_check(puddles == 0 and found > ROUNDS, "a puddle finds who stands in it", "%d wrong, %d found" % [puddles, found])
	_check(paths == 0, "a projectile finds the first on its path", "%d wrong" % paths)

	var points := PackedVector3Array()
	for i in 40:
		var _p := points.append(_spot(rng, 12.0))
	var from := Vector3(0.5, 0.7, -0.5)
	var order: PackedInt32Array = game.survivors_lane.nearest_first(points, from, 2.0, 9.0)
	var near := Array(range(points.size())).filter(func(i: int) -> bool:
		return points[i].distance_to(from) >= 2.0 and points[i].distance_to(from) <= 9.0)
	near.sort_custom(func(a: int, b: int) -> bool: return points[a].distance_to(from) < points[b].distance_to(from))
	_check(Array(order) == near, "a sentry's zombies come nearest first, those out of its range left out")
	_finished()


func _test_hooks(game: ZzGame) -> void:
	_section("a bots script with its own idea of the team is asked")
	var lane: Lane = game.survivors_lane
	var team := game.survivors()
	var feet := PackedVector3Array()
	for p in team:
		var _f := feet.append(p.feet())
	_check(lane.take_roster(game.bots, team, feet), "the stock stand-ins use the lane")
	var mod := GDScript.new()
	mod.source_code = "extends \"res://game/zz_bots.gd\"\nfunc _team() -> Array[ZzPlayer]:\n\treturn []\n"
	_check(mod.reload() == OK, "a bots script with its own _team compiles")
	var own: Object = mod.new(game)
	_check(not lane.take_roster(own, team, feet), "its searches are its own")
	if own is Node:
		(own as Node).free()
	_finished()


## A kind of volume the lane calls far must be one the script rules find nothing of, at every place asked.
func _test_near(game: ZzGame) -> void:
	_section("a volume the lane leaves out is one the script rules do not touch")
	var player: ZzPlayer = game.survivors()[0]
	var water: Array[AABB] = [AABB(Vector3(-4, -2, -4), Vector3(3, 2.4, 3)), AABB(Vector3(9, 0, 9), Vector3(2, 3, 2))]
	var ladders: Array[AABB] = [AABB(Vector3(2, 0, 2), Vector3(0.2, 4, 1)), AABB(Vector3(-9, 1, 3), Vector3(1, 3, 0.1))]
	player.water = water
	_check(player.after_move == null, "new water takes the lane off until the game shares it again")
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
