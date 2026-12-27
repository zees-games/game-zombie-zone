extends "zz_bots_base.gd"

## What a stand-in sees: the threat it picks among the zombies in sight, the points it aims at, and the crowd round it.


## What a bots script and a game script may define again to change what a stand-in sees; the look then asks them.
const LOOK_HOOKS: PackedStringArray = ["_sees_from", "_sees_zombie", "_aim_point", "_head_point"]

## The team's look at the crowd (gs-sim's `GSSimZzSight`).
var _sight: RefCounted = preload("zz_native.gd").create(&"GSSimZzSight")
## Who stands in a stand-in's line of fire (gs-sim's `GSSimZzLine`).
var _line: RefCounted = preload("zz_native.gd").create(&"GSSimZzLine")
## Whether this drive's deciding stand-ins have looked already.
var _looked := false
## Tells the look to cast its own rays.
var _no_hook := Callable()
## The one asked about outside a drive, for [method _look].
var _lone: Array[Variant] = [null]

## The most dangerous zombie this bot can see: a special within reach first, then the nearest. A drive looks for the whole
## team at once ([method _look]); a stand-in it had no memory of yet, or a question outside a drive, looks here.
func _threat(player) -> GSNpcInstance:
	var memory := _memory(player)

	if not _looked or not memory.has("threat_until"):
		_lone[0] = player
		_look(_lone)

	return memory.get("threat")

# native-twin: GSSimZzSight.look
## Each of [param team] looks at the crowd, into its memory's `threat`, `threat_until` and `calm_until`.
func _look(team: Array[Variant]) -> void:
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
	var senses: Object = game.horde.senses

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

## Where to shoot [param npc] from [param player]'s eye: the chest, or the head when only the
## head shows (over a window's boards, a person aims there; aimed at the chest, every shot
## went into the planks and the crowd at the window was never thinned).
func _shot_point(player, npc: GSNpcInstance, eye: Vector3) -> Vector3:
	var chest := _aim_point(npc)
	if _sees_from(player.flashed, eye, chest):
		return chest
	var head := _head_point(npc)
	return head if _sees_from(player.flashed, eye, head) else chest

func _sees(player, at: Vector3) -> bool:
	return _sees_from(player.flashed, player.eye_position(), at)

## [method _sees] with the looker's eye (and whether it is flashed) already in hand: a look down a ranked list asks it once, not twice a ray.
func _sees_from(flashed: bool, eye: Vector3, at: Vector3) -> bool:
	# A flashed stand-in sees nothing; smoke stops sight the way it does for zombies.
	if flashed:
		return false

	var senses: Object = game.horde.senses if game.horde != null else null

	if senses != null and senses.sight_blocked(eye, at):
		return false

	return game.clear_between(eye, at)

## How many living commons stand within [param reach] of [param player].
func _crowd_within(player, reach: float) -> int:
	return game.horde.commons_near(player.feet(), reach) if game.horde != null else 0

## Whether the held weapon's round goes on through a body it hits (a friend behind the target is then hit too).
func _round_passes_bodies(player) -> bool:
	var rules: Object = game.combat if game != null else null

	if rules == null or not rules.penetration_enabled or not rules.penetration_players:
		return false

	var held: GSWeaponDef = player.weapons.current_def() if player.weapons != null else null
	var arsenal: Object = player.weapons.arsenal if player.weapons != null else null

	if held == null or arsenal == null or not arsenal.has_method("round_for"):
		return false

	var ammo := arsenal.call("round_for", held.id) as GSWeaponAmmoType
	return ammo != null and ammo.penetration > 0.0

## Metres the held weapon's shot flies (0 when it has no ballistics).
func _held_range(player: ZzPlayer) -> float:
	var held: GSWeaponDef = player.weapons.current_def() if player.weapons != null else null
	var ballistics := held.tuning as GSWeaponBallistics if held != null else null
	return ballistics.max_range if ballistics != null else 0.0

## The level the server's combat manager judges shots under (its `mp_teammate_passthrough`).
func _pass_through_level() -> int:
	if game == null or game.combat == null or game.combat.rules == null:
		return GSDamageRules.PASS_THROUGH_AT_MUZZLE
	return game.combat.rules.pass_through_level()

# native-twin: GSSimZzLine.friend_in_way
## Whether another survivor stands in the line from [param player]'s eye to [param at]: by hitbox, or by angle past
## the target; a friend holding the eye is skipped. Nobody is in the way at `mp_teammate_passthrough` 2.
func _friend_in_the_way(player: ZzPlayer, at: Vector3) -> bool:
	var level := _pass_through_level()

	if level >= GSDamageRules.PASS_THROUGH_ALWAYS:
		return false

	var eye := player.eye_position()

	if _round_passes_bodies(player):
		at = eye + (at - eye).normalized() * (eye.distance_to(at) + game.config.bot_penetration_reach)

	var ray: Object = game.wall_ray()
	return _line.friend_in_way(player, _team(), eye, at, _held_range(player), level, game.config, ray,
			_no_hook if ray != null else game.clear_between)
