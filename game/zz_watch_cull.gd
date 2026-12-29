extends RefCounted

## The horde's mover watch and cull (gs-spawn's GSSpawnWatch and GSSpawnCull): who is stuck or
## has fallen out of the map, and what is done about it. The game applies the actions; the watch
## is also what tools/stuck_meter.gd and the long run read, so "stuck" means one thing.

const ZzNative := preload("zz_native.gd")
const ZzUnstick := preload("zz_unstick.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const WAVE := &"wave"
const WATCH_HOOKS: PackedStringArray = ["report", "forget", "advance"]

var watch: GSSpawnWatch
var cull: GSSpawnCull
## Zombies the cull took out, by verdict name.
var removed: Dictionary = {}
var _horde: Object
var _watched: Dictionary = {}
## A `GSSimSpawnWatch` asked only for the living ids.
var _living_of: Object = ZzNative.create(&"GSSimSpawnWatch")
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
	watch = GSSpawnWatch.new(rules)
	cull = GSSpawnCull.new(rules)
	cull.nudge_fn = _nudge
	cull.despawn_fn = _despawn


## Once a horde tick: tells the watch who lives and where they are, and applies what the cull decides. The watch says whose
## sample is due (a thirtieth of the horde a tick); only those are asked where they are and whether they walk.
func tick(delta: float) -> void:
	var here: PackedVector3Array = _horde.tables.alive_places(_horde._survivors)  # perf-lint: allow dynamic_call a native class reached by name
	watch.set_players(here)

	# Asked each tick, as a mod may put its own watch in its place: one with its own report() or advance() is told of each.
	if GSNativeHooks.overridden(watch, GSSpawnWatch, WATCH_HOOKS, "zz.watch"):
		_tell_each(here, delta)
		return

	var due := watch.open(_living(), delta)

	for id: int in watch.gone():
		cull.forget(id)

	var seen: Array = _horde.tables.watched(_horde, due, here)  # perf-lint: allow dynamic_call a native class reached by name
	_kinds.assign(seen[2])
	var _culled := cull.apply(cull.process(watch.judge(seen[0], seen[1], _kinds)))


## The same for a mod's own watch, which is told of every zombie.
func _tell_each(here: PackedVector3Array, delta: float) -> void:
	var ids := _living()
	var state: Array = _horde.tables.watched(_horde, ids, here)  # perf-lint: allow dynamic_call a native class reached by name
	var seen := {}

	for i in ids.size():
		seen[ids[i]] = true
		watch.report(ids[i], state[0][i], state[2][i], state[1][i] == 1)

	for id: int in _watched.keys():
		if not seen.has(id):
			watch.forget(id)
			cull.forget(id)

	_watched = seen
	var _applied := cull.apply(cull.process(watch.advance(delta)))


## The ids of the horde's living zombies.
func _living() -> PackedInt64Array:
	return _living_of.living(_horde.spawner)  # perf-lint: allow dynamic_call a native class reached by name


## Whether [param npc] has somewhere to go and is going (tools/stuck_meter.gd asks it too). Idle, at the boards, swinging,
## staggered, held up behind a shut gate or in a fight it is not.
# native-twin: GSSimZzHorde.walks
func walks(npc: GSNpcInstance, survivors: Variant) -> bool:
	return _horde.tables.walks(_horde, npc, PackedVector3Array(survivors))  # perf-lint: allow dynamic_call a native class reached by name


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
