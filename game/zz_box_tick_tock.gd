extends "zz_box_effect.gd"

## Tick Tock: the box was a bomb. A short fuse, a fast tick and sparks, then it goes off. The bomb
## is a ZzCrates bomb (it can be shot and blasted about); the ticking is a "ticking" hazard area,
## which hurts nobody and is what every client hangs the sound and the sparks on.

const ZzHazards := preload("zz_hazards.gd")

const ZzBoxSfx := preload("zz_box_sfx.gd")
const ZzHazardView := preload("zz_hazard_view.gd")

const TICK_REACH := 0.6

## Length of `bomb_ticking`, which quickens to its end (tools/build_box_sounds.py).
const TICKING_SEC := 3.0

## How far into `tick_tock_boom` its bang is.
const BANG_AT := 0.7


func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var fuse := maxf(float(fx["until"]) - boxes.game.now(), 0.05)
	var opener = ctx.get("opener")  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var owner: int = opener.entity_id if opener != null else 0
	var at: Vector3 = fx["at"]
	boxes.game.crates.bomb(at, Vector3.ZERO, fuse, float(fx["radius"]),
		boxes.number(fx["box"], "damage", 80.0, 160.0), owner)
	var _area: int = boxes.game.hazards.add(ZzHazards.TICKING, at, TICK_REACH, fuse, 0.0, owner)
