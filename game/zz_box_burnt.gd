extends "zz_box_effect.gd"

## Burnt alive: the opener is on fire and slowed until it runs out, they die, or they get into water.

const ZzPlayer := preload("zz_player.gd")
const ZzHazards := preload("zz_hazards.gd")

const LINGER := 0.4


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))
	fx["data"]["dps"] = boxes.number(box, "dps", 4.0)
	fx["data"]["slow"] = boxes.number(box, "slow", 0.7)


func on_tick(boxes, fx: Dictionary, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"burnt", boxes, fx, delta, LINGER, ZzPlayer.WaterLevel.NONE, ZzHazards.BOX_FIRE)
