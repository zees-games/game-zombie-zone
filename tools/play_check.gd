extends Node

## Plays maps in the real simulation with a team of stand-ins and reports what stops them being playable:
## survivor spawns inside geometry or over nothing, items with no floor or cut off from the horde graph,
## stand-ins or zombies falling, stand-ins standing still. One `PLAY` line per map, exit 1 on a FAIL.
## `godot --headless --path . res://tools/play_check.tscn -- --maps=a,b [--seconds=90] [--map-budget=150]`
## Add `-d` before `--path` and `--profile` after `--` for the functions the ticks spend their time in.

const ZzConfig := preload("../game/zz_config.gd")
const ZzGame := preload("../game/zz_game.gd")
const ZzMapDoc := preload("../game/zz_map_doc.gd")
const StuckMeter := preload("stuck_meter.gd")
const Scripts := preload("res://addons/gs_profiler/runtime/gs_profiler_scripts.gd")

const TICK := 1.0 / 64.0
## A drop of more than this between two samples (0.5 s) with little sideways movement is a fall.
const FALL := 6.0
## Wall-clock seconds a map may hold play while it builds navigation.
const LOAD_LIMIT := 300.0
## A tick longer than this many seconds is a fault: players see the game freeze.
const HITCH_FAULT := 5.0
const HITCH_LIMIT := 150.0

var _maps: PackedStringArray = []
var _seconds := 90.0
## Wall-clock seconds one map's sim may take once loaded; it is cut short there.
var _budget := 150.0
## `--profile` (start Godot with -d): print the functions the sim spends its time in.
var _profile := false


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--maps="):
			_maps = arg.trim_prefix("--maps=").split(",", false)
		elif arg.begins_with("--seconds="):
			_seconds = arg.trim_prefix("--seconds=").to_float()
		elif arg == "--profile":
			_profile = true
		elif arg.begins_with("--map-budget="):
			_budget = arg.trim_prefix("--map-budget=").to_float()
	_run.call_deferred()


func _run() -> void:
	var failed := 0
	for id in _maps:
		# A script error aborts _play and gives null back: that is a failure, never a pass.
		var result: Variant = await _play(StringName(id))
		failed += 0 if result is int and result == 0 else 1
	print("PLAYSUM maps=%d failed=%d" % [_maps.size(), failed])
	get_tree().quit(1 if failed > 0 or _maps.is_empty() else 0)


func _play(id: StringName) -> int:
	var started := Time.get_ticks_msec()
	var game := _new_game(id)
	await get_tree().physics_frame

	if not game.catalogue.maps.has(id):
		print("PLAY %s FAIL not in the catalogue" % id)
		game.queue_free()
		return 1

	game.next_map_id = id
	var team := clampi(int(game.catalogue.doc(id).get("survivors", 4)), 4, 8)
	for i in team:
		var player = game.add_player(StringName("u%d" % (100 + i)), "Bot%d" % i)
		player.is_bot = true
	game.start()

	while Time.get_ticks_msec() - started < LOAD_LIMIT * 1000.0 and (game.horde == null or game.horde.nav_blocks_play()):
		for i in 8:
			game.simulate(TICK)
		await get_tree().physics_frame
	await get_tree().physics_frame

	var load_s := (Time.get_ticks_msec() - started) / 1000.0
	if game.horde == null or game.horde.nav_blocks_play():
		print("PLAY %s FAIL play still waits for navigation after %.0fs" % [id, load_s])
		game.queue_free()
		return 1
	var doc: Dictionary = game.map.doc
	if str(doc.get("id", "")) != String(id):
		print("PLAY %s FAIL the game built '%s' instead" % [id, doc.get("id", "")])
		game.queue_free()
		return 1

	var faults: Array[String] = []
	var checked := Time.get_ticks_msec()
	_static_checks(game, doc, faults)
	var static_s := (Time.get_ticks_msec() - checked) / 1000.0
	var run: Dictionary = await _simulate(game, id)
	var meter: StuckMeter = run["meter"]
	_judge(run, faults)
	_check_masks(game, faults)

	print("  TIME %s: static checks %.0fs, %d ticks, slowest tick %.0f ms" % [id, static_s, run["ticks"], run["slowest"] / 1000.0])
	print("PLAY %s %s mode=%s team=%d sim=%.1fs load=%.0fs wall=%.0fs furthest=%.0fm falls=%s unreachable=%.0fs zombies=%d | %s" % [id,
		"OK" if faults.is_empty() else "FAIL", doc.get("mode", ""), team, run["t"], load_s, (Time.get_ticks_msec() - started) / 1000.0,
		run["furthest"], run["falls"], meter.unreachable, game.horde.spawner.all_npcs().size() if game.horde != null else -1, meter.line()])
	for f in faults:
		print("  FAULT %s: %s" % [id, f])
	for f: String in run["fall_notes"]:
		print("  FALL %s: %s" % [id, f])
	_print_still(id, meter)

	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	return 0 if faults.is_empty() else 1


func _new_game(id: StringName) -> ZzGame:
	var config := ZzConfig.new()
	config.warmup_seconds = 0.0
	config.survival_warmup_seconds = 0.0
	config.prestart_seconds = 0.0
	config.intermission_seconds = 0.0
	config.minimum_players = 0
	config.keep_progress = false
	config.map_ids = PackedStringArray([String(id)])
	config.survival_style = 0
	var game := ZzGame.new()
	game.name = "World"
	game.config = config
	game.tick_rate = 64
	game.authoritative = true
	game.register_service = false
	add_child(game)
	game.set_physics_process(false)
	return game


## Plays the loaded map and gives back what happened: ticks, their times, falls and how far anyone got.
func _simulate(game: ZzGame, id: StringName) -> Dictionary:
	var run := {"meter": StuckMeter.new(game), "ticks": 0, "slowest": 0, "hitched": 0, "t": 0.0,
		"last": {}, "from": {}, "falls": {}, "fall_notes": [], "furthest": 0.0}
	var kill_y := float(game.map.doc.get("kill_y", -30.0))
	var rounds: int = game.round_number
	var played := Time.get_ticks_msec()
	var scripts := Scripts.new()
	if _profile:
		var began := scripts.start()
		if not began.ok:
			print("  PROFILE off: %s" % began.error.message)

	# A hitch (a tick over half a second) does not eat the budget, up to HITCH_LIMIT: a huge map still gets played.
	while run["t"] < _seconds and Time.get_ticks_msec() - played < _budget * 1000.0 + minf(run["hitched"] / 1000.0, HITCH_LIMIT * 1000.0):
		_step(game, id, run)
		run["t"] += 32.0 * TICK
		await get_tree().physics_frame
		if game.round_number != rounds:
			rounds = game.round_number
			run["last"].clear()
			run["from"].clear()
		_watch_movers(game, kill_y, run)

	if scripts.is_running():
		var ticks: int = run["ticks"]
		for f: Dictionary in scripts.stop(20, ticks)["functions"]:
			print("  PROFILE %s self=%.0fms total=%.0fms calls/tick=%.1f %s:%s %s" % [id, f["self_ms"] * ticks, f["total_ms"] * ticks,
				f["calls_per_frame"], f["script"].get_file(), f["line"], f["function"]])
	return run


## Half a second of ticks, each one timed.
func _step(game: ZzGame, id: StringName, run: Dictionary) -> void:
	for i in 32:
		var before := Time.get_ticks_usec()
		game.simulate(TICK)
		var took := Time.get_ticks_usec() - before
		run["slowest"] = maxi(run["slowest"], took)
		run["ticks"] += 1
		if took > 500000:
			run["hitched"] += took
			print("  SLOW %s tick %d took %.1fs" % [id, run["ticks"], took / 1000000.0])
		run["meter"].sample()


func _watch_movers(game: ZzGame, kill_y: float, run: Dictionary) -> void:
	var movers := {}
	for p in game.survivors():
		if p.is_alive() and not p.watching:
			movers[String(p.player_id)] = p.feet()
	if game.horde != null and game.horde.spawner != null:
		for z: GSNpcInstance in game.horde.spawner.all_npcs():
			movers["z%d" % z.instance_id] = z.position()

	var last: Dictionary = run["last"]
	var from: Dictionary = run["from"]
	var falls: Dictionary = run["falls"]
	for key: String in movers:
		var at: Vector3 = movers[key]
		var kind := "zombie" if key.begins_with("z") else "standin"
		if kind == "standin":
			if not from.has(key):
				from[key] = at
			run["furthest"] = maxf(run["furthest"], at.distance_to(from[key]))
		if last.has(key):
			var was: Vector3 = last[key]
			var dropped := was.y - at.y > FALL and Vector2(at.x - was.x, at.z - was.z).length() < 6.0
			if dropped or (at.y < kill_y + 1.0 and was.y >= kill_y + 1.0):
				falls[kind] = int(falls.get(kind, 0)) + 1
				if run["fall_notes"].size() < 6:
					run["fall_notes"].append("%s fell from %s to %s" % [key, was.snappedf(0.1), at.snappedf(0.1)])
		last[key] = at


func _judge(run: Dictionary, faults: Array[String]) -> void:
	var t: float = run["t"]
	var falls: Dictionary = run["falls"]
	if run["slowest"] > HITCH_FAULT * 1000000.0:
		faults.append("a tick froze the game for %.0fs" % (run["slowest"] / 1000000.0))
	if t < minf(10.0, _seconds):
		faults.append("only %.1fs of play simulated in the time budget" % t)
	if int(falls.get("standin", 0)) > 0:
		faults.append("stand-ins fell %d times" % falls["standin"])
	if int(falls.get("zombie", 0)) > 5:
		faults.append("zombies fell %d times" % falls["zombie"])
	var stand: float = (run["meter"] as StuckMeter).ratio(&"standin", 20.0)
	if stand > 0.25:
		faults.append("stand-ins still %.0f%% of their walking time" % (stand * 100.0))
	if run["furthest"] < 3.0 and t >= minf(10.0, _seconds):
		faults.append("no stand-in got 3 m from its spawn")


## A rebuilt movement setup that forgot its mask walks through every clip brush.
func _check_masks(game: ZzGame, faults: Array[String]) -> void:
	var clip := game.physics.layer_mask(&"clip")
	for player in game.survivors():
		if player.controller != null and player.controller.tunables.collision_mask & clip == 0:
			faults.append("a survivor's movement sweeps no clip layer (mask %d)" % player.controller.tunables.collision_mask)
			return


func _print_still(id: StringName, meter: StuckMeter) -> void:
	for kind: StringName in [&"standin", &"common"]:
		var cells := meter.worst_cells(kind)
		if cells != "":
			print("  STILL %s %s: %s" % [id, kind, cells])
	for c in meter.cases.slice(0, 3):
		print("  CASE %s: %s" % [id, c])


func _static_checks(game: ZzGame, doc: Dictionary, faults: Array[String]) -> void:
	var players: Array = game.survivors()
	if players.is_empty():
		faults.append("no survivors seated")
		return
	var body: CharacterBody3D = players[0]
	var space := body.get_world_3d().direct_space_state
	var skip: Array[RID] = []
	for p: CharacterBody3D in players:
		skip.append(p.get_rid())

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.25
	capsule.height = 1.4
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = body.collision_mask
	query.exclude = skip

	var inside := 0
	var stuck: Array[Vector3] = []
	var no_floor := 0
	var spawns: Array = (doc.get("spawns", {}) as Dictionary).get("survivors", [])
	for s: Dictionary in spawns:
		var at := ZzMapDoc.v3(s["at"])
		query.transform = Transform3D(Basis(), at + Vector3(0.0, 1.0, 0.0))
		if not space.intersect_shape(query, 1).is_empty():
			inside += 1
			stuck.append(at)
		if _floor(space, at, 4.0, body.collision_mask, skip) == INF:
			no_floor += 1
	if inside > 0:
		faults.append("%d of %d survivor spawns inside geometry at %s" % [inside, spawns.size(), stuck.slice(0, 8)])
	if no_floor > 0:
		faults.append("%d of %d survivor spawns over nothing" % [no_floor, spawns.size()])

	var nav = game.horde.spawner.nav if game.horde != null and game.horde.spawner != null else null
	var graph: GSNpcNavGraph = GSNpcNavGraph.new(nav.data) if nav != null and nav.data != null else null
	var home: int = -1 if graph == null or spawns.is_empty() else nav.data.nearest_point(ZzMapDoc.v3(spawns[0]["at"]), 2.5)
	var floating: Array[String] = []
	var cut: Array[String] = []
	for item: Dictionary in doc.get("items", []):
		var at := ZzMapDoc.v3(item["at"])
		var name := "%s %s" % [item.get("id", item["kind"]), at.snappedf(0.1)]
		if _floor(space, at, 2.0, body.collision_mask, skip) == INF:
			floating.append(name)
		if home >= 0:
			var point: int = nav.data.nearest_point(at, 2.5)
			if point < 0 or not graph.connected(home, point):
				cut.append(name)
	if home < 0 and graph != null:
		faults.append("first spawn has no nav point within 2.5 m")
	if not floating.is_empty():
		faults.append("%d items with no floor: %s" % [floating.size(), ", ".join(floating.slice(0, 4))])
	if not cut.is_empty():
		print("  NOTE %s: %d items off the start's graph piece: %s" % [doc.get("id", ""), cut.size(), ", ".join(cut.slice(0, 4))])


func _floor(space: PhysicsDirectSpaceState3D, at: Vector3, deep: float, mask: int, skip: Array[RID]) -> float:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3(0.0, 0.6, 0.0), at + Vector3(0.0, -deep, 0.0), mask, skip)
	ray.hit_from_inside = true
	var hit := space.intersect_ray(ray)
	return INF if hit.is_empty() else (hit["position"] as Vector3).y
