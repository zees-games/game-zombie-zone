extends RefCounted
## The native brains' per-tick feed from the horde: its survivor table and chase rules, what `zz_common_brain.gd`'s
## `_chase_plan` reads instead of quarry, survivor_position, survivor_is and common_chase_speed.

const ZzNpcs := preload("zz_npcs.gd")
const ZzHordeState := preload("zz_horde_state.gd")


## Sets [code]brains_now[/code], [code]brains_crowd[/code], [code]brains_steer[/code] and [code]brains_barred[/code] on [param h] (a `ZzHorde`) for
## this tick, off its `_survivors` and the boxes, and hands the native brains the table and the rules.
static func feed(h: Object) -> void:
	var native: Object = h.brains_native
	h.brains_now = native
	h.brains_crowd = h.crowd if native != null and h.crowd_native else null
	h.brains_steer = native
	h.brains_barred = native if native != null and h._barricades_native == native \
			and h._barricades_reach == h.config.bash_reach else null

	if native == null:
		return

	native.feed_survivors(h._survivors)
	var game: Object = h.game
	var config: Object = h.config
	var stacks: int = h.hard_stacks()
	var runners: float = h.runner_fraction()
	var down_attack: bool = game != null and bool(game.config.down_attack)
	native.call(&"set_rules", ZzNpcs.common_chase_speed(config, stacks, false),
		ZzNpcs.common_chase_speed(config, stacks, true), runners > 0.0, runners, down_attack)

	# The spawner's repath tuning, which the stored walk (`walk_stored`) paths by.
	var sp: GSNpcSpawner = h.spawner
	if sp != null and native.has_method(&"set_repath"):
		native.call(&"set_repath", sp.repath_drift, sp.repath_interval, sp.repath_drift_ratio, sp.repath_interval_per_m)


## Drops [param h]'s per-tick brains once its spawner has ticked.
static func clear(h: Object) -> void:
	h.brains_now = null
	h.brains_crowd = null
	h.brains_steer = null
	h.brains_barred = null


## Hands [param h]'s native brains its intact barricades and their cells' size and reach, so the brains ask it
## ([code]brains_barred[/code]) instead of [code]barricade_in_way[/code].
static func push_barricades(h: Object) -> void:
	var native: Object = h.brains_native
	var config: Object = h.config
	h._barricades_native = null

	if native == null or config == null:
		return

	if native.feed_barricades(h.barricades, ZzHordeState.BARRICADE_CELL, config.bash_reach):
		h._barricades_native = native
		h._barricades_reach = config.bash_reach
	else:
		push_error("ZzHorde: the native brains refused the barricades")
