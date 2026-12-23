extends RefCounted
## Teaches gs-map's GSMapImport this game's map documents (the thin glue; the intake, the folder and ZIP walk and the dialog are the addon's).

const ZzConfig := preload("zz_config.gd")
const ZzMapDoc := preload("zz_map_doc.gd")
const ZzCatalogue := preload("zz_catalogue.gd")


## What the refusal says this game takes.
const DROP_TAKES := "a Zombie Zone map (.json of kind zombiezone_map, or a .zip or folder of them)"
## `--zz-<key> <value>` is a config option on the command line, never a dropped path.
const DROP_CONFIG_PREFIX := "--zz-"
## The gs-map API level that has GSMapImport (requires.floor.json holds the same number).
const NEEDS_LEVEL := 52


## Teaches [param importer] (a [GSMapImport]) this game's map documents: a .json of [constant ZzMapDoc.KIND], a folder or a
## .zip of them. Config options on the command line are no drops, and the paths on this process's command line are handled
## once, deferred. [param solo] says whether dropped maps may join (solo only).
static func wire(catalogue: ZzCatalogue, importer: GSMapImport, solo: Callable) -> void:
	var intake := importer.intake
	intake.value_flags.append("--config")
	intake.config_prefixes = PackedStringArray([DROP_CONFIG_PREFIX])
	var config := ZzConfig.new()
	intake.option_takes_value = func(_prefix: String, stem: String) -> bool: return GSMapDropIntake.config_takes_value(config, stem)
	intake.add_acceptor(DROP_TAKES, func(path: String, into: String) -> Dictionary:
		return GSMapDocDrop.accept(path, into, PackedStringArray([ZzMapDoc.KIND]), intake.search_depth,
			func(doc: Dictionary, text: String, name: String, dest: String) -> Dictionary:
				return _take(catalogue, doc, text, name, dest, bool(solo.call()))))
	(func() -> void: var _taken: Dictionary = intake.take_cmdline()).call_deferred()


## One dropped document: checked as the catalogue checks one, written to [param dest] and joined to the catalogue.
static func _take(catalogue: ZzCatalogue, _raw: Variant, text: String, name: String, dest: String, solo: bool) -> Dictionary[String, Variant]:
	if not solo:
		return {"error": "dropped maps play in solo only"}
	var parsed := ZzMapDoc.parse_json(text, name)
	if not parsed.ok:
		return {"error": "%s %s" % [parsed.error.message, parsed.error.detail]}
	var doc: Variant = parsed.value
	var id := str(doc["id"])
	var target := dest.path_join(id + ".json")
	if catalogue.maps.has(StringName(id)) and not catalogue.dropped.has(StringName(id)) and not FileAccess.file_exists(target):
		return {"error": "%s is already one of this game's maps" % id}
	if GSMapDocDrop.write_doc(dest, id, text) == "":
		return {"error": "cannot write %s" % target}
	catalogue.add_dropped(doc, target)
	return {"added": {"id": id, "name": str(doc.get("name", id)), "title": str(doc.get("name", id)), "path": target}}


## One line about a dropped map, in the chat (GSMapImport), else the console.
static func say(line: String, chat: Object) -> void:
	if chat != null:
		chat.notice(line)
	else:
		print(line)  # check-logging: allow print (the console's answer when there is no chat)


## Installs gs-map's GSMapImport on [param owner] (the client): a drop on the window or the executable, `--map-path=`, and an
## "Import a map" row in the settings [param menu]. Solo only; no converted (BSP) maps in this game.
static func build(owner: Node, game: Object, chat: Object, menu: Object) -> GSMapImport:
	if GSAddonApi.build_level("gs_map") < NEEDS_LEVEL:
		GSLog.warn("zz_map_import", "dropped maps are off: this build's gs-map is older than API %d" % NEEDS_LEVEL)
		return null
	var importer := GSMapImport.install(owner, false)
	wire(game.catalogue, importer, func() -> bool: return game.authoritative)
	importer.said.connect(func(line: String) -> void: say(line, chat))
	if menu != null:
		var _row := GSMapImport.add_menu_row(menu, importer)
	return importer
