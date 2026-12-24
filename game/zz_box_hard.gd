extends "zz_box_effect.gd"

## Hard: every opening draws its own rises (mobs, mutants, their health, mob size, how many
## mutants may be out) and they multiply with the ones before, up to `max_stacks`.

const RISES := [["mob_rate", "spawn_rate", 1.05, 1.3], ["special_rate", "special_rate", 1.05, 1.4],
	["special_health", "special_health", 1.0, 1.15], ["mob_size", "mob_size", 1.0, 1.2]]

func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_rise(boxes, fx)


func on_stack(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_rise(boxes, fx)


func on_end(boxes, _fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	if boxes.game.horde != null:
		boxes.game.horde.box_special_extra = 0


func _rise(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var id := StringName(str(fx["box"]))  # perf-lint: allow all once per box open
	var data: Dictionary = fx["data"]  # perf-lint: allow all once per box open
	var scales: Dictionary = data.get("scales", {})  # perf-lint: allow all once per box open

	for r: Array in RISES:  # perf-lint: allow all once per box open
		scales[r[0]] = float(scales.get(r[0], 1.0)) * float(boxes.number(id, r[1], r[2], r[3]))  # perf-lint: allow all once per box open

	data["scales"] = scales

	if boxes.game.horde != null:
		boxes.game.horde.box_special_extra += int(boxes.count(id, "extra_mutants", 0, 1))
