extends "zz_box_area.gd"

## Floor is lava: it can be walked through, but it burns and drags.

const ZzHazards := preload("zz_hazards.gd")


func kind() -> StringName:
	return ZzHazards.BOX_LAVA


func roll(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))  # perf-lint: allow all once a call, only while this box is live
	fx["data"]["dps"] = boxes.number(box, "dps", 8.0)
	fx["data"]["slow"] = boxes.number(box, "slow", 0.55)


func affect(boxes, fx: Dictionary, player: ZzPlayer, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	if player.controller != null:
		player.controller.goo_slow(float(fx["data"]["slow"]))
	boxes.game.hazard_damage(player, float(fx["data"]["dps"]) * delta, 0, ZzHazards.BOX_LAVA)
