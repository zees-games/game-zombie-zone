extends GSGameSimServer

const ZzConfig := preload("zz_config.gd")
const ZzGame := preload("zz_game.gd")
const ZzSimHost := preload("zz_sim_host.gd")

## The authoritative game of a solo session in its own process ([code]zz_sim_host.gd[/code]): the same world,
## [GSServer] and [code]zz_module.gd[/code] a public server runs, as a loopback server the solo client spawns and joins.
## Flags after `--`: `--port N --bots N --ready PATH --config_file PATH --cvar name=value` plus `--zz-*` (docs/comment-notes.md).

## Solo's own cap on a weak machine ([constant ZzClient.WEAK_HARDWARE_BOTS]): the same stand-ins either way.
const WEAK_HARDWARE_BOTS := 7
## A bench's server half: keeps its crowd round the player (only when `--bench_crowd=N` is given).
const BENCH_HELPER := "res://tools/bench_sim_crowd.gd"

var world: ZzGame = null


func _build(server: GSServer) -> GSGameModule:
	# The solo client's config layers (its file, the environment, the forwarded `--zz-*`): both ends read the same numbers.
	var game_config := ZzConfig.new()
	var config_file := ZzSimHost.arg("--config_file")
	var loaded := ZzConfig.boot(game_config, config_file if config_file != "" else "user://cfg/zombiezone.json")
	if not loaded.ok:
		_die("config: %s" % loaded.error.message)
		return null
	# Solo seats at most this many stand-ins on a weak machine; the module's bot_max is the same cap.
	var bots := int(ZzSimHost.arg("--bots"))
	if bots > WEAK_HARDWARE_BOTS and OS.get_processor_count() <= 4 and (game_config.bot_max <= 0 or game_config.bot_max > WEAK_HARDWARE_BOTS):
		game_config.bot_max = WEAK_HARDWARE_BOTS
	world = ZzGame.new()
	world.name = "World"
	world.config = game_config
	world.config_binder = loaded.value
	world.tick_rate = Engine.physics_ticks_per_second
	world.nav_async = true
	add_child(world)

	var module_loaded: GSResult = await server.modules.load_module("res://game/zz_module.gd")
	if not module_loaded.ok:
		_die("module: %s" % module_loaded.error.message)
		return null
	return server.modules.get_module("zombiezone") as GSGameModule


func _setup(server: GSServer) -> bool:
	# Solo's stand-ins: offline_bots, or the map's team less the player, whichever is more; none for 0. Fill mode with
	# one seat for the player is that rule on the server (the module raises it to the map's team itself).
	var bots := int(ZzSimHost.arg("--bots"))
	if not _set_cvar(server, "bot_quota_mode", "fill") or not _set_cvar(server, "bot_quota", str(bots + 1)) \
			or not _set_cvar(server, "bot_quota_empty", "0") or not _set_cvar(server, "zz_bots", "1" if bots > 0 else "0"):
		return false
	var difficulty := ZzSimHost.arg("--bot_difficulty")
	if difficulty != "":
		GSLog.result(CHANNEL, "bot difficulty from the command line", GSBotSettings.of(world).set_difficulty(difficulty))
	_bench(server)
	return true


# hot-script: boot log only, runs once
func _ready_note() -> String:
	var id: String = String(world.map.doc.get("id", "?")) if world.map != null else "?"  # perf-lint: allow dynamic_call (boot log, runs once)
	return "map=%s bots=%d" % [id, int(ZzSimHost.arg("--bots"))]  # perf-lint: allow string_build (boot log, runs once)


## `--bench_crowd=N`: tools/bench.gd's crowd, kept here where the horde is (the bench client only draws it).
func _bench(server: GSServer) -> void:
	if ZzSimHost.arg("--bench_crowd") == "":
		return
	if not ResourceLoader.exists(BENCH_HELPER):  # pack-path: ok (tools/ is not shipped; a bench runs from a checkout)
		GSLog.warn(CHANNEL, "sim server: --bench_crowd needs %s, which is not in this build" % BENCH_HELPER)
		return
	var helper: Node = (load(BENCH_HELPER) as GDScript).new()  # pack-path: ok (as above)
	helper.name = "BenchCrowd"
	helper.set(&"game", world)
	helper.set(&"server", server)
	add_child(helper)
