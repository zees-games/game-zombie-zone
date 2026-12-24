extends RefCounted

## The questions a tick asks about the whole team, in gs-sim's `GSSimSurvivors` and `GSSimWaterBoxes` (`zz_native_team`):
## who stands in a puddle or on a projectile's path, what each stand-in's searches over friends, pickups and puddles come
## to, how deep the water is, what a sentry aims at. Without the library every question runs its script loop.

const ZzPlayer := preload("zz_player.gd")
const ZzHazards := preload("zz_hazards.gd")
const AfterMove := preload("zz_after_move_lane.gd")

const NATIVE := &"GSSimSurvivors"
const WATER := &"GSSimWaterBoxes"
const NEEDS: PackedStringArray = ["load", "within", "near_segment", "closer", "weakest", "on_line", "load_picks", "picks",
	"load_areas", "area_at", "nearest_first"]
## The row flags of `GSSimSurvivors.load`.
const ALIVE := 1
const UP := 2
const PINNED := 4
const WATCHING := 8
## What `on_line` says of a friend.
const HIT := 1
const FAR := 2
const CLOSE := 4
## Survivors are read through their own methods, so a mod's hold. What a bots script may override of what the drive's rows stand for.
const BOT_HOOKS: PackedStringArray = ["_team", "_team_feet", "_team_standing", "_clear_of_humans", "_seat"]

## Whether the native side answers this tick ([member ZzConfig.native_team] and the library).
var live := false
## Native questions asked, and tables handed over for them.
var calls := 0
var loads := 0

var _found := false
## The hazards' table and the drive's: a drive never runs inside the hazards' window, but its rows carry other flags.
var _team: Object = null
var _bots: Object = null
var _water: Object = null
var _after: AfterMove = null

## What the rows are between two windows.
const NOBODY: Array[ZzPlayer] = []

var _open := false
var _rows: Array[ZzPlayer] = []
## [member ZzPlayer.all_warps] when [member _rows] was read; -1 asks for a new read.
var _warps := -1

var _roster: Array[ZzPlayer] = []
var _has_health := false
var _has_picks := false
var _has_areas := false
var _health := PackedFloat64Array()
var _areas := PackedVector3Array()

var _boxes: Array[AABB] = []
var _box_count := -1


func _init() -> void:
	_found = available()
	if _found:
		_team = ClassDB.instantiate(NATIVE)
		_bots = ClassDB.instantiate(NATIVE)
		_water = ClassDB.instantiate(WATER)
		if AfterMove.available():
			_after = AfterMove.new()


## Whether the lane can run here: the library is loaded and has the calls (the web keeps the script).
static func available() -> bool:
	if not ClassDB.class_exists(NATIVE) or not ClassDB.class_has_method(WATER, &"depth"):
		return false
	for method in NEEDS:
		if not ClassDB.class_has_method(NATIVE, method):
			return false
	return true


## Starts a tick; [param on] is [member ZzConfig.native_team]. True when the lane was just turned on or off.
func refresh(on: bool) -> bool:
	var was := live
	live = on and _found
	return live != was


# Puddles and projectiles

## From here to [method close] nobody walks, so one read of the team answers every puddle and projectile.
func open() -> void:
	_open = live
	_warps = -1


func close() -> void:
	_open = false
	_rows = NOBODY


## Whether the native rows answer now. [param survivors] (`() -> Array[ZzPlayer]`) is read on the
## first question, and again once somebody was placed somewhere.
func ready(survivors: Callable) -> bool:
	if not _open:
		return false
	if _warps == ZzPlayer.all_warps:
		return true
	_rows = survivors.call()  # perf-lint: allow dynamic_call once a tick, not per puddle
	_warps = ZzPlayer.all_warps
	var feet := PackedVector3Array()
	var flags := PackedByteArray()
	feet.resize(_rows.size())
	flags.resize(_rows.size())
	# Everybody counts as alive here: who died since is asked of the survivor on a match.
	flags.fill(ALIVE)
	for i in _rows.size():
		feet[i] = _rows[i].feet()
	loads += 1
	_team.call(&"load", feet, flags)  # perf-lint: allow dynamic_call a native class reached by name, once a tick
	return true


## [method ZzGame.survivors_within] over [param survivors], from the rows read where the lane has them.
func within(survivors: Callable, at: Vector3, radius: float, vertical: float) -> Array[ZzPlayer]:
	var out: Array[ZzPlayer] = []  # perf-lint: allow alloc the answer, the caller keeps it
	if not ready(survivors):
		var team: Array[ZzPlayer] = survivors.call()  # perf-lint: allow dynamic_call the script loop
		for player in team:
			if not player.is_alive() or player.watching:
				continue
			var p := player.feet()
			if absf(p.y - at.y) <= vertical and Vector2(p.x - at.x, p.z - at.z).length() <= radius:
				out.append(player)
		return out
	calls += 1
	var rows: PackedInt32Array = _team.call(&"within", at, radius, vertical)  # perf-lint: allow dynamic_call once a puddle
	for row in rows:
		if _rows[row].is_alive() and not _rows[row].watching:
			out.append(_rows[row])
	return out


## [method ZzGame.survivor_near_segment] over [param survivors], from the rows read where the lane has them.
func near_segment(survivors: Callable, from: Vector3, to: Vector3, radius: float) -> StringName:
	if not ready(survivors):
		var team: Array[ZzPlayer] = survivors.call()  # perf-lint: allow dynamic_call the script loop
		for player in team:
			if not player.is_alive() or player.watching:
				continue
			var middle := player.feet() + Vector3(0.0, 0.9, 0.0)
			if Geometry3D.get_closest_point_to_segment(middle, from, to).distance_to(middle) <= radius:
				return player.player_id
		return &""
	calls += 1
	var rows: PackedInt32Array = _team.call(&"near_segment", from, to, radius)  # perf-lint: allow dynamic_call once a projectile
	for row in rows:
		if _rows[row].is_alive() and not _rows[row].watching:
			return _rows[row].player_id
	return &""


# Stand-ins

## The drive's rows: [param roster] with the [param feet] the drive read. False when [param bots] has its own idea of the
## team or of personal space, or the lane is off: its loops then stay script.
func take_roster(bots: Object, roster: Array[ZzPlayer], feet: PackedVector3Array) -> bool:
	if not live or GSNativeHooks.overridden(bots, load("res://game/zz_bots.gd"), BOT_HOOKS, "stand-in searches"):
		return false
	_roster = roster
	_has_health = false
	_has_picks = false
	_has_areas = false
	var flags := PackedByteArray()
	flags.resize(roster.size())
	for i in roster.size():
		var who := roster[i]
		flags[i] = (ALIVE if who.is_alive() else 0) | (UP if who.is_up() else 0) \
			| (PINNED if who.is_pinned() else 0) | (WATCHING if who.watching else 0)
	loads += 1
	_bots.call(&"load", feet, flags)  # perf-lint: allow dynamic_call a native class reached by name, once a drive
	return true


## How many up and free are nearer [param at] than [param mine], the two of them left out.
func closer(at: Vector3, mine: float, player: ZzPlayer, friend: ZzPlayer) -> int:
	calls += 1
	return _bots.call(&"closer", at, mine, _roster.find(player), _roster.find(friend))  # perf-lint: allow dynamic_call once a stand-in


## The row of the roster [method ZzBots._support] goes to, or -1.
func weakest(player: ZzPlayer, feet: Vector3) -> int:
	if not _has_health:
		_has_health = true
		_health.resize(_roster.size())
		for i in _roster.size():
			_health[i] = _roster[i].health_fraction()
	calls += 1
	return _bots.call(&"weakest", feet, _roster.find(player), _health)  # perf-lint: allow dynamic_call once a stand-in


## The friends a shot may meet, as `row, bits` pairs ([constant HIT], [constant FAR], [constant CLOSE]) in roster order.
func on_line(player: ZzPlayer, eye: Vector3, at: Vector3, clearance: float, flies: float, far_cone: float, cone: float) -> PackedInt32Array:
	calls += 1
	return _bots.call(&"on_line", eye, at, _roster.find(player), clearance, flies, far_cone, cone)  # perf-lint: allow dynamic_call once a shot


## The ids of [param entries] worth asking the stand-in's own rules about, in order. [param humans] are the drive's.
func picks(entries: Dictionary, humans: PackedVector3Array, feet: Vector3, reach: float, kept: int, ignore: int,  # perf-lint: allow untyped_array the loot and hazard tables are untyped
		ignore_at: Vector3, seat: float, points: int) -> PackedInt64Array:
	if not _has_picks:
		_has_picks = true
		_load_picks(entries, humans)
	calls += 1
	return _bots.call(&"picks", feet, reach, kept, ignore, ignore_at, seat, points)  # perf-lint: allow dynamic_call once a stand-in


func _load_picks(entries: Dictionary, humans: PackedVector3Array) -> void:  # perf-lint: allow untyped_array the loot and hazard tables are untyped
	var ids := PackedInt64Array()
	var at := PackedVector3Array()
	var price := PackedInt64Array()
	ids.resize(entries.size())
	at.resize(entries.size())
	price.resize(entries.size())
	var i := 0
	for id: int in entries:
		var e: Dictionary = entries[id]  # perf-lint: allow untyped_array the loot and hazard tables are untyped
		ids[i] = id
		at[i] = e["at"]
		price[i] = int(e.get("price", 0))
		i += 1
	loads += 1
	_bots.call(&"load_picks", ids, at, price, humans)  # perf-lint: allow dynamic_call a native class reached by name, once a drive


## Where the first of the hazards' [param areas] that hurts and reaches [param feet] lies, or [constant Vector3.INF].
func area_at(areas: Dictionary, feet: Vector3) -> Vector3:  # perf-lint: allow untyped_array the loot and hazard tables are untyped
	if not _has_areas:
		_has_areas = true
		_load_areas(areas)
	if _areas.is_empty():
		return Vector3.INF
	calls += 1
	var row: int = _bots.call(&"area_at", feet)  # perf-lint: allow dynamic_call once a stand-in
	return _areas[row] if row >= 0 else Vector3.INF


func _load_areas(areas: Dictionary) -> void:  # perf-lint: allow untyped_array the loot and hazard tables are untyped
	_areas.clear()
	var radius := PackedFloat64Array()
	for id: int in areas:
		var a: Dictionary = areas[id]  # perf-lint: allow untyped_array the loot and hazard tables are untyped
		if a["kind"] == ZzHazards.HEAL:
			continue
		var _at := _areas.append(a["at"])
		var _radius := radius.append(float(a["radius"]))
	loads += 1
	_bots.call(&"load_areas", _areas, radius)  # perf-lint: allow dynamic_call a native class reached by name, once a drive


# Sentries

## The indices of [param at] from [param least] to [param most] away from [param from], nearest first.
func nearest_first(at: PackedVector3Array, from: Vector3, least: float, most: float) -> PackedInt32Array:
	calls += 1
	return _team.call(&"nearest_first", at, from, least, most)  # perf-lint: allow dynamic_call once a sentry


# Water

## The native water holding [param boxes], or null when a script loop has to ask them (the lane is off, or it is dry).
func water_for(boxes: Array[AABB]) -> Object:
	if not live or boxes.is_empty():
		return null
	if not is_same(_boxes, boxes) or _box_count != boxes.size():
		reload_water(boxes)
	return _water


## Points the water questions of every survivor of [param players] at the native copy, or back at their own loop.
func share_water(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table, on a change only
	for id: StringName in players:
		give_water(players[id])


## The same for one survivor just added, and the volumes near it after a move.
# hot-script: runs when a survivor joins or the water changes, not per tick
func give_water(player: ZzPlayer) -> void:
	player.water_native = water_for(player.water)
	player.after_move = null
	if live and _after != null and AfterMove.fits(player, player.swim, player.ladder):
		_after.use_water(player.water)
		player.after_move = _after


## Reads [param boxes] again: a map built anew refills the list it had.
# hot-script: once a map load or water change
func reload_water(boxes: Array[AABB]) -> void:
	if not _found:
		return
	_boxes = boxes
	_box_count = boxes.size()
	if _after != null:
		_after.forget()
	loads += 1
	_water.call(&"load", boxes)  # perf-lint: allow dynamic_call a native class reached by name, once a map


## One line for a probe: what the lane did.
func describe() -> String:
	return "native team: %s, %d questions over %d tables" % ["on" if live else "off", calls, loads]
