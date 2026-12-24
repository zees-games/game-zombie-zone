extends "zz_box_area.gd"

## A box full of fire: taller than a jump, no slow, and it sets zombies alight too.

const ZzHazards := preload("zz_hazards.gd")

const LINGER := 0.6


func kind() -> StringName:
	return ZzHazards.BOX_FIRE


func roll(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))  # perf-lint: allow all once a call, only while this box is live
	fx["data"]["dps"] = boxes.number(box, "dps", 12.0)
	fx["data"]["height"] = boxes.number(box, "flame_height", 2.8)


func height(_boxes, fx: Dictionary) -> float:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	return float(fx["data"].get("height", 2.8))  # perf-lint: allow all a dictionary lookup


func affect(boxes, fx: Dictionary, player: ZzPlayer, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	player.burning_until = maxf(player.burning_until, boxes.game.now() + LINGER)
	boxes.game.hazard_damage(player, float(fx["data"]["dps"]) * delta, 0, ZzHazards.BOX_FIRE)


func on_tick(boxes, fx: Dictionary, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	super(boxes, fx, delta)

	if boxes.game.horde == null:
		return

	for spot: Vector4 in (fx["data"] as Dictionary).get("spots", []):
		for npc: GSNpcInstance in boxes.game.horde.spawner.npcs_near(Vector3(spot.x, spot.y, spot.z), spot.w):
			boxes.game.hazards.ignite(npc)
