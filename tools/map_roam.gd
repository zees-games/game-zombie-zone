extends GSGameMapRoam

## Zombie Zone's map roam (gs-game docs/map-roam.md): this file only builds one map the way a hosting client has it (boxes, world hulls,
## props, then the drawn world) and names its survivor spawns. tools/map_roam.sh drives it. Zombie Zone ships no `_orig` packs, so no original.

const MapScript := preload("res://game/zz_map.gd")
const MapDoc := preload("res://game/zz_map_doc.gd")
const Props := preload("res://game/zz_props.gd")
const Config := preload("res://game/zz_config.gd")


func _default_maps() -> PackedStringArray:
	return PackedStringArray(["gm_valley", "zz_mall"])


func _load_map(id: String, holder: Node3D) -> Dictionary:
	var path := "res://maps/%s.json" % id
	if not FileAccess.file_exists(path):
		return {}
	var read: GSResult = MapDoc.parse_json(FileAccess.get_file_as_string(path), path)
	if not read.ok:
		printerr("map_roam: %s: %s" % [id, read.error.message])
		return {}
	var config := Config.new()
	var catalogue := Props.new()
	catalogue.load_file()
	var map := MapScript.new()
	map.name = "Map"
	map.catalogue = catalogue
	map.draw_world = true
	map.sun_floor = config.sun_floor
	holder.add_child(map)
	map.set_light_floor(config.light_floor)
	var built: GSResult = map.build(read.value)
	if not built.ok:
		printerr("map_roam: %s would not build: %s" % [id, built.error.message])
		return {}
	map.build_world_collision_local()
	map.build_world_props_local()
	map.build_mechanics_local()
	var drawn: GSResult = await map.load_world()
	var wants_world := str(map.doc.get("world", "")) != ""
	print("ROAM %s world %s" % [id, "drawn" if drawn.ok and bool(drawn.value) else ("NOT DRAWN" if wants_world else "none (boxes)")])
	for key: String in map.get_meta(&"missing_sets", []):
		_flag("missing-texture-fallback", "PBR set not installed, drawn as a stand-in", {"node": str(map.get_path()), "material": key})
	var spawns: Array[Vector3] = []
	for s: Dictionary in (map.doc.get("spawns", {}) as Dictionary).get("survivors", []):
		if not bool(s.get("disabled", false)):
			spawns.append(MapDoc.v3(s["at"]))
	var teleports: Array = []
	for row: Array in (map.doc.get("nav", {}) as Dictionary).get("teleports", []):
		var pad := Vector3(row[0], row[1], row[2])
		teleports.append({"box": AABB(pad - Vector3(0.5, 0.5, 0.5), Vector3.ONE), "to": Vector3(row[3], row[4], row[5])})
	return {"scene": map, "body": map, "spawns": spawns, "nav_source": null, "doors": _doors(map), "teleports": teleports,
		"ladders": map.mechanics.ladder_boxes() if map.mechanics != null else []}


## The shapes of [param map]'s doors, brush and prop, and of its barricades and gates: shut they stop the camera, not the way through.
func _doors(map: Node) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	for parts: Dictionary in map._barricades.values() + map._gates.values():
		out.append_array((parts["body"] as Node).find_children("*", "CollisionShape3D", true, false))
	if map.mechanics == null:
		return out
	for m: Dictionary in map.mechanics._movers:
		var node: Node = m["node"] if m.has("door") else (m["body"] if map.mechanics._is_brush_door(m["mv"]) else null)
		if node != null:
			out.append_array(node.find_children("*", "CollisionShape3D", true, false).filter(func(c: CollisionShape3D) -> bool: return not c.disabled))
	return out


## A drawn world's library and pack textures are decoded from files at run time and have no resource path, and this game sets no
## GSMapSurfaces.stand_in_texture grid, so the only generated albedo is the small white one behind a flat-colour face.
func _is_stand_in(tex: Texture2D) -> bool:
	return tex.resource_path == "" and maxi(tex.get_width(), tex.get_height()) <= 4
