extends GSGameCheckSuite

const ZzCatalogue := preload("../game/zz_catalogue.gd")
const ZzMapDoc := preload("../game/zz_map_doc.gd")
const ZzConfig := preload("../game/zz_config.gd")
const ZzGame := preload("../game/zz_game.gd")
const ZzVote := preload("../game/zz_vote.gd")
const ZzWorkshop := preload("../game/zz_workshop.gd")
const ZzPackWarning := preload("../game/zz_pack_warning.gd")
const ZzSoloHost := preload("../game/zz_solo_host.gd")
const ZzSimHost := preload("../game/zz_sim_host.gd")
const ZzClient := preload("../game/zz_client.gd")
const ZzModule := preload("../game/zz_module.gd")

## What a subscribed map pack does to this game's lists, against a fixture [GSContentIndex]: a solo map is listed on the map menu
## and the ballot with its pack's name, an online session lists none, a map kind the game does not accept is left out, the game's own ids win,
## a pack's map entry builds from the document its `scene` names, and a malformed document is refused. `godot --headless --path . res://examples/headless_workshop.tscn`

const SECTIONS := 11
const MAP := "fixture_ruin"
const OTHER_KIND := "fixture_run"
const BAD := "fixture_bad"
const DIR := "user://ws_fixture/"


## The client shell's solo session as this game reads it: mounted map directories and the map asked for.
class FakeSolo:
	extends RefCounted
	var dirs := PackedStringArray()
	var start_map: StringName = &""

	func map_dirs(_subdir: String) -> PackedStringArray:
		return dirs


var _entered := 0
var _completed := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("game-zombie-zone — Workshop maps")
	_test_accepts()
	_test_solo()
	_test_lazy_solo()
	_test_online()
	_test_ballot_needs_two()
	_test_ids()
	_test_refused()
	_test_default_weapons()
	await _test_play()
	await _test_start_map()
	await _test_world_key()

	_report_sections(_entered, _completed, SECTIONS)


## A pack with a survival map, a race map the game does not accept, and a map that claims the
## id of the built-in practice street.
func _index(session: StringName) -> GSContentIndex:
	_write_fixtures()
	var index := GSContentIndex.new()
	index.set_session(session)
	var added := index.add_pack({
		"content_id": "fixture/ruins", "version": "1.0.0", "prefix": DIR,
		"session": session, "source": &"subscription",
		"provides": {"schema": 1, "title": "Ruins Pack", "kinds": ["map"], "entries": [
			{"kind": "map", "id": MAP, "name": "Fixture Ruin", "scene": "ruin.json", "map_kind": "survival"},
			{"kind": "map", "id": OTHER_KIND, "name": "Fixture Run", "scene": "run.tscn", "map_kind": "race"},
			{"kind": "map", "id": BAD, "name": "Fixture Bad", "scene": "bad.json", "map_kind": "survival"},
			{"kind": "map", "id": "zz_practice", "name": "Not The Street", "scene": "p.tscn", "map_kind": "exodus"},
		]},
	})
	_check(added.ok, "the fixture pack registers for %s" % session)
	return index


## The pack's files: a map document of the practice street under the entry's id, and a broken one.
func _write_fixtures() -> void:
	var made := DirAccess.make_dir_recursive_absolute(DIR)
	_check(made == OK, "the fixture directory exists")
	var doc := ZzCatalogue.practice().duplicate(true)
	doc["id"] = MAP
	doc["name"] = "Fixture Ruin"
	doc["mode"] = ZzMapDoc.SURVIVAL
	doc["objectives"] = []
	doc["caches"] = [[-2.0, 0.0, 10.0], [2.0, 0.0, 10.0]]
	var ordered := {"format": ZzMapDoc.FORMAT, "kind": ZzMapDoc.KIND, "id": MAP, "name": doc["name"], "mode": doc["mode"]}
	for key: String in doc:
		if not ordered.has(key):
			ordered[key] = doc[key]
	_put("ruin.json", JSON.stringify(ordered, " ", false))  # identity keys first, as the builder writes them, for the lazy peek
	_put("bad.json", '{"format": 1, "kind": "zz_map", "id": "fixture_bad", "boxes": "not a list"')


func _put(file: String, text: String) -> void:
	var f := FileAccess.open(DIR + file, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


func _game(index: GSContentIndex) -> ZzGame:
	var game := ZzGame.new()
	game.config = ZzConfig.new()
	game.catalogue = ZzCatalogue.new()
	game.catalogue.maps[ZzCatalogue.PRACTICE] = {"id": "zz_practice", "name": "Practice Street"}
	game.catalogue._order.append(ZzCatalogue.PRACTICE)
	game.catalogue.follow_content(index, ZzWorkshop.accepted_map_kinds())
	game.content_index = index
	return game


func _names(rows: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for row: Dictionary in rows:
		out.append(str(row["name"]))
	return out


func _vote(index: GSContentIndex) -> ZzVote:
	var vote := ZzVote.new()
	vote.content_index = index
	vote.config_path = ""
	vote.maps_fn = func() -> Array: return [[&"zz_practice", "Practice Street"]]
	var built := vote.setup()
	_check(built.ok, "the vote builds")
	return vote


func _labels(vote: ZzVote) -> PackedStringArray:
	var out := PackedStringArray()
	for choice in vote.source.choices():
		out.append(choice.label())
	return out


## The base game names zz-modern-weapons as its suggested weapon pack, so the Workshop subscribes it on install and for solo play.
func _test_default_weapons() -> void:
	_entered += 1
	var text := FileAccess.get_file_as_string("res://game.yml")
	_check(text.contains("  - weapons=gamemann/zz-modern-weapons!"), "game.yml suggests the modern weapons pack")
	_check(text.contains("  - maps=gamemann/zombie-zone-maps"), "game.yml still suggests the maps pack")
	_check(text.contains("  - mutants=zees-games/zz-mutants!"), "game.yml recommends the mutants pack")
	var declared := GSCloudSuggested.from_entries(PackedStringArray(["maps=gamemann/zombie-zone-maps", "mutants=zees-games/zz-mutants!"]))
	_check(not ZzPackWarning.text_for(declared, "zees-games/zz-mutants").is_empty(), "removing the mutants pack is warned")
	_check(ZzPackWarning.text_for(declared, "gamemann/zombie-zone-maps").is_empty(), "removing the maps pack is not")
	var ran := [0]
	var host := Control.new()
	var shown: Node = ZzPackWarning.confirm(host, declared, "zees-games/zz-mutants", func() -> void: ran[0] += 1)
	_check(shown is ConfirmationDialog and ran[0] == 0, "a recommended pack asks first, and has not been removed yet")
	var _none: Node = ZzPackWarning.confirm(host, declared, "gamemann/zombie-zone-maps", func() -> void: ran[0] += 1)
	_check(ran[0] == 1, "any other pack goes straight through")
	host.free()
	_completed += 1


func _test_accepts() -> void:
	_entered += 1
	var kinds := ZzWorkshop.accepted_map_kinds()
	_check(kinds.has("survival") and kinds.has("exodus") and not kinds.has("race"),
		"provides.json accepts survival and exodus maps (%s)" % ",".join(kinds))
	_completed += 1


func _test_solo() -> void:
	_entered += 1
	var index := _index(GSContentIndex.SESSION_SOLO)
	var listed := _game(index)
	var names := _names(listed.map_rows())
	listed.free()
	_check(names.has("Fixture Ruin [Ruins Pack]"), "solo: the map menu lists the pack's map with its pack (%s)" % ",".join(names))
	_check(not names.has("Fixture Run [Ruins Pack]"), "solo: a kind the game does not accept is left out")
	var vote := _vote(index)
	var labels := _labels(vote)
	_check(labels.has("Fixture Ruin [Ruins Pack]"), "solo: the ballot lists the pack's map (%s)" % ",".join(labels))
	_check(not labels.has("Fixture Run [Ruins Pack]"), "solo: the ballot leaves the unaccepted kind out")
	vote.free()
	_completed += 1


## On the web the pack's map is held as a stand-in (name and mode from its head) and read whole
## only when asked for, and a later sync keeps the whole document it was handed.
func _test_lazy_solo() -> void:
	_entered += 1
	var catalogue := ZzCatalogue.new()
	catalogue.lazy = true
	catalogue.follow_content(_index(GSContentIndex.SESSION_SOLO), ZzWorkshop.accepted_map_kinds())
	_check(catalogue.maps.has(StringName(MAP)) and catalogue.maps[StringName(MAP)].get("_stub", false),
		"lazy: the pack's map is held as a stand-in")
	_check(catalogue.display_name(StringName(MAP)) == "Fixture Ruin [Ruins Pack]", "lazy: the stand-in names it with its pack")
	_check(not catalogue.maps.has(StringName(BAD)) or catalogue.maps[StringName(BAD)].get("_stub", false) == false,
		"lazy: a broken document is not passed off as a stand-in")
	var whole := catalogue.doc(StringName(MAP))
	_check(not whole.has("_stub") and (whole["caches"] as Array).size() == 2, "lazy: doc() reads the whole document")
	var _playable := catalogue.playable(PackedStringArray())
	_check(is_same(catalogue.maps[StringName(MAP)], whole) and catalogue.is_content(StringName(MAP)),
		"lazy: a later sync keeps the whole document and the map stays the pack's")
	_completed += 1


func _test_ballot_needs_two() -> void:
	_entered += 1
	var vote := ZzVote.new()
	vote.config_path = ""
	vote.maps_fn = func() -> Array: return [[&"a", "A"], [&"b", "B"]]
	add_child(vote)
	var humans: Array = [&"u1"]
	vote.voters_fn = func() -> Array: return humans
	_check(vote.setup().ok, "ballot: the vote builds")
	vote.note_map(&"a")
	vote.open_after_sec = 1.0
	vote.advance(2.0)
	_check(not vote.is_voting(), "ballot: one human is never given an automatic ballot")
	humans.append(&"u2")
	vote.advance(0.1)
	_check(vote.is_voting(), "ballot: a second human brings it")
	vote.free()

	var gated := ZzVote.new()
	gated.config_path = ""
	gated.maps_fn = func() -> Array: return [[&"a", "A"], [&"b", "B"]]
	add_child(gated)
	gated.voters_fn = func() -> Array: return [&"u1", &"u2"]
	gated.round_in_progress_fn = func() -> bool: return false
	_check(gated.setup().ok, "ballot: the second vote builds")
	gated.note_map(&"a")
	gated.open_after_sec = 1.0
	gated.advance(5.0)
	_check(not gated.is_voting(), "ballot: warmup seconds are not counted toward it")
	_check(gated.configured_rules().min_players_to_vote == 2 and gated.configured_rules().rtv_min_players == 2,
		"ballot: and rtv wants two humans as well")
	gated.free()
	_completed += 1


func _test_online() -> void:
	_entered += 1
	# A subscribed pack is tagged solo; the session then goes online, as it does on joining a server.
	var index := _index(GSContentIndex.SESSION_SOLO)
	index.set_session(GSContentIndex.SESSION_ONLINE)
	var listed := _game(index)
	var names := _names(listed.map_rows())
	listed.free()
	_check(not names.has("Fixture Ruin [Ruins Pack]") and names.size() == 1,
		"online: the map menu lists only the game's own (%s)" % ",".join(names))
	var vote := _vote(index)
	var labels := _labels(vote)
	_check(labels.size() == 1 and labels[0] == "Practice Street", "online: the ballot lists only the game's own (%s)" % ",".join(labels))
	vote.free()
	_completed += 1


func _test_ids() -> void:
	_entered += 1
	var index := _index(GSContentIndex.SESSION_SOLO)
	var game := _game(index)
	var names := _names(game.map_rows())
	_check(not names.has("Not The Street [Ruins Pack]") and str(game.catalogue.maps[ZzCatalogue.PRACTICE]["name"]) == "Practice Street"
			and not game.catalogue.is_content(ZzCatalogue.PRACTICE),
		"the game's own id wins over a pack's (%s)" % ",".join(names))
	game.free()
	_completed += 1


func _test_refused() -> void:
	_entered += 1
	var game := _game(_index(GSContentIndex.SESSION_SOLO))
	var names := _names(game.map_rows())
	_check(not names.has("Fixture Bad [Ruins Pack]"), "a malformed document is not listed")
	var why := ""
	for key: String in game.catalogue.refused:
		if key.find(BAD) >= 0:
			why = str(game.catalogue.refused[key])
	_check(why != "" and why.find("JSON") >= 0, "it is refused with a reason that says what is wrong (%s)" % why)
	game.authoritative = true
	var res := game.change_map_now(StringName(BAD))
	_check(not res.ok and res.error.message.find(BAD) >= 0, "choosing it answers that there is no such map (%s)" % (res.error.message if not res.ok else ""))
	game.free()
	_completed += 1


## A real world in solo: the pack's map is chosen and the round starts on it.
func _test_play() -> void:
	_entered += 1
	var solo := ZzGame.new()
	solo.config = ZzConfig.new()
	solo.config.minimum_players = 0
	solo.authoritative = true
	solo.register_service = false
	solo.tick_rate = 30
	solo.content_index = _index(GSContentIndex.SESSION_SOLO)
	add_child(solo)
	solo.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var res := solo.change_map_now(StringName(MAP))
	_check(res.ok, "solo: choosing the pack's map succeeds (%s)" % (res.error.message if not res.ok else ""))
	_check(solo.map_doc.get("id", "") == MAP, "solo: the round is on the pack's map (%s)" % str(solo.map_doc.get("id", "")))
	_check(solo.map != null and solo.map.id() == StringName(MAP), "solo: the map is built")
	_check(not (solo.map_doc.get("spawns", {}) as Dictionary).get("survivors", []).is_empty(), "solo: the pack map has survivor spawns")
	var spawn: Array = solo.map.spawn("survivors", 0) if solo.map != null else []
	_check(spawn.size() == 2 and spawn[0] is Vector3, "solo: a spawn is placed on it")
	var rows := solo.map_rows()
	var mine := rows.filter(func(r: Dictionary) -> bool: return r["id"] == MAP)
	_check(mine.size() == 1 and mine[0]["name"] == "Fixture Ruin [Ruins Pack]", "solo: listed once, with its pack")
	solo.free()

	# Online the same pack is not even a catalogue entry.
	var index := _index(GSContentIndex.SESSION_SOLO)
	index.set_session(GSContentIndex.SESSION_ONLINE)
	var online := _game(index)
	online.authoritative = true
	var denied := online.change_map_now(StringName(MAP))
	_check(not denied.ok and not online.catalogue.maps.has(StringName(MAP)), "online: the pack's map is not playable")
	online.free()
	_completed += 1


## The id of the first map of a world laid out with [param host] as the `gs_solo` service (none when null).
func _first_map(host: Object) -> String:
	if host != null:
		GSRegistry.register(ZzSoloHost.SERVICE, host)
	var game := ZzGame.new()
	game.config = ZzConfig.new()
	game.config.minimum_players = 0
	game.config.shuffle_maps = false
	game.authoritative = true
	game.register_service = false
	game.tick_rate = 30
	add_child(game)
	game.set_physics_process(false)
	await get_tree().physics_frame
	var id := str(game.map_doc.get("id", ""))
	game.free()
	if host != null:
		GSRegistry.unregister_instance(ZzSoloHost.SERVICE, host)
	return id


## A solo link that names a map opens on it (`?map=`, `--solo-map`), from the pack the shell mounted.
func _test_start_map() -> void:
	_entered += 1
	_write_fixtures()
	var plain := await _first_map(null)
	_check(plain != "" and plain != MAP, "start map: with no solo host the first map is the game's own (%s)" % plain)
	_check(ZzSoloHost.start_map() == &"", "start map: and none is asked for")
	var asked := FakeSolo.new()
	_check(await _first_map(asked) == plain, "start map: a host that asks for none changes nothing")
	asked.start_map = &"zz_not_a_map"
	_check(await _first_map(asked) == plain, "start map: one nobody has falls back to the game's own")
	asked.dirs = PackedStringArray([DIR])
	asked.start_map = MAP
	var first := await _first_map(asked)
	_check(first == MAP, "start map: one from the mounted pack is the first map laid out (%s)" % first)
	_completed += 1


## A map from a mounted pack names its drawn world with no server to do it: the real solo client's game, and the module of
## solo's own server process (whose server names no pack). Without the key [method ZzMap.load_world] draws only the boxes.
func _test_world_key() -> void:
	_entered += 1
	var doc := ZzCatalogue.practice().duplicate(true)
	doc["id"] = MAP
	doc["world"] = "zz_fixture_world"
	var want := "me/zz_fixture_world@1.2.3"
	var was := ZzSimHost.forced
	ZzSimHost.forced = 0
	var client := ZzClient.new()
	client.force_offline = true
	client.standalone_content = false
	client.offline_bots = 0
	add_child(client)
	await get_tree().process_frame
	var game: ZzGame = client.game
	_check(game != null and game.authoritative, "world key: the solo client runs its own game")
	for mounts: String in ["res://gs_cloud/", GSGameContent.LEGACY_MOUNT_ROOT]:
		game.catalogue.roots[StringName(MAP)] = mounts + "me/zz-maps/1.2.3/maps"
		var built := game.build_map(doc)
		_check(built.ok and str(game.map.doc.get("world_key", "")) == want,
			"world key: solo builds a map from %s with its world's key (%s)" % [mounts, game.map.doc.get("world_key", "")])
	var module := ZzModule.new()
	module.server = GSServer.new()
	module.game = game
	_check(module._world_key(doc) == want, "world key: solo's server process names it too (%s)" % module._world_key(doc))
	module.server.free()
	module.server = null
	module.game = null
	if (module as Object) is Node:
		(module as Object).call(&"free")
	game.catalogue.roots[StringName(MAP)] = "res://maps"
	_check(game.catalogue.world_key(doc) == "", "world key: a map from no pack has none")
	client.free()
	ZzSimHost.forced = was
	_completed += 1
