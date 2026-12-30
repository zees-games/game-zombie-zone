extends "zz_bots_base.gd"

## What a stand-in sees: the threat it picks among the zombies in sight, and the points it aims at.

## What a bots script and a game script may define again to change what a stand-in sees; the look then asks them.
const LOOK_HOOKS: PackedStringArray = ["_sees_from", "_sees_zombie", "_aim_point", "_head_point"]

## The team's look at the crowd (gs-sim's `GSSimZzSight`).
var _sight: RefCounted = preload("zz_native.gd").create(&"GSSimZzSight")
## Who stands in a stand-in's line of fire (gs-sim's `GSSimZzLine`).
var _line: RefCounted = preload("zz_native.gd").create(&"GSSimZzLine")
## Tells the look to cast its own rays.
var _no_hook := Callable()

## The most dangerous zombie this bot can see: a special within reach first, then the nearest. A drive looks for the whole
## team at once ([method _look]); a stand-in with no look behind it yet looks here.
# native-twin: GSSimZzBots.threat
func _threat(player: ZzPlayer) -> GSNpcInstance:
	return _bots.threat(self, _stock_ray(), player, _memory(player)) as GSNpcInstance

# native-twin: GSSimZzSight.look
## Each of [param team] looks at the crowd, into its memory's `threat`, `threat_until` and `calm_until`.
func _look(team: Array) -> void:  # perf-lint: allow untyped_array handed to gs-sim, which takes any row
	var horde: Object = game.horde

	if horde == null or not horde.threat_is_native():
		return

	var ray := _stock_ray()
	_sight.look(horde, team, _state, game.current_tick(), game.config.bot_sight, game.config.bot_calm_radius, ray,
			_no_hook if ray != null else _sees_zombie)

# hot-script: hook one question a drive
## The bound ray for [method _look]; null where part of the look is a mod's or a setting's (a bots or game script with
## its own sight, other senses, script sight): then [method _sees_zombie] is asked.
func _stock_ray() -> Object:
	var senses: Object = game.horde.senses if game.horde != null else null

	if (senses != null and senses.get_script() != GSNpcSenses) \
			or GSNativeHooks.overridden(self, preload("zz_bots.gd"), LOOK_HOOKS, "stand-in sight"):
		return null

	return game.wall_ray()

# hot-script: hook asked only where a script changed what a stand-in sees
## Whether [param player] sees [param npc]: its chest, or its head.
func _sees_zombie(player: ZzPlayer, npc: GSNpcInstance) -> bool:
	var eye := player.eye_position()
	return _sees_from(player.flashed, eye, _aim_point(npc)) or _sees_from(player.flashed, eye, _head_point(npc))

func _aim_point(npc: GSNpcInstance) -> Vector3:
	var height := float(npc.def.meta.get("height", 1.7))
	return npc.position() + Vector3(0.0, height * 0.72, 0.0)

func _head_point(npc: GSNpcInstance) -> Vector3:
	var height := float(npc.def.meta.get("height", 1.7))
	return npc.position() + Vector3(0.0, height * 0.9, 0.0)

## Whether [param player] sees the place [param at].
# native-twin: GSSimZzBots.sees
func _sees(player: ZzPlayer, at: Vector3) -> bool:
	return _bots.sees(self, _stock_ray(), player, at)

## Whether an eye at [param eye] sees [param at]: the rule itself, for a script to change.
func _sees_from(flashed: bool, eye: Vector3, at: Vector3) -> bool:
	# A flashed stand-in sees nothing; smoke stops sight the way it does for zombies.
	if flashed:
		return false

	var senses: Object = game.horde.senses if game.horde != null else null

	if senses != null and senses.sight_blocked(eye, at):
		return false

	return game.clear_between(eye, at)

## Whether another survivor stands in the line from [param player]'s eye to [param at]: by hitbox, or by angle past
## the target; a friend holding the eye is skipped. Nobody is in the way at `mp_teammate_passthrough` 2.
# native-twin: GSSimZzBots.friend_in_way
func _friend_in_the_way(player: ZzPlayer, at: Vector3) -> bool:
	return _bots.friend_in_way(self, _stock_ray(), player, at)
