extends "zz_box_effect.gd"

## Ambush: `mutants` specials at once, over the cap, each `distance` metres from the box.

const ZzNpcs := preload("zz_npcs.gd")

func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var horde = boxes.game.horde  # perf-lint: allow all once per box open
	var kinds := ZzNpcs.specials()

	if horde == null or kinds.is_empty():
		return

	var id := StringName(str(fx["box"]))
	var at: Vector3 = ctx.get("at", fx["at"])

	for i in int(boxes.count(id, "mutants", 2, 4)):
		var angle: float = boxes.number(id, "angle", 0.0, TAU)
		var spot := at + Vector3(cos(angle), 0.0, sin(angle)) * float(boxes.number(id, "distance", 4.0, 10.0))

		if horde.nav != null:
			spot = horde.nav.snap(spot, 3.0)

		var _npc = horde.spawn_special(kinds[int(boxes.count(id, "kind", 0, kinds.size() - 1)) % kinds.size()], spot)  # perf-lint: allow all once per box open
