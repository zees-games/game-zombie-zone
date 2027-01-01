extends RefCounted

## Zombie Zone's navigation commands and editor: gs-npc's [GSNpcNavTools] on the horde. The server's console and the
## in-game editor run the same verbs; `nav_show` and `nav_edit` are the client's, to draw and edit what the server holds.

const ZzNpcs := preload("zz_npcs.gd")
const ZzNetBridge := preload("net/zz_net_bridge.gd")
const ZzNavGraph := preload("zz_nav_graph.gd")
const ZzGame := preload("zz_game.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzHorde := preload("zz_horde.gd")

var tools := GSNpcNavTools.new()

var _horde: WeakRef
var _oneway := PackedInt32Array()
var _oneway_of := ""


# hot-script: console command or editor request, on demand
func _init(horde: ZzHorde) -> void:
	_horde = weakref(horde)
	# Methods, not lambdas: a lambda holds this object, which holds the tools, and neither is ever freed.
	tools.base_fn = _base
	tools.map_fn = _map
	tools.reload_fn = _reload
	tools.delete_cache_fn = delete_cache
	tools.cache_fn = cache
	tools.oneway_fn = _one_way
	tools.path_fn = _path


# hot-script: menu a nav_* console command or editor request, run when an admin asks
func _base() -> GSNpcNavData:
	return _h().nav_base


# hot-script: menu a nav_* console command or editor request, run when an admin asks
func _map() -> StringName:
	return StringName(map_id())  # perf-lint: allow alloc an admin command, on demand


## The id the map's cache and edit files are named after.
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func map_id() -> String:
	return str(_h()._doc.get("id", "map"))  # perf-lint: allow all on demand, not per tick


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func _h() -> ZzHorde:
	return _horde.get_ref() as ZzHorde


## The cached graph is keyed by the map's digest, so an unforced load builds only when the map changed.
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func _reload(force: bool) -> GSResult:
	if force:
		var _gone := delete_cache()

	return _h().rebuild_navigation()


## Deletes every cached graph of this map (one per set of open gates); how many went.
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func delete_cache() -> int:
	var dir := DirAccess.open(ZzNpcs.NAV_CACHE_DIR)

	if dir == null:
		return 0

	var prefix := map_id().validate_filename() + "-"  # perf-lint: allow all on demand, not per tick
	var gone := 0

	for file in dir.get_files():
		if file.begins_with(prefix) and file.ends_with(".nav") and dir.remove(file) == OK:
			gone += 1

	return gone


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func cache() -> Dictionary:  # perf-lint: allow all on demand, not per tick
	var h := _h()
	var path := h.nav_cache_path
	var file := FileAccess.open(path, FileAccess.READ) if path != "" and FileAccess.file_exists(path) else null
	return {"path": path, "bytes": file.get_length() if file != null else 0, "from_cache": h.nav_from_cache,  # perf-lint: allow all on demand, not per tick
		"building": h.nav_building(), "progress": h.nav_progress()}


## Worked out once per graph: the editor asks every second.
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func _one_way() -> PackedInt32Array:
	var graph := _h().spawner.nav as ZzNavGraph

	if graph == null:
		return PackedInt32Array()

	var key := "%d:%d" % [graph.get_instance_id(), graph._link_epoch]  # perf-lint: allow all on demand, not per tick

	if key != _oneway_of:
		_oneway_of = key
		_oneway = _pairs(graph)

	return _oneway


## The drops, climbs and teleports as from, to index pairs: what the editor draws and `nav_check` walks one way.
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func _pairs(graph: ZzNavGraph) -> PackedInt32Array:
	var out := PackedInt32Array()

	for table: Dictionary in [graph._down, graph._up, graph._tele]:
		for from: int in table:
			for to: int in table[from]:
				var _a := out.append(from)
				var _b := out.append(to)

	return out


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
func _path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var graph := _h().spawner.nav
	return graph.find_path(from, to) if graph != null else PackedVector3Array()


## `nav_<verb>` on the console of a server (or the solo server's process).
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func add_commands(module: Variant) -> void:
	for verb: String in GSNpcNavTools.COMMANDS:
		if verb != "window":
			module.add_command("nav_" + verb, _console.bind(module, verb), str(GSNpcNavTools.COMMANDS[verb]), GSAdminFlags.CHANGEMAP)  # perf-lint: allow all on demand, not per tick


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func _console(ctx: GSCmdContext, module: Variant, verb: String) -> void:
	var args := PackedStringArray()

	for i in ctx.argc():
		var _added := args.append(ctx.arg(i))

	var userid := int(ctx.session.userid) if ctx.session != null else -1
	var got := run(module.game as ZzGame, userid, verb, args)
	ctx.reply_lines(got["lines"])


## The editor's requests, from a connected admin (gs-game checks the flag before this).
# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func remote(peer: int, verb: String, args: PackedStringArray, module: Variant) -> Dictionary:  # perf-lint: allow all on demand, not per tick
	var session: Variant = module.server.session_of(peer) if module.server != null else null
	return run(module.game as ZzGame, int(session.userid) if session != null else -1, verb, args)


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func run(world: ZzGame, userid: int, verb: String, args: PackedStringArray) -> Dictionary:  # perf-lint: allow all on demand, not per tick
	if world == null or world.horde == null:
		return {"ok": false, "lines": PackedStringArray(["No map is up."])}  # perf-lint: allow all on demand, not per tick

	var who: ZzPlayer = world.players.get(ZzNetBridge.player_key(userid))
	return world.horde.nav_admin.tools.run(verb, args, who.feet() if who != null else Vector3.INF)


## `nav_show` and `nav_edit` at a client's console, and the editor behind them. Connected, the editor asks the
## server through [param host]'s remote workbench; hosting the game here, it runs on this process's horde.
# hot-script: console command or editor request, on demand
static func bind_client(host: Node, source: GSConsoleLocal) -> void:
	for edit: bool in [false, true]:
		source.add_command(&"nav_edit" if edit else &"nav_show",
			"Edit the navigation graph in the world (again to stop)" if edit else "Draw the navigation graph round you (again to stop)",
			func(_args: Variant = null) -> String: return _toggle(host, edit))


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func _toggle(host: Node, edit: bool) -> String:
	var editor := host.get_node_or_null(^"NavEditor") as GSWorkbenchNavEditor  # perf-lint: allow all on demand, not per tick

	if editor == null:
		editor = _editor(host)

		if editor == null:
			return "The navigation editor needs a game and, on a server, its remote workbench."

		editor.visible = false

	# Asked for what is already on: off. Otherwise show, editing or not.
	var off := editor.visible and editor.editing == edit
	editor.visible = not off
	editor.editing = edit and not off
	editor.refresh()
	return "Navigation hidden." if off else ("Editing navigation. nav_edit again to stop." if edit else "Showing navigation.")


# hot-script: console command or editor request, on demand
# hot-script: menu a nav_* console command or editor request, run when an admin asks
static func _editor(host: Node) -> GSWorkbenchNavEditor:
	var game := host.get(&"game") as ZzGame  # perf-lint: allow all on demand, not per tick

	if game == null:
		return null

	var editor := GSWorkbenchNavEditor.new()
	editor.name = "NavEditor"
	editor.aim_centre = true

	if host.get(&"link") != null:  # perf-lint: allow all on demand, not per tick
		var remote_client: Object = host.get(&"workbench_remote")  # perf-lint: allow all on demand, not per tick

		if remote_client == null:
			editor.free()
			return null

		editor.send_fn = Callable(remote_client, &"request")  # perf-lint: allow all on demand, not per tick
		var _replied := remote_client.connect(&"replied", editor.handle_reply)
		var _refused := remote_client.connect(&"refused", editor.handle_refused)
	else:
		var seqs := [0]  # perf-lint: allow all on demand, not per tick
		editor.send_fn = func(req: Dictionary) -> int:  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
			seqs[0] += 1
			var got := run(game, -1, str(req["verb"]), PackedStringArray(req["args"]))  # perf-lint: allow all on demand, not per tick
			editor.handle_reply.call_deferred(seqs[0], {"ok": true, "value": got})  # perf-lint: allow all on demand, not per tick
			return seqs[0]

	host.add_child(editor)
	return editor
