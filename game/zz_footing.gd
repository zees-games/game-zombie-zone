extends RefCounted

## The safety net under every survivor: one who falls below the map's floor plane, or who
## pushes against the world for [member stuck_seconds] without moving, is put back on the last ground they
## stood on. The map is meant not to need this (tools/fall_probe.gd finds the places that do); a net catches
## the ones a converted world still has.

const ZzMap := preload("zz_map.gd")

const CHANNEL := "zz.footing"
## Metres below the lowest floor that count as out of the map, when the kill height is deeper.
const FALL_DEPTH := 4.0

const ZzPlayer := preload("zz_player.gd")
const ZzConfig := preload("zz_config.gd")

var rescued: int = 0

## One survivor's watch: typed, so the per-tick read is field access, not Dictionary lookups.
class Watch:
	var safe: Array[Vector3] = []
	var since: float = 0.0
	var stuck: float = 0.0
	var anchor: Vector3 = Vector3.ZERO
	var warps: int = 0

var _seen: Dictionary[StringName, Watch] = {}
## [method floor_plane] for the last map asked, keyed like its cache on the map (water count, mover count),
## kept here so the per-survivor read builds no key array and asks no meta.
var _plane_map: Object = null
var _plane_water: int = -1
var _plane_movers: int = -2
var _plane: float = -INF


## One player's tick on the authority. Returns whether the player was moved.
func advance(game: Node, player: ZzPlayer, delta: float) -> bool:
	var map: ZzMap = game.get(&"map")
	var controller := player.controller
	if map == null or controller == null:
		return false
	var config: ZzConfig = game.get(&"config")
	var id := player.player_id
	var rec: Watch = _seen.get(id)
	var feet := player.feet()
	if rec == null:
		rec = Watch.new()
		rec.anchor = feet
		rec.warps = player.warps
		_seen[id] = rec
	# A teleport that is not ours (a rescue, a respawn) restarts the watch.
	if player.warps != rec.warps:
		rec.warps = player.warps
		rec.anchor = feet
		rec.stuck = 0.0

	if not feet.is_finite() or (config.fall_rescue and _out_of_map(map, feet)):
		return _put_back(game, player, rec, "fell" if feet.is_finite() else "not a number", feet)

	var state := controller.state
	var grounded := state != null and state.ground_ticks > 0
	rec.since += delta
	var safe := rec.safe
	if grounded and rec.since >= config.footing_sample_every and (safe.is_empty() or safe[-1].distance_to(feet) >= config.footing_sample_move):
		rec.since = 0.0
		safe.append(feet)
		if safe.size() > config.footing_keep:
			safe.pop_front()

	var stuck_seconds := config.stuck_rescue_seconds
	if stuck_seconds <= 0.0 or not player.is_up() or player.is_pinned():
		rec.stuck = 0.0
		rec.anchor = feet
		return false
	var command := controller.current_command
	var pushing := command != null and command.move.length() > 0.5
	var flat := Vector2(feet.x - rec.anchor.x, feet.z - rec.anchor.z)
	if flat.length() > config.footing_progress or not pushing:
		rec.anchor = feet
		rec.stuck = 0.0
		return false
	rec.stuck += delta
	if rec.stuck >= stuck_seconds:
		return _put_back(game, player, rec, "stuck", feet)
	return false


## [method out_of_map] through this net's own floor-plane cache.
func _out_of_map(map: ZzMap, feet: Vector3) -> bool:
	var water := map.water_boxes.size()
	var movers := map.mechanics.mover_count() if map.mechanics != null else -1
	if map != _plane_map or water != _plane_water or movers != _plane_movers:
		_plane = floor_plane(map)
		_plane_map = map
		_plane_water = water
		_plane_movers = movers
	return feet.y < _plane and feet.y >= map.kill_height()


func forget(player_id: StringName) -> void:
	_seen.erase(player_id)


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


func _put_back(game: Node, player: ZzPlayer, rec: Watch, why: String, feet: Vector3) -> bool:
	var map: ZzMap = game.get(&"map")
	var at := Vector3.ZERO
	var yaw := player.controller.state.yaw
	var found := false
	# The oldest sample far enough from here is clear of whatever held them; the newest may be the trap's own mouth.
	for p: Vector3 in rec.safe:
		if p.distance_to(feet) >= 1.0 and not out_of_map(map, p):
			at = p
			found = true
			break
	if not found:
		var spot: Array = map.spawn("survivors", 0)
		at = spot[0]
		yaw = float(spot[1])
	player.place_at(at, yaw)
	rec.stuck = 0.0
	rec.anchor = at
	rec.warps = player.warps
	rescued += 1
	GSLog.warn(CHANNEL, "a survivor was put back on the ground", {"player": String(player.player_id), "why": why,
		"from": "%.1f,%.1f,%.1f" % [feet.x, feet.y, feet.z] if feet.is_finite() else "nan", "to": "%.1f,%.1f,%.1f" % [at.x, at.y, at.z],
		"map": String(map.id())})
	return true
