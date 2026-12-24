extends "zz_box_effect.gd"

## The box goes off like a flashbang: whoever is looking at it is blinded and staggers until it wears off.

const ZzPlayer := preload("zz_player.gd")

const BOX_MIDDLE := Vector3(0.0, 0.6, 0.0)
## A ray stopped this close to the box hit the box itself.
const CLOSE := 1.0


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))
	var game: Object = boxes.game
	var at: Vector3 = (fx["at"] as Vector3) + BOX_MIDDLE
	var only := StringName(str(fx["who"]))
	var cone: float = cos(deg_to_rad(boxes.number(box, "look_angle", 60.0)))
	var slow: float = boxes.number(box, "slow", 0.55)
	var stunned: Array[StringName] = []
	fx["data"]["slow"] = slow
	fx["data"]["stunned"] = stunned

	for player: ZzPlayer in game.survivors():
		if (only != &"" and player.player_id != only) or not player.is_alive() or player.controller == null:
			continue

		var eye := player.eye_position()
		var to := at - eye
		var facing := player.aim_direction().dot(to.normalized()) if to.length() > CLOSE else 1.0

		if facing < cone:
			continue

		var hit: Vector3 = game.ray_hit(eye, at)

		if hit != Vector3.INF and hit.distance_to(at) > CLOSE:
			continue

		var seconds: float = boxes.number(box, "stun", 3.0)
		player.flash_until = maxf(player.flash_until, game.now() + seconds)
		player.flash_sec = seconds
		player.flash_strength = clampf(remap(facing, cone, 1.0, 0.6, 1.0), 0.6, 1.0)
		stunned.append(player.player_id)


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	for id: StringName in (fx["data"] as Dictionary).get("stunned", []):
		var player: ZzPlayer = boxes.game.player_by_id(id)

		if player != null and player.controller != null and boxes.game.now() < player.flash_until:
			player.controller.goo_slow(float(fx["data"]["slow"]))
