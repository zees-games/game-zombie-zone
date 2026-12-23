extends "zz_bots_steer.gd"

const ZzWeaponLayer := preload("zz_weapon_layer.gd")

# The stand-ins' pickups and arms: what loot and dropped weapons they want and walk to, which carried gun they
# hold and when its trigger may go. [code]zz_bots.gd[/code] decides when.


## The slots a primary or heavy gun goes in, worked out once: asked every tick by every
## stand-in, the weapon tables are too long to walk each time.
var _primary_slots: Array[int] = []

## Auto up close, burst mid range, semi far; assign `_fire_modes.rule` to change it.
var _fire_modes := GSBotFireMode.new()

const MODE_NAMES := {GSWeaponDef.Fire.AUTO: "auto", GSWeaponDef.Fire.SEMI: "semi", GSWeaponDef.Fire.BURST: "burst"}

func _has_primary(player: ZzPlayer) -> bool:
	if _primary_slots.is_empty():
		for id in ZzWeapons.ids_of(&"primary") + ZzWeapons.ids_of(&"heavy"):
			var def: GSWeaponDef = ZzWeapons.def_of(id)
			if def != null and not _primary_slots.has(def.slot):
				_primary_slots.append(def.slot)

	for slot: int in _primary_slots:
		if player.weapons.arsenal.has_slot(slot):
			return true

	return false


## A semi-automatic weapon fires on the press, not while held: the trigger is let go every
## other few ticks, or a stand-in with a pistol fires once and then holds a dead trigger.
func _pulse_trigger(player: ZzPlayer, command: GSFpsCommand) -> void:
	if not command.is_pressed(ZzNetCommand.BUTTON_FIRE) or player.weapons == null:
		return

	var def: GSWeaponDef = player.weapons.current_def()
	var threat: Variant = _memory(player).get("threat")
	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	if def != null and threat is GSNpcInstance and def.allowed_fire_modes().size() > 1 and not arsenal.is_switching():
		var names := PackedStringArray()
		for m in def.allowed_fire_modes():
			names.append(MODE_NAMES[m])
		var want := _fire_modes.pick(player.feet().distance_to((threat as GSNpcInstance).position()), names)
		if want != "":
			var _set := arsenal.set_fire_mode(GSWeaponDef.fire_mode_named(want))

	var mode := arsenal.fire_mode()
	if def != null and mode != GSWeaponDef.Fire.AUTO and (game.current_tick() % 6) >= 3:
		command.set_button(ZzNetCommand.BUTTON_FIRE, false)


## Fires only once it has had its reaction time on this target, with its view on its aim and
## in bursts at range ([GSBotAim.trigger]), and never through a friend.
func _fire_ok(player: ZzPlayer, memory: Dictionary, npc: GSNpcInstance) -> bool:
	var aim: GSBotAim = memory["aim"]
	if player.flashed or aim.target_id != npc.instance_id:
		return false
	var held: GSWeaponDef = player.weapons.current_def() if player.weapons != null else null
	if held != null and ZzWeapons.explosive(held.id) and npc.position().distance_to(player.feet()) < game.config.bot_blast_safe:
		return false
	var at: Vector3 = memory["target_at"] if memory.get("target_at", Vector3.INF) != Vector3.INF else _aim_point(npc)
	var eye: Vector3 = player.eye_position()
	if not aim.trigger(game.now(), eye.distance_to(at)):
		return false
	if _friend_in_the_way(player, at):
		return false
	aim.note_shot(eye, at, game.now())
	return true


## Picks up what it needs within a few metres: a medkit without one, pills, ammo when low, a box.
func _pick_up(player: ZzPlayer, command: GSFpsCommand, memory: Dictionary, reach: float = -1.0) -> bool:
	if reach < 0.0:
		reach = game.config.bot_pick_up_reach
	var loot: ZzLoot = game.loot

	if loot == null:
		return _pick_up_drop(player, command, memory, reach)

	var kept := int(memory.get("pick", -1))
	# An item taken on is kept until it is had, gone or `zz_bot_pick_up_give_up` seconds old: the path to
	# one 7 m away can lead off the other way, and re-judging by straight distance each tick
	# made the stand-in alternate between it and its post, standing still.
	if kept >= 0 and (not loot.entries.has(kept) or game.now() > float(memory.get("pick_until", 0.0))):
		_give_up_pick(memory, loot, kept)
		kept = -1

	# One given up on stays off the list for a while, and so does anything that lies where it lay.
	var ignoring: bool = game.now() < float(memory.get("pick_ignore_until", 0.0))
	var ignore_id: int = int(memory.get("pick_ignore", -1)) if ignoring else -1
	var ignore_at: Vector3 = memory.get("pick_ignore_at", Vector3.INF) if ignoring else Vector3.INF
	var best := _best_pick(player, loot, reach, kept, ignore_id, ignore_at)

	if best < 0:
		memory["pick"] = -1
		return _pick_up_drop(player, command, memory, reach)

	if best != kept:
		memory["pick"] = best
		memory.erase("pick_blocked")
		memory["pick_until"] = game.now() + game.config.bot_pick_up_give_up + maxf(reach - game.config.bot_pick_up_reach, 0.0) / 3.0

		# Nowhere to walk to it (a rail, a ledge, another level): leave it be at once, not after fifteen seconds of pushing at the nearest point.
		if not _can_walk_to(player, loot.position_of(best)):
			_give_up_pick(memory, loot, best)
			return false

	var at: Vector3 = loot.position_of(best)

	# A crate pushed or dropped onto another level since it was judged: judge again.
	if best == kept and at.distance_to(memory.get("pick_judged_at", at)) > 1.0 and not _can_walk_to(player, at):
		_give_up_pick(memory, loot, best)
		return false

	if best != kept or at.distance_to(memory.get("pick_judged_at", at)) > 1.0:
		memory["pick_judged_at"] = at

	var eye: Vector3 = player.eye_position()
	var in_reach: bool = eye.distance_to(at) <= game.config.use_reach

	# In reach through a wall or a rail is not in reach: the game's use needs a clear line, and a stand-in that stopped here pressed E at it for good. The clock keeps running while it hops about, and stops only when the line is seen clear.
	if in_reach:
		if game.clear_between(eye, at + Vector3(0.0, 0.35, 0.0)):
			memory.erase("pick_blocked")
		else:
			var since: float = memory.get("pick_blocked", game.now())
			memory["pick_blocked"] = since

			if game.now() - since > game.config.bot_pick_blocked_give_up:
				_give_up_pick(memory, loot, best)
				return false

			in_reach = false

	if in_reach:
		_aim(player, command, at + Vector3(0.0, 0.25, 0.0))
		player.actions |= ZzNetCommand.ACT_USE
		# A begin needs a fresh press, and a key held since a first press that missed (the view still turning) never gives another. Only a box that takes time to open is held, once begun.
		var holding: bool = loot.kind_of(best) == ZzLoot.BOX and player.using == &"loot"
		if not holding and game.current_tick() % 6 >= 3 and (game.config.bot_repress_use or loot.kind_of(best) != ZzLoot.BOX):
			player.actions &= ~ZzNetCommand.ACT_USE
	else:
		_walk_to(player, command, at, memory)

	return true


## The loot entry the stand-in should go for within [param reach] (the one it has taken on, while it still wants it),
## or -1. Skips [param ignore_id] and anything within 6.5 m of [param ignore_at].
func _best_pick(player: ZzPlayer, loot: ZzLoot, reach: float, kept: int, ignore_id: int, ignore_at: Vector3) -> int:
	var best := -1
	var best_gap := reach
	var feet: Vector3 = player.feet()

	if _native_team:
		for id: int in game.survivors_lane.picks(loot.entries, _human_feet, feet, reach, kept, ignore_id, ignore_at, float(_seat(player)), player.points):
			var e := loot.entries[id] as Dictionary
			var gap: float = (e["at"] as Vector3).distance_to(feet)
			if (gap > best_gap and id != kept) or (game.spawners != null and game.spawners.refusal(id, player) != "") or not _wants_loot(player, e):
				continue
			best = id
			best_gap = gap
			if id == kept:
				break
		return best

	for id: int in loot.entries:
		var e := loot.entries[id] as Dictionary
		var gap: float = (e["at"] as Vector3).distance_to(feet)

		if id == ignore_id or (e["at"] as Vector3).distance_to(ignore_at) < 6.5:
			continue

		if gap > best_gap and id != kept:
			continue

		# Whatever lies at a person's feet is theirs to take: a team of stand-ins crowding the start seat for it put a head in
		# their first-person camera (zz-look-model-survivors).
		if _clear_of_humans(player, e["at"] as Vector3).distance_squared_to(e["at"] as Vector3) > 0.0:
			continue

		# Shelf goods cost points: a stand-in that cannot pay would stand pressing use on it.
		if int(e.get("price", 0)) > player.points:
			continue

		# A shelf while the trader is closed refuses the press for good: standing at it is all that is left.
		if game.spawners != null and game.spawners.refusal(id, player) != "":
			continue

		var wanted := _wants_loot(player, e)

		if wanted and id == kept:
			best = id
			break

		if wanted:
			best = id
			best_gap = gap

	return best


## Whether the stand-in has a use for the loot entry [param e] (a kind it is short of, or lacks).
func _wants_loot(player: ZzPlayer, e: Dictionary) -> bool:
	match e["kind"]:
		ZzLoot.MEDKIT:
			return player.medkits == 0
		ZzLoot.PILLS:
			return player.pills == 0
		ZzLoot.DEFIB:
			return game.config.bot_defib and player.defibs == 0
		ZzLoot.AMMO:
			return _low_on_ammo(player)
		ZzLoot.BOX:
			return game.config.bot_open_boxes and (game.config.box_carry <= 0 or (game.boxes != null and game.boxes.can_carry(player)))
		ZzLoot.WEAPON, ZzLoot.THROWABLE:
			return _wants_weapon(player, e["item"])
	return false


## A thrown or dropped weapon (the weapon layer's drops) the stand-in wants, within [param reach]: walks to the nearest.
## The layer's own take hands it over once the stand-in stands at it, so no key is pressed.
func _pick_up_drop(player: ZzPlayer, command: GSFpsCommand, memory: Dictionary, reach: float) -> bool:
	var layer: ZzWeaponLayer = game.weapon_layer

	if layer == null or layer.drops == null or layer.drops.count() == 0 or player.weapons == null or player.weapons.arsenal == null:
		return false

	var at := Vector3.INF
	var best_gap := reach
	var feet: Vector3 = player.feet()

	for d: Dictionary in layer.drops.snapshot():
		var pos: Vector3 = (d["at"] as Transform3D).origin
		var gap := pos.distance_to(feet)

		if gap > best_gap or not _wants_weapon(player, StringName(d["state"]["id"])):
			continue

		best_gap = gap
		at = pos

	if at == Vector3.INF or not _can_walk_to(player, at):
		return false

	_walk_to(player, command, at, memory)
	return true


## Whether [param id] is better than what [param player] has in its slot: anything in an empty
## slot, a primary over a sidearm-only hand. A stand-in does not trade one rifle for another.
func _wants_weapon(player: ZzPlayer, id: StringName) -> bool:
	if player.weapons == null or player.weapons.arsenal == null:
		return true

	var def: GSWeaponDef = ZzWeapons.def_of(id)

	if def == null:
		return false

	var arsenal: GSWeaponArsenal = player.weapons.arsenal

	if not arsenal.has_slot(def.slot):
		return true

	# Same slot: only a clearly better gun, and never a launcher over a gun that can be fired at close range.
	return not ZzWeapons.explosive(id) and ZzWeapons.rating(id) > ZzWeapons.rating(arsenal.slot_at(def.slot).def.id) * game.config.bot_upgrade_ratio


## Which carried gun to hold against [param danger]: the best-rated that has rounds, a launcher only against a special
## or a brute that is far enough off not to catch its owner in the blast. Changes only for a clear gain, so a stand-in does not hop.
func _choose_slot(player: ZzPlayer, danger: GSNpcInstance) -> void:
	if player.weapons == null or player.weapons.arsenal == null or player.weapons.arsenal.is_switching() or player.weapons.arsenal.is_reloading():
		return

	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	var gap := danger.position().distance_to(player.feet())
	var big := danger.def.id != ZzNpcs.COMMON
	var held: GSWeaponSlot = arsenal.current()
	var best := -1
	var best_score := 0.0

	for slot_no: int in arsenal.slots():
		var slot := arsenal.slot_at(slot_no)
		var def := slot.def

		if def.tags.has(&"melee") or def.tags.has(&"thrown") or not _loaded(arsenal, slot):
			continue

		if ZzWeapons.explosive(def.id) and (gap < game.config.bot_blast_safe or not big):
			continue

		# One rocket is worth a long reload only against something big: a launcher in reach is the pick, whatever its rate says.
		var score: float = ZzWeapons.rating(def.id) * (game.config.bot_upgrade_ratio if slot == held else 1.0) + (game.config.bot_launcher_bonus if ZzWeapons.explosive(def.id) else 0.0)

		if score > best_score:
			best = slot_no
			best_score = score

	if best >= 0 and best != arsenal.current_slot():
		player.wanted_slot = best


func _loaded(arsenal: GSWeaponArsenal, slot: GSWeaponSlot) -> bool:
	return slot.magazine > 0 or slot.def.infinite_reserve or slot.def.ammo_type == &"" or arsenal.ammo().has(slot.def.ammo_type, 1)


func _low_on_ammo(player: ZzPlayer) -> bool:
	if player.weapons == null or player.weapons.arsenal == null:
		return false

	var arsenal: GSWeaponArsenal = player.weapons.arsenal

	for pool in arsenal.ammo().pools():
		if arsenal.ammo().count(pool) < arsenal.ammo().cap(pool) * 0.3:
			return true

	return false
