extends "zz_box_area.gd"

## A box full of fire: taller than a jump, no slow, and it sets zombies alight too.

const ZzHazards := preload("zz_hazards.gd")


func kind() -> StringName:
	return ZzHazards.BOX_FIRE


func roll(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))  # perf-lint: allow all once a call, only while this box is live
	fx["data"]["dps"] = boxes.number(box, "dps", 12.0)
	fx["data"]["height"] = boxes.number(box, "flame_height", 2.8)
