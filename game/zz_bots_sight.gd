extends "zz_bots_base.gd"

## What a stand-in sees: the threat it picks among the zombies in sight, the points it aims at, and the crowd round it.

## The most dangerous zombie this bot can see: a special within reach first, then the nearest. Scored first, looked at in
## order, and the first one seen wins, since a sight line is a raycast and testing a crowd of forty would cast forty a tick.
## Asked again only every few ticks while the one it has is alive.
func _threat(player) -> GSNpcInstance:
	if game.horde == null:
		return null

	var memory := _memory(player)

	if player.flashed:
		memory["threat"] = null
		return null

	var held: Variant = memory.get("threat")

	# Nobody in sight is an answer too: kept as long as a sighting is.
	if game.current_tick() < int(memory.get("threat_until", 0)) \
			and (held == null or (held is GSNpcInstance and (held as GSNpcInstance).is_alive())):
		return held

	var eye: Vector3 = player.eye_position()
	var horde: Variant = game.horde

	var feet: Vector3 = player.feet()

	if horde.threat_is_native():
		return _threat_native(player, memory, feet, eye)

	var near: Array = horde.zombies_near(feet, game.config.bot_sight)
	# Sorted as one packed key (millimetres above, the index below) rather than with a lambda,
	# which was a script call per comparison: six thousand a frame at wave 7.
	var keys := PackedInt64Array()
	var calm_radius: float = game.config.bot_calm_radius
	var close_sq := calm_radius * calm_radius
	var calm := true

	for i in near.size():
		var npc: GSNpcInstance = near[i]

		if calm and npc.position().distance_squared_to(feet) < close_sq:
			calm = false

		# The sleeper is left alone unless she is up.
		if npc.def.id == ZzNpcs.SLEEPER and npc.brain != null and str(npc.brain.get(&"state")) == "sitting":
			continue

		var score := _aim_point(npc).distance_to(eye)

		if ZzNpcs.is_special(npc.def.id):
			score -= 12.0

		keys.append((int((score + 64.0) * 1000.0) << 12) | i)

	keys.sort()
	var best: GSNpcInstance = null

	# The ten it would rather shoot, at most: past those, a crowd behind a wall is a crowd
	# behind a wall.
	for n in mini(keys.size(), 10):
		var npc: GSNpcInstance = near[keys[n] & 0xFFF]
		if _sees_from(player.flashed, eye, _aim_point(npc)) or _sees_from(player.flashed, eye, _head_point(npc)):
			best = npc
			break

	return _threat_noted(player, memory, best, calm)

# native-twin: GSSimBotThreat.pick
## [method _threat] off gs-sim: the ranking of the crowd and the sight rays down it, in one call for a stock look.
func _threat_native(player, memory: Dictionary, feet: Vector3, eye: Vector3) -> GSNpcInstance:
	var horde: Object = game.horde
	var ray := _stock_ray()

	if ray != null:
		var row: int = horde.threat_native.pick(horde.crowd, feet, eye, game.config.bot_sight,
				game.config.bot_calm_radius, ray, horde.senses)
		horde.threat_calm = horde.threat_native.calm()
		var seen: GSNpcInstance = horde.crowd_npc(row) if row >= 0 else null

		# One gone since the grid was built is passed over by the ranked walk below.
		if seen == null or seen.is_alive():
			return _threat_noted(player, memory, seen, horde.threat_calm)

	var best: GSNpcInstance = null

	for npc: GSNpcInstance in horde.ranked_threats(feet, eye, game.config.bot_sight, game.config.bot_calm_radius):
		if _sees_from(player.flashed, eye, _aim_point(npc)) or _sees_from(player.flashed, eye, _head_point(npc)):
			best = npc
			break

	return _threat_noted(player, memory, best, horde.threat_calm)

# hot-script: one question a look
## The bound ray for [method _threat_native]'s one call; null where part of the look is a mod's or a setting's (a bots
## or game script of its own, other senses, script sight) or gs-sim predates the pick.
func _stock_ray() -> Object:
	var horde: Object = game.horde
	var world: World3D = game.get_world_3d()  # perf-lint: allow singleton_lookup once a look, for the one native pick

	# An older gs-sim has no pick.
	var picks: bool = horde.threat_native.has_method(&"pick")  # perf-lint: allow dynamic_call once a look, not per zombie

	if world == null or not game.config.native_sight or not picks \
			or not (get_script() as Script).resource_path.ends_with("/zz_bots.gd") \
			or not (game.get_script() as Script).resource_path.ends_with("/zz_game.gd") \
			or (horde.senses != null and horde.senses.get_script() != GSNpcSenses):
		return null

	return game.sight_rays.bound(world.direct_space_state, game.world_mask())  # perf-lint: allow singleton_lookup once a look, for the one native pick

## Keeps [param best] as [param player]'s threat for a few ticks, and whether nothing was near.
func _threat_noted(player, memory: Dictionary, best: GSNpcInstance, calm: bool) -> GSNpcInstance:
	memory["threat"] = best
	# Staggered by the stand-in's own seat, so a dozen do not all look on the same tick.
	memory["threat_until"] = game.current_tick() + 3 + (hash(String(player.player_id)) & 1)
	memory["calm_until"] = int(memory["threat_until"]) if calm and best == null else 0
	return best

## True while the last look found nothing in sight and no zombie within `bot_calm_radius`.
func is_calm(player) -> bool:
	return game.current_tick() < int(_memory(player).get("calm_until", 0))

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

func _crowd_within(player, reach: float) -> int:
	if game.horde == null:
		return 0

	if game.horde.threat_is_native():
		return game.horde.commons_near(player.feet(), reach)

	var n := 0

	for npc in game.horde.zombies_near(player.feet(), reach):
		if npc.is_alive() and npc.def.id == ZzNpcs.COMMON:
			n += 1

	return n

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

## Whether another survivor stands in the line from [param player]'s eye to [param at].
##
## Tested against hitboxes, not middles (past the target, by angle); a friend holding the eye is skipped. Nobody is in the way at `mp_teammate_passthrough` 2.
func _friend_in_the_way(player: ZzPlayer, at: Vector3) -> bool:
	var level := _pass_through_level()

	if level >= GSDamageRules.PASS_THROUGH_ALWAYS:
		return false

	var eye: Vector3 = player.eye_position()

	if _round_passes_bodies(player):
		at = eye + (at - eye).normalized() * (eye.distance_to(at) + game.config.bot_penetration_reach)

	var reach := eye.distance_to(at)
	var cone := tan(deg_to_rad(game.config.bot_friend_cone_degrees))
	var flies := _held_range(player)
	var far_cone := deg_to_rad(game.config.bot_friend_far_cone_degrees)

	if _native_team:
		var rows: PackedInt32Array = game.survivors_lane.on_line(player, eye, at, game.config.bot_friend_clearance, flies, far_cone, cone)
		for i in range(0, rows.size(), 2):
			var bits := rows[i + 1]
			var middle := _roster_feet[rows[i]] + Vector3(0.0, 0.9, 0.0)
			if bits & Lane.HIT or (bits & Lane.FAR and game.clear_between(eye, middle)):
				return true
			if bits & Lane.CLOSE and _hitbox_on_line(_roster[rows[i]], middle, eye, at, cone, level):
				return true
		return false

	for other in _team():
		if other == player or not other.is_alive() or other.watching:
			continue

		var middle: Vector3 = other.feet() + Vector3(0.0, 0.9, 0.0)
		var off := Geometry3D.get_closest_point_to_segment(middle, eye, at).distance_to(middle)

		# Only somebody between the gun and the target, not behind either.
		if (middle - eye).dot(at - eye) > 0.0 and middle.distance_to(eye) <= reach and off < game.config.bot_friend_clearance:
			return true

		# Past the target the shot still flies: recoil lifts it over the zombie and into a friend down the street.
		var away := middle.distance_to(eye)

		if away > reach and away < flies and (middle - eye).angle_to(at - eye) < far_cone and game.clear_between(eye, middle):
			return true

		# Nowhere near the line: no hitbox of theirs can be on it. A dozen stand-ins each
		# testing every friend's every hitbox every shot was most of what they cost.
		if off > 2.5 + reach * cone:
			continue

		if _hitbox_on_line(other, middle, eye, at, cone, level):
			return true

	return false


## Whether [param other]'s hitboxes, their middle at [param middle], are on the line from [param eye] to [param at].
func _hitbox_on_line(other: ZzPlayer, middle: Vector3, eye: Vector3, at: Vector3, cone: float, level: int) -> bool:
	var set_node: GSHitboxSet = other.hitboxes

	if set_node == null or not is_instance_valid(set_node):
		return false

	# A friend this close, holding the muzzle or not: the command fires a few ticks after this decision, and a stand-in that
	# walks on in between has the friend at its muzzle by then (23 damage in headless_run, a friend 0.19 m away).
	if Vector2(middle.x - eye.x, middle.z - eye.z).length() < FRIEND_NEAR:
		return true

	if level >= GSDamageRules.PASS_THROUGH_AT_MUZZLE and _holds_muzzle(set_node, eye):
		return false

	for box in set_node.hitboxes():
		if not box.enabled:
			continue

		var half := maxf(0.0, box.height * 0.5 - box.radius) if box.shape == GSHitbox.Shape.CAPSULE else 0.0
		var low: Vector3 = box.global_transform * Vector3(0.0, -half, 0.0)
		var high: Vector3 = box.global_transform * Vector3(0.0, half, 0.0)
		var near := Geometry3D.get_closest_points_between_segments(eye, at, low, high)
		var along: float = eye.distance_to(near[0])

		if near[0].distance_to(near[1]) < box.radius + 0.1 + along * cone:
			return true

	return false
