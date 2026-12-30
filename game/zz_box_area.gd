extends "zz_box_effect.gd"

## The boxes that leave something on the floor (acid, lava, fire, electric): one [ZzHazards] area per opening,
## plus `satellites` smaller ones round it, so every end draws it from the hazard messages it already hears.
## The area deals no damage of its own: a stock kind's is gs-sim's, a new kind says [method affect] again.

const ZzPlayer := preload("zz_player.gd")

const FLOOR_UP := Vector3(0.0, 0.5, 0.0)
const FLOOR_DOWN := Vector3(0.0, -6.0, 0.0)


## The hazard kind the clients draw.
func kind() -> StringName:
	return &""


## How far above or below the floor a survivor is still in it.
# native-twin: GSSimZzBoxRules.reach
func height(_boxes, fx: Dictionary) -> float:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	return _box_rules.call(&"reach", self, fx)  # perf-lint: allow dynamic_call a native class reached by name


## One survivor inside it, once a tick.
# native-twin: GSSimZzBoxRules.touch
func affect(boxes, fx: Dictionary, player: ZzPlayer, delta: float) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_box_rules.call(&"touch", self, boxes, fx, player, delta)  # perf-lint: allow dynamic_call a native class reached by name


## Rolls this opening's numbers into `fx.data`.
func roll(_boxes, _fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	pass


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var data := fx["data"] as Dictionary

	# One opening held by several survivors is still one area.
	for other: Dictionary in boxes.effects:
		if not is_same(other, fx) and other["what"] == fx["what"] and other.get("started") == fx["started"] \
				and other.get("at") == fx["at"] and (other["data"] as Dictionary).has("spots"):
			data.merge(other["data"])
			return

	var box := StringName(str(fx["box"]))
	var at: Vector3 = fx["at"]
	var ground: Vector3 = boxes.game.ray_hit(at + FLOOR_UP, at + FLOOR_DOWN)
	if ground != Vector3.INF:
		at = ground

	var radius: float = boxes.number(box, "radius", float(fx.get("radius", 5.0)))
	var seconds: float = maxf(float(fx["until"]) - boxes.game.now(), 0.1)
	var spots: Array[Vector4] = [Vector4(at.x, at.y, at.z, radius)]

	for i in int(boxes.count(box, "satellites", 0.0)):
		var angle := randf() * TAU
		var out := at + Vector3(cos(angle), 0.0, sin(angle)) * radius * randf_range(1.0, 1.7)
		# Not through a wall.
		if boxes.game.ray_hit(at + FLOOR_UP, out + FLOOR_UP) == Vector3.INF:
			spots.append(Vector4(out.x, out.y, out.z, radius * boxes.number(box, "satellite_scale", 0.45)))

	# Rolled first: the clients are told the height with the area.
	roll(boxes, fx)
	var ids := PackedInt32Array()
	for spot in spots:
		var _added := ids.append(boxes.game.hazards.add(kind(), Vector3(spot.x, spot.y, spot.z), spot.w, seconds, 0.0, 0, float(data.get("height", 0.0))))

	data["spots"] = spots
	data["ids"] = ids


func on_end(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	for id: int in (fx["data"] as Dictionary).get("ids", PackedInt32Array()):
		boxes.game.hazards.remove(id)
