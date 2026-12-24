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
	var player: ZzPlayer = boxes.game.player_by_id(StringName(str(fx["who"])))

	if player == null or not player.is_alive():
		fx["until"] = boxes.game.now()
		return

	if player.water_level != ZzPlayer.WaterLevel.NONE:
		fx["until"] = boxes.game.now()
		player.burning_until = -1.0
		return

	player.burning_until = maxf(player.burning_until, boxes.game.now() + LINGER)

	if player.controller != null:
		player.controller.goo_slow(float(fx["data"]["slow"]))

	boxes.game.hazard_damage(player, float(fx["data"]["dps"]) * delta, 0, ZzHazards.BOX_FIRE)
