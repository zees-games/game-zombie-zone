extends RefCounted

## The game module's workbench: the editable sets (settings, personas, waves, boxes, ambience) and the wiring that
## applies a change at once.

const ZzGame := preload("zz_game.gd")
const ZzSpawnEdit := preload("zz_spawn_edit.gd")
const ZzBots := preload("zz_bots.gd")
const ZzNetBridge := preload("net/zz_net_bridge.gd")
const ZzSimHost := preload("zz_sim_host.gd")

## No GSServer console offline: the bot rows and a restart run on the match itself.
static func setup_solo(wb: GSGameWorkbench, game: ZzGame) -> void:
	GSGameAdminActions.solo_wiring(wb, game, ZzNetBridge.FIRST_BOT_SESSION, func(i: int) -> String: return GSBotNames.pick([], i, ZzBots.BOT_NAMES))


## {maps, current} as the workbench's Match page takes them: what `map <id>` accepts.
static func describe_maps(world: ZzGame) -> Dictionary[String, Variant]:
	var ids: Array[String] = []
	if world.catalogue != null:
		for id in world.catalogue.playable(world.config.map_ids):
			ids.append(String(id))
	return {"maps": ids, "current": str(world.map_doc.get("id", ""))}


# hot-script: runs once at module start
# hot-script: menu the navigation editor and its setup, run on a key or a request
static func start(module: Variant, world: ZzGame) -> void:
	preload("zz_nav_admin.gd").add_commands(module)
	var rt := world.ensure_runtime()
	var admin_permit := Callable()
	if module.server != null and module.server.admins != null:
		admin_permit = module.server.admins.uid_has_permission
	rt.permit = func(actor: Variant, flag: String) -> bool:
		if typeof(actor) == TYPE_STRING_NAME and actor == ZzGame.LOCAL_ACTOR:
			return true
		return admin_permit.is_valid() and actor is String and bool(admin_permit.call(actor, flag))
	rt.actor_name = func(actor: Variant) -> String: return str(actor)
	var workbench := GSGameWorkbench.new()
	module.workbench = workbench
	workbench.name = "Workbench"
	if ZzSimHost.is_server_child():
		ZzSimHost.configure_child_workbench(workbench)
	workbench.dedicated = DisplayServer.get_name() == "headless"
	workbench.listen_host_fn = func() -> bool: return DisplayServer.get_name() != "headless"  # hot-script: menu editor or admin tool, driven by input. Per-tick work here: WRITE IT IN RUST.
	workbench.restart_round_fn = func(_args: Variant) -> GSResult:  # hot-script: menu editor or admin tool, driven by input. Per-tick work here: WRITE IT IN RUST.
		world.start()
		return GSResult.success("round restarted")
	workbench.permit_fn = func(actor: Variant, flag: String) -> bool:  # hot-script: menu editor or admin tool, driven by input. Per-tick work here: WRITE IT IN RUST.
		return admin_permit.is_valid() and actor is String and bool(admin_permit.call(actor, flag))
	if world.config_binder != null:
		for set: GSProfileSet in world.config_binder.profile_sets():
			workbench.add_set(set, "Game settings: %s" % set.rel_path.trim_prefix("config_"))
	if world.flashlight_binder != null:
		for set: GSProfileSet in world.flashlight_binder.profile_sets():
			workbench.add_set(set, "Flashlight")
	workbench.add_set(world.bot_persona_set(), "Bot personas (add, edit, delete)")
	workbench.add_set(GSWaveSet.make_set("game-zombie-zone"), "Wave sets (sizes, pools, bosses, difficulty)")
	workbench.add_set(world.box_profile_set(), "Boxes (odds, effects, colours, sounds)")
	var ambient_set := GSGameWorkbench.cvar_set(module.console, world.ambient_rules.cvar_types(), module.AMBIENT_KIND)
	if ambient_set != null:
		workbench.add_set(ambient_set, "Ambience (zz_ambient*)")
	ZzSpawnEdit.wire(world, workbench, module, false)
	# The Match page's maps: this game's `map` command has no completer to read them from. `set`: an older gs-game has no hook.
	workbench.set(&"maps_fn", describe_maps.bind(world))  # perf-lint: allow dynamic_call module load, once
	var started := workbench.start(rt)
	if not started.ok:
		module.log_warn("the workbench", {"why": started.error.message})
		return
	# Flagged admins edit from a client unless the owner sets sv_workbench_remote 0.
	if module.net != null:
		var served := workbench.serve_remote(module.net)
		if served != null:
			served.nav_fn = preload("zz_nav_admin.gd").remote.bind(module)  # perf-lint: allow all runs once at module start
	if world.config_binder != null:
		world.config_binder.attach(rt)
	if world.flashlight_binder != null:
		world.flashlight_binder.attach(rt)
	rt.profile_changed.connect(func(kind: String, _id: String, _rev: int) -> void:
		if kind == GSBotPersona.KIND:
			world.reload_personas()
		elif kind == GSBoxProfiles.KIND:
			world.reload_boxes())
	if ambient_set != null:
		var _applied := GSGameWorkbench.bind_cvar_set(ambient_set, rt, module.console)
