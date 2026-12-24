extends "zz_box_effect.gd"

## More Wishes: more boxes are launched in random directions from where this one was opened.


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	if game.loot == null:
		return

	var box := StringName(str(fx["box"]))
	var at: Vector3 = (fx["at"] as Vector3) + Vector3(0.0, 0.8, 0.0)

	for i in boxes.count(box, "boxes", 1, 5):
		var type: StringName = boxes.random_type(&"map", boxes._rng)
		if type == &"":
			return
		var angle := randf() * TAU
		var speed: float = boxes.number(box, "speed", 3.0, 8.0)
		var velocity := Vector3(cos(angle) * speed, speed * 0.8, sin(angle) * speed)
		if game.crates != null:
			var _thrown: int = game.crates.launch(at, velocity, &"box", type)
		else:
			var _laid: int = boxes.drop(type, (fx["at"] as Vector3) + Vector3(cos(angle), 0.0, sin(angle)) * 1.5)
