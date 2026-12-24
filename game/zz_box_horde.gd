extends "zz_box_effect.gd"

## Horde: a rush of commons at once, some of them running (more while an Angry Box is on).
## `size` is drawn, then scaled by `difficulty_step` per difficulty step off normal; `runners` of
## the commons run for `rush_seconds`.

func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var horde = boxes.game.horde  # perf-lint: allow all once per box open

	if horde == null:
		return

	var id := StringName(str(fx["box"]))
	var step: float = boxes.number(id, "difficulty_step", 0.25)
	var by_difficulty := maxf(1.0 + float(horde.config.difficulty - 1) * step, 0.0)
	var size := roundi(float(boxes.count(id, "size", 15, 35)) * by_difficulty * horde.mob_size_scale)
	horde.box_rush_share = boxes.number(id, "runners", 0.2, 0.5)
	horde.box_rush_until = horde.now() + float(boxes.number(id, "rush_seconds", 15.0, 30.0))
	var _n: int = horde.spawn_mob(size)
