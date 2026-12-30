extends "zz_box_effect.gd"

## Burnt alive: the opener is on fire and slowed until it runs out, they die, or they get into water.


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))
	fx["data"]["dps"] = boxes.number(box, "dps", 4.0)
	fx["data"]["slow"] = boxes.number(box, "slow", 0.7)
