extends RefCounted

## Every living body a map's hurt, push or teleport volume can touch, read by gs-sim's `GSSimZzMechanics`. A zombie counts as a client of the
## source game (it was one), so a volume made for "clients" reaches it and the map's own team filter picks who.

const ZzGame := preload("zz_game.gd")
const ZzMechanics := preload("zz_mechanics.gd")
const Lane := preload("zz_mechanics_lane.gd")

## What a game script may define again: the lane then leaves that test to it.
const DOOR_HOOKS: PackedStringArray = ["_mechanics_occupied", "_mechanics_points"]
const BODY_HOOKS: PackedStringArray = ["_volume_bodies"]
const WATER_HOOKS: PackedStringArray = ["water_pace_at"]

var _game: ZzGame = null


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
	out.game = _game
	if not GSNativeHooks.overridden(_game, ZzGame, DOOR_HOOKS, "map doors"):
		out.occupants_for = occupants
		out.points_for = points
	if not GSNativeHooks.overridden(_game, ZzGame, BODY_HOOKS, "map volume bodies"):
		out.bodies_for = bodies
	return out


## The running map's lane counters as one line, for a match's log.
# native-twin: GSSimZzMechanics.describe
func counters() -> String:
	var mechanics: ZzMechanics = _game.map.mechanics if _game.map != null else null
	return str(mechanics.native.call(&"describe")) if mechanics != null else "native mechanics: no map mechanics"  # perf-lint: allow all one line for a match log


## Every body's row, for a script that asks for the whole list.
# native-twin: GSSimZzMechanics.bodies
func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []  # perf-lint: allow alloc a script asked for the whole list
	var native: Object = preload("zz_native.gd").create(&"GSSimZzMechanics")
	out.assign(native.call(&"bodies", _game))  # perf-lint: allow dynamic_call a native class reached by name
	return out
