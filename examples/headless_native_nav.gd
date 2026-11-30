extends GSGameCheckSuite

const ZzMapDoc := preload("../game/zz_map_doc.gd")
const ZzNpcs := preload("../game/zz_npcs.gd")
const ZzBrainMove := preload("../npcs/zz_zombie_brain_move.gd")

## The horde's navigation graph built in gs-sim ([member ZzNpcs.native_nav], cvar `zz_native_nav`, on by default) is the
## script build's: on real maps, the whole job (strict pass, prune, reach) gives the same points, areas, flags, edges
## and cover. Also the game's native switches: on by default, the builder follows `zz_native_nav`, and every
## [constant ZzNpcs.NATIVE_SWITCHES] row names a static that is there. Without the library the parity half is
## skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

const SECTIONS := 3
const CHECKS := 15
const NATIVE := &"GSSimNavBuild"
## Two maps of different builds: a city of boxes and a house of floors and stairs. Skipped when maps/ is not linked.
const MAPS: Array[String] = ["zm_chaos_city", "zs_goth_house"]

var _entered := 0
var _finished := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("zombiezone native navigation")
	print("")
	_entered += 1
	print("the switches: on by default, each row a static that is there")
	_check(ZzNpcs.native_nav, "ZzNpcs.native_nav (zz_native_nav) is on by default")
	_check(ZzBrainMove.native_avoid, "the brain's native_avoid (zz_native_avoid) is on by default")
	var missing := PackedStringArray()
	for row: Array in ZzNpcs.NATIVE_SWITCHES:
		var script := load(str(row[1])) as Script
		if script == null or not (script.get(StringName(str(row[2]))) is bool):
			missing.append(str(row[0]))
	_check(missing.is_empty() and ZzNpcs.NATIVE_SWITCHES.size() == 2, "every native switch names a bool static",
		"missing %s" % [missing])
	_finished += 1

	_entered += 1
	print("the builder follows the switch")
	var has_switch := &"native_enabled" in GSNpcNavBuilder.new()
	ZzNpcs.native_nav = false
	var off := ZzNpcs.new_builder()
	ZzNpcs.native_nav = true
	var on := ZzNpcs.new_builder()
	_check(not has_switch or not bool(off.get(&"native_enabled")), "zz_native_nav 0: the builder keeps the script passes")
	_check(not has_switch or bool(on.get(&"native_enabled")), "zz_native_nav 1: the builder asks for the native passes")
	if not has_switch or not ClassDB.class_exists(NATIVE):
		print("  gs-sim's navigation build or gs-npc's switch is not there: the parity half is skipped")
		_check(OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_finished += 1
		_report_sections(_entered, _finished, SECTIONS - 1, CHECKS - 9)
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

	_report_sections(_entered, _finished, SECTIONS, CHECKS)


## One map's whole job, script then native: four checks. 1 when both built a graph of a hundred points or more.
func _compare(id: String) -> int:
	var path := "res://maps/%s.json" % id
	if not FileAccess.file_exists(path):
		for i in 4:
			_check(true, "%s: skipped without maps/" % id)
		return 0
	var doc: Dictionary = ZzMapDoc.parse_json(FileAccess.get_file_as_string(path), path).value
	ZzNpcs.native_nav = false
	var script_nav := ZzNpcs.nav_job(doc, Callable(), PackedStringArray(), [], false, true).run_blocking()
	ZzNpcs.native_nav = true
	var job := ZzNpcs.nav_job(doc, Callable(), PackedStringArray(), [], false, true)
	var probe: GSNpcNavBuilder = job.make_builder.call(ZzNpcs.LINK_TEST_HEIGHTS, {})
	probe.begin(StringName(id), "probe")
	var ran_native := probe.is_native()
	probe.cancel()
	var native_nav := job.run_blocking()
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
