extends "res://addons/gs_npc_ai/runtime/gs_npc_ai_brain.gd"
## The part of every zombie's mind that knows where it is (`zz_zombie_brain.gd` extends this): the horde it reports
## to, the body it moves, and gs-sim's brains. Steering, halting, facing and spacing are gs-sim's too
## (`GSSimZzBrains`): a wish written for the body, never a move of its own.

const ZzZombieBody := preload("zz_zombie_body.gd")
const ZzNative := preload("../game/zz_native.gd")
const CHANNEL := "zz.zombie_brain"

## Where the horde publishes itself on the spawner, so a brain built from a path can reach it.
const HORDE_META := &"zz_horde"

var _horde: Object = null
## gs-sim's `GSSimZzBrains`. It keeps nothing of its own, so one serves every zombie.
static var _mind: Object = null


# hot-script: rules the process's one native object, made on first use
static func mind() -> Object:
	return _mind if _mind != null else _make_mind()


static func _make_mind() -> Object:
	_mind = ZzNative.create(&"GSSimZzBrains")
	return _mind


## The horde this zombie belongs to. Duck-typed: see `zz_horde.gd`.
func horde() -> Object:
	if _horde == null and director != null and director.has_meta(HORDE_META):
		_horde = director.get_meta(HORDE_META)

	return _horde


# hot-script: hook a game may override it: API for pack and mod brain scripts. Per-tick work here: WRITE IT IN RUST.
func body() -> ZzZombieBody:
	return npc.node as ZzZombieBody if npc != null else null
