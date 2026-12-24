extends "zz_box_effect.gd"

## Angry: mutants come quicker and tougher, faster and harder to see (the world view counts this
## box as a fade stack), and `sprinters` of the commons run, move and swing faster.

func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var id := StringName(str(fx["box"]))
	fx["data"]["scales"] = {
		"special_rate": boxes.number(id, "special_rate", 1.3, 2.0),
		"special_health": boxes.number(id, "special_health", 1.2, 1.6),
	}
	var horde = boxes.game.horde  # perf-lint: allow all once per box open

	if horde == null:
		return

	horde.box_sprinters = boxes.number(id, "sprinters", 0.15, 0.4)
	horde.box_sprint_speed = boxes.number(id, "sprint_speed", 1.0, 1.3)
	horde.box_attack_rate = boxes.number(id, "attack_speed", 1.2, 1.6)
	horde.box_mutant_speed = boxes.number(id, "mutant_speed", 1.1, 1.35)


func on_end(boxes, _fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var horde = boxes.game.horde  # perf-lint: allow all once per box open

	if horde == null:
		return

	horde.box_sprinters = -1.0
	horde.box_sprint_speed = 1.0
	horde.box_attack_rate = 1.0
	horde.box_mutant_speed = 1.0
