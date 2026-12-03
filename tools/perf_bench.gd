extends GSGamePerfBench

## Solo-client benchmark (gs-game's GSGamePerfBench: see it for the flags and the report). Runs the offline client on the
## pinned map with `--bots N` stand-ins; windowed on a GPU box through tools/perf_bench.sh, not headless.

const ZzNavNotes := preload("res://game/zz_nav_notes.gd")


func _configure() -> void:
	client_scene = "res://game/zz.tscn"
	# A small survival map, pinned so profiles compare; `--map ID` overrides.
	map = "zs_verystill"
	bots = 3
	warmup = 10.0


## The client boots into the catalogue's first map: change to the pinned one the way the map menu does, then wait for its world.
## `--weapon-idle 0|1` then sets [member ZzConfig.native_weapon_idle] (the idle weapon ticks' gs-sim batch) for an A/B.
func _select(game: Object) -> void:
	if map != "" and String(game.get("map").call("id")) != map:
		var changed: GSResult = await game.call("change_map_now", StringName(map))
		say("map %s: %s" % [map, "ok" if changed.ok else changed.error.message])
		await wait_gate(120.0)
	await _wait_nav(game, 120.0)
	if args.has("weapon-idle"):
		game.get("config").set("native_weapon_idle", int(args["weapon-idle"]) != 0)
		say("native_weapon_idle %s" % game.get("config").get("native_weapon_idle"))
	if args.has("set"):
		_set_config(game.get("config"), String(args["set"]))


## Waits for the horde's navigation notes and their plan (and the bot nav bake before them, which the gate covered), so the
## record measures play, not the one-off build; says the worst frame of the wait.
func _wait_nav(game: Object, limit: float) -> void:
	var horde: Object = game.get("horde")
	if horde == null:
		return
	var notes: Object = horde.get("notes")
	var t0 := Time.get_ticks_msec()
	var worst := 0.0
	var last := Time.get_ticks_usec()
	while (int(notes.get("state")) < ZzNavNotes.State.READY or bool(horde.call("plan_pending"))) \
			and Time.get_ticks_msec() - t0 < int(limit * 1000.0):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
	say("nav ready after %.1f s (state %d), worst frame meanwhile %.1f ms" % [(Time.get_ticks_msec() - t0) / 1000.0,
		int(notes.get("state")), worst])


## `--set name=value[,name=value..]` sets ZzConfig fields for an A/B, each converted to the field's own type.
func _set_config(config: Object, pairs: String) -> void:
	for pair: String in pairs.split(",", false):
		var at := pair.find("=")
		var key := pair.substr(0, at).strip_edges()
		if at < 0 or not key in config:
			say("--set %s: no such config field" % pair)
			continue
		var old: Variant = config.get(key)
		config.set(key, type_convert(str_to_var(pair.substr(at + 1)), typeof(old)))
		say("config %s = %s" % [key, config.get(key)])


## Motor A/B switches (all default to the game's own settings): `--native 1` GSFpsMotor.native_tick, `--native-full 1`
## GSFpsMotor.native_full, `--motor-us 1` the controller's and motor's phase timers (they cost a little), totals in the sidecar.
func _record_begin() -> void:
	if args.has("native"):
		GSFpsMotor.native_tick = int(args["native"]) != 0
	if args.has("native-full"):
		GSFpsMotor.native_full = int(args["native-full"]) != 0
	if int(args.get("motor-us", 0)) != 0:
		GSFpsMotor.profile = true
		GSFpsController.phase_us.fill(0)
		GSFpsMotor.phase_us.fill(0)


func _record_end() -> void:
	GSFpsMotor.profile = false


func _sidecar_extra(game: Object) -> Dictionary:
	var phases := {}
	if int(args.get("motor-us", 0)) != 0:
		var ctl := ["pre", "consume", "motor", "publish", "report", "signals_stats", "post"]
		for i in ctl.size():
			phases["ctl." + ctl[i]] = GSFpsController.phase_us[i] / 1000.0
		for i in GSFpsMotor.PHASES.size():
			if GSFpsMotor.PHASES[i] != "":
				phases["motor." + GSFpsMotor.PHASES[i]] = GSFpsMotor.phase_us[i] / 1000.0
	return {"phases_total_ms": phases, "survivors": (game.call("survivors") as Array).size(),
		"native_tick": GSFpsMotor.native_tick, "native_full": GSFpsMotor.native_full}
