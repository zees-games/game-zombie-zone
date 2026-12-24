extends "zz_bots_sight.gd"

const ZzNavGraph := preload("zz_nav_graph.gd")

const ZzHazards := preload("zz_hazards.gd")

# The stand-ins' moving and looking: walking a route on the path budget, turning a view, getting unstuck, keeping out
# of hazards and out of the way of the people at the keyboard. [code]zz_bots.gd[/code] decides where to go.


## Route searches the tick [member _path_budget_tick] may still spend on stand-ins that already have a route
## ([member ZzConfig.bot_paths_per_tick]). Keyed to the sim tick, not reset in [method drive]: a caller that walks a
## stand-in outside the drive (a suite, a probe) still gets each new tick's budget.
var _path_refreshes_left: int = 0

var _path_budget_tick: int = -1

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


## Personal space round a person at the keyboard: a post (or a start seat standing in for one) on
## top of them put a stand-in's head in their first-person camera (zz-look-model-survivors).
const PERSONAL_SPACE := 3.0

## [param post] moved out to [constant PERSONAL_SPACE] from any human survivor it is closer than, along the way
## from them to it (spread by seat when it is on them, so two stand-ins do not take the same spot).
func _clear_of_humans(player: ZzPlayer, post: Vector3) -> Vector3:
	var humans := _human_feet

	if not _roster_live:
		humans = PackedVector3Array()
		for other in _team():
			if not other.is_bot and other.is_up() and not other.watching:
				humans.append(other.feet())

	for at: Vector3 in humans:
		var off := Vector3(post.x - at.x, 0.0, post.z - at.z)

		if off.length() >= PERSONAL_SPACE:
			continue

		var seat := float(_seat(player))
		var dir := off.normalized() if off.length() > 0.1 else Vector3(cos(seat * 2.39996), 0.0, sin(seat * 2.39996))
		post = Vector3(at.x, post.y, at.z) + dir * PERSONAL_SPACE

	return post


## Where the nearest sitting sleeper within [param reach] is, or INF.
func _sleeper_near(player: ZzPlayer, reach: float) -> Vector3:
	# Every walking stand-in asks each tick, and most maps have no sleeper: no list is built for nothing.
	if game.horde == null or game.horde.spawner.count_of(ZzNpcs.SLEEPER) == 0:
		return Vector3.INF

	for npc in game.horde.zombies_near(player.feet(), reach):
		if npc.def.id == ZzNpcs.SLEEPER and npc.brain != null and str(npc.brain.get(&"state")) == "sitting":
			return npc.position()

	return Vector3.INF


# Moving


## Aims at a zombie the way a person would: engaged with it from the first tick it is aimed at
## (its reaction starts), the view turned onto it at the settings' speed, off by the aim error
## of this engagement.
func _aim_at(player: ZzPlayer, command: GSFpsCommand, npc: GSNpcInstance) -> void:
	_aiming = true
	var memory := _memory(player)
	var aim: GSBotAim = memory["aim"]
	var eye: Vector3 = player.eye_position()
	var at := _shot_point(player, npc, eye)
	var was: Vector3 = memory["target_at"]
	var velocity := (at - was) / _dt if aim.target_id == npc.instance_id and was != Vector3.INF and _dt > 0.0 else Vector3.ZERO
	memory["target_at"] = at
	var _new := aim.engage(npc.instance_id, eye, at, game.now())
	var view := aim.track(eye, at, velocity, game.now(), _dt)
	command.yaw = view.x
	command.pitch = clampf(view.y, -89.0, 89.0)


## Turns toward [param at] (a friend to revive, a door, a box): looking, not shooting, but
## still no faster than the settings turn a view.
func _aim(player: ZzPlayer, command: GSFpsCommand, at: Vector3) -> void:
	_aiming = true
	var aim: GSBotAim = _memory(player)["aim"]
	var view := aim.look_at_point(player.eye_position(), at, _dt)
	command.yaw = view.x
	command.pitch = clampf(view.y, -89.0, 89.0)


## Moves along [param direction] (world space), whatever the bot is aiming at.
func _move_world(_player: ZzPlayer, command: GSFpsCommand, direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)

	if flat.length() < 0.01:
		command.move = Vector2.ZERO
		return

	flat = flat.normalized()
	var yaw := deg_to_rad(command.yaw)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	command.move = Vector2(flat.dot(right), flat.dot(forward)).limit_length(1.0)


func _walk_to(player: ZzPlayer, command: GSFpsCommand, goal: Vector3, memory: Dictionary) -> void:
	var here: Vector3 = player.feet()
	var nav: GSNpcNavGraph = game.horde.spawner.nav if game.horde != null and game.horde.spawner != null and not game.horde.nav_blocks_play() else null
	var path: PackedVector3Array = memory["path"]

	if ZzBotLadders.drive(game, player, command, memory):
		return

	# An empty path (unreachable goal, or arrived) retries at most every 0.5 s: searching the
	# whole graph every tick for an unreachable post cost 9 ms a tick on Boat Escape.
	var age: float = game.now() - float(memory["path_at"])
	var moved := (memory["goal"] as Vector3).distance_to(goal) > 2.0

		# Only a stand-in that still has a route waits on the budget, moved goal or not (a wave start moved 11 goals: 17 ms); one
		# without a route would stand still meanwhile, so its search is never deferred. A partial route walked to its end has no
		# better place to be, so it waits too, not a search every 0.5 s (partial ends that are reached doubled searches a tick).
	var short: bool = memory["partial"]

	if nav != null and nav.is_ready() and ((path.is_empty() and not short and (moved or age > 0.5)) or ((moved or age > 1.0) and _may_refresh_path())):
		# Its own filter: the graph keeps the last searcher's, and a zombie's would send a
		# stand-in off a balcony.
		var kept: GSNpcNavFilter = nav.filter
		var zz_nav := nav as ZzNavGraph
		if zz_nav != null:
			nav.filter = zz_nav.bot_filter
		# Smoothed only at its head, like the zombies': it repaths every second, so the rest of a
		# forty-point path was smoothed and thrown away.
		var cost := GSFrameCost.now()
		path = nav.find_smooth_path(here, goal, 2.5, true, game.config.bot_smooth_horizon)
		GSFrameCost.add(&"zz.bots.path", cost)
		memory["partial"] = nav.last_partial
		nav.filter = kept
		memory["path"] = path
		memory["path_at"] = game.now()
		memory["goal"] = goal

	# The points already reached go in one slice: taken off one at a time, each moved the whole route.
	var passed := 0
	while passed < path.size() and Vector2(path[passed].x - here.x, path[passed].z - here.z).length() < 0.9:
		passed += 1
	if passed > 0:
		path = path.slice(passed)
		memory["path"] = path
	var next := goal if path.is_empty() else path[0]

	if not _aiming:
		# Not aiming at anything: look where it is going, turning there as a person would
		# rather than snapping round at every corner of the path.
		var aim: GSBotAim = memory["aim"]
		var eye: Vector3 = player.eye_position()
		var view := aim.look_at_point(eye, Vector3(next.x, eye.y, next.z), _dt)
		command.yaw = view.x
		command.pitch = view.y

	var heading := next - here
	heading.y = 0.0
	var quiet := _sleeper_near(player, 11.0)

	# Past a sleeper: at a walk, and edging away from her. Running by within seven metres is
	# what wakes her, and a stand-in that does it loses a teammate.
	if quiet != Vector3.INF:
		command.set_button(GSFpsCommand.BUTTON_WALK, true)
		var away := here - quiet
		away.y = 0.0
		if away.length() < 9.0 and heading.length() > 0.01:
			heading = heading.normalized() + away.normalized() * (9.0 - away.length()) * 0.25

	_move_world(player, command, heading)
	_unstick(player, command, memory)


## Whether a stand-in with a route may search a new one this tick. Stand-ins that began
## together refresh together every second: 30 searches in one tick were a 28 ms tick. Past the cap the
## refresh waits for a later tick, keeping its old route meanwhile, and the refreshes spread themselves out.
func _may_refresh_path() -> bool:
	var cap: int = game.config.bot_paths_per_tick

	if cap <= 0:
		return true

	var tick: int = game.current_tick()

	if tick != _path_budget_tick:
		_path_budget_tick = tick
		_path_refreshes_left = cap

	if _path_refreshes_left == 0:
		return false

	_path_refreshes_left -= 1
	return true


## Lets go of item [param id] for 30 s, and of its neighbours (a shelf behind boards holds several goods: giving up one gives up the rest too, or each costs a full give-up in turn).
func _give_up_pick(memory: Dictionary, loot: ZzLoot, id: int) -> void:
	memory["pick"] = -1
	memory.erase("pick_blocked")
	memory["pick_ignore"] = id if loot.entries.has(id) else -1
	memory["pick_ignore_until"] = game.now() + 30.0
	memory["pick_ignore_at"] = (loot.entries[id]["at"] as Vector3) if loot.entries.has(id) else Vector3.INF


## Whether the graph has a way from [param player] to [param at]; true when there is no graph to ask.
func _can_walk_to(player: ZzPlayer, at: Vector3) -> bool:
	var nav: GSNpcNavGraph = game.horde.spawner.nav if game.horde != null and game.horde.spawner != null and not game.horde.nav_blocks_play() else null

	if nav == null or not nav.is_ready():
		return true

	var kept: GSNpcNavFilter = nav.filter
	var zz_nav := nav as ZzNavGraph
	if zz_nav != null:
		nav.filter = zz_nav.bot_filter
	# Not partial: a way to the nearest point of another piece of the graph is a path that ends short of the item, and a stand-in that took it stood there until the idle watchdog.
	var cost := GSFrameCost.now()
	var path: PackedVector3Array = nav.find_smooth_path(player.feet(), at, 2.5, false, 2)
	GSFrameCost.add(&"zz.bots.reach", cost)
	nav.filter = kept
	return not path.is_empty()


## Inside an electric box's area moving, firing and switching all shock: the stand-in does none of them.
## Only asked by [method _decide], so a command left empty is what it sends.
func _shock_still(player: ZzPlayer, memory: Dictionary) -> bool:  # perf-lint: allow untyped_array bot memory is a mixed table
	if game.hazards == null or game.hazards.areas.is_empty():
		return false

	var feet: Vector3 = player.feet()

	for id: int in game.hazards.areas:  # perf-lint: allow untyped_array int keys of a Dictionary, typed
		var a: Dictionary = game.hazards.areas[id]  # perf-lint: allow untyped_array the hazard table is untyped

		if a["kind"] != ZzHazards.BOX_ELECTRIC:
			continue

		var off: Vector3 = feet - (a["at"] as Vector3)

		if absf(off.y) <= 3.0 and Vector2(off.x, off.z).length() <= float(a["radius"]):
			# Standing still on purpose is not being stuck.
			memory["idle_at"] = Vector3.INF
			memory["stuck_at"] = Vector3.INF
			return true

	return false


## Standing in acid or fire: step out of it, whatever else.
func _get_out_of_hazards(player: ZzPlayer, command: GSFpsCommand) -> void:
	if game.hazards == null:
		return

	var feet: Vector3 = player.feet()
	if _native_team:
		var area: Vector3 = game.survivors_lane.area_at(game.hazards.areas, feet)
		if area != Vector3.INF:
			var out := feet - area
			out.y = 0.0
			_move_world(player, command, out if out.length() > 0.1 else Vector3.RIGHT)
		return

	for id: int in game.hazards.areas:
		var a: Dictionary = game.hazards.areas[id]

		if a["kind"] == &"heal":
			continue

		var away: Vector3 = feet - (a["at"] as Vector3)
		away.y = 0.0

		if away.length() < float(a["radius"]) + 0.5:
			_move_world(player, command, away if away.length() > 0.1 else Vector3.RIGHT)
			return


func _unstick(player: ZzPlayer, command: GSFpsCommand, memory: Dictionary) -> void:
	var here: Vector3 = player.feet()
	var mark: Vector3 = memory["stuck_at"]

	if mark == Vector3.INF or here.distance_to(mark) > game.config.bot_stuck_radius:
		memory["stuck_at"] = here
		memory["stuck_time"] = game.now()
		memory["hops"] = 0

		# A step does not end the spell: only getting away from where it began does.
		if not memory.has("first_at") or here.distance_to(memory["first_at"]) > game.config.bot_stuck_area:
			memory["first_at"] = here
			memory["stuck_first"] = game.now()

		return

	if command.move.length() > 0.5 and game.now() - float(memory["stuck_time"]) > 1.0:
		command.set_button(GSFpsCommand.BUTTON_JUMP, true)
		memory["path"] = PackedVector3Array()
		memory["stuck_time"] = game.now()
		memory["hops"] = int(memory.get("hops", 0)) + 1

		# A hop that has not freed it twice will not: a step along where it was going, if it fits.
		if int(memory["hops"]) > game.config.bot_hops_before_nudge:
			var yaw := deg_to_rad(command.yaw)
			var heading := Vector3(cos(yaw), 0.0, -sin(yaw)) * command.move.x + Vector3(-sin(yaw), 0.0, -cos(yaw)) * command.move.y
			var moved := ZzUnstick.nudge_player(player, heading, command.yaw)
			memory["hops"] = 0
			memory["nudges"] = int(memory.get("nudges", 0)) + (1 if moved else 0)

		# Steps have not freed it either (inside a barricade, in the lee of a prop): onto clear ground.
		if game.now() - float(memory.get("stuck_first", game.now())) > game.config.bot_stuck_before_relocate:
			var aim: Vector3 = memory["goal"] if (memory["goal"] as Vector3) != Vector3.INF else here
			memory["stuck_first"] = game.now()

			if ZzUnstick.relocate_player(player, aim, command.yaw):
				memory["relocations"] = int(memory.get("relocations", 0)) + 1
