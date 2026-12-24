extends "zz_box_effect.gd"

## 9 Lives: for the rest of the round, each stack brings its holder back after a death, near
## another survivor who is still alive.

const ZzPlayer := preload("zz_player.gd")


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all box framework is untyped; box event
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	var player = game.player_by_id(StringName(str(fx["who"])))  # perf-lint: allow all box framework is untyped; box event
	var data: Dictionary = fx["data"]  # perf-lint: allow all box framework is untyped; box event

	if player == null or player.life != ZzPlayer.Life.DEAD or int(fx["stacks"]) <= 0:
		data.erase("due")
		return

	var now: float = game.now()
	var box := StringName(str(fx["box"]))

	if not data.has("due"):
		data["due"] = now + boxes.number(box, "delay", 2.0)

	if now < float(data["due"]) or not game.rescue(player):
		return

	data.erase("due")
	_scatter(boxes, box, player)
	fx["stacks"] = int(fx["stacks"]) - 1

	if int(fx["stacks"]) <= 0:
		fx["until"] = now

	boxes.effects_changed.emit()


## Moves [param player] from beside one survivor to `params.distance` metres from a random one,
## when there is floor and a clear line there; else they stay where the rescue put them.
func _scatter(boxes, box: StringName, player) -> void:  # perf-lint: allow all a box event, not per tick
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	var buddies: Array = game.survivors().filter(func(p) -> bool: return p != player and p.is_up() and not p.watching)  # perf-lint: allow all box framework is untyped; box event

	if buddies.is_empty():
		return

	var buddy = buddies[randi() % buddies.size()]  # perf-lint: allow all box framework is untyped; box event
	var from: Vector3 = buddy.feet() + Vector3(0.0, 1.0, 0.0)
	var angle := randf() * TAU
	var to: Vector3 = from + Vector3(cos(angle), 0.0, sin(angle)) * boxes.number(box, "distance", 3.0, 8.0)

	if game.ray_hit(from, to) != Vector3.INF:
		return

	var ground: Vector3 = game.ray_hit(to, to + Vector3(0.0, -3.0, 0.0))

	if ground != Vector3.INF:
		player.place_at(ground + Vector3(0.0, 0.1, 0.0), buddy.controller.state.yaw)
