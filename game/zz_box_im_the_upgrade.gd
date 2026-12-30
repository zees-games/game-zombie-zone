extends "zz_box_effect.gd"

## I'm The Upgrade: its holder moves faster and revives faster (and the HUD narrows their sight).
## The move scale is the controller step nearest the drawn `params.move_speed`.

const ZzController := preload("zz_controller.gd")


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var box := StringName(str(fx["box"]))
	var data: Dictionary = fx["data"]  # perf-lint: allow all box framework is untyped; box event
	data["move"] = ZzController.upgrade_id(boxes.number(box, "move_speed", 1.2))
	data["revive"] = maxf(boxes.number(box, "revive_speed", 2.0), 0.01)


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"upgrade", boxes, fx)


func on_end(boxes, fx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var player = boxes.game.player_by_id(StringName(str(fx["who"])))  # perf-lint: allow all box framework is untyped; box event
	var id: StringName = (fx["data"] as Dictionary).get("move", &"")

	if player != null and player.controller != null and id != &"":
		var _off: bool = player.controller.remove_modifier(id)
