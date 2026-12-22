extends RefCounted

## The pack's per-map download groups (`groups.json`): a map's baked light. A client joins with the group of the map being played (the server reports it with the map) and tops up the next
## map's group on a change, so a player never downloads the other maps' files. A server and a native solo host ask for every group. Built in, or on a gs-cloud before API 22, there is nothing to fetch.

const CHANNEL := "zombie.content"

const ZzPaths := preload("zz_paths.gd")
const ZzGame := preload("zz_game.gd")
const ZzMap := preload("zz_map.gd")
const PREFIX := "map-"

## Counts the maps built, so a fetch that returns after a newer one says so.
static var _built: int = 0


## The group holding [param map_id]'s files; a map with none of its own simply has an empty group.
static func group_for(map_id: StringName) -> String:
	return PREFIX + String(map_id)


## The groups a server reports beside [param map_id] (gs-server's `set_current_map`).
static func groups_for(map_id: StringName) -> PackedStringArray:
	return PackedStringArray([group_for(map_id)]) if map_id != &"" else PackedStringArray()  # perf-lint: allow all runs once per map change


## Fetches and mounts [param map_id]'s group into this game's mounted pack.
## Never fatal: a map without its bake is lit by its lamps, so a failure is logged and the change goes on.
static func top_up(map_id: StringName) -> GSResult:
	var root := ZzPaths.root()
	var cloud: Object = GSRegistry.get_service(GSMapLoader.CLOUD_SERVICE)  # perf-lint: allow all runs once per map change
	if map_id == &"" or root == "res://" or cloud == null or not cloud.has_method(&"ensure_groups_at"):  # perf-lint: allow all runs once per map change
		return GSResult.success(false)
	var got: GSResult = await cloud.call(&"ensure_groups_at", root, groups_for(map_id))  # perf-lint: allow all runs once per map change
	if not got.ok:
		GSLog.warn(CHANNEL, "could not fetch the map's files", {"map": String(map_id), "why": got.error.message})  # perf-lint: allow all runs once per map change
		return got
	return GSResult.success(true)


## Lays the baked light over the map [param world] has just built, fetching it first (under [param gate]'s cover) when this copy
## does not hold it. False when a newer map was built meanwhile: that one's build lifts the cover. The map's drawn world comes after,
## since it takes a bake of the boxes off again.
static func lit(world: ZzGame, gate: GSLoadGate) -> bool:
	_built += 1
	var ticket := _built
	if not lacks_light(world.map):
		return true
	if gate != null:
		gate.timeout_sec = maxf(gate.timeout_sec, GSGameStandaloneContent.max_wait_sec())
	# A world opened offline builds its map twice in one frame: only the last fetches.
	await world.get_tree().process_frame
	if ticket != _built or not is_instance_valid(world):
		return false
	var _got: GSResult = await top_up(world.map.id())
	if ticket != _built or not is_instance_valid(world):
		return false
	if world.map.baked == null:
		world.map._attach_bake()
	return true


## Whether [param map] is drawn without its baked light because the file is not here.
static func lacks_light(map: ZzMap) -> bool:
	return map != null and map.draw_world and map.use_bakes and map.baked == null and ZzMap.can_bake() \
			and not ResourceLoader.exists(ZzPaths.rebase(ZzMap.BAKE_PATH % String(map.id())))
