extends "zz_bots_sight.gd"

const ZzNavGraph := preload("zz_nav_graph.gd")
const ZzUnstick := preload("zz_unstick.gd")

# The stand-ins' drive, and what gs-sim's `GSSimZzBots` asks this script. What a stand-in decides, where it walks, what
# it picks up and when it fires is in gs-sim (`src/zz/bots*.rs`).

## What a bots script may define again to change who the team is and where it stands; the native then asks.
const BOT_HOOKS: PackedStringArray = ["_team", "_clear_of_humans", "_seat"]

## Personal space round a person at the keyboard: a post (or a start seat standing in for one) on
## top of them put a stand-in's head in their first-person camera (zz-look-model-survivors).
const PERSONAL_SPACE := 3.0

## Whether this script is a mod's with its own idea of the team ([constant BOT_HOOKS]).
var _team_hooked: bool = GSNativeHooks.overridden(self, preload("zz_bots.gd"), BOT_HOOKS, "stand-in searches")

## Auto up close, burst mid range, semi far; assign `_fire_modes.rule` to change it.
var _fire_modes := GSBotFireMode.new()

## Sprint and slide of the whole team's commands (gs-sim's `GSSimZzGait`).
var _gait: RefCounted = preload("zz_native.gd").create(&"GSSimZzGait")

## [map instance id, seat] -> where that seat starts.
var _spawn_posts: Dictionary = {}

## id -> {persona, behaviour} of every stand-in that has one, for suites and probes.
func describe_personas() -> Dictionary:
	var out := {}

	for id: StringName in _state:
		var m: Dictionary = _state[id]
		out[String(id)] = {"persona": String((m["persona"] as GSBotPersona).id) if m.has("persona") else "", "behaviour": String(m.get("behave", &""))}

	return out

## One tick of every stand-in's decisions, as commands on their controllers.
# native-twin: GSSimZzBots.drive
func drive(_delta: float) -> void:
	var cost := GSFrameCost.now()
	_roster = game.survivors()
	_roster_live = true
	_bots.drive(self, _deciding(), _stock_ray(), GSFpsCommand, _state)
	# A plain copy: the native refuses the typed array, and then no bot sprints or slides.
	_gait.drive(Array(_roster, TYPE_NIL, &"", null), _state)  # perf-lint: allow all the native takes a plain array, once a tick
	_roster_live = false
	GSFrameCost.add(&"zz.bots", cost)

# native-twin: GSSimZzMotorTurns.deciding
## The stand-ins that decide this tick, their look at the crowd done. Standing posts decide every second tick, like a far
## zombie's brain: the native hands the others their last command.
func _deciding() -> Array[Variant]:
	var idle: bool = game.phase == game.Phase.IDLE
	var every: int = 0 if idle else maxi(game.config.bot_decide_every_far, 1)
	var team: Array[Variant] = game.motor_turns.deciding(game.players, _roster, _state, game.current_tick(),
			game.config.bot_motor_stride_far, every)

	if not idle:
		_look(team)

	return team


# One stand-in, for suites, probes and tools

## Steers [param player] one tick toward [param goal], into [param command].
# native-twin: GSSimZzBots.walk_to
func _walk_to(player: ZzPlayer, command: GSFpsCommand, goal: Vector3, memory: Dictionary) -> void: # perf-lint: allow untyped_array gs-sim reads the bot's memory as a plain dictionary
	_bots.walk_to(self, player, command, goal, memory)

## Whether the graph has a way from [param player] to [param at]; true when there is no graph to ask.
# native-twin: GSSimZzBots.can_walk_to
func _can_walk_to(player: ZzPlayer, at: Vector3) -> bool:
	return _bots.can_walk_to(self, player, at)

## Whether [param player] may fire at [param npc] now.
# native-twin: GSSimZzBots.fire_ok
func _fire_ok(player: ZzPlayer, memory: Dictionary, npc: GSNpcInstance) -> bool: # perf-lint: allow untyped_array gs-sim reads the bot's memory as a plain dictionary
	return _bots.fire_ok(self, _stock_ray(), player, memory, npc)

## Walks to the best thing to pick up nearby, and takes it. False when there is nothing to fetch.
# native-twin: GSSimZzBots.pick_up
func _pick_up(player: ZzPlayer, command: GSFpsCommand, memory: Dictionary) -> bool: # perf-lint: allow untyped_array gs-sim reads the bot's memory as a plain dictionary
	return _bots.pick_up(self, _stock_ray(), player, command, memory)

## Whether [param player] would swap what it carries for weapon [param id].
# native-twin: GSSimZzBots.wants_weapon
func _wants_weapon(player: ZzPlayer, id: StringName) -> bool:
	return _bots.wants_weapon(self, player, id)

## Holds the carried gun that suits [param danger] (null when nothing is in sight).
# native-twin: GSSimZzBots.choose_slot
func _choose_slot(player: ZzPlayer, danger: GSNpcInstance) -> void:
	_bots.choose_slot(self, _stock_ray(), player, _memory(player), danger)

## Where [param player] stands on a survival map: a choke on the horde's route (`zz_bot_hold_chokes`), else its post.
# native-twin: GSSimZzBots.hold_of
func _hold_of(player: ZzPlayer) -> Vector3:
	return _bots.hold_of(self, player)

## One tick of acting by persona. False when there is nothing for it to do.
# native-twin: GSSimZzBots.persona_act
func persona_act(player: ZzPlayer, command: GSFpsCommand, memory: Dictionary) -> bool:
	return _bots.persona_act(self, _stock_ray(), player, command, memory)


# What the native asks. The first two only of a script that changed the team ([constant BOT_HOOKS]).

## This stand-in's place among the stand-ins, sorted by id: it does not change while it plays.
func _seat(player: ZzPlayer) -> int:
	var memory := _memory(player)
	var roster: int = game.players.size()

	if int(memory.get("seat_roster", -1)) == roster:
		return int(memory["seat"])

	var ids := PackedStringArray()

	for other in _team():
		if other.is_bot:
			ids.append(String(other.player_id))

	ids.sort()
	memory["seat"] = maxi(ids.find(String(player.player_id)), 0)
	memory["seat_roster"] = roster
	return int(memory["seat"])

## [param post] moved out to [constant PERSONAL_SPACE] from any human survivor it is closer than, along the way
## from them to it (spread by seat when it is on them, so two stand-ins do not take the same spot).
func _clear_of_humans(player: ZzPlayer, post: Vector3) -> Vector3:
	for other in _team():
		if other.is_bot or not other.is_up() or other.watching:
			continue

		var at := other.feet()
		var off := Vector3(post.x - at.x, 0.0, post.z - at.z)

		if off.length() >= PERSONAL_SPACE:
			continue

		var seat := float(_seat(player))
		var dir := off.normalized() if off.length() > 0.1 else Vector3(cos(seat * 2.39996), 0.0, sin(seat * 2.39996))
		post = Vector3(at.x, post.y, at.z) + dir * PERSONAL_SPACE

	return post

## Whether there is a route graph to walk by now.
# hot-script: hook the horde answers
func _nav_ready() -> bool:
	var horde: Object = game.horde

	if horde == null or horde.spawner == null or horde.nav_blocks_play():
		return false

	var nav: GSNpcNavGraph = horde.spawner.nav
	return nav != null and nav.is_ready()

## The way between two places on the stand-ins' part of the graph, and whether it ends short: [path, partial].
# hot-script: hook a stand-in wants a new way
func _route(from: Vector3, to: Vector3, partial: bool, horizon: int) -> Array:  # perf-lint: allow untyped_array two answers for gs-sim
	var nav: GSNpcNavGraph = game.horde.spawner.nav
	var kept: GSNpcNavFilter = nav.filter
	var zz_nav := nav as ZzNavGraph

	if zz_nav != null:
		nav.filter = zz_nav.bot_filter

	var cost := GSFrameCost.now()
	var path: PackedVector3Array = nav.find_smooth_path(from, to, 2.5, partial, horizon)
	GSFrameCost.add(&"zz.bots.reach", cost)
	nav.filter = kept
	return [path, nav.last_partial]  # perf-lint: allow alloc once a way

# hot-script: hook a stuck stand-in
func _nudge(player: ZzPlayer, heading: Vector3, yaw_degrees: float) -> bool:
	return ZzUnstick.nudge_player(player, heading, yaw_degrees)

# hot-script: hook a stuck stand-in
func _relocate(player: ZzPlayer, goal: Vector3, yaw_degrees: float) -> bool:
	return ZzUnstick.relocate_player(player, goal, yaw_degrees)

## What a stand-in weighs about a weapon; empty for one nobody knows.
# hot-script: hook the weapon table answers
func _weapon_facts(id: StringName) -> Dictionary:  # perf-lint: allow untyped_array read by gs-sim
	var def := ZzWeapons.def_of(id)

	if def == null:
		return {}  # perf-lint: allow alloc a gun seen for the first time

	return {"explosive": ZzWeapons.explosive(id), "rating": ZzWeapons.rating(id), "slot": def.slot}  # perf-lint: allow alloc a gun seen for the first time

## The slots a primary or heavy gun goes in.
# hot-script: hook the weapon table answers
func _primary_slots() -> PackedInt64Array:
	return _build_primary_slots()


func _build_primary_slots() -> PackedInt64Array:
	var out := PackedInt64Array()

	for id: StringName in ZzWeapons.ids_of(&"primary") + ZzWeapons.ids_of(&"heavy"):
		var def := ZzWeapons.def_of(id)
		if def != null and not out.has(def.slot):
			out.append(def.slot)

	return out

## Where seat [param seat] starts: its post on a map without posts.
# hot-script: hook the map answers, kept
func _spawn_post(seat: int) -> Vector3:
	var key := [game.map.get_instance_id(), seat]  # perf-lint: allow alloc a two-part key

	# spawn() probes the physics world and scans the map's entities (~3 ms): a start does not move.
	if not _spawn_posts.has(key):
		_spawn_posts[key] = (game.map.spawn("survivors", seat) as Array)[0]

	return _spawn_posts[key]

# hot-script: hook the map answers
func _barricade_box(id: String) -> AABB:
	return game.map.barricade_bounds(id)

# hot-script: hook a log line on a change
func _log_behaviour(player: ZzPlayer, persona: GSBotPersona, behaviour: StringName, infected_left: int) -> void:
	GSLog.debug(CHANNEL, "a stand-in picked a behaviour", {"player": String(player.player_id),  # perf-lint: allow all a log line on a change
			"persona": String(persona.id), "behaviour": String(behaviour), "infected_left": infected_left})  # perf-lint: allow all a log line on a change

# hot-script: hook a log line when one gives up
func _log_idle(player: ZzPlayer, at: Vector3, pick: int, how: String, limit: float) -> void:
	GSLog.info(CHANNEL, "a stand-in stood still wanting to move; given another goal", {  # perf-lint: allow all a log line when one gives up
		"player": String(player.player_id), "at": str(at.snappedf(0.1)), "pick": pick, "how": how, "seconds": limit})  # perf-lint: allow all a log line when one gives up
