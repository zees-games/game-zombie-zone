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
var _watched := PackedInt64Array()
## A `GSSimSpawnWatch` asked only for the living ids.
var _living_of: Object = ZzNative.create(&"GSSimSpawnWatch")
var _native: Object = ZzNative.create(&"GSSimZzHordeTick")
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
	cull.nudge_fn = Callable(_native, &"watch_nudge").bind(self)
	cull.despawn_fn = Callable(_native, &"watch_despawn").bind(self)


## The ids of the horde's living zombies.
# native-twin: GSSimSpawnWatch.living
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
	return GSSimZzHordeTick.tidy_far(self, npcs)


func describe() -> String:
	return "%s; removed %s" % [cull.describe(), removed]
