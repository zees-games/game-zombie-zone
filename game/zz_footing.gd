extends RefCounted

## The safety net under every survivor: one who falls below the map's floor plane, or who
## pushes against the world for `zz_stuck_rescue_seconds` without moving, is put back on the last ground they
## stood on. The map is meant not to need this (tools/fall_probe.gd finds the places that do); a net catches
## the ones a converted world still has.

const ZzMap := preload("zz_map.gd")

const CHANNEL := "zz.footing"
## Metres below the lowest floor that count as out of the map, when the kill height is deeper.
const FALL_DEPTH := 4.0

const ZzPlayer := preload("zz_player.gd")

var rescued: int = 0


## Under the floor plane but above the kill height: below that the map's own death applies, and a net that caught it first made the kill height dead letter. The walls (ZzMap._build_boundary) keep a body in; a nav region is not a wall, so it is not tested here.
static func out_of_map(map: Object, feet: Vector3) -> bool:
	return feet.y < floor_plane(map) and feet.y >= float(map.call(&"kill_height"))


## The lowest ground the document names, less [constant FALL_DEPTH]; INF-safe when it names none. Cached on the map, because it is asked per survivor per tick and walks every nav floor and spawn.
static func floor_plane(map: Object) -> float:
	var mech: Object = map.get("mechanics")
	var key := [(map.get("water_boxes") as Array).size(), int(mech.call(&"mover_count")) if mech != null else -1]
	if map.has_meta(&"zz_floor_plane") and (map.get_meta(&"zz_floor_plane_key") as Array) == key:
		return float(map.get_meta(&"zz_floor_plane"))
	var plane := _floor_plane(map)
	map.set_meta(&"zz_floor_plane", plane)
	map.set_meta(&"zz_floor_plane_key", key)
	return plane


static func _floor_plane(map: Object) -> float:
	var doc: Dictionary = map.get("doc")
	var lowest := INF
	for fl: Array in (doc.get("nav", {}) as Dictionary).get("floors", []):
		lowest = minf(lowest, float(fl[4]))
	for side: String in (doc.get("spawns", {}) as Dictionary):
		for entry: Dictionary in doc["spawns"][side]:
			lowest = minf(lowest, float((entry["at"] as Array)[1]))
	# A lift's plate rests below the floors it serves.
	var mech: Object = map.get("mechanics")
	if mech != null:
		for i in int(mech.call(&"mover_count")):
			lowest = minf(lowest, ((mech.call(&"mover", i) as Dictionary)["zone"] as AABB).position.y)
	if lowest == INF:
		return -INF
	lowest = minf(lowest, _mechanics_low(map))
	# Water is a place the map meant: a swimmer's bed lies below every deck, and is not the void.
	for pool: AABB in (map.get("water_boxes") as Array):
		lowest = minf(lowest, pool.position.y)
	return maxf(lowest - FALL_DEPTH, float(map.call(&"kill_height")) + 1.0)


## The lowest point of a lift, door or volume: a shaft or an acid pit is a place the map meant, below its lowest floor.
static func _mechanics_low(map: Object) -> float:
	if map.has_meta(&"zz_mech_low"):
		return float(map.get_meta(&"zz_mech_low"))
	var mech: Object = map.get("mechanics")
	if mech == null:
		return INF
	var low := INF
	for i in int(mech.call(&"mover_count")):
		var zone: Variant = (mech.call(&"mover", i) as Dictionary).get("zone")
		if zone is AABB:
			low = minf(low, (zone as AABB).position.y)
	for t: Dictionary in mech.call(&"volume_toggles"):
		low = minf(low, ((t["vol"] as Object).call(&"bounds") as AABB).position.y)
	map.set_meta(&"zz_mech_low", low)
	return low


## Puts [param player] on [param at], ground it stood on, or at a spawn when that is null. GSSimZzBodies finds who and where.
func _put_back(map: ZzMap, player: ZzPlayer, why: String, at: Variant) -> void:
	var feet := player.feet()
	var yaw := player.controller.state.yaw
	if at == null:
		var spot: Array = map.spawn("survivors", 0)
		at = spot[0]
		yaw = float(spot[1])
	var to: Vector3 = at
	player.place_at(to, yaw)
	rescued += 1
	GSLog.warn(CHANNEL, "a survivor was put back on the ground", {"player": String(player.player_id), "why": why,
		"from": "%.1f,%.1f,%.1f" % [feet.x, feet.y, feet.z] if feet.is_finite() else "nan", "to": "%.1f,%.1f,%.1f" % [to.x, to.y, to.z],
		"map": String(map.id())})
