extends "zz_box_effect.gd"

## Bombs Below: the opened box spits bombs out in every direction. They slide along the floor and
## go off one `blast_interval` after another. The bombs are ZzCrates' bombs, so they can be seen,
## shot and blasted like any other.

const MUZZLE := Vector3(0.0, 0.5, 0.0)
const LIFT := 1.5
const MIN_SLIDE := 1.0


func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var bombs: int = maxi(boxes.count(fx["box"], "bombs", 6, 14), 0)
	var now: float = boxes.game.now()
	var data: Dictionary = fx["data"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	data["left"] = bombs
	data["gap"] = maxf(float(fx["until"]) - now, 0.0) / maxf(float(bombs), 1.0)
	data["next"] = now
	data["boom"] = now
	data["turn"] = randf() * TAU
	data["step"] = TAU / maxf(float(bombs), 1.0)
	var opener = ctx.get("opener")  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	data["owner"] = opener.entity_id if opener != null else 0


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"bombs_below", boxes, fx, MUZZLE, LIFT, MIN_SLIDE)
