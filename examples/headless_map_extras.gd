extends RefCounted
## The sounds-and-props check of headless_maps, split out of it for size.
const ZzMap := preload("../game/zz_map.gd")
const ZzMapDoc := preload("../game/zz_map_doc.gd")
const ZzPaths := preload("../game/zz_paths.gd")


static func run(world: RefCounted, file: String, id: String, check: Callable) -> void:
	var manifest: Dictionary = world.get("manifest")
	# Sounds and props: as many nodes as the manifest has stand-ins that exist, none for a
	# world without them, and no collision on any.
	var extras := ZzMap.new()
	extras.doc = (ZzMapDoc.parse_json(FileAccess.get_file_as_string(ZzPaths.rebase("res://maps/" + file))).value as Dictionary)
	var host := Node3D.new()
	extras.call(&"_attach_world_extras", world, host)
	var wanted_props := 0
	# A library model draws when the pack's model store resolves (the game's .stores link, present only
	# while a tool such as solid_props.sh holds it) and otherwise becomes a proxy, so count both worlds.
	# The world finds its own store (gs-map follows a linked world folder; a lexical `../` off res:// does not).
	var licence: Dictionary = manifest.get("licence", {})
	var in_store := {}
	for row: Dictionary in licence.get("model_stand_ins", []):
		var stored: String = world.call(&"_library_path", str(row.get("stand_in", "")))
		if stored != "" and FileAccess.file_exists(stored):
			# A damaged model is drawn as its box (gs-map warns); it is a data defect to print, not a prop to count.
			var defect: String = (load(ZzMap.MESH_SCRIPT) as GDScript).call(&"gltf_defect", stored)
			if defect != "":
				print("  note  %s: %s" % [row.get("stand_in", ""), defect])
			else:
				in_store[str(row.get("stand_in", ""))] = true
	for rec: Dictionary in manifest.get("props", []):
		if rec.has("box") or in_store.has(str(rec.get("stand_in", ""))):
			wanted_props += 1
		elif (load(ZzMap.MESH_SCRIPT) as GDScript).call(&"find_resource", str(rec.get("stand_in", "")),
				PackedStringArray(["res://addons/gs_map/props"]), PackedStringArray([".glb", ".tscn"])) != null:
			wanted_props += 1
	var props_node := host.get_node_or_null("Props")
	# Low-detail boxes for library models this checkout lacks (gs-map's proxies) are counted apart.
	var drawn_props := 0
	var proxies := 0
	for c in (props_node.get_children() if props_node != null else []):
		if c.has_meta(&"gs_map_proxy") or c.name == &"UnseenProps":
			proxies += 1
		else:
			drawn_props += 1
	var bodies := host.find_children("*", "CollisionObject3D", true, false).size()
	check.call(drawn_props == wanted_props and bodies == 0, "%s: its sounds and props attach" % id,
		"%d props drawn of %d, %d proxies, %d bodies" % [drawn_props, wanted_props, proxies, bodies])
	_check_fx(world, extras, id, check)
	host.free()
	extras.free()


## Worlds converted before the converter kept the source document: they have no effects to attach, as in the game.
const NO_SOURCE_DOC: Array[String] = ["zs_ravenstreet"]


## A converted map keeps its effects: glows, spotlight cones, decals and trails attach as many nodes as gs-map draws from
## the document's entities outside the 3D skybox room. The game attaches them only with a display, so nothing else here would notice.
static func _check_fx(world: RefCounted, map: ZzMap, id: String, check: Callable) -> void:
	var ray := func(from: Vector3, to: Vector3) -> Dictionary: return {"position": from.lerp(to, 0.5), "normal": Vector3.UP}
	var path := map.local_world_prefix() + ".doc.json"
	if id in NO_SOURCE_DOC and not FileAccess.file_exists(path):
		check.call(true, "%s: its glows, spotlights and decals attach" % id, "no source document, none")
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var entities: Array = (parsed as Dictionary).get("entities", []) if parsed is Dictionary else []
	var sky: Variant = (world.get("manifest") as Dictionary).get("sky3d")
	var room: Array = sky["room"] if sky is Dictionary and sky.has("room") else []
	var plain := GSMapFx.new()
	plain.unit_scale = float(world.get("manifest")["units"]["metres_per_unit"])
	plain.ray_fn = ray
	var wanted := plain.build(entities.filter(func(rec: Variant) -> bool: return rec is Dictionary and not _in_room(rec, room)))
	var host := Node3D.new()
	map._attach_fx(world, host, ray)
	var drawn := host.get_node_or_null("Fx")
	var count := drawn.get_child_count() if drawn != null else -1
	check.call(parsed is Dictionary and count == wanted.get_child_count(), "%s: its glows, spotlights and decals attach" % id,
		"%d of %d" % [count, wanted.get_child_count()])
	wanted.free()
	host.free()


static func _in_room(rec: Dictionary, room: Array) -> bool:
	if room.size() < 2:
		return false
	for pair: Array in rec.get("pairs", []):
		if str(pair[0]).to_lower() == "origin":
			var at := str(pair[1]).split_floats(" ", false)
			return at.size() >= 3 and range(3).all(func(i: int) -> bool: return at[i] >= float(room[0][i]) and at[i] <= float(room[1][i]))
	return false
