extends RefCounted

const ZzWeapons := preload("zz_weapons.gd")
const ZzThrowables := preload("zz_throwables.gd")
const ZzItemSlots := preload("zz_item_slots.gd")
const ZzLoot := preload("zz_loot.gd")
const ZzPickupPanel := preload("zz_pickup_panel.gd")

## Weapons lying in the world, thrown with the drop key (Q) or left by the dead: gs-weapon's
## [GSWeaponDrops] under `sv_weapon_drop*`, with the survivor's hands and carry rules as the hooks.
## An empty slot in reach takes a drop (so weight and quota still apply); a full slot swaps.

const CHANNEL := "zz.weapon_layer"

## Slot 1 is the melee weapon, which a survivor never puts down.
const KEEP_SLOTS: Array[int] = [1]

## The weapon a throw takes out of the hand, and the damage of a hit (a zombie has hundreds of health at most).
const KNIFE_WEAPON := &"zz_knife"
const KNIFE_DAMAGE := 120.0

var rules := GSWeaponDropRules.new()
var drops: GSWeaponDrops = null
## The aim key throws the knife in hand ([GSWeaponKnives], `zz_knife_throw*`). A thrown knife is a
## weapon like any other, so it hurts what the horde is made of: the default is a hard hit, not a kill.
var knives: GSWeaponKnives = null
var knife_rules: Dictionary = GSWeaponKnives.DEFAULT_RULES.duplicate()
## Entity ids whose aim key was last handed to [member knives] down.
var _aim_sent: Dictionary = {}
## Entity ids whose drop key was last stepped released: stepping a released key again changes nothing,
## and [method GSWeaponDropKey.step] resolves the drop rules first (about 80 us a call), so it is skipped.
var _drop_up: Dictionary = {}
## Each survivor's use key, by entity id (kept here, not as a meta on the game read and written per tick).
var _use_keys: Dictionary[int, GSWeaponUseKey] = {}
var _use_held: Dictionary[int, bool] = {}
var game = null


func _init(p_game: Object) -> void:
	game = p_game


## Builds the layer under the game (both sides: the server simulates, a client draws what it is told).
func build() -> void:
	if drops != null:
		return
	drops = GSWeaponDrops.new()
	drops.name = "WeaponDrops"
	rules.auto_pickup = true
	drops.rules = rules
	drops.is_authority = game.authoritative
	drops.draws = DisplayServer.get_name() != "headless"
	drops.collision_mask = game.ragdoll_rules.collision_mask
	drops.keep_slots = KEEP_SLOTS
	drops.look_of = _look
	game.add_child(drops)
	if drops.is_authority:
		drops_warming = true
		_warm_drops(drops)
	_build_knives()
	if not drops.is_authority:
		var panel := ZzPickupPanel.new()
		panel.name = "PickupPanel"
		panel.game = game
		game.add_child(panel)


## Bodies parked per offered weapon by [method _warm_drops]: a death drops what the survivor held, and
## deaths come together (a down wave), so one spare left the next drop building its model in the tick.
const DROP_POOL_DEPTH := 2
## Milliseconds a frame [method _warm_drops] may spend building bodies.
const DROP_WARM_SLICE_MSEC := 3
## True from [method build] on the server until [method _warm_drops] has parked every offered weapon's
## bodies (and so loaded their models into the model cache: most of a round start's static memory).
var drops_warming := false


## Parks drop bodies for every offered weapon a slice a frame, so a death or a throw takes a built body
## instead of building a RigidBody3D and its model inside the tick (133 ms on zz_stadium). Ends when the layer leaves the tree.
func _warm_drops(layer: GSWeaponDrops) -> void:
	var ids: Array[StringName] = []  # perf-lint: allow alloc once at build
	for def: GSWeaponDef in ZzWeapons.offered_defs():
		ids.append(def.id)
	var next := 0
	while next < ids.size():
		await layer.get_tree().process_frame
		if not is_instance_valid(layer) or not layer.is_inside_tree() or layer != drops:
			drops_warming = false
			return
		var until := Time.get_ticks_msec() + DROP_WARM_SLICE_MSEC
		while next < ids.size() and Time.get_ticks_msec() < until:
			layer.prewarm(ids[next], DROP_POOL_DEPTH)
			next += 1
	drops_warming = false


func _build_knives() -> void:
	knife_rules["damage"] = KNIFE_DAMAGE
	knives = GSWeaponKnives.new()
	knives.name = "Knives"
	knives.rules = knife_rules
	knives.weapon_id = KNIFE_WEAPON
	knives.is_authority = game.authoritative
	knives.draws = DisplayServer.get_name() != "headless"
	knives.tick_rate = game.tick_rate
	knives.player_for = func(entity: int) -> Object: return game.player_for_entity(entity)
	knives.player_ids = func() -> Array:
		var ids: Array = []
		for player in game.players.values():
			ids.append(player.entity_id)
		return ids
	knives.look_of = _look
	game.add_child(knives)


## A new round: whatever lay about goes.
func clear() -> void:
	if drops != null:
		drops.clear()
	if knives != null:
		knives.clear()


## The aim key before the survivor's weapons simulate: a knife in hand leaves it (no protection of
## any kind: a thrown knife hurts whoever the game's damage rules let it hurt).
func knife_input(player, command: GSWeaponCommand) -> void:
	var down := command.is_pressed(GSWeaponCommand.BUTTON_AIM)
	# Only a press throws; a released key the knives last saw released changes nothing there.
	if not down and not _aim_sent.has(player.entity_id):
		return
	if knives == null or not knives.is_authority or not _free(player):
		return
	if down:
		_aim_sent[player.entity_id] = true
	else:
		_aim_sent.erase(player.entity_id)
	var before := knives.count()
	knives.input(player.entity_id, player, command)
	if knives.count() != before:
		player.wanted_slot = player.weapons.arsenal.current_slot()


## Every tick, after everybody moved.
func knife_tick(tick: int, delta: float) -> void:
	if knives == null or not knives.is_authority:
		return
	knives.combat = game.combat
	knives.tick(tick, delta)


func _look(weapon_id: StringName) -> Node3D:
	var art: Variant = ZeeWeaponArtTable.table().get(ZzWeapons.resolve(weapon_id))
	if not (art is ZeeWeaponArt):
		return null
	var model := ZeeWorldModel.new()
	var _drawn := model.equip(art as ZeeWeaponArt)
	return model


## Whether [param player] may handle a weapon now.
func _free(player) -> bool:
	return drops != null and drops.is_authority and player.weapons != null and player.weapons.arsenal != null \
		and player.is_alive() and not player.is_down() and not player.is_held()


## The drop key tapped once: the weapon in hand goes along the aim when `sv_weapon_drop_key_hold` is 0. True if one left.
func throw(player) -> bool:
	var thrown := drop_key(player, true, 0.0)
	var _released := drop_key(player, false, 0.0)
	return thrown


## The player's drop key, every tick: a press throws the weapon in hand along the aim at once, or once the key has been
## held for `sv_weapon_drop_key_hold`. True if one left.
func drop_key(player, pressed: bool, delta: float) -> bool:
	if not _free(player):
		reset_key(player)
		return false
	if not pressed and _drop_up.has(player.entity_id):
		return false
	if pressed:
		_drop_up.erase(player.entity_id)
	else:
		_drop_up[player.entity_id] = true
	var keys: Dictionary = game.get_meta(&"drop_keys", {})
	game.set_meta(&"drop_keys", keys)
	var key: GSWeaponDropKey = keys.get(player.entity_id)
	if key == null:
		key = GSWeaponDropKey.new()
		keys[player.entity_id] = key
	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	var id := key.step(drops, arsenal, player.eye_position(), player.aim_direction(), player.entity_id,
		pressed, delta, player.class_def, player.controller.state.velocity)
	if id == 0:
		return false
	player.wanted_slot = arsenal.current_slot()
	GSLog.debug(CHANNEL, "threw", {"player": String(player.player_id), "drop": id})
	return true


## The backpack's two commands: [param drop] throws [param weapon_id] out, else it comes to hand and to the
## front of its slot. Whoever asks selects that slot too, or their next command switches away again.
## A kit ([constant ZzItemSlots.ITEMS]) can only be dropped.
func gear(player: Object, weapon_id: StringName, drop: bool) -> bool: # hot-script: a backpack command
	if drop and ZzItemSlots.ITEMS.has(weapon_id):
		return _drop_kit(player, weapon_id)
	if not _free(player) or player.cooking:
		return false
	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	for slot: int in arsenal.slots():
		var held: Array[GSWeaponSlot] = arsenal.weapons_in(slot)
		if not held.any(func(w: GSWeaponSlot) -> bool: return w.id() == weapon_id):
			continue
		if drop and KEEP_SLOTS.has(slot):
			return false
		arsenal.bring_to_hand(slot)
		for i in held.size():
			if arsenal.current().id() == weapon_id:
				break
			var _cycled := arsenal.cycle_slot(game._tick)
		player.wanted_slot = slot
		if not drop:
			return true
		return drops.throw(arsenal, player.eye_position(), player.aim_direction(), player.entity_id,
			player.class_def, player.controller.state.velocity) != 0
	return false


## Puts one med kit or bottle of pills on the floor, where E picks it up like any other.
func _drop_kit(player: Object, item: StringName) -> bool: # hot-script: a backpack command
	var kit := item == ZzItemSlots.MEDKIT
	if not _free(player) or game.loot == null or player.using != &"" or ZzItemSlots.count(player, item) <= 0:
		return false
	if kit:
		player.medkits -= 1
	else:
		player.pills -= 1
	var _laid: int = game.loot.add(ZzLoot.MEDKIT if kit else ZzLoot.PILLS, item, player.global_position, game.config.drop_despawn_seconds)
	return true


## Forgets a hold in progress: call on death, respawn and disconnect.
func reset_key(player) -> void:
	var keys: Dictionary = game.get_meta(&"drop_keys", {})
	var key: GSWeaponDropKey = keys.get(player.entity_id)
	if key != null:
		key.reset()


## Every tick: an empty slot takes a drop in reach.
func take(player) -> void:
	if drops == null or drops.count() == 0 or not _free(player):
		return
	var at: Vector3 = player.feet() + Vector3.UP * 0.5
	var _taken := drops.take_for(player.weapons.arsenal, at, player.entity_id, player.class_def)


## The use key (E) on a dropped weapon in view, by [GSWeaponUseKey]'s shared rules.
## True while the key belongs to the weapon, so the caller leaves loot and objectives alone.
func use_key(player, held: bool, delta: float) -> bool: # hot-script: only while a weapon lies on the ground
	if drops == null or drops.count() == 0 or not _free(player):
		return false
	var key: GSWeaponUseKey = _use_keys.get(player.entity_id)
	if key == null:
		key = GSWeaponUseKey.new()
		_use_keys[player.entity_id] = key
	if player.cooking:
		return false
	return ZzThrowables.use_drop(drops, key, player, held, delta, _use_held)


## Lets traced shots and splash push dropped weapons about (the trace is built after this layer).
func hook_shots() -> void:
	if drops == null or game.combat == null or not game.combat.trace is GSTrace:
		return
	var trace: GSTrace = game.combat.trace
	if trace.ray_observer.is_valid():
		return
	var layer := drops
	trace.ray_observer = func(from: Vector3, dir: Vector3, dist: float) -> void:
		if layer.count() == 0:
			return
		var found := layer.raycast(from, from + dir * dist)
		if not found.is_empty():
			var _pushed := layer.hit(int(found["id"]), found["point"], dir, 3.0)
	trace.sphere_observer = func(centre: Vector3, radius: float) -> void:
		if layer.count() > 0:
			var _n := layer.blast(centre, radius, 8.0)


## Called as [param player] dies, before the arsenal is disabled (a dead arsenal gives up nothing).
func drop_dead(player) -> void: # hot-script: once per death
	ZzThrowables.drop_armed(game, player)
	if drops == null or not drops.is_authority or player.weapons == null or player.weapons.arsenal == null:
		return
	var at: Vector3 = player.feet() + Vector3.UP
	var _gun := drops.drop_dead(player.weapons.arsenal, at, player.controller.state.velocity * 0.5 + player.aim_direction() * 0.5 + Vector3.UP * 2.0,
		player.entity_id, player.class_def)


## Whether a death leaves a real weapon, so the client skips its look-alike prop.
func on_death() -> bool:
	return drops != null and rules.enabled and rules.on_death
