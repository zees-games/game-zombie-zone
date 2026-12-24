extends "zz_box_effect.gd"

## I'm The Upgrade: its holder moves faster and revives faster (and the HUD narrows their sight).
## The move scale is the controller step nearest the drawn `params.move_speed`.

const ZzController := preload("zz_controller.gd")


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:
	var box := StringName(str(fx["box"]))
	var data: Dictionary = fx["data"]
	data["move"] = ZzController.upgrade_id(boxes.number(box, "move_speed", 1.2))
	data["revive"] = maxf(boxes.number(box, "revive_speed", 2.0), 0.01)


func on_tick(boxes, fx: Dictionary, _delta: float) -> void:
	var player = boxes.game.player_by_id(StringName(str(fx["who"])))

	if player == null or player.controller == null or not player.is_alive():
		return

	var data: Dictionary = fx["data"]
	var id: StringName = data["move"]

	if id != &"" and not player.controller.has_modifier(id):
		var _on: bool = player.controller.add_modifier(id)

	# Once per revive: `use_started` tells one from the next.
	if player.using == &"revive" and float(data.get("sped", -1.0)) != player.use_started:
		data["sped"] = player.use_started
		player.use_needs /= float(data["revive"])


func on_end(boxes, fx: Dictionary) -> void:
	var player = boxes.game.player_by_id(StringName(str(fx["who"])))
	var id: StringName = (fx["data"] as Dictionary).get("move", &"")

	if player != null and player.controller != null and id != &"":
		var _off: bool = player.controller.remove_modifier(id)
