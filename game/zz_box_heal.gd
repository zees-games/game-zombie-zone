extends "zz_box_effect.gd"

## Heal: each survivor it lands on is healed to full `params.pulses` times, `params.pulse_delay`
## seconds apart (the first at once). A downed one is stood up first.


func duration(_config, spec: Dictionary) -> Dictionary:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	# The box's own length is only the roof over the pulses; the last pulse ends it sooner.
	return spec if str(spec.get("mode", "")) == "seconds" else {"mode": "round", "min": 0.0, "max": 0.0}  # perf-lint: allow all box framework is untyped; box event


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var box := StringName(str(fx["box"]))  # perf-lint: allow all box framework is untyped; box event
	var data: Dictionary = fx["data"]  # perf-lint: allow all box framework is untyped; box event
	data["left"] = maxi(boxes.count(box, "pulses", 2, 3), 1)
	data["next"] = boxes.game.now()


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"heal", boxes, fx)
