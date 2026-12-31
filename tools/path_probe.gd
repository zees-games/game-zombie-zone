extends Node
## Where a bot's path call goes (snap, plan, NARROW retry, smoothing) and which ticks of a bot match hitch, on one map.
##   hv . scene res://tools/path_probe.tscn -- --map=gm_balkans [--bots=32] [--ticks=600] [--pairs=300]
## The last line splits the bare search: AStar3D against GSNpcNavNativeSearch on the same pairs.

const ZzConfig := preload("../game/zz_config.gd")
const ZzGame := preload("../game/zz_game.gd")

var _game: ZzGame


func _ready() -> void:
	GSLog.set_level(GSLog.Level.WARN)
	_run.call_deferred()


func _run() -> void:
	var map := "gm_balkans"
	var bots := 32
	var ticks := 600
	var pairs := 300
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			map = a.substr(6)
		elif a.begins_with("--bots="):
			bots = int(a.substr(7))
		elif a.begins_with("--ticks="):
			ticks = int(a.substr(8))
		elif a.begins_with("--pairs="):
			pairs = int(a.substr(8))
	var config := ZzConfig.new()
	config.warmup_seconds = 0.0
	config.minimum_players = bots
	config.map_ids = PackedStringArray([map])
	_game = ZzGame.new()
	_game.config = config
	_game.authoritative = true
	_game.draw_world = false
	_game.register_service = false
	add_child(_game)
	_game.set_physics_process(false)
	for b in bots:
		var p := _game.add_player(StringName("b%d" % b), "Bot%d" % b)
		p.is_bot = true
	var t0 := Time.get_ticks_usec()
	_game.start()
	print("PROBE start %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	var wait := Time.get_ticks_usec()
	while _game.horde == null or _game.horde.spawner == null or _game.horde.spawner.nav == null \
			or not _game.horde.spawner.nav.is_ready() or _game.horde.nav_blocks_play():
		if Time.get_ticks_usec() - wait > 180000000:
			var h = _game.horde
			print("PROBE nav never ready: map %s horde %s spawner %s nav %s blocks %s" % [_game.map != null, h != null,
				h != null and h.spawner != null, h != null and h.spawner != null and h.spawner.nav != null,
				h != null and h.nav_blocks_play()])
			get_tree().quit(1)
			return
		_game.simulate(0.05)
		await get_tree().process_frame
	print("PROBE nav ready after %.0f ms" % ((Time.get_ticks_usec() - wait) / 1000.0))
	await _ticks(ticks)
	_pairs(pairs, config)
	get_tree().quit(0)


func _ticks(count: int) -> void:
	GSFrameCost.enabled = true
	GSFrameCost.take()
	var dt := 1.0 / float(maxi(_game.tick_rate, 1))
	var times := PackedFloat64Array()
	var path_ms := 0.0
	var path_calls := 0
	for i in count:
		var t := Time.get_ticks_usec()
		_game.simulate(dt)
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		times.append(ms)
		var rows := GSFrameCost.take()
		if rows.has(&"zz.bots.path"):
			path_ms += float(rows[&"zz.bots.path"]["ms"])
			path_calls += int(rows[&"zz.bots.path"]["calls"])
		if ms > 60.0:
			var top: Array = []
			for k: StringName in rows:
				if float(rows[k]["ms"]) > 5.0:
					top.append("%s=%.1f/%d(w%.1f %s)" % [k, rows[k]["ms"], rows[k]["calls"], rows[k]["worst_ms"], rows[k]["what"]])
			print("PROBE hitch tick %d %.1f ms players %d: %s" % [i, ms, _game.survivors().size(), " ".join(top)])
		if i % 10 == 9:
			await get_tree().process_frame
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for ms in times:
		total += ms
	print("PROBE ticks %d avg %.2f p50 %.2f p95 %.2f max %.1f ms; path %d calls %.1f ms (%.2f ms/call)" % [
		count, total / count, sorted[count / 2], sorted[int(count * 0.95)], sorted[count - 1], path_calls, path_ms,
		path_ms / maxf(path_calls, 1)])


func _pairs(count: int, config: ZzConfig) -> void:
	var graph := _game.horde.spawner.nav as GSNpcNavGraph if _game.horde != null and _game.horde.spawner != null else null
	if graph == null or graph.data == null:
		print("PROBE no nav")
		return
	if graph.has_method(&"relabel"):
		graph.filter = graph.get(&"bot_filter")
	var pts := graph.data.points
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var t := Time.get_ticks_usec()
	var astar: AStar3D = graph._native_for(graph.filter)
	var build_ms := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	GSNpcNavPieces.groups_of(astar, pts.size())
	print("PROBE %d points; first native build %.1f ms, pieces %.1f ms" % [pts.size(), build_ms, (Time.get_ticks_usec() - t) / 1000.0])
	var snap := 0.0
	var plan := 0.0
	var smooth := 0.0
	var worst := 0.0
	var partial := 0
	var empty := 0
	var slow: Array = []
	for i in count:
		var a := pts[rng.randi() % pts.size()] + Vector3(rng.randf_range(-0.5, 0.5), 0.3, rng.randf_range(-0.5, 0.5))
		var b := pts[rng.randi() % pts.size()] + Vector3(rng.randf_range(-0.5, 0.5), 0.3, rng.randf_range(-0.5, 0.5))
		t = Time.get_ticks_usec()
		graph.data.nearest_point(a, 2.5)
		graph.data.nearest_point(b, 2.5)
		var s_ms := (Time.get_ticks_usec() - t) / 1000.0
		t = Time.get_ticks_usec()
		var raw := graph.find_path(a, b, 2.5, true)
		var p_ms := (Time.get_ticks_usec() - t) / 1000.0
		var was_partial := graph.last_partial
		t = Time.get_ticks_usec()
		var sm := graph.find_smooth_path(a, b, 2.5, true, config.bot_smooth_horizon)
		var f_ms := (Time.get_ticks_usec() - t) / 1000.0
		snap += s_ms
		plan += p_ms
		smooth += f_ms
		worst = maxf(worst, f_ms)
		partial += int(was_partial)
		empty += int(raw.is_empty())
		if f_ms > 20.0:
			slow.append("%.1f(plan %.1f, %d pts, partial %s)" % [f_ms, p_ms, raw.size(), was_partial])
	print("PROBE pairs %d: snap %.2f plan %.2f smooth-total %.2f ms/call, worst %.1f; partial %d empty %d" % [
		count, snap / count, plan / count, smooth / count, worst, partial, empty])
	print("PROBE slow: %s" % " ".join(slow.slice(0, 20)))
	_search_split(astar, count)


## The bare search on the same filter: the engine's AStar3D against gs-sim's copy, same seeded id pairs.
func _search_split(astar: AStar3D, count: int) -> void:
	var t := Time.get_ticks_usec()
	GSNpcNavNativeSearch.prepare(astar)
	var load_ms := (Time.get_ticks_usec() - t) / 1000.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var n := astar.get_point_count()
	var engine_us := 0
	var native_us := 0
	var differ := 0
	for i in count:
		var a := rng.randi_range(0, n - 1)
		var b := rng.randi_range(0, n - 1)
		t = Time.get_ticks_usec()
		var e := astar.get_id_path(a, b, true)
		engine_us += Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		var s := GSNpcNavNativeSearch.id_path(astar, a, b, true)
		native_us += Time.get_ticks_usec() - t
		differ += int(e != s)
	print("PROBE search %d pairs: AStar3D %.2f ms/path, native %.2f ms/path (%s, load %.0f ms), %d differ" % [
		count, engine_us / 1000.0 / count, native_us / 1000.0 / count,
		"native" if GSNpcNavNativeSearch.is_native(astar) else "off", load_ms, differ])
