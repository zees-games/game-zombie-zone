extends GSGameCheckSuite

const ZzClient := preload("../game/zz_client.gd")
const ZzConfig := preload("../game/zz_config.gd")
const ZzGame := preload("../game/zz_game.gd")
const ZzSimHost := preload("../game/zz_sim_host.gd")
const ZzSimServer := preload("../game/zz_sim_server.gd")

## Hosted solo through the real server child process: the player who started it edits the workbench and the map, a restart
## still has the edits, the export file brings them to a dedicated server, and a peer without the child's secret may edit nothing.

const SECTIONS := 4
const CHECKS := 28
const MAP := "zz_practice"
const ROOT := "user://zz_solo_edit_test"
const SAVED := "user://cfg/server/game/zombie-zone/%s/" + MAP + "." + GSProfileSet.EXTENSION
const SETTING := "fall_rescue"
## The server's boot (map load included) and the join; the host's own limits are the same order.
const JOIN_LIMIT_SEC := 180.0

var _entered := 0
var _finished := 0
## What this machine had saved before the run, put back at the end: path -> bytes.
var _kept: Dictionary[String, PackedByteArray] = {}
var _paths := PackedStringArray()
var _placed := ""
var _zip := ""
## The set that holds [constant SETTING], found on the first solo.
var _setting_kind := ""
var _setting_id := ""


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("game-zombie-zone: editing in hosted solo")
	if not GSGameMapEditMode.available() or not ResourceLoader.exists(ZzSimHost.HOST_PROOF):
		print("gs-workbench is not linked or gs-game has no host proof: skipped")
		get_tree().quit(0)
		return
	_paths.append(SAVED % GSSpawnOverrides.KIND)
	_keep_saved()
	ZzSimHost.forced = 1
	ZzSimHost.extra_args = PackedStringArray(["--zz-map-ids=" + MAP, "--zz-director-enabled=false"])
	await _solo_edits()
	await _solo_restarted()
	await _other_peer()
	await _dedicated_import()
	ZzSimHost.forced = -1
	ZzSimHost.extra_args = PackedStringArray()
	ZzSimHost.proof_override = ""
	_restore_saved()
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(condition.call()):
			return true
		await get_tree().process_frame
	return bool(condition.call())


## A solo client over its own server process, its workbench and map editor built. Null (checked) when it did not come up.
func _start_solo(what: String) -> ZzClient:
	var client := ZzClient.new()
	client.name = "Client"
	client.force_offline = true
	client.standalone_content = false
	client.offline_bots = 0
	add_child(client)
	var built := await _until(func() -> bool:
		return client.player != null and client.workbench != null and client.game != null \
				and client.game.spawn_model != null and client.game.spawn_model.mode != null, JOIN_LIMIT_SEC)
	var host: ZzSimHost = client._sim_host
	_check(built and host != null and host.up, what, "player=%s workbench=%s up=%s" % [client.player != null, client.workbench != null, host != null and host.up])
	if built and host != null:
		return client
	remove_child(client)
	client.free()
	return null


## Ends [param client] and waits until its server process is gone.
func _stop_solo(client: ZzClient) -> void:
	var pid: int = client._sim_host._pid
	remove_child(client)
	client.free()
	_check(await _until(func() -> bool: return not OS.is_process_running(pid), 20.0), "the server process ends with the client")
	# The old link leaves the registry at the end of a frame; a client added before that would take it for the shell's.
	await get_tree().process_frame
	await get_tree().process_frame


## Sends [param req] to the server process and waits for its answer; {} when none came.
func _ask(remote: GSGameWorkbenchRemoteClient, req: Dictionary) -> Dictionary:
	var got: Dictionary = {}
	var take := func(seq: int, reply: Dictionary) -> void: got[seq] = reply
	var _c := remote.replied.connect(take)
	var seq := remote.request(req)
	var _answered := await _until(func() -> bool: return got.has(seq), 10.0)
	remote.replied.disconnect(take)
	return got.get(seq, {})


func _get_in_child(remote: GSGameWorkbenchRemoteClient, kind: String, id: String) -> String:
	return JSON.stringify(await _ask(remote, {"op": "get", "kind": kind, "id": id}))


## Turns [constant SETTING] off in the server process and saves it, finding which game-settings set holds it.
func _edit_setting(client: ZzClient) -> bool:
	for set: GSProfileSet in client.game.config_binder.profile_sets():
		var id := String(client.game.config_binder.profile_id)
		var done: Dictionary = await _ask(client.workbench_remote, {"op": "set", "kind": set.rel_path, "id": id, "key": SETTING, "value": false})
		if not bool(done.get("ok", false)):
			continue
		_setting_kind = set.rel_path
		_setting_id = id
		done = await _ask(client.workbench_remote, {"op": "save", "kind": set.rel_path, "id": id})
		return bool(done.get("ok", false))
	return false


func _setting_is_off(text: String) -> bool:
	return text.contains("\"%s\":false" % SETTING)


func _solo_edits() -> void:
	_entered += 1
	print("solo: the player who started the server edits it")
	var client := await _start_solo("the client joined its own server process")
	if client == null:
		return
	var remote := client.workbench_remote
	var mode: GSGameMapEditMode = client.game.spawn_model.mode
	_check(await _until(func() -> bool: return remote.owner, 20.0), "the server took the proof")
	_check(mode.may_edit(), "the map editor may edit", mode.refuse_reason())
	client.workbench.toggle()
	_check(client.workbench.is_open(), "the workbench opens")
	client.workbench.toggle()
	_check(not client.workbench.is_open(), "and closes")
	var first: Vector3 = client.game.spawn_model.sites(MAP)[0].position
	var cam := Camera3D.new()
	client.add_child(cam)
	cam.global_position = first + Vector3(1.5, 2.0, 0.0)
	mode.camera_fn = func() -> Camera3D: return cam
	var opened := mode.toggle().ok and mode.is_active() and mode.editor != null
	_check(opened, "F9 opens the map editor")
	if opened:
		_placed = str(mode.editor.call("click", cam.global_position, Vector3.DOWN))
		var _closed := mode.toggle()
	_check(_placed != "", "a click places a spawn")
	var in_child := await _get_in_child(remote, GSSpawnOverrides.KIND, MAP)
	_check(_placed != "" and in_child.contains(_placed), "the server process has it", in_child.left(200))
	_check(_placed != "" and FileAccess.get_file_as_string(SAVED % GSSpawnOverrides.KIND).contains(_placed), "and it is saved")
	_check(await _edit_setting(client), "a game setting is edited and saved", _setting_kind)
	await _stop_solo(client)
	_finished += 1


func _solo_restarted() -> void:
	_entered += 1
	print("solo restarted: the edits are still there, and export to one file")
	var client := await _start_solo("a second start joins a new server process")
	if client == null:
		return
	var remote := client.workbench_remote
	var _owned := await _until(func() -> bool: return remote.owner, 20.0)
	var in_child := await _get_in_child(remote, GSSpawnOverrides.KIND, MAP)
	_check(_placed != "" and in_child.contains(_placed), "the new server process read the spawn from its files", in_child.left(200))
	var setting := await _get_in_child(remote, _setting_kind, _setting_id)
	_check(_setting_is_off(setting), "and the setting", setting.left(200))
	var out: Variant = client.workbench.console_command(PackedStringArray(["export"]))
	if out is PackedStringArray:
		for line: String in out:
			if line.begins_with("zip: "):
				_zip = line.trim_prefix("zip: ")
	_check(FileAccess.file_exists(_zip), "`workbench export` writes one zip", str(out))
	await _stop_solo(client)
	_finished += 1


func _other_peer() -> void:
	_entered += 1
	print("a peer without the secret may edit nothing")
	ZzSimHost.proof_override = "00".repeat(24)
	var client := await _start_solo("it joins like any player")
	ZzSimHost.proof_override = ""
	if client == null:
		return
	var remote := client.workbench_remote
	var mode: GSGameMapEditMode = client.game.spawn_model.mode
	var file := SAVED % GSSpawnOverrides.KIND
	var was := FileAccess.get_file_as_string(file)
	var answer := await _ask(remote, {"op": "set", "kind": GSSpawnOverrides.KIND, "id": MAP, "key": "mode", "value": "replace"})
	_check(not answer.is_empty() and not bool(answer.get("ok", true)), "a forged edit is refused by the server", JSON.stringify(answer).left(200))
	answer = await _ask(remote, {"op": "save", "kind": GSSpawnOverrides.KIND, "id": MAP})
	_check(not answer.is_empty() and not bool(answer.get("ok", true)), "and a forged save", JSON.stringify(answer).left(200))
	# Both answers came after the access answer (one ordered channel), so "not yet told" cannot pass for "refused".
	_check(not remote.allowed and not remote.owner, "it holds no workbench flag")
	_check(not mode.may_edit() and not mode.toggle().ok, "F9 opens nothing for it")
	_check(was != "" and FileAccess.get_file_as_string(file) == was, "the saved file is unchanged")
	await _stop_solo(client)
	_finished += 1


func _dedicated_import() -> void:
	_entered += 1
	print("a dedicated server imports the file")
	# The export file is all that travels.
	_drop_saved()
	var server := GSServer.new()
	server.name = "Server"
	server.config = ZzSimServer.server_config(ZzSimHost.free_port(), 60, ROOT)
	server.config_file = ""
	server.auto_boot = false
	add_child(server)
	var booted: GSResult = await server.boot()
	var config := ZzConfig.new()
	config.map_ids = PackedStringArray([MAP])
	config.director_enabled = false
	var world := ZzGame.new()
	world.name = "World"
	world.config = config
	world.config_binder = ZzConfig.make_binder(config, ROOT + "/zombiezone.json")
	add_child(world)
	var loaded: GSResult = await server.modules.load_module("res://game/zz_module.gd")
	var module := server.modules.get_module("zombiezone")
	var bench: GSGameWorkbench = module.get(&"workbench") if module != null else null
	_check(booted.ok and loaded.ok and bench != null and bench.api != null, "a dedicated server with its workbench")
	if bench != null and bench.api != null:
		_check(str(bench.remote_server.owner_proof) == "", "it accepts no host proof")
		_check(not JSON.stringify(world.spawn_model.shown()).contains(_placed), "it does not have the spawn yet")
		var said: Variant = bench.console_command(PackedStringArray(["import", _zip]))
		await get_tree().process_frame
		_check(_placed != "" and JSON.stringify(world.spawn_model.shown()).contains(_placed), "`workbench import` puts it on the map", str(said))
		_check(FileAccess.get_file_as_string(SAVED % GSSpawnOverrides.KIND).contains(_placed), "and saves it for the next start")
	await server.shutdown()
	# The server first: its module unloads from a world that must still be there.
	server.queue_free()
	await get_tree().process_frame
	world.queue_free()
	_finished += 1


func _keep_saved() -> void:
	for path: String in _paths:
		if FileAccess.file_exists(path):
			_kept[path] = FileAccess.get_file_as_bytes(path)
	_drop_saved()


func _drop_saved() -> void:
	for path: String in _paths:
		if FileAccess.file_exists(path):
			var _gone := DirAccess.remove_absolute(path)


func _restore_saved() -> void:
	_drop_saved()
	for path: String in _kept:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			var _stored := f.store_buffer(_kept[path])
