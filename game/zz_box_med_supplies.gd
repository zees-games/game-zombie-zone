extends "zz_box_effect.gd"

## Med Supplies: medkits, pills and defibs shoot out of the opened box.

const ZzLoot := preload("zz_loot.gd")

const KINDS := {"medkits": ZzLoot.MEDKIT, "pills": ZzLoot.PILLS, "defibs": ZzLoot.DEFIB}


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	if game.loot == null:
		return

	var box := StringName(str(fx["box"]))
	var at: Vector3 = (fx["at"] as Vector3) + Vector3(0.0, 0.6, 0.0)

	for key: String in KINDS:
		for i in boxes.count(box, key, 1):
			var angle := randf() * TAU
			var speed: float = boxes.number(box, "force", 6.0)
			var velocity := Vector3(cos(angle) * speed * 0.6, speed * 0.6, sin(angle) * speed * 0.6)
			if game.crates != null:
				var _thrown: int = game.crates.launch(at, velocity, KINDS[key])
			else:
				var _laid: int = game.loot.add(KINDS[key], &"", at + Vector3(cos(angle), -0.5, sin(angle)))
