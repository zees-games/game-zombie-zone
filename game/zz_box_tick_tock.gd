extends "zz_box_effect.gd"

## Tick Tock: the box was a bomb. A short fuse, a fast tick and sparks, then it goes off. The bomb
## is a ZzCrates bomb (it can be shot and blasted about); the ticking is a "ticking" hazard area,
## which hurts nobody and is what every client hangs the sound and the sparks on.

const ZzHazards := preload("zz_hazards.gd")

const ZzBoxSfx := preload("zz_box_sfx.gd")

const TICK_REACH := 0.6

## Length of `bomb_ticking`, which quickens to its end (tools/build_box_sounds.py).
const TICKING_SEC := 3.0


## What a client hangs on the hazard's node.
# hot-script: once, when a client hangs the hazard node
static func show(node: Node3D) -> void:
	var tick := ZzBoxSfx.loop(node, "bomb_ticking")
	var life: float = node.get_meta(&"life", TICKING_SEC)

	# Started partway into the loop so it wraps for the last time on the bang: the quickest ticks come just before it.
	tick.play(fposmod(-life, TICKING_SEC))
	var sparks := GSFxSparks.emitter(16)
	sparks.position.y = 0.4
	sparks.emitting = true
	node.add_child(sparks)


func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var fuse := maxf(float(fx["until"]) - boxes.game.now(), 0.05)
	var opener = ctx.get("opener")  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var owner: int = opener.entity_id if opener != null else 0
	var at: Vector3 = fx["at"]
	boxes.game.crates.bomb(at, Vector3.ZERO, fuse, float(fx["radius"]),
		boxes.number(fx["box"], "damage", 80.0, 160.0), owner)
	var _area: int = boxes.game.hazards.add(ZzHazards.TICKING, at, TICK_REACH, fuse, 0.0, owner)
