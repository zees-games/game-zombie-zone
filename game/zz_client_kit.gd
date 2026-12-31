extends RefCounted

## The client's half of the backpack keys: the number keys, the supply in the hand, and the armed grenade's show.

const State := preload("zz_client_state.gd")
const ZzNetBridge := preload("net/zz_net_bridge.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzGrenadeHand := preload("zz_grenade_hand.gd")
const ZzHandsSounds := preload("zz_hands_sounds.gd")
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
