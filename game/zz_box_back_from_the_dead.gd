extends "zz_box_effect.gd"

## Back From The Dead: dead survivors come back, up to a share of the server's capacity
## (`params.capacity` overrides it; 0 is the server's max players, else the team's size).


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	var box := StringName(str(fx["box"]))  # perf-lint: allow all box framework is untyped; box event
	var capacity: int = boxes.count(box, "capacity", 0)

	if capacity <= 0:
		capacity = game.server_slots if game.server_slots > 0 else maxi(game.team_size(), game.survivors().size())

	var left := maxi(1, ceili(capacity * boxes.number(box, "fraction", 0.25)))
	var dead: Array = game.survivors().filter(func(p) -> bool: return not p.is_alive() and p.died_at >= 0.0)  # perf-lint: allow all box framework is untyped; box event
	dead.shuffle()

	for p in dead:
		if left <= 0:
			break
		if game.rescue(p):
			left -= 1
