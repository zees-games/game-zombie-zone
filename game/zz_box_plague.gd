extends "zz_box_effect.gd"

## The plague: the opener sickens, and so does whoever stands near them. Medkits and pills heal it back as usual.
## `contagion` (chance a second, 0 = off) passes it on to a neighbour, who then carries their own cloud.


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))
	var data := fx["data"] as Dictionary
	data["dps"] = boxes.number(box, "dps", 2.0)
	data["radius"] = boxes.number(box, "radius", 3.0)
	data["contagion"] = boxes.number(box, "contagion", 0.0)
	var carriers: Array[StringName] = [StringName(str(fx["who"]))]
	data["carriers"] = carriers
