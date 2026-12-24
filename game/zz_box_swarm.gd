extends "zz_box_effect.gd"

## Swarm: mobs come `spawn_rate` times as often while it lasts.

func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	fx["data"]["scales"] = {"mob_rate": boxes.number(StringName(str(fx["box"])), "spawn_rate", 1.5, 3.0)}
