extends GSGameCheckSuite

const ZzConfig := preload("../game/zz_config.gd")
const ZzGame := preload("../game/zz_game.gd")
const ZzMap := preload("../game/zz_map.gd")
const ZzPlayer := preload("../game/zz_player.gd")
const ZzNetBridge := preload("../game/net/zz_net_bridge.gd")
const ZzNetLink := preload("../game/net/zz_net_link.gd")
const ZZTestPorts := preload("test_ports.gd")
const _Probe := preload("dedicated_exit_probe.gd")

## The game as a deployed server runs it: a real [GSServer], booted from a config file, with the module loaded BY PATH
## the way an operator names it, so the netcode, services, cvars and stand-ins are a deployment's, not a test's copy.
## The only suite where [ZzModule] loads and a round is played by the stand-ins the module seats itself.

const SECTIONS := 15
const CHECKS := 125

const SERVER_DIR := "user://zz_dedicated"
const TICK_RATE := 60

## The practice street's end room.
const END_ROOM := Vector3(0.0, 0.05, 85.0)

var _sections_entered := 0
var _sections_finished := 0

## Picked per run so two suites never collide; the query port is the next one.
var _port := ZZTestPorts.free_port(2)
var server: GSServer = null
var game: ZzGame = null


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(condition.call()):
			return true
		await get_tree().physics_frame
	return bool(condition.call())


## The bot settings at the console: the preset, a single override and the old name.
func _check_bot_commands() -> void:
	# How the stand-ins aim and shoot is gs-bot's, the family's names: bot_difficulty sets the
	# bundle, a single setting overrides it, and the old zz_bot_reaction still means bot_reaction.
	var bots := GSBotSettings.of(game)
	_check(server.console.get_string("bot_difficulty", "") == "medium" and bots.difficulty() == "medium",
		"bot_difficulty is the module's and medium is the default")
	var _hard := _run_command("bot_difficulty hard")
	_check(bots.difficulty() == "hard" and is_equal_approx(server.console.get_float("bot_aim_error"), GSBotProfile.preset_value("hard", "aim_error")),
		"bot_difficulty hard writes every bot_* setting", server.console.get_string("bot_aim_error"))
	var _old := _run_command("zz_bot_reaction 0.4")
	_check(is_equal_approx(bots.profile.reaction, 0.4) and server.console.get_string("bot_reaction") == "0.4",
		"zz_bot_reaction still sets bot_reaction", server.console.get_string("bot_reaction"))
	var _reset := _run_command("bot_settings_reset")
	var _medium := _run_command("bot_difficulty medium")
	_check(is_equal_approx(bots.profile.reaction, GSBotProfile.preset_value("medium", "reaction")), "and bot_settings_reset puts the preset back")


func _module() -> GSModule:
	return server.modules.get_module("zombiezone") if server != null and server.modules != null else null


func _run_command(line: String) -> PackedStringArray:
	var captured: Array[String] = []
	var context := GSCmdContext.console("", PackedStringArray())
	context.reply_sink = func(text: String) -> void: captured.append(text)
	server.console.execute(line, context)
	return PackedStringArray(captured)


func _said(lines: PackedStringArray, text: String) -> bool:
	for line in lines:
		if line.findn(text) >= 0:
			return true

	return false


func _section(name: String) -> void:
	_sections_entered += 1
	print(name)


func _finished() -> void:
	_sections_finished += 1


func _check_round_points(world: ZzGame) -> void:
	_check(world != null and world.match_node.round_ended.get_connections().any(func(c: Dictionary) -> bool: return (c["callable"] as Callable).get_method() == &"_report_round_points"),
		"a round's end reports the players' app points")
	_check_round_points_paid(_module())


## A finished round pays each seated player and says how many people played; an abandoned one pays nobody.
func _check_round_points_paid(module: Object) -> void:
	_check(module != null and module.has_method(&"report_points"), "the module can report app points")
	if module == null or not module.has_method(&"report_points"):
		return
	var recorder := GDScript.new()
	recorder.source_code = "extends Node\nvar got: Array = []\nfunc report(key, event, count, meta):\n\tgot.append([key, event, count, meta])\n\treturn GSResult.success(null)\n"
	var _built := recorder.reload()
	var fake: Node = recorder.new()
	var seats: Dictionary = {}
	for userid: int in [9901, 9902]:
		var session := GSClientSession.new()
		session.userid = userid
		session.identity = GSAuthIdentity.new()
		(session.identity as GSAuthIdentity).claims = {"scoped_key": "k%d" % userid}
		seats[userid] = session
	var roster: GSGameRoster = module.get("roster")
	var kept := [module.get("points"), roster.joined, roster.session_fn]
	module.set("points", fake)
	roster.joined = {9901: true, 9902: true}
	roster.session_fn = func(userid: int) -> GSClientSession: return seats.get(userid)
	module.call(&"_report_round_points", 1, 0, GSMatchRules.Outcome.ABANDONED)
	var got: Array = fake.get("got")
	_check(got.is_empty(), "an abandoned round files no app points", str(got))
	module.call(&"_report_round_points", 1, 0, GSMatchRules.Outcome.TIME)
	_check(got == [["k9901", "round_played", 1, {"humans": 2}], ["k9902", "round_played", 1, {"humans": 2}]],
		"a finished round files one event per player, with how many people played", str(got))
	module.set("points", kept[0])
	roster.joined = kept[1]
	roster.session_fn = kept[2]
	fake.free()


## After a reload: one link under the server, and no ear left on a bridge that is gone.
func _check_one_live_link() -> void:
	var links := 0
	for child in server.get_children():
		if child.get_script() == ZzNetLink:
			links += 1
	_check(links == 1 and server.has_node(NodePath(String(ZzNetLink.NODE_NAME))),
		"exactly one link, under the name the client routes to", "%d" % links)

	var dead := 0
	for wire: Dictionary in game.player_armed.get_connections():
		var ear: Callable = wire["callable"]
		if not is_instance_valid(ear.get_object()) or ear.get_bound_arguments().any(func(held: Variant) -> bool:
				return typeof(held) == TYPE_OBJECT and not is_instance_valid(held)):
			dead += 1
	_check(dead == 0, "and nothing hears an arming for a bridge that is gone", "%d" % dead)
