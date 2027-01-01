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
		client.game.grenade_armed.connect(GSSimStatic.of(&"GSSimZzFrame", &"local_grenade").bind(client))
	elif client.bridge != null:
		client.bridge.grenade_heard.connect(GSSimStatic.of(&"GSSimZzFrame", &"grenade_heard").bind(client))


## A grenade armed or let go of: the pin's sound and a molotov's flame, on the holder or in our own view.
# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
static func armed(client: State, session_id: int, on: bool) -> void:
	GSSimZzFrame.grenade_heard(session_id, on, client)


## Makes the view of the supply in the hand, under the camera, following what the slots say is held and seen
## when [param gun] is; gives [param gun] back to be added.
# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
static func with_supplies(client: State, gun: ZeeViewModel) -> ZeeViewModel:
	GSSimZzFrame.with_supplies(client, gun)
	return gun
