extends RefCounted

## The horde's mover watch and cull (gs-spawn's GSSpawnWatch and GSSpawnCull): who is stuck or
## has fallen out of the map, and what is done about it. The game applies the actions; the watch
## is also what tools/stuck_meter.gd and the long run read, so "stuck" means one thing.

const ZzNpcs := preload("zz_npcs.gd")
const ZzUnstick := preload("zz_unstick.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const WAVE := &"wave"
## gs-spawn's watch with its rows in GameSpice Sim; a gs-spawn before it has no such file.
const ROWS := "res://addons/gs_spawn/core/gs_spawn_watch_rows.gd"
## A survivor this close to a zombie is a fight, not a snag.
const FIGHT := 3.0

var watch: GSSpawnWatch
var cull: GSSpawnCull
## Zombies the cull took out, by verdict name.
var removed: Dictionary = {}
var _horde: Object
var _watched: Dictionary = {}
## A `GSSimSpawnWatch` asked only for the living ids; null without the library.
var _native_ids: Object = null
## The kinds of the zombies sampled this tick.
var _kinds: Array[StringName] = []


func _init(p_horde: Object, kill_y: float) -> void:
	_horde = p_horde
	var rules := GSSpawnCullRules.new()
	rules.enabled = true
	rules.kill_y = kill_y
	# Stuck is nudged along its way; the horde's rescue repaths and relocates on its own clock.
	rules.stuck_action = GSSpawnDecision.Action.NUDGE
	rules.cooldown_sec = 4.0
	rules.fell_out_action = GSSpawnDecision.Action.DESPAWN
	# Off nav and unreachable are not judged here, and "far" is asked for at a wave's overtime
	# (see tidy_far), never on a clock: a wave is meant to come a long way.
	rules.off_nav_action = GSSpawnDecision.Action.IGNORE
	rules.unreachable_action = GSSpawnDecision.Action.IGNORE
	rules.far_action = GSSpawnDecision.Action.DESPAWN
	rules.far_sec = 1.0e9
	var rows: GDScript = load(ROWS) if ResourceLoader.exists(ROWS) else null
	watch = rows.make(rules) if rows != null else null  # perf-lint: allow dynamic_call once per horde

	if watch == null:
		watch = GSSpawnWatch.new(rules)

	cull = GSSpawnCull.new(rules)
	cull.nudge_fn = _nudge
	cull.despawn_fn = _despawn


## Once a horde tick: tells the watch who lives and where they are, and applies what the cull decides.
func tick(delta: float) -> void:
	var here := PackedVector3Array()

	for id: StringName in _horde.survivor_ids():
		here.append(_horde.survivor_position(id))

	watch.set_players(here)

	# Asked each tick, so a watch a mod puts in its place is told in the way it knows.
	if watch.has_method(&"open"):  # perf-lint: allow dynamic_call one question a tick
		var _culled := cull.apply(cull.process(_watch_rows(here, delta)))
		return

	var seen := {}

	for npc: GSNpcInstance in _horde.spawner.all_npcs():
		if not npc.is_alive():
			continue

		seen[npc.instance_id] = true
		var kind := &"special" if ZzNpcs.is_special(npc.def.id) else &"common"
		watch.report(npc.instance_id, npc.position(), kind, walks(npc, here))

	for id: int in _watched.keys():
		if not seen.has(id):
			watch.forget(id)
			cull.forget(id)

	_watched = seen
	var _applied := cull.apply(cull.process(watch.advance(delta)))


## The same with the watch's rows in GameSpice Sim: it says whose sample is due (a thirtieth of the horde a tick), and only
## those are asked where they are and whether they walk.
func _watch_rows(here: PackedVector3Array, delta: float) -> Array[GSSpawnVerdict]:
	var spawner: GSNpcSpawner = _horde.spawner
	var ids := _living(spawner)
	var at := PackedVector3Array()
	var goals := PackedByteArray()
	var wanted: PackedInt64Array = watch.open(ids, delta)  # perf-lint: allow dynamic_call one call for the whole horde

	for id: int in watch.gone():  # perf-lint: allow dynamic_call one call a tick
		cull.forget(id)

	_kinds.clear()

	for id in wanted:
		var npc := spawner.get_npc(id)
		at.append(npc.position())
		goals.append(int(walks(npc, here)))
		_kinds.append(&"special" if ZzNpcs.is_special(npc.def.id) else &"common")

	return watch.judge(at, goals, _kinds)  # perf-lint: allow dynamic_call one call for every sample of the tick


# native-twin: GSSimSpawnWatch.living
## The ids of [param spawner]'s living zombies: one native call for a stock spawner.
func _living(spawner: GSNpcSpawner) -> PackedInt64Array:
	if _native_ids == null and ClassDB.class_exists(&"GSSimSpawnWatch"):
		_native_ids = ClassDB.instantiate(&"GSSimSpawnWatch")

	if spawner.get_script() == GSNpcSpawner and _native_ids != null and _native_ids.has_method(&"living"):  # perf-lint: allow dynamic_call once a tick for the whole horde
		var got: Variant = _native_ids.call(&"living", spawner)  # perf-lint: allow dynamic_call one call for the whole horde

		if got != null:
			return got

	var ids := PackedInt64Array()

	for npc in spawner.all_npcs():
		ids.append(npc.instance_id)

	return ids


## Whether [param npc] has somewhere to go and is going: chasing, investigating or luring on a
## path it has not finished. Idle, at the boards, swinging, staggered, held up behind a shut gate
## or within [constant FIGHT] of a survivor it is not.
func walks(npc: GSNpcInstance, survivors: Variant) -> bool:
	var brain = npc.brain

	if brain == null:
		return false

	var state: StringName = brain.get(&"state")

	# A special's brain names its walking states approach and retreat, never chase.
	if state != &"chase" and state != &"investigate" and state != &"lure" and state != &"approach" and state != &"retreat":
		return false

	# At its place round a lure it stands by design.
	if state == &"lure" and brain.has_method(&"at_lure") and brain.at_lure():
		return false

	# With no way to go (a shut gate between it and who it chases) it waits, which is the rule's
	# doing and not a snag: only a mover with a path it does not follow is stuck.
	var path: GSNpcPath = brain.get(&"path")

	if path == null or path.partial or path.points.is_empty() or path.current(Vector3.INF) == Vector3.INF:
		return false

	# At the boards, even between two blows or in the hop the body takes there.
	var b := npc.node

	if b != null and _horde.barricade_in_way(npc.position(), b.get(&"wish")) != "":
		return false

	if bool(brain.get(&"bashing")) or brain.has_method(&"staggered") and brain.staggered() \
			or brain.has_method(&"swinging") and brain.swinging():
		return false

	var at := npc.position()

	for spot: Vector3 in survivors:
		if spot.distance_to(at) < FIGHT:
			return false

	return true


## A wave's overtime tidy: [param npcs] go through the cull as lost ("far"), so they are counted
## like any other removal. Returns how many were removed.
func tidy_far(npcs: Array[GSNpcInstance]) -> int:
	var verdicts: Array[GSSpawnVerdict] = []

	for npc in npcs:
		var v := GSSpawnVerdict.new()
		v.id = npc.instance_id
		v.kind = npc.def.id if npc.def != null else &""
		v.category = GSSpawnVerdict.Category.FAR
		v.seconds = watch.rules.far_sec
		v.position = npc.position()
		v.time = watch.now
		verdicts.append(v)

	return cull.apply(cull.process(verdicts))


func describe() -> String:
	return "%s; removed %s" % [cull.describe(), removed]


func _nudge(id: Variant, v: GSSpawnVerdict) -> void:
	var npc: GSNpcInstance = _horde.spawner.get_npc(int(id))
	var b := npc.node as ZzZombieBody if npc != null else null

	if b == null or b.anchored:
		return

	var toward := Vector3.INF
	var best := INF

	for sid: StringName in _horde.survivor_ids():
		var p: Vector3 = _horde.survivor_position(sid)
		var gap := p.distance_to(v.position)

		if gap < best:
			best = gap
			toward = p

	if toward != Vector3.INF and ZzUnstick.nudge(b, toward - b.global_position):
		_horde.stuck_nudges += 1


func _despawn(id: Variant, v: GSSpawnVerdict) -> void:
	var npc: GSNpcInstance = _horde.spawner.get_npc(int(id))

	if npc == null:
		return

	var label := GSSpawnVerdict.category_name(v.category)
	removed[label] = int(removed.get(label, 0)) + 1

	if v.category == GSSpawnVerdict.Category.FELL_OUT:
		_horde.note_fallen(npc)

	if npc.owner_id == WAVE:
		_horde.refused_wave += 1

	var _gone: bool = _horde.spawner.remove(npc.instance_id, GSNpcSpawner.REASON_CLEANUP)
