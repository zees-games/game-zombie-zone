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


## A ticking hazard on a client: a time bomb's rides the runner, the box's own has its clip.
# hot-script: once, when a client hangs the hazard node
static func hang(view: Node, node: Node3D, radius: float) -> void:
	show(node)
	if radius < TICK_REACH - 0.15:
		ZzHazardView.follow(view, node)
	else:
		boom(node)


## The box's own voice line and bang, from where it sits. Lives beside the hazard's node, not on it:
## the clip outlasts the fuse. A long fuse delays it, a short one starts it partway, so the bang is on the bang.
# hot-script: once, when a client hangs the hazard node
static func boom(node: Node3D) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = load(ZzBoxSfx.path("tick_tock_boom")) as AudioStream
	player.bus = &"SFX"
	player.max_distance = 80.0
	player.unit_size = 12.0
	player.finished.connect(player.queue_free)
	node.get_parent().add_child(player)
	player.global_position = node.global_position
	var life: float = node.get_meta(&"life", TICKING_SEC)

	if life <= BANG_AT:
		player.play(BANG_AT - life)
		return

	var wait := player.create_tween()
	var _interval := wait.tween_interval(life - BANG_AT)
	var _play := wait.tween_callback(player.play)


func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var fuse := maxf(float(fx["until"]) - boxes.game.now(), 0.05)
	var opener = ctx.get("opener")  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var owner: int = opener.entity_id if opener != null else 0
	var at: Vector3 = fx["at"]
	boxes.game.crates.bomb(at, Vector3.ZERO, fuse, float(fx["radius"]),
		boxes.number(fx["box"], "damage", 80.0, 160.0), owner)
	var _area: int = boxes.game.hazards.add(ZzHazards.TICKING, at, TICK_REACH, fuse, 0.0, owner)
