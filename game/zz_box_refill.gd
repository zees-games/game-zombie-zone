extends "zz_box_effect.gd"

## Refill: every survivor's ammunition is full again.

const ZzLoot := preload("zz_loot.gd")


func on_start(boxes, _fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event

	for p in game.survivors():
		if p.is_alive() and not p.watching and ZzLoot.give_ammo(p, 1.0) > 0:
			game.ammo_given.emit(p.player_id)

	game.notice.emit("Ammo refilled.")
