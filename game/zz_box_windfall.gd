extends "zz_box_effect.gd"

## Windfall and Famine: while one lasts, [ZzDrops] multiplies its drop chance and count by the box's
## `chance` and `count` params, drawn once per opening.


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))

	for key: String in ["chance", "count"]:
		fx["data"][key] = boxes.number(box, key, 1.0, 1.0)
