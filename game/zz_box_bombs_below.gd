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
	var data: Dictionary = fx["data"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var now: float = boxes.game.now()

	if int(data["left"]) <= 0 or now < float(data["next"]):
		return

	var id: StringName = fx["box"]
	data["left"] = int(data["left"]) - 1
	data["next"] = now + float(data["gap"])
	data["boom"] = maxf(float(data["boom"]) + boxes.number(id, "blast_interval", 0.6, 1.5), now + MIN_SLIDE)

	# Evenly round the circle with a little scatter, so "all directions" is true of six bombs too.
	var angle := float(data["turn"]) + float(data["step"]) * (float(data["left"]) + randf_range(-0.3, 0.3))
	var speed: float = boxes.number(id, "speed", 4.0, 9.0)
	var velocity := Vector3(sin(angle) * speed, LIFT, cos(angle) * speed)
	var at: Vector3 = fx["at"]
	boxes.game.crates.bomb(at + MUZZLE, velocity, float(data["boom"]) - now,
		boxes.number(id, "blast_radius", 2.5, 4.0), boxes.number(id, "damage", 40.0, 90.0), int(data["owner"]))
