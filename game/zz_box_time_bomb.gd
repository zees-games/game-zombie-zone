extends "zz_box_effect.gd"

## Time Bomb: the opener explodes when the fuse ends and is thrown forward over a line of fire;
## with more explosions rolled the next `delay` starts on landing. The throw is a controller
## modifier ([method ZzController.launch_ids]), never a velocity, so prediction replays it.

const ZzController := preload("zz_controller.gd")
const ZzHazards := preload("zz_hazards.gd")

## Smaller than a planted bomb's: a client tells the two apart by it ([ZzWorldView]).
const TICK_REACH := 0.3
const FIRE_GAP := 1.5
const FIRE_DROP := Vector3(0.0, -30.0, 0.0)
const OFF_GROUND := 0.2
const MAX_FLIGHT := 6.0


func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var opener = ctx.get("opener")  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var data: Dictionary = fx["data"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	data["player"] = opener.player_id if opener != null else &""
	data["boom"] = float(fx["until"])
	data["left"] = maxi(boxes.count(fx["box"], "explosions", 1, 4), 1)
	data["flying"] = -1.0
	data["area"] = 0
	# The registry's clock would end it mid-flight; this file ends it, and the round still can.
	fx["until"] = -1.0


func on_stack(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	fx["data"]["left"] = int(fx["data"]["left"]) + maxi(boxes.count(fx["box"], "explosions", 1, 4), 1)
	fx["until"] = -1.0


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var data: Dictionary = fx["data"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var now: float = boxes.game.now()
	var player = boxes.game.player_by_id(data["player"])  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface

	if player == null or not player.is_alive():
		fx["until"] = now
		return

	if float(data["flying"]) >= 0.0:
		_fly(boxes, fx, player, now)
		return

	if now >= float(data["boom"]):
		_explode(boxes, fx, player, now)
		return

	# One area a fuse, never renewed: its sound quickens to the bang and a new one would start it over.
	var area: int = data["area"]

	if area == 0:
		data["area"] = boxes.game.hazards.add(ZzHazards.TICKING, player.feet(), TICK_REACH,
			float(data["boom"]) - now, 0.0, player.entity_id)
	elif boxes.game.hazards.areas.has(area):
		boxes.game.hazards.areas[area]["at"] = player.feet()


func on_end(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_silence(boxes, fx)


# hot-script: once, when a fuse ends
func _silence(boxes, fx: Dictionary) -> void:  # perf-lint: allow all boxes is untyped: it preloads this file
	boxes.game.hazards.remove(int(fx["data"]["area"]))
	fx["data"]["area"] = 0


# hot-script: one blast per fuse
func _explode(boxes, fx: Dictionary, player, now: float) -> void:  # perf-lint: allow all boxes is untyped: it preloads this file
	var game = boxes.game  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var id: StringName = fx["box"]
	var data: Dictionary = fx["data"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var at: Vector3 = player.feet() + Vector3.UP
	var radius: float = boxes.number(id, "blast_radius", 4.0, 7.0)
	var amount: float = boxes.number(id, "damage", 60.0, 120.0)
	var owner: int = player.entity_id
	data["left"] = int(data["left"]) - 1
	_silence(boxes, fx)
	game.explode(at, radius, amount, owner, &"box", 0.0)

	for other in game.survivors_within(at, radius, 3.0):
		if other == player:
			continue

		var falloff := 1.0 - clampf(other.feet().distance_to(at) / radius, 0.0, 0.9)
		game.hazard_damage(other, amount * falloff, owner, &"blast")
		game.knock_survivor(other.player_id, at, 0.0, owner)

	var own: float = amount * boxes.number(id, "self_damage", 0.0, 0.0)

	if own > 0.0:
		game.hazard_damage(player, own, owner, &"blast")

	_patch(boxes, fx, player.feet(), owner)

	if player.is_up() and not player.is_pinned():
		var speed: float = boxes.number(id, "launch_speed", 8.0, 16.0)

		for modifier in ZzController.launch_ids(player.aim_direction(), speed):
			var _launched: bool = player.controller.add_modifier(modifier)

		data["flying"] = now
	else:
		_rearm(boxes, fx, now)


func _fly(boxes, fx: Dictionary, player, now: float) -> void:  # perf-lint: allow all boxes is untyped: it preloads this file
	var data: Dictionary = fx["data"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	var airtime := now - float(data["flying"])
	var feet: Vector3 = player.feet()
	var landed: bool = airtime > OFF_GROUND and player.controller.state.mode != GSFpsState.Mode.AIR

	if feet.distance_squared_to(data["last"]) >= FIRE_GAP * FIRE_GAP:
		_patch(boxes, fx, feet, player.entity_id)

	if landed or airtime >= MAX_FLIGHT:
		data["flying"] = -1.0
		_rearm(boxes, fx, now)


## One patch of the fire line, on the ground under [param feet].
func _patch(boxes, fx: Dictionary, feet: Vector3, owner: int) -> void:  # perf-lint: allow all boxes is untyped: it preloads this file
	var id: StringName = fx["box"]
	fx["data"]["last"] = feet
	var ground: Vector3 = boxes.game.ray_hit(feet + Vector3(0.0, 0.3, 0.0), feet + FIRE_DROP)

	if ground == Vector3.INF:
		return

	var _area: int = boxes.game.hazards.add(ZzHazards.FIRE, ground, boxes.number(id, "fire_radius", 1.0, 1.4),
		boxes.number(id, "fire_seconds", 5.0, 10.0), boxes.number(id, "burn_dps", 6.0, 10.0), owner)


func _rearm(boxes, fx: Dictionary, now: float) -> void:  # perf-lint: allow all boxes is untyped: it preloads this file
	if int(fx["data"]["left"]) <= 0:
		fx["until"] = now
		return

	fx["data"]["boom"] = now + boxes.number(fx["box"], "delay", 1.0, 3.0)
