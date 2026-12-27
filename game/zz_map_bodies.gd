extends RefCounted

## Every living body a map's hurt, push or teleport volume can touch: the feet of all of them, and the row of any one,
## so [code]zz_mechanics_lane.gd[/code] has rows built only for the bodies near a volume. A zombie counts as a client of the
## source game (it was one), so a volume made for "clients" reaches it and the map's own team filter picks who.

const ZzPlayer := preload("zz_player.gd")
const ZzGame := preload("zz_game.gd")
const ZzMechanics := preload("zz_mechanics.gd")
const Lane := preload("zz_mechanics_lane.gd")

## What a game script may define again: the lane then leaves that test to it.
const DOOR_HOOKS: PackedStringArray = ["_mechanics_occupied", "_mechanics_points"]
const BODY_HOOKS: PackedStringArray = ["_volume_bodies"]
const WATER_HOOKS: PackedStringArray = ["water_pace_at"]

var _game: ZzGame = null
var _players: Array[ZzPlayer] = []
var _npcs: Array[GSNpcInstance] = []


func _init(game: ZzGame) -> void:
	_game = game


## Whether a game script says itself how fast a zombie wades, so the horde has to ask it of every one.
# hot-script: asked once a horde
func own_water_pace() -> bool:
	return GSNativeHooks.overridden(_game, ZzGame, WATER_HOOKS, "zombie paces in water")


## The mechanics' native lane wired to [param occupants], [param points] and [param bodies], the game's own answers, unless a game
## script overrides them.
func lane(occupants: Callable, points: Callable, bodies: Callable) -> Lane:
	var out := Lane.new()
	out.enabled_fn = func() -> bool: return _game.config.native_mechanics
	if not GSNativeHooks.overridden(_game, ZzGame, DOOR_HOOKS, "map doors"):
		out.occupants_for = occupants
		out.points_for = points
		out.crowd_fn = zombie_in
	if not GSNativeHooks.overridden(_game, ZzGame, BODY_HOOKS, "map volume bodies"):
		out.bodies_for = bodies
		out.feet_fn = feet
		out.rows_fn = rows
	return out


## The running map's lane counters as one line, for a match's log.
func counters() -> String:
	var mechanics: ZzMechanics = _game.map.mechanics if _game.map != null else null
	return mechanics.lane.describe() if mechanics != null else "native mechanics: no map mechanics"


func zombie_in(zone: AABB) -> bool:
	return _game.horde != null and _game.horde.any_zombie_in(zone)


## Every body's feet, survivors first; [method rows] answers for the same bodies until the next call.
func feet() -> PackedVector3Array:
	var out := PackedVector3Array()
	_players.clear()
	_npcs.clear()
	for id: StringName in _game.players:
		var p: ZzPlayer = _game.players[id]
		if p.is_alive() and not p.watching:
			_players.append(p)
			var _added := out.append(p.feet())
	if _game.horde != null and _game.horde.spawner != null:
		for npc in _game.horde.spawner.all_npcs():
			if npc.is_alive():
				_npcs.append(npc)
				var _put := out.append(npc.position())
	return out


## The rows of the bodies at [param picked] in [method feet]'s order.
func rows(picked: PackedInt32Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []  # perf-lint: allow alloc one list a volume step, as zz_game's was
	for i in picked:
		out.append(_row(i))
	return out


## Every body's row.
func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []  # perf-lint: allow alloc one list a volume step, as zz_game's was
	for i in feet().size():
		out.append(_row(i))
	return out


func _row(i: int) -> Dictionary:  # perf-lint: allow untyped_array the row gs-map's volumes read, mixed values
	if i < _players.size():
		var p := _players[i]
		return {  # perf-lint: allow alloc the volume row, only for a body near one
				"id": p.player_id, "body": p, "position": p.feet(), "height": 1.8, "kind": "player",
				"name": String(p.player_id), "class": "player", "team": ZzGame.VOLUME_TEAM_SURVIVORS}
	var npc := _npcs[i - _players.size()]
	return {  # perf-lint: allow alloc the volume row, only for a body near one
			"id": npc.instance_id, "body": npc, "position": npc.position(), "height": 1.75, "kind": "player",
			"name": "", "class": "npc", "team": ZzGame.VOLUME_TEAM_ZOMBIES}
