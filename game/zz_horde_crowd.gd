extends "zz_horde_state.gd"

## The horde's native tables: the crowd grid rebuilt each tick, the choice of which native passes run, and gs-sim's
## `GSSimBotThreat` (each zombie's height and kind) with the commons count asked of it.

const ZzBrainsFeed := preload("zz_brains_feed.gd")

## Whether the native tables behind the stand-ins' look at the crowd and [method commons_near] are filled now.
func threat_is_native() -> bool:
	return threat_native != null and crowd_native

## How many living commons stand within [param reach] of [param point].
func commons_near(point: Vector3, reach: float) -> int:
	return threat_native.commons(crowd, point, reach) if threat_is_native() else 0

## Tells the native threat table [param npc]'s height and kind (the sleeper sitting until the grid's rebuild says otherwise).
func _register_threat(npc: GSNpcInstance) -> void:
	if threat_native == null:
		return

	var flags := 0

	if ZzNpcs.is_special(npc.def.id):
		flags = ClassDB.class_get_integer_constant(NATIVE_THREAT, &"SPECIAL")
	elif npc.def.id == ZzNpcs.COMMON:
		flags = ClassDB.class_get_integer_constant(NATIVE_THREAT, &"COMMON")

	threat_native.register(npc.instance_id, float(npc.def.meta.get("height", 1.7)), flags)

## Refills [member crowd] with the living zombies; one below the map is the watch's to remove and is left out.
func _rebuild_grid() -> void:
	_pick_crowd()
	tables.read_crowd(self, float(_doc.get("kill_y", -30.0)))  # perf-lint: allow dynamic_call a native class reached by name

## Makes the horde's native tables and turns the senses and the think pacing over to gs-sim.
func _pick_crowd() -> void:
	if senses != null:
		senses.native_enabled = true
	# Through `set` so an older gs-npc without pacing is simply not told.
	if spawner != null:
		spawner.set(&"pacing", true)

	if not think_native:
		think_native = true
		think_core = ClassDB.instantiate(NATIVE_THINK)
	if brains_native == null:
		brains_native = ClassDB.instantiate(NATIVE_BRAINS)
		ZzBrainsFeed.push_barricades(self)

	var threat := crowd_native and ClassDB.class_exists(NATIVE_THREAT)

	if threat != (threat_native != null):
		threat_native = ClassDB.instantiate(NATIVE_THREAT) if threat else null

		if threat and spawner != null:
			for npc in spawner.all_npcs():
				_register_threat(npc)
