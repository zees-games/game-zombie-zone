extends RefCounted

## The med kit and pills after the weapons on the loadout row, one slot each (a text slot: no model to render). A heal
## in progress fills the bar along the foot of the med kit's. Built only when the row changes.

const ZzPlayer := preload("zz_player.gd")
const ZzItemSlots := preload("zz_item_slots.gd")


## [param keys] are the HUD's hand-use keys (med kit, pills), shown for a supply on no number key.
static func append(rows: Array, player: ZzPlayer, items: ZzItemSlots, keys: Array, heal: float) -> void: # perf-lint: allow all rebuilt only when the row changes
	if player.medkits <= 0 and player.pills <= 0:
		return
	var kit: Array[Dictionary] = [] # perf-lint: allow all rebuilt only when the row changes
	if player.medkits > 0:
		var row := _row(ZzItemSlots.MEDKIT, &"medkit", "MEDKIT", player.medkits, items, str(keys[0])) # perf-lint: allow all rebuilt only when the row changes
		row["fill"] = heal # perf-lint: allow all rebuilt only when the row changes
		kit.append(row)
	if player.pills > 0:
		kit.append(_row(ZzItemSlots.PILLS, &"pills", "PILLS", player.pills, items, str(keys[1]))) # perf-lint: allow all rebuilt only when the row changes
	kit.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["key"]) < str(b["key"])) # perf-lint: allow all rebuilt only when the row changes
	rows.append_array(kit)


static func _row(item: StringName, glyph: StringName, title: String, count: int, items: ZzItemSlots, # perf-lint: allow all rebuilt only when the row changes
		hand_key: String) -> Dictionary: # perf-lint: allow all rebuilt only when the row changes
	var at := items.slot_of(item) if items != null else 0
	return {"key": str(at) if at != 0 else hand_key, "glyph": glyph, "name": title, "text": "x%d" % count, # perf-lint: allow all rebuilt only when the row changes
		"accent": Color(0.35, 0.9, 0.5), "selected": items != null and items.held == item} # perf-lint: allow alloc rebuilt only on a change
