extends "zz_box_effect.gd"

## The plague: the opener sickens, and so does whoever stands near them. Medkits and pills heal it back as usual.
## `contagion` (chance a second, 0 = off) passes it on to a neighbour, who then carries their own cloud.

const ZzPlayer := preload("zz_player.gd")
const ZzHazards := preload("zz_hazards.gd")

const LINGER := 0.5


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var box := StringName(str(fx["box"]))
	var data := fx["data"] as Dictionary
	data["dps"] = boxes.number(box, "dps", 2.0)
	data["radius"] = boxes.number(box, "radius", 3.0)
	data["contagion"] = boxes.number(box, "contagion", 0.0)
	var carriers: Array[StringName] = [StringName(str(fx["who"]))]
	data["carriers"] = carriers


func on_tick(boxes, fx: Dictionary, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var data := fx["data"] as Dictionary
	var carriers: Array[StringName] = data["carriers"]
	var hurt: Array[ZzPlayer] = []

	for i in range(carriers.size() - 1, -1, -1):
		var carrier: ZzPlayer = boxes.game.player_by_id(carriers[i])

		if carrier == null or not carrier.is_alive():
			carriers.remove_at(i)
			continue

		if carrier not in hurt:
			hurt.append(carrier)
		carrier.plague_until = boxes.game.now() + LINGER

		for near: ZzPlayer in boxes.game.survivors_within(carrier.feet(), float(data["radius"]), 2.0):
			if near not in hurt and near.is_alive():
				hurt.append(near)
				if near.player_id not in carriers and randf() < float(data["contagion"]) * delta:
					carriers.append(near.player_id)

	for player in hurt:
		boxes.game.hazard_damage(player, float(data["dps"]) * delta, 0, ZzHazards.BOX_PLAGUE)

	if carriers.is_empty():
		fx["until"] = boxes.game.now()
