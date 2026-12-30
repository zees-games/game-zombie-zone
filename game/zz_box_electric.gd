extends "zz_box_area.gd"

## A ball of electricity: whoever is inside it and moves, shoots, jumps or changes weapon is shocked. Stand still.

const ZzHazards := preload("zz_hazards.gd")

## Arcs stay on a body this long after its last twitch.
const ARC_LINGER := 0.4


func kind() -> StringName:
	return ZzHazards.BOX_ELECTRIC


func roll(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))  # perf-lint: allow all once a call, only while this box is live
	var data := fx["data"] as Dictionary
	data["still_speed"] = boxes.number(box, "still_speed", 0.6)
	# Per survivor: the weapon last seen and when the next shock may land. Shared by the opening's effects.
	data["held"] = {}  # perf-lint: allow all once a call, only while this box is live
	data["next"] = {}  # perf-lint: allow all once a call, only while this box is live


func height(_boxes, _fx: Dictionary) -> float:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	return 3.0


# native-twin: GSSimZzBoxRules.electric
func affect(boxes, fx: Dictionary, player: ZzPlayer, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"electric", boxes, fx, player, ARC_LINGER, ZzHazards.BOX_ELECTRIC)  # perf-lint: allow dynamic_call a native class reached by name
