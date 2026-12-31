extends "zz_horde_crowd.gd"

## The horde's bodies, each given its pace and its tick by gs-sim's `GSSimHordeBodies`. A body whose own script overrides
## a step is ticked by that script, and so is every body where a mod's horde or game says a pace itself.

const NATIVE_BODIES := &"GSSimHordeBodies"
## What `enrol` is told of a body, and what `next` asks for.
const BODY_PLAIN := 1
const BODY_SPECIAL := 2
const BODY_TICK := 1
const BODY_LOOK := 2
const BODY_HOOKS: PackedStringArray = ["tick", "advance", "climbing", "leap", "_walk_native", "_sweep"]
const PACE_HOOKS: PackedStringArray = ["_box_pace", "is_runner", "_body_pace"]

var bodies_native: Object = preload("zz_native.gd").create(NATIVE_BODIES)
## Whether a mod says a pace, asked at the first enrolment.
var bodies_scripted := false


## Gives every living zombie its pace and [param ticks] ticks of [param step] seconds, and shows the stuck watch those due.
# native-twin: GSSimZzHordeTick.bodies
func _tick_bodies(step: float, ticks: int) -> void:
	tick_native.bodies(self, step, ticks)  # perf-lint: allow dynamic_call a native class reached by name


## The tick of a body a script has a say in.
# hot-script: hook runs only for a body a script has a say in; gs-sim ticks the rest
func _tick_body(npc: GSNpcInstance, step: float, ticks: int, speed: float) -> void:
	var b := npc.node as ZzZombieBody
	b.speed_scale = _body_pace(npc, b, speed)
	b.tick(step, ticks)


## What [param npc]'s pace is multiplied by: the round's [param speed], the Angry Box's, its lost legs' and the water's.
# hot-script: hook runs only for a body a script has a say in; gs-sim ticks the rest
func _body_pace(npc: GSNpcInstance, b: ZzZombieBody, speed: float) -> float:
	return speed * (_box_pace(npc) if box_sprint_speed + box_mutant_speed != 2.0 else 1.0) * b.limb_speed_scale() \
			* (game.water_pace_at(b.global_position) if game != null else 1.0)


## The horde's own, in zz_horde.gd.
func _rescue_if_stuck(_npc: GSNpcInstance, _act: Array) -> void:  # perf-lint: allow untyped_array an answer of gs-sim
	pass


# hot-script: rules, once a spawn and a blow
## How many commons' arms it has against a barricade or a prop.
static func arms_of(npc: GSNpcInstance) -> float:
	return 10.0 if npc.def.id == ZzNpcs.BRUTE or (ZzPackList.is_pack_kind(npc.def.id) and npc.def.weight == GSNpcDef.Weight.HEAVY) \
		else 4.0 if ZzPackList.is_pack_kind(npc.def.id) else 2.0 if ZzNpcs.is_special(npc.def.id) else 1.0
