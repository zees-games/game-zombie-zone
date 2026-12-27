extends RefCounted

## The wire for what a player's hands and body do that no state or use carries: a dry click, a blade or club landing,
## a grenade armed or let go of, a grunt and a shove. The server tells everybody but the one who did it, whose own rig
## is heard already; an armed grenade or a shove it tells them too, for their own arms.

const ZzEvents := preload("zz_events.gd")
const ZzEventsText := preload("zz_events_text.gd")
const ZzNetBridge := preload("zz_net_bridge.gd")
const ZzBodyCues := preload("../zz_body_cues.gd")
const ZzPlayer := preload("../zz_player.gd")
const ZzWeaponSounds := preload("../zz_weapon_sounds.gd")

## A held trigger reports dry every tick, and a cleave hits several: closer than this is the same click or blow.
const DRY_GAP_S := 0.25
const HIT_GAP_S := 0.1

## What the three code bits say; [ZzBodyCues] has the grunt and the shove above these.
const DRY := 0
const HIT := 1
const ARMED := 2
const DISARMED := 3


## Server side, on every arm: hears that player's rig run dry, once per rig.
## Connect it through a lambda of the bridge: bound as a static it stays connected to a bridge that was freed.
# hot-script: once per rig armed
static func watch(player_id: StringName, _weapon_id: StringName, bridge: ZzNetBridge) -> void:
	var who := bridge.game.player_by_id(player_id)
	if who == null or who.weapons == null or who.weapons.arsenal == null:
		return
	var dry: Signal = who.weapons.arsenal.dry_used
	if _heard_by(dry, bridge):
		return
	var last: Array[int] = [-bridge.game.tick_rate]  # perf-lint: allow alloc once per rig armed
	dry.connect(_on_dry.bind(bridge, player_id, last))  # perf-lint: allow dynamic_call once per rig armed


## Whether [param bridge] hears [param dry] already. The ear of a bridge that is gone (a module reload) is taken off:
## `is_connected` looks past the bound bridge, and would leave the rig with a dead one.
# hot-script: once per rig armed
static func _heard_by(dry: Signal, bridge: ZzNetBridge) -> bool:
	for link: Dictionary in dry.get_connections():
		var ear: Callable = link["callable"]
		if ear.get_method() != &"_on_dry":
			continue
		if is_same(ear.get_bound_arguments()[0], bridge):
			return true
		dry.disconnect(ear)
	return false


## [param last] is the tick of the last report, refreshed by each: one click for one held trigger.
static func _on_dry(_slot: int, bridge: ZzNetBridge, player_id: StringName, last: Array[int]) -> void:
	var tick := bridge.game.current_tick()
	var fresh := tick - last[0] > int(bridge.game.tick_rate * DRY_GAP_S)
	last[0] = tick
	if fresh:
		_send(bridge, player_id, false, Vector3.ZERO)


## Server side, on a confirmed hit: blood for the others, and the thud where the shooter swings.
static func landed(bridge: ZzNetBridge, shooter: StringName, shooter_peer: int, point: Vector3) -> void:
	var who := bridge.game.player_by_id(shooter)
	if who == null:
		return
	var _sent := bridge.splat(point, who.eye_position(), shooter_peer)
	if not ZzWeaponSounds.is_melee(who.held_id()):
		return
	var tick := bridge.game.current_tick()
	if tick - int(who.get_meta(&"zz_hit_heard", -bridge.game.tick_rate)) <= int(bridge.game.tick_rate * HIT_GAP_S):
		return
	who.set_meta(&"zz_hit_heard", tick)
	_send(bridge, shooter, true, point)


static func _send(bridge: ZzNetBridge, player_id: StringName, hit: bool, point: Vector3) -> void:
	var session_id := bridge.session_of(player_id)
	var body := write(session_id, hit, point)
	var own := bridge.peer_for_player(session_id)
	for peer_id: int in bridge._ready_peers:
		if peer_id != own:
			bridge._tell(peer_id, ZzEvents.Kind.HAND, body)


## Server side: [param player_id] armed a grenade, or no longer holds an armed one. To everybody, the holder too.
static func serve(bridge: ZzNetBridge) -> void: # hot-script: runs once per backpack or grenade event, never per tick
	bridge.game.player_shoved.connect(func(id: StringName) -> void: cue(bridge, id, ZzBodyCues.SHOVE))
	bridge.game.player_armed.connect(bridge.announce_armed)
	bridge.game.player_armed.connect(func(id: StringName, weapon_id: StringName) -> void: watch(id, weapon_id, bridge))
	bridge.game.player_disarmed.connect(func(id: StringName) -> void: bridge.announce_armed(id, &""))
	bridge.game.grenade_armed.connect(func(id: StringName, on: bool) -> void: armed(bridge, id, on))
	# Healed (a kit, or pills): the ammunition event with player id 0, to that survivor alone.
	bridge.game.player_healed.connect(func(id: StringName, _by: StringName, _amount: float) -> void:
		bridge._tell(bridge.peer_for_player(bridge.session_of(id)), ZzEvents.Kind.AMMO, ZzEvents.write_player(0)))


## The backpack, from a client: [param drop] throws [param weapon_id] out, else it is taken in hand and put first in
## its slot. Offline call `game.weapon_layer.gear`.
static func ask_gear(bridge: ZzNetBridge, weapon_id: StringName, drop: bool) -> void: # hot-script: runs once per backpack or grenade event, never per tick
	bridge._ask(ZzEvents.Ask.GEAR, ZzEventsText.write_fit(weapon_id, int(drop)))


## [method ask_gear] on the server.
static func gear(bridge: ZzNetBridge, peer_id: int, reader: GSNetReader) -> void: # hot-script: runs once per backpack or grenade event, never per tick
	var asked := ZzEventsText.read_fit(reader)
	var owner: ZzPlayer = bridge.game.players.get(bridge.player_key(bridge.player_for_peer(peer_id)))
	if bool(asked["ok"]) and owner != null:
		var _done: bool = bridge.game.weapon_layer.gear(owner, asked["id"], int(asked["code"]) == 1)


static func armed(bridge: ZzNetBridge, player_id: StringName, on: bool) -> void: # hot-script: runs once per backpack or grenade event, never per tick
	var session_id := bridge.session_of(player_id)
	var body := write(session_id, false, Vector3.ZERO, ARMED if on else DISARMED)
	for peer_id: int in bridge._ready_peers:
		bridge._tell(peer_id, ZzEvents.Kind.HAND, body)


## Server side: a survivor was hurt, so they grunt. Gives the peer who is them, for the wound's direction.
# hot-script: one-off event, a hit landed
static func hurt(bridge: ZzNetBridge, player_id: StringName) -> int:
	cue(bridge, player_id, ZzBodyCues.GRUNT)
	return bridge.peer_for_player(bridge.session_of(player_id))


## A grunt or a shove ([ZzBodyCues] codes) to whoever should hear it.
# hot-script: one-off event, never per tick
static func cue(bridge: ZzNetBridge, player_id: StringName, what: int) -> void:
	var who := bridge.game.player_by_id(player_id)
	if who == null or (what == ZzBodyCues.GRUNT and (not who.is_up() or not ZzBodyCues.may_grunt(who))):
		return
	var session_id := bridge.session_of(player_id)
	var body := write(session_id, false, Vector3.ZERO, what)
	var own := bridge.peer_for_player(session_id)
	for peer_id: int in bridge._ready_peers:
		if peer_id != own or what == ZzBodyCues.SHOVE:
			bridge._tell(peer_id, ZzEvents.Kind.HAND, body)


static func write(session_id: int, hit: bool, point: Vector3, code: int = -1) -> PackedByteArray:
	var w := GSNetWriter.new()
	w.write_varint(session_id)
	w.write_uint(code if code >= 0 else int(hit), 3)
	w.write_vector3_range(point, -ZzEvents.WORLD_EXTENT, ZzEvents.WORLD_EXTENT, ZzEvents.POS_BITS)
	return w.to_bytes()


## Client side.
static func receive(bridge: ZzNetBridge, reader: GSNetReader) -> void: # hot-script: runs once per backpack or grenade event, never per tick
	var session_id := reader.read_varint()
	var code := reader.read_uint(3)
	var point := reader.read_vector3_range(-ZzEvents.WORLD_EXTENT, ZzEvents.WORLD_EXTENT, ZzEvents.POS_BITS)
	if not reader.ok():
		return
	if code >= ZzBodyCues.GRUNT:
		bridge.body_heard.emit(session_id, code)
	elif code >= ARMED:
		bridge.grenade_heard.emit(session_id, code == ARMED)
	else:
		bridge.hand_heard.emit(session_id, code == HIT, point)
