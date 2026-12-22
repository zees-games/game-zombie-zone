extends RefCounted

## F9 spawn editing for zombie-zone: gs-game's [GSGameMapEditSpawns] over the map document's one `survivors` group (team 1). [ZzMapSpawns.start] asks the model first, so a saved edit moves where everybody starts and a map keeps its own spawns until somebody edits one.

const GAME_ID := "zombie-zone"
const SIDES := ["survivors"]
const TEAM := "1"


## The model over [param game]'s current map, whatever it is when asked.
static func make_model(game: Node) -> GSGameMapEditSpawns:
	var id_fn := func() -> String: return String(game.map.id()) if game.map != null else ""
	var base_fn := func(_map_id: String) -> Array: return GSGameMapEditSpawns.doc_points(game.map.doc, PackedStringArray(SIDES)) if game.map != null else []
	return GSGameMapEditSpawns.make(GAME_ID, id_fn, base_fn)


## A fresh map for [param game], over the game's spawn model (made on the first call, kept across map changes).
static func make_map(game: Node) -> Node3D:
	if game.spawn_model == null:
		game.spawn_model = make_model(game)
	# The game's own const, not a preload here: the map script preloads this one.
	var map: Node3D = game.ZzMap.new()
	map.set("spawn_model", game.spawn_model)
	map.set("defer_ground", game.defer_ground)
	return map


## Where seat [param seat] starts under a saved edit of [param map]: `[position, yaw]`, or `[]` when the map keeps its own.
static func make_start(map: Node3D, seat: int) -> Array[Variant]:
	if map.spawn_model == null:
		return []
	var edited: Variant = map.spawn_model.seat(TEAM, seat, String(map.id()))
	if edited.is_empty():
		return []
	return [map.clear_spot(edited[0]), edited[1]]


## Registers the model's profile set on [param wb] before it starts, adds [param wb] to [param host], and attaches F9 once its api exists.
static func wire(game: Node, wb: GSGameWorkbench, host: Node, with_editor: bool) -> void:
	if game.spawn_model != null:
		game.spawn_model.register(wb)
	host.add_child(wb)
	if with_editor and game.spawn_model != null:
		game.spawn_model.attach_when_ready(host, wb, func() -> Camera3D: return host.get_viewport().get_camera_3d(), func() -> Node: return game.map)
