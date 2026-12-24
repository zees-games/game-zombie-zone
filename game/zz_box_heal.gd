extends "zz_box_effect.gd"

## Heal: each survivor it lands on is healed to full `params.pulses` times, `params.pulse_delay`
## seconds apart (the first at once). A downed one is stood up first.


func duration(_config, spec: Dictionary) -> Dictionary:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	# The box's own length is only the roof over the pulses; the last pulse ends it sooner.
	return spec if str(spec.get("mode", "")) == "seconds" else {"mode": "round", "min": 0.0, "max": 0.0}


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:
	var box := StringName(str(fx["box"]))
	var data: Dictionary = fx["data"]
	data["left"] = maxi(boxes.count(box, "pulses", 2, 3), 1)
	data["next"] = boxes.game.now()


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:
	var data: Dictionary = fx["data"]
	var now: float = boxes.game.now()

	if int(data["left"]) <= 0 or now < float(data["next"]):
		return

	var player = boxes.game.player_by_id(StringName(str(fx["who"])))

	if player != null and player.is_down():
		boxes.game.stand_up(player)

	if player != null and player.is_up():
		var _healed: float = player.heal_real(player.health.max_health)

	data["left"] = int(data["left"]) - 1
	data["next"] = now + boxes.number(StringName(str(fx["box"])), "pulse_delay", 0.5, 1.5)

	if int(data["left"]) <= 0:
		fx["until"] = now
