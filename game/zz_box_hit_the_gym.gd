extends "zz_box_effect.gd"

## Hit The Gym: its holder can carry `params.carry` times the weight, for the round. The arsenal's limit
## is a shared [GSWeaponCarry], so the holder gets a copy with the gym's factor, kept in step each tick.


func available(boxes, _params: Dictionary) -> bool:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	return boxes.game == null or bool(boxes.game.config.weight_enabled)


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var data: Dictionary = fx["data"]  # perf-lint: allow all box framework is untyped; box event
	data["factor"] = boxes.number(StringName(str(fx["box"])), "carry", 1.5, 2.0)
	data["carry"] = GSWeaponCarry.new()


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"gym", boxes, fx)


func on_end(boxes, fx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var player = boxes.game.player_by_id(StringName(str(fx["who"])))  # perf-lint: allow all box framework is untyped; box event

	if player != null and player.weapons != null and player.weapons.arsenal != null:
		player.weapons.arsenal.carry = boxes.game.carry.carry
		player.carry_dirty = true
