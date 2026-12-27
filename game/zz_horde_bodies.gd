extends "zz_horde_crowd.gd"

## The horde's bodies, each given its pace and its tick: the whole loop in gs-sim's `GSSimHordeBodies` where the library
## has it, the script loop where it does not, or where a mod's horde or game says a pace itself. A body whose own script
## overrides a step is ticked by the script inside either.

const NATIVE_BODIES := &"GSSimHordeBodies"
## What `enrol` is told of a body, and what `next` asks for.
const BODY_PLAIN := 1
const BODY_SPECIAL := 2
const BODY_TICK := 1
const BODY_LOOK := 2
const BODY_HOOKS: PackedStringArray = ["tick", "advance", "climbing", "leap", "_walk_native", "_cheap_move", "_blocked_ahead",
	"_open_move", "_sweep", "_step_up"]
const PACE_HOOKS: PackedStringArray = ["_box_pace", "is_runner", "_body_pace"]

## `GSSimHordeBodies`, null while the script loop runs.
var bodies_native: Object = null
var _bodies_asked := false


## Gives every living zombie its pace and [param ticks] ticks of [param step] seconds, and shows the stuck watch those due.
# native-twin: GSSimHordeBodies.next
func _tick_bodies(step: float, ticks: int) -> void:
	var speed := zombie_speed_scale * wave_speed_scale
	var now := spawner.all_npcs()

	if _begin_bodies(now, step, ticks, speed):
		var at: int = bodies_native.next()  # perf-lint: allow dynamic_call runs every row up to one a script has to see
		while at >= 0:
			var npc := now[at >> 2]
			if at & BODY_TICK and npc.is_alive():
				_tick_body(npc, step, ticks, speed)
			if at & BODY_LOOK and npc.is_alive() and stuck.due(npc.instance_id, _time):
				_rescue_if_stuck(npc)
			at = bodies_native.next()  # perf-lint: allow dynamic_call as above
		return

	for npc in now:
		if npc.is_alive() and npc.node is ZzZombieBody:
			_tick_body(npc, step, ticks, speed)

			if config.stuck_rescue and stuck.due(npc.instance_id, _time):
				_rescue_if_stuck(npc)


# native-twin: GSSimHordeBodies.next
func _tick_body(npc: GSNpcInstance, step: float, ticks: int, speed: float) -> void:
	var b := npc.node as ZzZombieBody
	b.speed_scale = _body_pace(npc, b, speed)
	b.tick(step, ticks)


## What [param npc]'s pace is multiplied by: the round's [param speed], the Angry Box's, its lost legs' and the water's.
# native-twin: GSSimHordeBodies.next
func _body_pace(npc: GSNpcInstance, b: ZzZombieBody, speed: float) -> float:
	return speed * (_box_pace(npc) if box_sprint_speed + box_mutant_speed != 2.0 else 1.0) * b.limb_speed_scale() \
			* (game.water_pace_at(b.global_position) if game != null else 1.0)


## The horde's own, in zz_horde.gd.
func _rescue_if_stuck(_npc: GSNpcInstance) -> void:
	pass


## Starts the native tick over [param now]; false when the script loop has to run it.
# hot-script: four calls a tick for the whole horde, no loop
func _begin_bodies(now: Array[GSNpcInstance], step: float, ticks: int, speed: float) -> bool:
	if config == null or not config.native_brains or not _bodies_available():
		return false

	var wet: bool = game != null and game.map != null and not game.map.water_boxes.is_empty() and game.water_rules.is_on()
	var water: Object = game.survivors_lane.water_for(game.map.water_boxes) if wet else null
	if wet and water == null:
		return false

	if not bodies_native.holds(now):  # perf-lint: allow dynamic_call one call for the whole horde
		_enrol_bodies(now)

	# A row whose rescue had nothing to measure is asked again after the interval, not on the next tick.
	bodies_native.begin(step, ticks, speed, _time, stuck.interval if config.stuck_rescue else -1.0)  # perf-lint: allow dynamic_call once a tick
	if box_sprint_speed + box_mutant_speed != 2.0:
		bodies_native.begin_boxes(box_sprint_speed, box_mutant_speed, runner_fraction())  # perf-lint: allow dynamic_call once a tick
	if water != null:
		bodies_native.begin_water(water, game.water_rules.zombie_wade, game.water_rules.zombie_deep)  # perf-lint: allow dynamic_call once a tick
	return true


# hot-script: asks the library and the scripts once
func _bodies_available() -> bool:
	if not _bodies_asked:
		_bodies_asked = true
		var scripted: bool = GSNativeHooks.overridden(self, preload("zz_horde_bodies.gd"), PACE_HOOKS, "zombie paces") \
				or (game != null and game.map_bodies.own_water_pace())
		if not scripted and ClassDB.class_exists(NATIVE_BODIES):
			bodies_native = ClassDB.instantiate(NATIVE_BODIES)
	return bodies_native != null


# hot-script: rules, once a spawn and a blow
## How many commons' arms it has against a barricade or a prop.
static func arms_of(npc: GSNpcInstance) -> float:
	return 10.0 if npc.def.id == ZzNpcs.BRUTE or (ZzPackList.is_pack_kind(npc.def.id) and npc.def.weight == GSNpcDef.Weight.HEAVY) \
		else 4.0 if ZzPackList.is_pack_kind(npc.def.id) else 2.0 if ZzNpcs.is_special(npc.def.id) else 1.0


# hot-script: on a roster change only
func _enrol_bodies(now: Array[GSNpcInstance]) -> void:
	var bodies: Array[CharacterBody3D] = []  # perf-lint: allow alloc a roster change only
	var flags := PackedByteArray()
	var rolls := PackedFloat64Array()
	for npc in now:
		var b := npc.node as ZzZombieBody
		var plain := b != null and not GSNativeHooks.overridden(b, ZzZombieBody, BODY_HOOKS, "zombie bodies")
		var roll: Variant = npc.brain.get(&"runner_roll") if npc.brain != null else null  # perf-lint: allow dynamic_call a roster change only
		bodies.append(b)
		flags.append((BODY_PLAIN if plain else 0) | (BODY_SPECIAL if ZzNpcs.is_special(npc.def.id) else 0))
		rolls.append(float(roll) if roll != null else NAN)
	bodies_native.enrol(now, bodies, flags, rolls, ZzZombieBody.STEP_UP)  # perf-lint: allow dynamic_call a roster change only
