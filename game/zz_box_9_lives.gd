extends "zz_box_effect.gd"

## 9 Lives: for the rest of the round, each stack brings its holder back after a death, near
## another survivor who is still alive.

const ZzPlayer := preload("zz_player.gd")


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"nine_lives", self, boxes, fx, ZzPlayer.Life.DEAD)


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
