extends "zz_box_effect.gd"

## Careful What You Wish For: for the rest of the round every zombie's box chance is multiplied,
## by a draw per source (`common`, `special`, `brute`). `ZzBoxes.maybe_drop` reads them.

func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var id := StringName(str(fx["box"]))
	fx["data"]["common"] = boxes.number(id, "common", 1.5, 3.0)
	fx["data"]["special"] = boxes.number(id, "special", 1.2, 2.0)
	fx["data"]["brute"] = boxes.number(id, "brute", 1.0, 1.5)
