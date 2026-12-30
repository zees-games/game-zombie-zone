extends RefCounted
## What gs-sim's zombie brains think over, handed to them once a tick: the horde's survivor table, the chase rules, the
## ladders and the barricades.

const ZzNpcs := preload("zz_npcs.gd")
const ZzHordeState := preload("zz_horde_state.gd")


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
