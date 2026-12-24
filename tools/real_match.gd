extends GSGameRealMatch

## Zombie Zone's real-match capture: res://game/zz.tscn offline with bots (gs-game's docs/real-match.md). The game has no map picker, so it plays the map it boots into.
## ZZ's weapons are the shared zee-gs-weapons pack; the clip is one stretch of play. The weapon-swap soak (REAL_MATCH_SOAK in
## real_match.conf, docs/real-match.md "Arms gate" in gs-game) arms the survivor on the server and swaps with the slot keys, the real path.

const ZzBindings := preload("../game/zz_bindings.gd")
const ZzWeapons := preload("../game/zz_weapons.gd")
const Deaths := preload("real_match_deaths.gd")
## The soak's weapons, one or two per slot (melee, sidearm, primary, heavy, thrown), as data names them: each resolves to the installed
## pack's weapon (ZzWeapons.resolve), and one the game cannot arm is left out.
const SWAP_WEAPONS := "knife,pistol,revolver,smg,rifle,shotgun,sniper,minigun,launcher,frag"
## Seconds to wait for the client's rig to take a weapon the server handed out. Time, not frames: headless frames are not throttled.
const SYNC_SECONDS := 1.0
## Seconds a slot key may take to bring its slot up (the held weapon's holster runs first).
const SWITCH_SECONDS := 2.0


func _scene() -> String:
	return "res://game/zz.tscn"


## `deaths` films bodies falling (real_match_deaths.gd); every other clip is play.
func _clip(item: String, clip: String) -> void:
	if clip == "deaths":
		var deaths := Deaths.new(self)
		await deaths.run(item)
	else:
		await super._clip(item, clip)


## ZZ has no map picker: --maps lays a map out through the game (menu background stills).
func _change_map(map_id: String, mode: String) -> GSResult:
	var g: Object = client.get("game")
	if map_id != "boot" and g != null and g.has_method(&"change_map_now"):
		return g.change_map_now(StringName(map_id))
	return await super._change_map(map_id, mode)


## Live once the map's navigation graph is built: the "Navigation regenerating" meter (and its HOLD ON banner) is a loading screen, not play.
func _is_live() -> bool:
	if not super._is_live():
		return false
	var g: Object = client.get("game")
	return g == null or not g.has_method(&"nav_percent") or int(g.nav_percent()) < 0


func _swap_weapons() -> PackedStringArray:
	var out := PackedStringArray()
	for w in SWAP_WEAPONS.split(","):
		var id := String(ZzWeapons.resolve(StringName(w)))
		if ZzWeapons.exists(StringName(id)) and not out.has(id):
			out.append(id)
	return out


## Arms [param me] on the server when the client's rig lacks [param weapon] (the game's own arm, as a box or the shop does), then presses
## its slot key until the client holds it: a second press on the held slot steps to the next weapon in it, as a player does.
func _swap_to(me: Node, weapon: String) -> bool:
	var rig: Object = _rig()
	var g: Object = client.get("game")
	if me == null or not is_instance_valid(me) or rig == null or g == null:
		return false
	var id := StringName(weapon)
	if not rig.arsenal.carries(id):
		if not g.arm(me, id) and not (_make_room(me, id) and g.arm(me, id)):
			printerr("real_match: the game would not arm %s: %s" % [weapon, str(g.get("arm_failure"))])
			return false
		var sync_until := Time.get_ticks_msec() + int(SYNC_SECONDS * 1000.0)
		while not rig.arsenal.carries(id) and Time.get_ticks_msec() < sync_until:
			await physics_frame
		if not rig.arsenal.carries(id):
			printerr("real_match: the client's rig never took %s" % weapon)
			return false
	var def: Object = rig.arsenal.catalogue.get_def(id)
	var slot := int(def.slot)
	if slot < 1 or slot > ZzBindings.SLOTS.size():
		return false
	# Into the slot (its holster first), then a press per step through the slot's weapons; returns as the target's draw starts.
	for _press in rig.arsenal.weapons_in(slot).size() + 1:
		if _held_weapon(me) == weapon:
			return true
		var before := _held_weapon(me)
		_slot_key(ZzBindings.SLOTS[slot - 1])
		var switch_until := Time.get_ticks_msec() + int(SWITCH_SECONDS * 1000.0)
		while Time.get_ticks_msec() < switch_until:
			await physics_frame
			if _held_weapon(me) == weapon or (_held_weapon(me) != before and rig.arsenal.current_slot() == slot):
				break
	if _held_weapon(me) != weapon:
		printerr("real_match: swap_soak slot %d never drew %s (holding %s)" % [slot, weapon, _held_weapon(me)])
		return false
	return true


## Carry weight refused [param id] (zz_weight_enabled): the survivor wears the biggest backpack, then drops the heaviest guns (never the
## melee slot) until it fits, the way a player makes room. False when nothing more can go.
func _make_room(me: Node, id: StringName) -> bool:
	var arsenal: Object = me.weapons.arsenal if me.get("weapons") != null else null
	if arsenal == null or arsenal.carry == null:
		return false
	arsenal.equip_backpack(arsenal.carry.max_backpack_tier())
	var def: Object = arsenal.catalogue.get_def(id)
	if def == null:
		return false
	var need: float = arsenal.carry.weight_of(def)
	while arsenal.carried_weight() + need > arsenal.capacity():
		var heaviest := -1
		var most := 0.0
		for s: int in arsenal.slots():
			for w in arsenal.weapons_in(s):
				var kg: float = arsenal.carry.weight_of(w.def)
				if s > 1 and kg > most:
					most = kg
					heaviest = s
		if heaviest < 0 or arsenal.drop_from_slot(heaviest).is_empty():
			return false
	return true


## The client's rig: what the view draws (the server's own rig is the player's).
func _rig() -> Object:
	var rig: Object = client.get("weapons")
	return rig if rig != null and is_instance_valid(rig) and rig.get("arsenal") != null else null


func _held_weapon(_me: Node) -> String:
	var rig: Object = _rig()
	var held: Object = rig.arsenal.current_def() if rig != null else null
	return String(held.id) if held != null else ""


func _weapon_slot(_me: Node) -> String:
	var rig: Object = _rig()
	return str(rig.arsenal.current_slot()) if rig != null else ""


## Presses and lets go of [param action]'s bound key: the client reads slot keys only from key events (zz_client.gd _unhandled_input),
## so an InputEventAction would never reach it.
func _slot_key(action: StringName) -> void:
	var key: InputEventKey = null
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			key = e
			break
	if key == null:
		printerr("real_match: %s has no key bound" % action)
		return
	for down in [true, false]:
		var event := key.duplicate() as InputEventKey
		event.pressed = down
		Input.parse_input_event(event)
