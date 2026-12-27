extends RefCounted

## The client's half of the backpack keys: the number keys, the supply in the hand, and the armed grenade's show.

const State := preload("zz_client_state.gd")
const ZzBindings := preload("zz_bindings.gd")
const ZzNetBridge := preload("net/zz_net_bridge.gd")
const ZzNetCommand := preload("net/zz_net_command.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzGrenadeHand := preload("zz_grenade_hand.gd")
const ZzHandsSounds := preload("zz_hands_sounds.gd")
const ZzItemSlots := preload("zz_item_slots.gd")
const ZzThrowables := preload("zz_throwables.gd")
const ZzSupplyView := preload("zz_supply_view.gd")


## Hears who armed a grenade: the world's own word offline, the server's connected. Once, after either is up.
static func wire(client: State) -> void:
	if client._offline:
		client.game.grenade_armed.connect(func(id: StringName, on: bool) -> void:
			armed(client, client._watch_id if id == &"local" else ZzNetBridge.session_of(id), on))
	elif client.bridge != null:
		client.bridge.grenade_heard.connect(func(session_id: int, on: bool) -> void: armed(client, session_id, on))


## A grenade armed or let go of: the pin's sound and a molotov's flame, on the holder or in our own view.
static func armed(client: State, session_id: int, on: bool) -> void: # hot-script: once per grenade armed or let go of
	if session_id != client._watch_id:
		var other: ZzPlayer = client.game.players.get(ZzNetBridge.player_key(session_id))
		if other != null:
			ZzGrenadeHand.show_on(other, ZzHandsSounds.held_of(other), on, ZzGrenadeHand.BODY)
		return
	var weapons: ZeeWeaponRig = client.weapons
	var own: GSWeaponDef = weapons.arsenal.current_def() if weapons != null and weapons.arsenal != null else null
	if client.camera != null:
		ZzGrenadeHand.show_on(client.camera, own.id if own != null else &"", on, ZzGrenadeHand.VIEW)


## Makes the view of the supply in the hand, under the camera, following what the slots say is held and seen
## when [param gun] is; gives [param gun] back to be added.
static func with_supplies(client: State, gun: ZeeViewModel) -> ZeeViewModel: # hot-script: once, with the view model
	if client.supply_view == null or not is_instance_valid(client.supply_view):
		client.supply_view = ZzSupplyView.new()
		client.camera.add_child(client.supply_view)
		client._items.held_changed.connect(client.supply_view.show_item)
	client.supply_view.replace(gun, client._items.held)
	return gun


# hot-script: a key press
static func _moved_key(client: State, number: int, arsenal: GSWeaponArsenal) -> void:
	var id := client._items.pick(number, arsenal)
	if id == &"":
		return
	var held := arsenal.current()
	if held == null or held.id() != id or client._items.held != &"":
		client.weapon_wanted.emit(id)
	client._items.held = &""


## A number key pressed: a weapon slot (a second press goes on through what is in it), or a supply to hold.
static func slot_key(client: State, event: InputEvent) -> bool: # hot-script: a key press
	for i in range(ZzBindings.SLOTS.size()):
		if not event.is_action_pressed(ZzBindings.SLOTS[i]):
			continue
		var arsenal: GSWeaponArsenal = client.weapons.arsenal if client.weapons != null else null
		# An armed grenade stays in the hand until it is thrown.
		if arsenal != null and ZzThrowables.cooking(arsenal):
			return true
		if i + 1 >= ZzItemSlots.FIRST:
			var item: StringName = client._items.assigned.get(i + 1, &"")
			if item != &"" and client.player != null and ZzItemSlots.count(client.player, item) > 0:
				client._items.held = item
				client._firing = false
			return true
		# A moved weapon makes keys name weapons, not slots: brought up as the inventory does it.
		if arsenal != null and not client._items.moved.is_empty():
			_moved_key(client, i + 1, arsenal)
			return true
		var to := ZzItemSlots.slot_for(i + 1, client._slot, arsenal)
		if to == client._slot and client._items.held == &"" and arsenal != null and arsenal.weapons_in(to).size() > 1:
			client._cycle_ticks = 3
			var tick: int = client.game.round_number * 100000 + Engine.get_physics_frames()
			var _cycled := ZzThrowables.cycle(arsenal, tick)
		client._items.held = &""
		client._slot = to
		return true
	return false


## The action bits of the supply in the hand: the trigger uses it, aim hands one to the friend looked at.
static func supply_bits(client: State, fire: bool) -> int: # hot-script: a few reads of client state, only with a supply held
	var item: StringName = client._items.held
	if item == &"":
		return 0
	if client.player != null and ZzItemSlots.count(client.player, item) <= 0:
		# The last one is gone: back to the gun, with the trigger let go of.
		client._items.held = &""
		client._firing = false
		return 0
	var kit := item == ZzItemSlots.MEDKIT
	var out := 0
	if fire:
		out |= ZzNetCommand.ACT_HEAL if kit else ZzNetCommand.ACT_PILLS
	if client._aiming:
		out |= ZzNetCommand.ACT_GIVE_KIT if kit else ZzNetCommand.ACT_GIVE_PILLS
	return out
