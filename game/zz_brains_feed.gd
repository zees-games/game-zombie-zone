extends RefCounted
## What gs-sim's zombie brains think over, handed to them once a tick: the horde's survivor table, the chase rules, the
## ladders and the barricades.

const ZzNpcs := preload("zz_npcs.gd")
const ZzHordeState := preload("zz_horde_state.gd")


## Hands [param h]'s (a `ZzHorde`) native brains this tick's survivors, rules and ladders, and its barricades when the
## bash reach they were indexed with has changed.
static func feed(h: Object) -> void:
	var native: Object = h.brains_native

	if native == null:
		return

	var game: Object = h.game
	var config: Object = h.config
	var stacks: int = h.hard_stacks()
	var runners: float = h.runner_fraction()
	var down_attack: bool = game != null and bool(game.config.down_attack)
	native.feed_survivors(h._survivors)
	native.set_rules(ZzNpcs.common_chase_speed(config, stacks, false), ZzNpcs.common_chase_speed(config, stacks, true),
		runners > 0.0, runners, down_attack)
	native.set_ladders(h.ladders(), h.ladder_speed())

	if h._barricades_reach != config.bash_reach:
		push_barricades(h)


## Hands [param h]'s native brains its intact barricades with their cells' size and reach.
static func push_barricades(h: Object) -> void:
	var native: Object = h.brains_native
	var config: Object = h.config
	h._barricades_reach = -1.0

	if native == null or config == null:
		return

	if native.feed_barricades(h.barricades, ZzHordeState.BARRICADE_CELL, config.bash_reach):
		h._barricades_reach = config.bash_reach
	else:
		push_error("ZzHorde: the native brains refused the barricades")
