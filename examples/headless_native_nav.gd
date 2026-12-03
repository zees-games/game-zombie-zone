extends GSGameCheckSuite

const ZzMapDoc := preload("../game/zz_map_doc.gd")
const ZzNpcs := preload("../game/zz_npcs.gd")
const ZzNavGraph := preload("../game/zz_nav_graph.gd")

## The horde's navigation graph built in gs-sim ([member GSNpcNavBuilder.native_nav], cvar `npc_native_nav`) is the script
## build's on real maps, and so is gs-npc's [code]GSSimNavLine[/code] straight walk. Without the library the parity half is
## skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

const SECTIONS := 5
const CHECKS := 27
## The search parity's checks: two per map and the library one.
const SEARCH_CHECKS := 5
const SEARCH_PAIRS := 2000
## The walk parity's checks: three per map and the library one.
const WALK_CHECKS := 7
const WALK_LEGS := 3000
const WALK_SEED := 20261202
## Synthetic prune cuts per map, so the parity crosses cut edges too (a suite's graphs are not physics-pruned).
const WALK_CUTS := 40
const NATIVE := &"GSSimNavBuild"
## gs-game's shared NPC rows ([constant GSGameNativeCvars.SWITCHES]) this game relies on.
const SHARED: Array[String] = ["npc_native_nav", "npc_native_avoid"]
## Two maps of different builds: a city of boxes and a house of floors and stairs. Skipped when maps/ is not linked.
const MAPS: Array[String] = ["zm_chaos_city", "zs_goth_house"]

var _entered := 0
var _finished := 0
## The native build's graph of each map that built one, for the walk parity.
var _graphs: Array[GSNpcNavData] = []


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native navigation")
	print("")
	_entered += 1
	print("the switches: on by default, each shared row a static that is there")
	_check(GSNpcNavBuilder.native_nav, "GSNpcNavBuilder.native_nav (npc_native_nav) is on by default")
	_check(GSNpcAiAvoidance.native_avoid, "GSNpcAiAvoidance.native_avoid (npc_native_avoid) is on by default")
	var missing := PackedStringArray()
	var found := 0
	for row: Array in GSGameNativeCvars.SWITCHES:
		if not (str(row[0]) in SHARED):
			continue
		found += 1
		var script := load(str(row[1])) as Script
		if script == null or not (script.get(StringName(str(row[2]))) is bool):
			missing.append(str(row[0]))
	_check(missing.is_empty() and found == SHARED.size(), "gs-game's npc_native_nav and npc_native_avoid rows name bool statics",
		"missing %s, %d of %d rows" % [missing, found, SHARED.size()])
	_finished += 1

	_entered += 1
	print("the builder follows the switch")
	GSNpcNavBuilder.native_nav = false
	var off := GSNpcNavBuilder.new()
	off.begin(&"switch", "probe")
	var off_native := off.is_native()
	off.cancel()
	GSNpcNavBuilder.native_nav = true
	var on := GSNpcNavBuilder.new()
	on.begin(&"switch", "probe")
	var on_native := on.is_native()
	on.cancel()
	var has_switch := ClassDB.class_exists(NATIVE)
	_check(not off_native, "npc_native_nav 0: the builder keeps the script passes")
	_check(not has_switch or on_native, "npc_native_nav 1: the builder takes the native passes")
	if not has_switch:
		print("  gs-sim's navigation build or gs-npc's switch is not there: the parity half is skipped")
		_check(OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_finished += 1
		_report_sections(_entered, _finished, SECTIONS - 3, CHECKS - 9 - WALK_CHECKS - SEARCH_CHECKS)
		return
	_check(true, "the library has the navigation build")
	_finished += 1

	_entered += 1
	print("real maps, script build against native build")
	var built := 0
	for id in MAPS:
		built += _compare(id)
	_check(built == MAPS.size() or not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://maps")),
		"every map with maps/ linked has a graph to compare", "%d of %d" % [built, MAPS.size()])
	_finished += 1

	_entered += 1
	print("the straight-line walk: native against script on each map's graph")
	var native_line := ClassDB.class_exists(&"GSSimNavLine")
	_check(native_line or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library has the line walk (GS_SIM_REQUIRE_NATIVE=1)")
	for i in MAPS.size():
		_walk_parity(MAPS[i], _graphs[i] if i < _graphs.size() else null)
	_finished += 1

	_entered += 1
	print("the path search: gs-sim's against AStar3D.get_id_path on each map's graph")
	_check(ClassDB.class_exists(GSNpcNavNativeSearch.NATIVE_CLASS) or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1",
		"the library has the path search (GS_SIM_REQUIRE_NATIVE=1)")
	for i in MAPS.size():
		_search_parity(MAPS[i], _graphs[i] if i < _graphs.size() else null)
	_finished += 1

	_report_sections(_entered, _finished, SECTIONS, CHECKS)


## One map's walk parity: three checks. Every filter's native answers (centre and flanked) equal the script's.
func _walk_parity(id: String, data: GSNpcNavData) -> void:
	if data == null or data.points.size() < 100:
		for i in 3:
			_check(true, "%s: walk parity skipped without its graph" % id)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = WALK_SEED
	var n := data.points.size()
	var cuts := PackedVector3Array()
	var probe := ZzNavGraph.new(data)
	for c in WALK_CUTS:
		var i := rng.randi_range(0, n - 1)
		var near := probe.neighbours(i)
		if not near.is_empty():
			cuts.append(data.points[i])
			cuts.append(data.points[near[rng.randi_range(0, near.size() - 1)]])
	data.remember_cut_edges(cuts)
	var graph := ZzNavGraph.new(data)
	var starts := PackedVector3Array()
	var ends := PackedVector3Array()
	var corridors := PackedFloat64Array()
	for k in WALK_LEGS:
		var a := data.points[rng.randi_range(0, n - 1)] + Vector3(rng.randf_range(-0.6, 0.6), 0.0, rng.randf_range(-0.6, 0.6))
		var turn := rng.randf_range(0.0, TAU)
		starts.append(a)
		ends.append(a + Vector3(cos(turn), 0.0, sin(turn)) * rng.randf_range(0.0, 14.0))
		corridors.append(-1.0 if k % 2 == 0 else rng.randf_range(0.2, 1.5))
	var filters: Array[GSNpcNavFilter] = [GSNpcNavFilter.cautious(), graph.bot_filter, null]
	var kept := graph.filter
	var bound := 0
	var differ := 0
	var walkable := 0
	var native_usec := 0
	var script_usec := 0
	var flanked := PackedByteArray()
	flanked.resize(WALK_LEGS)
	var centre := PackedByteArray()
	centre.resize(WALK_LEGS)
	for f in filters:
		graph.filter = f
		graph._line.clear()
		graph._line.bind(graph, graph._native_for(f))
		if graph._line.is_native(graph):
			bound += 1
		var t0 := Time.get_ticks_usec()
		for k in WALK_LEGS:
			flanked[k] = 1 if graph.can_walk_straight(starts[k], ends[k], corridors[k]) else 0
			centre[k] = 1 if graph._line.can_walk_straight(graph, starts[k], ends[k], corridors[k]) else 0
		native_usec += Time.get_ticks_usec() - t0
		graph._unbind_line()
		t0 = Time.get_ticks_usec()
		for k in WALK_LEGS:
			var whole := graph.can_walk_straight(starts[k], ends[k], corridors[k])
			var line: bool = graph._line.script_walk(graph, starts[k], ends[k], corridors[k])
			if whole != (flanked[k] == 1) or line != (centre[k] == 1):
				differ += 1
			if whole:
				walkable += 1
		script_usec += Time.get_ticks_usec() - t0
	graph.filter = kept
	graph._line.clear()
	var legs := WALK_LEGS * filters.size()
	var native := GSNpcNavBuilder.native_nav and ClassDB.class_exists(&"GSSimNavLine")
	print("  navline bench: %s, %d points, %d legs x 2 walks: native %.2f us/leg, script %.2f us/leg (native %s)" % [
		id, n, legs, float(native_usec) / legs, float(script_usec) / legs, "bound" if bound > 0 else "off"])
	_check(bound == (filters.size() if native else 0), "%s: the native walk binds for every filter while the library has it" % id,
		"%d of %d" % [bound, filters.size()])
	_check(differ == 0, "%s: the native walk answers as the script over %d legs with cut edges" % [id, legs], "%d differ" % differ)
	_check(walkable > legs * 0.1 and walkable < legs * 0.9, "%s: the legs test both answers" % id, "%d of %d walkable" % [walkable, legs])


## One map's search parity: two checks. Every filter's native id path is the engine's, partial and unreachable pairs
## included, before and after stall weights change under it.
func _search_parity(id: String, data: GSNpcNavData) -> void:
	if data == null or data.points.size() < 100:
		for i in 2:
			_check(true, "%s: search parity skipped without its graph" % id)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = WALK_SEED + 1
	var n := data.points.size()
	var graph := ZzNavGraph.new(data)
	var filters: Array[GSNpcNavFilter] = [GSNpcNavFilter.cautious(), graph.bot_filter, null]
	var loaded := 0
	var differ := 0
	var found := 0
	var partial_found := 0
	var native_usec := 0
	var engine_usec := 0
	var pairs := 0
	for f in filters:
		var astar: AStar3D = graph._native_for(f)
		GSNpcNavNativeSearch.prepare(astar)
		if GSNpcNavNativeSearch.is_native(astar):
			loaded += 1
		for phase in 2:
			if phase == 1:
				for k in 40:
					var w := rng.randi_range(0, n - 1)
					astar.set_point_weight_scale(w, astar.get_point_weight_scale(w) * rng.randf_range(1.5, 8.0))
					GSNpcNavNativeSearch.sync_weight(astar, w)
			for k in SEARCH_PAIRS / 2:
				var a := rng.randi_range(0, n - 1)
				var b := rng.randi_range(0, n - 1)
				var partial := k % 2 == 1
				var t0 := Time.get_ticks_usec()
				var engine := astar.get_id_path(a, b, partial)
				engine_usec += Time.get_ticks_usec() - t0
				t0 = Time.get_ticks_usec()
				var native := GSNpcNavNativeSearch.id_path(astar, a, b, partial)
				native_usec += Time.get_ticks_usec() - t0
				pairs += 1
				if engine != native:
					differ += 1
				if not engine.is_empty():
					found += 1
					if partial and engine[engine.size() - 1] != b:
						partial_found += 1
	print("  navsearch bench: %s, %d points, %d pairs: native %.3f ms/path, AStar3D %.3f ms/path, %d found, %d partial (native %s)" % [
		id, n, pairs, native_usec / 1000.0 / pairs, engine_usec / 1000.0 / pairs, found, partial_found,
		"loaded" if loaded > 0 else "off"])
	var native_on := GSNpcNavNativeSearch.available()
	_check(loaded == (filters.size() if native_on else 0), "%s: the native search loads for every filter while the library has it" % id,
		"%d of %d" % [loaded, filters.size()])
	_check(differ == 0 and found > 0 and found < pairs, "%s: the native search answers the engine's ids over %d pairs" % [id, pairs],
		"%d differ, %d of %d found" % [differ, found, pairs])


## One map's whole job, script then native: four checks. 1 when both built a graph of a hundred points or more.
func _compare(id: String) -> int:
	var path := "res://maps/%s.json" % id
	if not FileAccess.file_exists(path):
		for i in 4:
			_check(true, "%s: skipped without maps/" % id)
		return 0
	var doc: Dictionary = ZzMapDoc.parse_json(FileAccess.get_file_as_string(path), path).value
	GSNpcNavBuilder.native_nav = false
	var script_nav := ZzNpcs.nav_job(doc, Callable(), PackedStringArray(), [], false, true).run_blocking()
	GSNpcNavBuilder.native_nav = true
	var job := ZzNpcs.nav_job(doc, Callable(), PackedStringArray(), [], false, true)
	var probe: GSNpcNavBuilder = job.make_builder.call(ZzNpcs.LINK_TEST_HEIGHTS, {})
	probe.begin(StringName(id), "probe")
	var ran_native := probe.is_native()
	probe.cancel()
	var native_nav := job.run_blocking()
	if native_nav != null:
		_graphs.resize(MAPS.find(id))
		_graphs.append(native_nav)
	var both := script_nav != null and native_nav != null
	_check(ran_native and both, "%s: the native passes ran and both builds gave a graph" % id)
	if not both:
		for i in 3:
			_check(false, "%s: no graph to compare" % id)
		return 0
	_check(native_nav.points == script_nav.points and native_nav.areas == script_nav.areas and native_nav.flags == script_nav.flags,
		"%s: the same points, areas and flags" % id, "%d vs %d points" % [native_nav.point_count(), script_nav.point_count()])
	_check(native_nav.edges == script_nav.edges, "%s: the same edges in the same order" % id,
		"%d vs %d" % [native_nav.edges.size(), script_nav.edges.size()])
	_check(native_nav.cover_positions == script_nav.cover_positions and native_nav.cover_normals == script_nav.cover_normals
			and native_nav.cover_flags == script_nav.cover_flags,
		"%s: the same cover" % id, "%d vs %d" % [native_nav.cover_positions.size(), script_nav.cover_positions.size()])
	return 1 if script_nav.point_count() >= 100 else 0
