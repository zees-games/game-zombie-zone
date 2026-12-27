extends "zz_bots_loot.gd"

## id -> {persona, behaviour} of every stand-in that has one, for suites and probes.
func describe_personas() -> Dictionary:
	var out := {}

	for id: StringName in _state:
		var m: Dictionary = _state[id]
		out[String(id)] = {"persona": String((m["persona"] as GSBotPersona).id) if m.has("persona") else "", "behaviour": String(m.get("behave", &""))}

	return out

## The leader that holds for every stand-in this drive (a route to follow, so it does not depend on who asks), or null (not worked out yet, or none).
var _shared_leader: Variant = null

## The caches that have loot on them this drive, or null when not worked out yet.
var _stocked_caches: Variant = null

## Sprint and slide of the whole team's commands (gs-sim's `GSSimZzGait`).
var _gait: RefCounted = preload("zz_native.gd").create(&"GSSimZzGait")

func _take_roster() -> void:
	_roster = game.survivors()
	_pinned.clear()
	_downed.clear()
	_stocked_caches = null
	_human_feet.clear()
	_shared_leader = null

	var count := _roster.size()
	_roster_feet.resize(count)
	_roster_standing.resize(count)

	for i in count:
		var other := _roster[i]
		var at := other.feet()
		var standing := other.is_up() and not other.watching
		_roster_feet[i] = at
		_roster_standing[i] = 1 if standing else 0
		if not other.is_bot and standing:
			_human_feet.append(at)
		if other.is_pinned() and other.is_alive():
			_pinned.append(other)
		if other.is_down() and not other.is_pinned():
			_downed.append(other)

	_native_team = game.survivors_lane.take_roster(self, _roster, _roster_feet)
	_roster_live = true

## One tick of every stand-in's decisions, as commands on their controllers.
func drive(_delta: float) -> void:
	var cost := GSFrameCost.now()
	_take_roster()
	_drive_each()
	_roster_live = false
	_native_team = false
	GSFrameCost.add(&"zz.bots", cost)

func _drive_each() -> void:
	for player in _roster:
		if not player.is_bot or not player.is_alive() or player.watching:
			continue

		# [b]Standing posts decide every second tick[/b], like a far zombie's brain: the command
		# of the tick before is applied again (a view, a walk and a held trigger are states, not
		# events), seats alternating so half the team thinks on each tick. Anyone down, pinned,
		# shoving or mid-mend decides every tick, as does the first tick.
		var kept: Variant = (_state.get(player.player_id, _NO_MEMORY) as Dictionary).get("last_command")
		if kept is GSFpsCommand and player.is_up() and not player.is_pinned() and player.using == &"" \
				and game.phase != game.Phase.IDLE:
			var turn: int = game.current_tick() + _seat(player)
			var every: int = game.config.bot_decide_every_far if game.stand_in_far(player) else 2
			if turn % every != 0:
				player.controller.apply_command(kept as GSFpsCommand)
				continue

		var command := GSFpsCommand.new()
		command.yaw = player.controller.state.yaw
		command.pitch = player.controller.state.pitch
		player.actions = 0
		player.shove_held = false
		_aiming = false

		var memory := _memory(player)
		(memory["aim"] as GSBotAim).view_from(command.yaw, command.pitch)
		_dt = clampf(game.now() - float(memory["now"]), 0.0, 0.25) if not is_nan(float(memory["now"])) else 0.0
		memory["now"] = game.now()

		if game.phase != game.Phase.IDLE:
			_decide(player, command)
			_pulse_trigger(player, command)
			_watch_idle(player, command, memory)

		memory["last_command"] = command
		memory["aiming"] = _aiming
		player.controller.apply_command(command)
	# A plain copy: the native refuses the typed array, and then no bot sprints or slides.
	_gait.drive(Array(_roster, TYPE_NIL, &"", null), _state)  # perf-lint: allow alloc,untyped_array one shallow copy a tick

func _decide(player, command: GSFpsCommand) -> void:
	var memory := _memory(player)

	if (player.is_pinned() and (game.hands.bot_hold(game, player) or player.pin_kind != &"grab")) or _shock_still(player, memory):
		return

	# Grabbed by the ankle: shoot what holds you.
	if player.is_pinned():
		var holder = _threat(player)
		if holder != null:
			_aim_at(player, command, holder)
		return

	# Down: shoot whatever is closest, which is all a downed survivor can do.
	if player.is_down():
		var threat := _threat(player)
		if threat != null:
			_aim_at(player, command, threat)
			command.set_button(ZzNetCommand.BUTTON_FIRE, _fire_ok(player, memory, threat))
		return

	_get_out_of_hazards(player, command)

	# 1. A friend pinned: kill or shove what is on them.
	var pinned = _pinned_friend(player)

	if pinned != null and not _answers(player, pinned):
		pinned = null

	if pinned != null and _help_pinned(player, command, memory, pinned):
		return

	# 2. A friend down, and nothing on top of us.
	var downed = _downed_friend(player)

	if downed != null and not _answers(player, downed):
		downed = null

	var threat_cost := GSFrameCost.now()
	var danger := _threat(player)
	GSFrameCost.add(&"zz.bots.threat", threat_cost)
	var close_danger := danger != null and danger.position().distance_to(player.feet()) < 4.0

	if downed != null and not close_danger:
		var gap: float = downed.feet().distance_to(player.feet())

		if gap <= game.config.revive_range:
			_aim(player, command, downed.feet() + Vector3(0.0, 0.3, 0.0))
			player.actions |= ZzNetCommand.ACT_USE
		else:
			_walk_to(player, command, downed.feet(), memory)
		return

	# 2b. A dead friend and a defibrillator in the hands: walk to the body and hold E.
	if not close_danger and _defib_body(player, command, memory):
		return

	# 3. Threats.
	if danger != null:
		var fight_cost := GSFrameCost.now()
		_fight(player, command, memory, danger)
		GSFrameCost.add(&"zz.bots.fight", fight_cost)
		return

	# 4. Itself.
	if _tend_self(player, command):
		return

	# Something useful lying near.
	var pick_cost := GSFrameCost.now()
	var picking := _pick_up(player, command, memory)
	GSFrameCost.add(&"zz.bots.pick", pick_cost)

	if picking:
		return

	# A survival map: mend, restock, hold.
	if game.is_survival():
		var stock_cost := GSFrameCost.now()
		var stocking: bool = _mend(player, command, memory) or _restock(player, command, memory)
		GSFrameCost.add(&"zz.bots.stock", stock_cost)

		if stocking:
			return

		var act_cost := GSFrameCost.now()
		if not _objective(player, command, memory) and not persona_act(player, command, memory):
			_hold_post(player, command, memory)
		GSFrameCost.add(&"zz.bots.act", act_cost)
		return

	# 5. The team, or the objective.
	if _objective(player, command, memory) or persona_act(player, command, memory):
		return

	_follow(player, command, memory)

## Pills, a medkit where it is quiet, a reload when nothing is happening, a box opened where it
## is quiet. True when it spent the tick on that.
func _tend_self(player: ZzPlayer, command: GSFpsCommand) -> bool:
	if player.pills > 0 and player.health_fraction() < 0.5:
		player.actions |= ZzNetCommand.ACT_PILLS
	elif player.medkits > 0 and player.real_health() < 40.0 and _crowd_within(player, 15.0) == 0:
		player.actions |= ZzNetCommand.ACT_HEAL
		return true

	# Reload when nothing is happening.
	if player.weapons != null and player.weapons.arsenal != null:
		var slot: GSWeaponSlot = player.weapons.arsenal.current()
		if slot != null and slot.def.magazine > 0 and slot.magazine < slot.def.magazine * 0.5:
			command.set_button(ZzNetCommand.BUTTON_RELOAD, true)

	# A box in the hands is opened where it is quiet: standing still for a few seconds is the cost.
	if game.config.bot_open_boxes and not player.carried.is_empty() and _crowd_within(player, 15.0) == 0:
		# Released for a tick now and then while nothing has begun: a begin needs a fresh press, and a key held since a refused first press never gives another.
		if player.using == &"deploy" or game.current_tick() % 8 != 0:
			player.actions |= ZzNetCommand.ACT_DEPLOY
		return true
	return false

## Kills or shoves what holds [param pinned]. True when it spent the tick on that.
func _help_pinned(player, command: GSFpsCommand, memory: Dictionary, pinned) -> bool:
	var holder: GSNpcInstance = game.pins.holder_of(pinned.player_id)

	if holder == null:
		return false

	var gap: float = holder.position().distance_to(player.feet())

	if gap <= 2.0:
		_aim(player, command, holder.position() + Vector3(0.0, 1.0, 0.0))
		player.shove_held = (game.current_tick() % 8) < 2
	else:
		if _sees(player, _aim_point(holder)):
			_aim_at(player, command, holder)
			command.set_button(ZzNetCommand.BUTTON_FIRE, _fire_ok(player, memory, holder))
		_walk_to(player, command, holder.position(), memory)
	return true

## Fights [param danger]: aims, picks a slot, shoves a crowd and backs off from what is in its face.
func _fight(player, command: GSFpsCommand, memory: Dictionary, danger: GSNpcInstance) -> void:
	_aim_at(player, command, danger)
	_choose_slot(player, danger)
	var crowd := _crowd_within(player, game.config.bot_shove_range)

	var feet: Vector3 = player.feet()
	var gap := danger.position().distance_to(feet)
	if crowd >= 2 or (danger.def.id == ZzNpcs.COMMON and gap < 1.3):
		player.shove_held = (game.current_tick() % 10) < 2

	command.set_button(ZzNetCommand.BUTTON_FIRE, _fire_ok(player, memory, danger))
	# Backpedal from anything in its face; otherwise keep with the team (or its post) while
	# shooting.
	if gap < 2.5:
		_move_world(player, command, feet - danger.position())
	elif game.is_survival():
		_hold_post(player, command, memory)
	else:
		_follow(player, command, memory)

## Shocks the nearest dead friend back when [param player] holds a defibrillator and the body is still good
## (inside the defibrillator's age limit and [member ZzConfig.bot_defib_reach]). Walks up, looks at the body and
## holds E, as a human would. True when it spent the tick on that.
func _defib_body(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	if not game.config.bot_defib or player.defibs <= 0 or game.now() < player.defib_ready_at:
		return false

	var body = null
	var best: float = game.config.bot_defib_reach
	var feet: Vector3 = player.feet()

	var team := _team()
	var feet_of := _team_feet(team)

	for i in team.size():
		var other := team[i]

		if other == player or not game.defib_body_ok(other):
			continue

		var gap: float = feet_of[i].distance_to(feet)

		if gap < best:
			best = gap
			body = other

	if body == null or not _answers(player, body):
		return false

	if best <= game.config.defib_range * 0.7:
		_aim(player, command, body.feet() + Vector3(0.0, 0.3, 0.0))
		player.actions |= ZzNetCommand.ACT_USE
	else:
		_walk_to(player, command, body.feet(), memory)

	return true


# Acting by persona

## With infected left and nothing in sight, acts by the persona's mix: hunt the rest, loot, hold a choke, support a
## teammate, scout. Never stands: a pick with nothing to do hands on to the next, and scouting always has somewhere
## to go. False only when no infected remain (the breather's mending and holding take over) or there is no map to walk.
func persona_act(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	if game.horde == null or game.horde.infected_left() <= 0:
		return false

	var persona: GSBotPersona = memory["persona"]
	var now: float = game.now()
	var behave: StringName = memory.get("behave", &"")

	if behave == &"" or now >= float(memory.get("behave_until", 0.0)):
		behave = persona.pick(_rng.randf(), behave)
		memory["behave"] = behave
		memory["behave_until"] = now + _rng.randf_range(game.config.bot_behave_min, game.config.bot_behave_max)
		memory.erase("scout_goal")
		GSLog.debug(CHANNEL, "a stand-in picked a behaviour", {"player": String(player.player_id), "persona": String(persona.id),
			"behaviour": String(behave), "infected_left": game.horde.infected_left()})

	if _behave(behave, player, command, memory):
		return true

	# Its pick has nothing to do now: the others in order of weight, then the two that nearly always can.
	var rest: Array = GSBotPersona.BEHAVIOURS.duplicate()
	rest.erase(behave)
	rest.sort_custom(func(a: StringName, b: StringName) -> bool: return float(persona.mix.get(a, 0.0)) > float(persona.mix.get(b, 0.0)))

	for other: StringName in rest:
		if _behave(other, player, command, memory):
			memory["behave_shown"] = other
			return true

	return false

func _behave(behaviour: StringName, player, command: GSFpsCommand, memory: Dictionary) -> bool:
	match behaviour:
		GSBotPersona.HUNT:
			return _hunt(player, command, memory)
		GSBotPersona.LOOT:
			return _loot(player, command, memory)
		GSBotPersona.HOLD:
			return _hold_choke(player, command, memory)
		GSBotPersona.SUPPORT:
			return _support(player, command, memory)
		_:
			return _scout(player, command, memory)

## Walks at the nearest live zombie, the horde's own list, so five stragglers somewhere on the map are found.
func _hunt(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	var npc: GSNpcInstance = memory.get("hunt_target")

	if npc == null or not is_instance_valid(npc.node) or not npc.is_alive() or game.now() >= float(memory.get("hunt_until", 0.0)):
		npc = game.horde.nearest_zombie(player.feet())
		memory["hunt_target"] = npc
		memory["hunt_until"] = game.now() + 1.5

	if npc == null:
		return false

	_walk_to(player, command, npc.position(), memory)
	return true

## Anything it wants within `zz_bot_loot_reach`, else a stocked cache it is not already standing at.
func _loot(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	if _pick_up(player, command, memory, game.config.bot_loot_reach):
		return true

	var best := Vector3.INF
	var best_gap := INF
	var feet: Vector3 = player.feet()

	for at: Vector3 in _caches_with_loot():
		var gap := at.distance_to(feet)

		if gap > 4.0 and gap < best_gap:
			best = at
			best_gap = gap

	if best == Vector3.INF:
		return false

	_walk_to(player, command, best, memory)
	return true

## Stands behind the choke on the horde's route, unless few infected are left: then nobody camps.
func _hold_choke(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	if game.horde.infected_left() <= game.config.stuck_low_count:
		return false

	var post := _clear_of_humans(player, _hold_of(player))

	var feet: Vector3 = player.feet()
	if Vector2(post.x - feet.x, post.z - feet.z).length() > 2.0:
		_walk_to(player, command, post, memory)

	return true

## Goes to the weakest teammate it is not already beside (a downed one is answered earlier in the decision).
func _support(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	var best = null
	var best_health := INF
	var best_at := Vector3.ZERO
	var feet: Vector3 = player.feet()

	if _native_team:
		var row: int = game.survivors_lane.weakest(player, feet)
		if row < 0 or _roster_feet[row].distance_to(feet) <= game.config.bot_follow_near:
			return false
		_walk_to(player, command, _roster_feet[row], memory)
		return true

	var team := _team()
	var feet_of := _team_feet(team)
	var standing := _team_standing(team)

	for i in team.size():
		var other := team[i]

		if standing[i] == 0 or other == player:
			continue

		var at := feet_of[i]
		var h: float = other.health_fraction() + at.distance_to(feet) * 0.002

		if h < best_health:
			best = other
			best_health = h
			best_at = at

	if best == null or best_at.distance_to(feet) <= game.config.bot_follow_near:
		return false

	_walk_to(player, command, best_at, memory)
	return true

## Walks the map's posts (or its spawns) one after another: always somewhere to go.
func _scout(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	var goal: Vector3 = memory.get("scout_goal", Vector3.INF)
	var here: Vector3 = player.feet()

	if goal == Vector3.INF or Vector2(goal.x - here.x, goal.z - here.z).length() < 3.0:
		goal = _scout_goal(here)
		memory["scout_goal"] = goal

	if goal == Vector3.INF:
		return false

	_walk_to(player, command, goal, memory)
	return true

func _scout_goal(here: Vector3) -> Vector3:
	var places: Array[Vector3] = []

	for p in game.horde.usable_posts() if game.horde != null else game.map_doc.get("posts", []):
		places.append(ZzMapDoc.v3(p))

	for p in game.map_doc.get("caches", []):
		places.append(ZzMapDoc.v3(p))

	var spawns: Array = (game.map_doc.get("spawns", {}) as Dictionary).get("survivors", [])

	for sp: Dictionary in spawns:
		places.append(ZzMapDoc.v3(sp["at"]))

	var far: Array[Vector3] = []

	for p in places:
		if Vector2(p.x - here.x, p.z - here.z).length() > 12.0:
			far.append(p)

	if far.is_empty():
		return Vector3.INF

	return far[_rng.randi_range(0, far.size() - 1)]


# Holding a survival map

var _spawn_posts: Dictionary = {}

## This stand-in's post: the map's posts shared out by seat (its place among the stand-ins,
## sorted by id, so it does not change while it plays), a ring round the post when there are
## more stand-ins than posts. The spawns when the map has no posts.
func _post_of(player) -> Vector3:
	var posts: Array = game.horde.usable_posts() if game.horde != null else game.map_doc.get("posts", [])

	if posts.is_empty():
		var key := [game.map.get_instance_id(), _seat(player)]

		# spawn() probes the physics world and scans the map's entities (~3 ms): a start does not move.
		if not _spawn_posts.has(key):
			_spawn_posts[key] = (game.map.spawn("survivors", key[1]) as Array)[0]

		return _spawn_posts[key]

	var seat := _seat(player)
	var at := ZzMapDoc.v3(posts[seat % posts.size()])
	var lap := seat / posts.size()

	if lap > 0:
		var angle := float(lap) * 2.39996
		at += Vector3(cos(angle), 0.0, sin(angle)) * 1.4

	return at

## Where this stand-in stands: behind a choke on the horde's route when the map has been
## annotated (`zz_bot_hold_chokes`), falling back along the route when that choke is overrun,
## and its post when not. The post still says which barricade it mends.
func _hold_of(player) -> Vector3:
	var horde: Variant = game.horde

	if horde != null and game.config.bot_hold_chokes and horde.notes.is_ready():
		var at: Vector3 = horde.notes.hold_for(_seat(player))

		if at != Vector3.INF:
			return at

	return _post_of(player)

func _hold_post(player, command: GSFpsCommand, memory: Dictionary) -> void:
	var post := _clear_of_humans(player, _hold_of(player))
	# Close enough to the post to stand still, unless that is a person's elbow: then on to the cleared spot.
	var feet: Vector3 = player.feet()
	var slack := 2.0 if _clear_of_humans(player, feet) == feet else 0.5

	if Vector2(post.x - feet.x, post.z - feet.z).length() > slack:
		_walk_to(player, command, post, memory)

## Mends the weakest barricade near its post when nothing is in sight: walks to its inside face
## and holds E until it is whole. A broken one is rebuilt first.
func _mend(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	var list: Array = game.map_doc.get("barricades", [])

	if list.is_empty():
		return false

	var post := _post_of(player)
	var best := int(memory.get("mend", -1))

	# Which barricade is chosen twice a second, not every tick: the walk there is every tick.
	if game.now() >= float(memory.get("mend_until", -1.0)):
		best = _barricade_to_tend(list, post)
		memory["mend"] = best
		memory["mend_until"] = game.now() + 0.5
	elif best >= 0 and (best >= list.size() or _needs_mending(list[best]) < 0.0):
		best = -1

	if best < 0:
		return false

	if game.barricade_to_mend(player) == best:
		var box: AABB = game.map.barricade_bounds(str((list[best] as Dictionary)["id"]))
		_aim(player, command, box.get_center())
		# Held through a mend, let go for a tick between: a mend starts on the press, and a key
		# held from the last one is no press.
		if player.using == &"repair" or game.current_tick() % 4 != 0:
			player.actions |= ZzNetCommand.ACT_USE
		return true

	# Its inside face: the nearest point of the box to the post, a metre back toward the post.
	var box: AABB = game.map.barricade_bounds(str((list[best] as Dictionary)["id"]))
	var face := Vector3(clampf(post.x, box.position.x, box.end.x), 0.0, clampf(post.z, box.position.z, box.end.z))
	var back := post - face
	back.y = 0.0
	var stand := face + (back.normalized() * 1.1 if back.length() > 0.1 else Vector3.ZERO)
	_walk_to(player, command, stand, memory)
	return true

## The weakest barricade near [param post] that wants mending (broken, or under three
## quarters), as its index; -1 for none.
func _barricade_to_tend(list: Array, post: Vector3) -> int:
	var best := -1
	var best_score := INF

	for i in list.size():
		var share := _needs_mending(list[i])

		if share < 0.0:
			continue

		var box: AABB = game.map.barricade_bounds(str((list[i] as Dictionary)["id"]))
		var gap := box.get_center().distance_to(post)

		if gap > 22.0:
			continue

		var score := gap + share * 20.0

		if score < best_score:
			best = i
			best_score = score

	return best

## How whole a barricade is (0 broken .. 0.75), or -1 when it does not want mending.
func _needs_mending(entry: Dictionary) -> float:
	var held: Dictionary = game.barricades.get(str(entry["id"]), {})

	if held.is_empty():
		return -1.0

	var share := float(held["health"]) / maxf(float(held["max"]), 1.0)

	# Being torn at: a mend would be refused, and whoever stood there would be the one in reach.
	if game.barricade_torn(str(entry["id"])):
		return -1.0

	if not bool(held["intact"]):
		return 0.0

	return share if share <= 0.75 else -1.0

## In a breather, short of ammunition, a medkit or a primary: to the nearest cache that has
## something on it.
func _restock(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	if game.survival == null or game.survival.waves == null or game.loot == null \
			or game.survival.waves.stage != GSNpcDirectorWaves.Stage.QUIET:
		return false

	# The opening quiet is for taking the chokes: the caches are stocked then too (the player
	# has something to find), but a stand-in without a primary walking off to them left the
	# chokes empty when wave 1 came (headless_nav). They restock from the first breather on.
	if game.survival.waves.index <= 1:
		return false

	var wants: bool = _low_on_ammo(player) or player.medkits == 0 \
		or (player.weapons != null and player.weapons.arsenal != null and not _has_primary(player))

	if not wants:
		return false

	var best := Vector3.INF
	var best_gap := 70.0
	var feet: Vector3 = player.feet()

	for at: Vector3 in _caches_with_loot():
		var gap := at.distance_to(feet)

		if gap < best_gap:
			best = at
			best_gap = gap

	if best == Vector3.INF:
		return false

	_walk_to(player, command, best, memory)
	return true

## Cache positions with something on them: once per drive, not once per stand-in that wants one.
func _caches_with_loot() -> Array:
	if _roster_live and _stocked_caches != null:
		return _stocked_caches

	var found: Array = []

	for raw: Array in game.map_doc.get("caches", []):
		var at := ZzMapDoc.v3(raw)

		for id: int in game.loot.entries:
			if (game.loot.position_of(id) as Vector3).distance_to(at) < 1.6:
				found.append(at)
				break

	if _roster_live:
		_stocked_caches = found

	return found

func _follow(player, command: GSFpsCommand, memory: Dictionary) -> void:
	var leader = _leader(player)

	if leader == null or leader == player:
		var goal := _route_goal(player)
		if goal != Vector3.INF:
			_walk_to(player, command, goal, memory)
		return

	var gap: float = leader.feet().distance_to(player.feet())

	if gap > game.config.bot_follow_far or (gap > game.config.bot_follow_near and leader.controller.state.horizontal_speed() > 1.0):
		_walk_to(player, command, leader.feet(), memory)

## Whom to keep up with: the human furthest along, or, with no humans, the bot furthest along —
## which is how a team of stand-ins walks a map at all.
func _leader(player):
	var flow = game.horde.director.flow if game.horde != null and game.horde.director != null else null
	var shared: bool = _roster_live and flow != null and flow.has_route()

	if shared and _shared_leader != null:
		return _shared_leader

	var best = null
	var best_flow := -INF
	var humans := false

	var team := _team()
	var feet_of := _team_feet(team)
	var standing := _team_standing(team)

	for i in team.size():
		if standing[i] != 0 and not team[i].is_bot:
			humans = true
			break

	var routed: bool = flow != null and flow.has_route()
	var mine: Vector3 = player.feet()

	for i in team.size():
		var other := team[i]

		if standing[i] == 0 or (humans and other.is_bot):
			continue

		var f: float = flow.flow_of(feet_of[i]) if routed else -feet_of[i].distance_to(mine)

		if best == null or f > best_flow:
			best = other
			best_flow = f

	if shared:
		_shared_leader = best

	return best

## Where a leading stand-in walks: to the objective while there is one to do (and to stand by
## it while it is held), then on into the end area.
func _route_goal(player) -> Vector3:
	var doc: Dictionary = game.map_doc
	var ends: Array = (doc.get("areas", {}) as Dictionary).get("end", [])
	var index: int = game.current_objective()

	if index >= 0:
		return ZzMapDoc.v3(((doc["objectives"] as Array)[index] as Dictionary)["at"])

	if game.is_survival():
		var spawns: Array = (doc.get("spawns", {}) as Dictionary).get("survivors", [])
		return ZzMapDoc.v3((spawns[0] as Dictionary)["at"]) if not spawns.is_empty() else Vector3.INF

	if not ends.is_empty():
		return ZzMapDoc.area_box(ends[0]).get_center() - Vector3(0.0, ZzMapDoc.area_box(ends[0]).size.y * 0.5 - 0.2, 0.0)

	return Vector3.INF

## Works the current objective when the team is there: walks to it and holds E.
func _objective(player, command: GSFpsCommand, memory: Dictionary) -> bool:
	var index: int = game.current_objective()

	if index < 0 or game.objective_states[index] != &"waiting":
		return false

	var o: Dictionary = (game.map_doc["objectives"] as Array)[index]
	var at := ZzMapDoc.v3(o["at"])

	# Only once the leader is near it: a stand-in that ran ahead and started an alarm on its own
	# is a stand-in that killed the team.
	var leader = _leader(player)

	if leader != null and leader != player and leader.feet().distance_to(at) > 12.0:
		return false

	if player.eye_position().distance_to(at) <= float(o["radius"]) + 0.4:
		_aim(player, command, at)
		if o["kind"] == "use":
			player.actions |= ZzNetCommand.ACT_USE
		return true

	_walk_to(player, command, at, memory)
	return true

## Seconds a stand-in may want something (an item, a place) and not move or act before it is given another goal (`zz_bot_idle_seconds`).
func _watch_idle(player, command: GSFpsCommand, memory: Dictionary) -> void:
	var limit: float = game.config.bot_idle_seconds
	var here: Vector3 = player.feet()
	var anchor: Vector3 = memory.get("idle_at", Vector3.INF)
	var acting: bool = command.is_pressed(ZzNetCommand.BUTTON_FIRE) or player.using != &"" or player.shove_held \
		or not player.is_up() or player.is_pinned() or not player.carried.is_empty()
	var wants: bool = int(memory.get("pick", -1)) >= 0 or command.move.length() > 0.3

	if limit <= 0.0 or acting or not wants or anchor == Vector3.INF or here.distance_to(anchor) > game.config.bot_stuck_radius:
		memory["idle_at"] = here
		memory["idle_since"] = game.now()
		return

	if game.now() - float(memory["idle_since"]) < limit:
		return

	memory["idle_since"] = game.now()
	memory["idle_fixes"] = int(memory.get("idle_fixes", 0)) + 1
	memory["path"] = PackedVector3Array()
	var pick := int(memory.get("pick", -1))
	var how := "new goal"

	if pick >= 0 and game.loot != null:
		_give_up_pick(memory, game.loot, pick)
	elif ZzUnstick.relocate_player(player, _hold_of(player), command.yaw):
		how = "relocated"

	GSLog.info(CHANNEL, "a stand-in stood still wanting to move; given another goal", {
		"player": String(player.player_id), "at": str(here.snappedf(0.1)), "pick": pick, "how": how, "seconds": limit,
	})
