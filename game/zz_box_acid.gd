extends "zz_box_area.gd"

## The floor turns to acid: the fastest of the floor boxes to take health.

const ZzHazards := preload("zz_hazards.gd")


func kind() -> StringName:
	return ZzHazards.BOX_ACID


func roll(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	fx["data"]["dps"] = boxes.number(StringName(str(fx["box"])), "dps", 20.0)  # perf-lint: allow all once a call, only while this box is live


# native-twin: GSSimZzBoxRules.acid
func affect(boxes, fx: Dictionary, player: ZzPlayer, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"acid", boxes, fx, player, delta, ZzHazards.BOX_ACID)  # perf-lint: allow dynamic_call a native class reached by name
