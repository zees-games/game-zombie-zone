extends "zz_box_effect.gd"

## Hit The Gym: its holder can carry `params.carry` times the weight, for the round.
##
## The arsenal reads its limit from a [GSWeaponCarry], shared by everybody; the holder gets a copy
## of it with the gym's factor on top, kept in step with the shared rules each tick.


func available(boxes, _params: Dictionary) -> bool:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	return boxes.game == null or bool(boxes.game.config.weight_enabled)


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var data: Dictionary = fx["data"]  # perf-lint: allow all box framework is untyped; box event
	data["factor"] = boxes.number(StringName(str(fx["box"])), "carry", 1.5, 2.0)
	data["carry"] = GSWeaponCarry.new()


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all box framework is untyped; box event
	var player = boxes.game.player_by_id(StringName(str(fx["who"])))  # perf-lint: allow all box framework is untyped; box event

	if player == null or player.weapons == null or player.weapons.arsenal == null:
		return

	var data: Dictionary = fx["data"]  # perf-lint: allow all box framework is untyped; box event
	var shared: GSWeaponCarry = boxes.game.carry.carry
	var own: GSWeaponCarry = data["carry"]
	var rules := hash([shared.enabled, shared.base_limit, shared.multiplier, shared.slot_capacity, shared.over_limit,
		shared.slow_floor, shared.backpack_tiers, shared._mods])

	if rules != int(data.get("rules", 0)):
		data["rules"] = rules
		own.enabled = shared.enabled
		own.base_limit = shared.base_limit
		own.multiplier = shared.multiplier
		own.slot_capacity = shared.slot_capacity
		own.over_limit = shared.over_limit
		own.slow_floor = shared.slow_floor
		own.backpack_tiers = shared.backpack_tiers
		own._mods = shared._mods.duplicate()
		own.set_modifier(&"gym", 1.0, float(data["factor"]), 0.0)
		player.carry_dirty = true

	# Every equip hands the arsenal the shared one again.
	if player.weapons.arsenal.carry != own:
		player.weapons.arsenal.carry = own
		player.carry_dirty = true


func on_end(boxes, fx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var player = boxes.game.player_by_id(StringName(str(fx["who"])))  # perf-lint: allow all box framework is untyped; box event

	if player != null and player.weapons != null and player.weapons.arsenal != null:
		player.weapons.arsenal.carry = boxes.game.carry.carry
		player.carry_dirty = true
