extends "zz_net_bridge_state.gd"

const ZzEventsProps := preload("zz_events_props.gd")
const ZzNetHands := preload("zz_net_hands.gd")
const ZzCaps := preload("../zz_caps.gd")

func _exit_tree() -> void:
	# The link and the runtime hold each other through broadcast; left, both outlive the process's exit.
	if profile_link != null:
		profile_link.release()
		profile_link = null


# Wiring

## [param p_game] and [param p_net], in the shape [GSGameNetcode] calls it.
func attach(p_game: Object, p_net: GSNetManager) -> GSResult:
	var world := p_game as ZzGame

	if world == null or p_net == null:
		return GSResult.fail(GSError.CODE_INVALID, "A bridge needs a world and a manager.")

	if world.authoritative != p_net.is_server:
		return GSResult.fail(
			GSError.CODE_STATE,
			"The world and the manager disagree about who is authoritative.",
			"world=%s net.is_server=%s" % [world.authoritative, p_net.is_server]
		)

	game = world
	net = p_net

	_entities = Node.new()
	_entities.name = "Entities"
	add_child(_entities)

	net.send_fn = _send

	if net.is_server:
		net.interest = Interest.make_interest(game.config if game != null else null)
		_interest_applied = Interest.interest_key(game.config if game != null else null)

	var event := net.messages.register(
		ZzEvent.NAME, ZzEvent,
		GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.TO_CLIENT
	)

	if not event.ok:
		return event

	var request := net.messages.register(
		ZzRequest.NAME, ZzRequest,
		GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.TO_SERVER
	)

	if not request.ok:
		return request

	net.messages.on(ZzEvent.NAME, _on_event)
	net.messages.on(ZzRequest.NAME, _on_request)

	# Edited profiles reach every client, so a remote admin's panel shows what the server holds. Nobody's
	# request is honoured here (a peer id is no actor the permit knows): edits go through the remote workbench.
	profile_link = GSNetProfileLink.attach(net, game.ensure_runtime())

	# Both ends. The server's tick is `server_tick` and the client's is `client_tick`, which
	# simulates what it predicts and leaves the rest to interpolation. A world still running
	# its own `_physics_process` would move every player twice.
	game.external_tick = true

	# The map's toys: the server's leave the registry before their nodes go and the new ones are
	# named after MAP; a client's mirrors stay registered and are handed this end's toys when
	# its map is built.
	if net.is_server:
		game.world_clearing.connect(_release_toys)
	else:
		game.world_clearing.connect(_unpair_toys)
		game.world_rebuilt.connect(_pair_pending_toys)

	if net.is_server:
		game.player_added.connect(_on_player_added)
		game.player_removed.connect(_on_player_removed)
		game.world_rebuilt.connect(_on_world_rebuilt)
		game.round_began.connect(_on_round_began)
		game.round_over.connect(_on_round_over)
		game.phase_changed.connect(_on_phase_changed)
		game.player_died.connect(_on_player_died)
		game.player_downed.connect(_on_downed)
		game.player_revived.connect(_on_revived)
		game.defibbed.connect(_on_defibbed)
		game.player_rescued.connect(_on_rescued)
		game.player_biled.connect(_on_biled)
		game.player_hurt.connect(_on_hurt)
		game.hit_landed.connect(_on_hit_landed)
		game.shot_marked.connect(_marks_to_all)
		game.ammo_given.connect(_on_ammo)
		game.notice.connect(_on_notice)
		game.objective_changed.connect(_on_objective)
		game.gate_opened.connect(_on_gate)
		game.support_broken.connect(_on_support)
		game.mover_changed.connect(_on_mover)
		game.copy_changed.connect(_on_copy)
		game.map_sound_fade.connect(_on_fade)
		game.map_sound_spin.connect(_on_spin)
		game.map_beat.connect(_on_beat)
		game.map_ending.connect(func(won: bool, time_scale: float, seconds: float, camera: Variant) -> void:
			_broadcast(ZzEvents.Kind.MAP_FX, GSSimZzWire.write_map_end(won, time_scale, seconds, camera)))
		game.barricade_changed.connect(_on_barricade)
		game.survival_changed.connect(_on_survival)
		_serve_player_events()

		if game.pins != null:
			game.pins.pinned.connect(_on_pin)
			game.pins.released.connect(_on_unpin)

		if game.hazards != null:
			game.hazards.area_added.connect(_on_hazard)
			game.hazards.area_ended.connect(_on_hazard_ended)
			game.hazards.launched.connect(_on_thrown)
			game.hazards.landed.connect(_on_landed)
			game.hazards.bounced.connect(_on_bounced)

		if game.turrets != null:
			game.turrets.placed.connect(_on_turret)
			game.turrets.fired.connect(_on_turret_fire)
			game.turrets.ended.connect(_on_turret_ended)

		_serve_item_events()

		_wire_lag_compensation()

	return GSResult.success(true)


## Server side: what a survivor is handed, refused, told and carries goes to the clients.
func _serve_player_events() -> void:
	# Not in the module: the net suite has none, and mg-deathrun found a handout wired there reached nobody.
	ZzNetHands.serve(self)
	ZzEventsProps.attach(self)
	game.player_classed.connect(announce_classed)
	# To the one who asked, never broadcast: a refusal is that person's business.
	game.refused.connect(_on_told)
	game.told.connect(_on_told)
	game.carry_changed.connect(_on_carry_changed)
	game.shop_changed.connect(_on_shop_changed)


## Server side: loot, dropped weapons, knives, boxes, the horde, spectators and possession go to the clients.
func _serve_item_events() -> void:
	game.ballistics.native.serve_world(self, ZzEvents.Kind.WORLD, ZzEvents.WORLD_EXTENT, preload("zz_events_sky.gd"))
	if game.loot != null:
		game.loot.added.connect(_on_loot_added)
		game.loot.removed.connect(_on_loot_removed)
		game.loot.moved_many.connect(_on_loot_moved)

	var layer: GSWeaponDrops = game.weapon_layer.drops
	if layer != null:
		layer.dropped.connect(_on_drop)
		layer.pushed.connect(_on_drop_pushed)
		layer.ammo_changed.connect(_on_drop_ammo)
		layer.settled.connect(_on_drop_settled)
		layer.removed.connect(_on_drop_removed)

	var knives: GSWeaponKnives = game.weapon_layer.knives
	if knives != null:
		knives.changed.connect(_on_knife)

	if game.boxes != null:
		game.boxes.opened.connect(_on_box)
		game.boxes.effects_changed.connect(_on_effects_changed)

	if game.horde != null and game.horde.spawner != null:
		game.horde.spawner.spawned.connect(_on_zombie_spawned)
		game.horde.spawner.removed.connect(_on_zombie_removed)
		game.horde.spawner.died.connect(_on_zombie_died)

	if game.spectate != null:
		game.spectate.view_changed.connect(_on_spectate_changed)

	if game.possession != null:
		game.possession.changed.connect(_on_possession_changed)


## Hands gs-combat the rewind and restore callables that make lag compensation real: unset, it
## resolves every shot against the present while the flag claims otherwise. The shooter is not excluded:
## `resolve_shot` fixes `shot.origin` before it rewinds, and the resolver refuses self damage.
func _wire_lag_compensation() -> void:
	if game.combat == null or net == null:
		return

	if game.combat.config != null:
		game.combat.config.lag_compensation = true

	game.combat.rewind_fn = _rewind_history
	game.combat.restore_fn = _restore_history

	GSLog.debug(CHANNEL, "lag compensation is wired to the netcode's history", {
		"max_rewind_ms": game.combat.config.max_rewind_ms if game.combat.config != null else 0.0,
	})


## Opens the link under [param parent], whose NAME is half the RPC routing: Godot routes an RPC by
## node path, so a link not under a `Server` node on both ends lands every message nowhere, silently.
func open_link(parent: Node) -> void:
	if parent == null or link != null:
		return

	link = ZzNetLink.attached_to(parent, self, net != null and net.is_server)
	# Not parent.add_child: the link has to sit under `Server` (RPCs route by path) but must
	# die with this bridge. A bare add_child left a second link after every module reload, and
	# Godot renamed the live one `@Node@n`, so RPCs to real clients were silently lost.
	GSGameLink.attach(link, parent, self, ZzNetLink.NODE_NAME)


# Identity

static func player_key(session_id: int) -> StringName:
	return StringName("u%d" % session_id)


# Server: players

## Puts a connected peer into the game. What [GSGameRoster] calls.
func add_player(peer_id: int, session_id: int, display_name: String) -> GSResult:
	if net == null or not net.is_server:
		return GSResult.fail(GSError.CODE_FORBIDDEN, "Only the server adds players.")

	if peer_id > 0:
		# FIRST, because `game.add_player` emits `player_added` and the handler has to be
		# able to find which peer this player belongs to.
		_player_of_peer[peer_id] = session_id
		_peer_of_player[session_id] = peer_id

	var player := game.add_player(player_key(session_id), display_name)

	if player == null:
		_player_of_peer.erase(peer_id)
		_peer_of_player.erase(session_id)
		return GSResult.fail(GSError.CODE_STATE, "The game refused the player.")

	if _ready_unseated.has(peer_id):
		_ready_unseated.erase(peer_id)
		_admit(peer_id)

	return GSResult.success(player)


## Somebody the world drives itself: a stand-in, or a test's player. The same entity a peer gets,
## with a peer id of zero; replicated, scored and crushed like a person, just without a socket.
func add_bot(display_name: String, team: int = 0) -> ZzPlayer:
	if net == null or not net.is_server or game == null:
		return null

	var session_id := _next_bot_session
	_next_bot_session += 1

	var player := game.add_player(player_key(session_id), display_name, team)

	if player == null:
		return null

	player.is_bot = true
	return player


func remove_peer(peer_id: int) -> void:
	_ready_unseated.erase(peer_id)

	if _player_of_peer.has(peer_id):
		remove_player(int(_player_of_peer[peer_id]))


## Removes a player whether or not a peer is behind it — a bot has none.
func remove_player(session_id: int) -> void:
	if not _behaviours.has(session_id):
		return

	var peer_id := peer_for_player(session_id)
	var was_ready := _ready_peers.has(peer_id)

	_player_of_peer.erase(peer_id)
	_peer_of_player.erase(session_id)
	_ready_peers.erase(peer_id)

	# Released BEFORE the game is told: `game.remove_player` emits `player_removed`, which
	# `_on_player_removed` answers by releasing and broadcasting the LEAVE. Releasing first empties
	# `_behaviours`, so this stays the one place a leaving player is announced.
	_release_entity(session_id)
	game.remove_player(player_key(session_id))

	if net != null and peer_id > 0:
		if was_ready:
			net.remove_peer(peer_id)

		if net.interest != null:
			net.interest.forget_peer(peer_id)

	_broadcast(ZzEvents.Kind.LEAVE, GSSimZzWire.write_player(session_id))
	roster_changed.emit(session_id)


func _on_player_added(id: StringName) -> void:
	if net == null or not net.is_server:
		return

	var session_id := session_of(id)

	if _behaviours.has(session_id):
		return

	# Every id on the wire is `u<session>`; anything else parses back to zero, gs-net's broadcast
	# address, and a second such player would silently replace the first here. Refused with a line
	# instead of accepted quietly.
	if player_key(session_id) != id:
		GSLog.warn(CHANNEL, "a player whose id is not a session key is not replicated", {
			"id": String(id), "hint": "use add_bot() or ZzNetBridge.player_key()",
		})
		return

	var player: ZzPlayer = game.players.get(id)

	if player == null:
		return

	var identity := _build_entity(player, peer_for_player(session_id))
	var registered: GSResult = net.registry.register(identity, 0, net.clock.tick, net.config)

	if not registered.ok:
		GSLog.warn(CHANNEL, "could not replicate a player", {"error": str(registered.error)})
		return

	# Before the JOIN, so the first thing anybody hears about this person is their face.
	if player.avatar == null and avatar_fn.is_valid():
		var avatar: Variant = avatar_fn.call(session_id)
		player.avatar = avatar as GSAvatar if avatar is GSAvatar else null

	_broadcast(ZzEvents.Kind.JOIN, _join_body(session_id))
	roster_changed.emit(session_id)


func _on_player_removed(id: StringName) -> void:
	var session_id := session_of(id)

	if _behaviours.has(session_id):
		# The game removed them itself; the entity and the LEAVE are still ours.
		_release_entity(session_id)
		_broadcast(ZzEvents.Kind.LEAVE, GSSimZzWire.write_player(session_id))
		roster_changed.emit(session_id)


func _build_entity(player: ZzPlayer, peer_id: int) -> GSNetIdentity:
	# The behaviour is added BEFORE the identity: [GSNetIdentity] collects behaviours in
	# `_ready` by walking the subtree, and one added afterwards would never be found.
	var behaviour := ZzPlayerNet.new()
	behaviour.name = "Net"
	behaviour.player = player
	behaviour.bridge = self
	player.add_child(behaviour)

	var identity := GSNetIdentity.new()
	identity.name = "Identity"
	identity.owner_peer_id = peer_id
	# SHARED: the server corrects, the owner predicts. SERVER would put a player's own
	# movement a round trip behind their keys, and a survivor running from a crowd would feel it.
	identity.authority = GSNetIdentity.Authority.SHARED
	# Relevant to everybody, always: a team that cannot see a teammate's outline across a map
	# cannot go to them, and there are four of them, not forty.
	identity.always_relevant = true
	player.add_child(identity)

	var session_id := session_of(player.player_id)
	_behaviours[session_id] = behaviour

	# Only ever emitted on a mirror, where the snapshot is what says a weapon was used.
	behaviour.weapon_used.connect(Callable(ZzSeatWire.wire(), &"weapon_used").bind(self, session_id))
	return identity


# Server: the world

## A new map: the whole document, to everybody, before anything that stands on it.
func _on_world_rebuilt() -> void:
	_sound_last.clear()
	if net == null or not net.is_server or game.map == null or game.map.doc.is_empty():
		return

	var encoded := ZzMapDoc.encode(game.map.doc)

	_map_seq += 1
	_map_parts = GSSimZzWire.write_map_parts(encoded, _map_seq)
	_map_body = PackedByteArray() if not _map_parts.is_empty() else GSSimZzWire.write_map(encoded)

	if _map_parts.is_empty():
		_broadcast(ZzEvents.Kind.MAP, _map_body)
	else:
		GSLog.debug(CHANNEL, "a map is sent in pieces", {"map": String(game.map.id()), "bytes": encoded.size(), "pieces": _map_parts.size()})
		for part in _map_parts:
			_broadcast(ZzEvents.Kind.MAP_PART, part)

	_register_toys()


# Server: what a joining peer is told

## A client asked to fit a weapon. The code is decoded against the server's catalogue and
## [code]fit_weapon[/code] validates the result: a hostile code can only ask for a legal fitting.
func _fit_asked(peer_id: int, asked: Dictionary) -> void:
	if bool(asked["ok"]):
		GSSimZzTicks.fit_request(self, peer_id, asked["id"], int(asked["code"]))


## Last percent of the navigation build sent, -1 when none was running.
var _nav_sent: int = -1


## Tells everybody who somebody is now: a late profile, a wardrobe change, an operator's rename.
## Server only. Through JOIN, which a client already applies idempotently to a player it has; an empty
## [param display_name] keeps the current one.
func refresh_player(session_id: int, display_name: String, avatar: GSAvatar) -> bool:
	if net == null or not net.is_server or game == null:
		return false

	var player: ZzPlayer = game.players.get(player_key(session_id))

	if player == null or not _behaviours.has(session_id):
		return false

	if display_name != "":
		player.display_name = display_name

	player.avatar = avatar
	_broadcast(ZzEvents.Kind.JOIN, _join_body(session_id))
	return true


## Splatters per second the server will announce, all shooters together; a shotgun or a full-auto
## crowd fight gets the first of them and the rest are only seen by the shooter.
const SPLAT_PER_SECOND := 24.0
const SPLAT_REACH := 4.0
var _splat_budget := SPLAT_PER_SECOND
var _splat_at := 0.0


## Map-logic cues per second; a beat rate or a flapping fade past this is dropped, never queued.
const MAP_FX_PER_SECOND := 16.0
var _map_fx_budget := MAP_FX_PER_SECOND
var _map_fx_at := 0.0


## Where each sound's last fade or spin ended, so a joiner hears the state, not the history: `entity * 4 + fx` -> [flag, end].
## One entry per (effect, entity) the map has, so it is bounded by the map, not by a number here.
var _sound_last: Dictionary = {}


const IMPACT_PER_SECOND := 30.0
var _impact_budget := IMPACT_PER_SECOND
var _impact_at := 0.0


# Zombies

## Seconds a zombie keeps being sent after it leaves a peer's radius: the time half of hysteresis
## (gs-net's strategies have one radius), so a zombie pacing along the edge is not a spawn and a
## despawn several times a second. Eight metres of walking at a common's pace.
const ZOMBIE_LINGER_SEC := 3.0
## A client hides a mirror with no snapshot for this long (the server's radius is its own config,
## so the client cannot tell by distance), unless it is within [constant NEAR_KEPT] metres.
const STALE_MSEC := 1000
const NEAR_KEPT := 30.0
var _mirrors: Object = preload("../zz_native.gd").create(&"GSSimZzMirrors")
## The ticks' loops, and what they need of this script's preloads and constants.
var _zz_codec: Object = ZzEvents.codec()
var _weapon_sounds: Script = preload("../zz_weapon_sounds.gd")
var _seat_scale: Script = GSFpsNetSync
var _tick_ctx := {
	"event": ZzEvent, "seat_wire": ZzSeatWire.wire(), "toy": ZzToyNet.mirror(), "events": ZzEvents,
	"clock_every": CLOCK_EVERY, "clock_kind": ZzEvents.Kind.CLOCK, "survival_kind": ZzEvents.Kind.SURVIVAL,
}
var _command_factory := func() -> GSNetInput: return ZzNetCommand.new()
var _client_ctx := {
	"packet": ZzNetCommand, "command": GSFpsCommand, "writer": GSNetWriter, "input": GSNetInput,
	"copies": INPUT_COPIES, "play_phase": ZzGame.Phase.PLAY,
}
var _frame_ctx := {"interest": Interest, "stale_msec": STALE_MSEC, "near_kept": NEAR_KEPT, "brute": ZzNpcs.BRUTE}


## How many zombies this end replicates or draws.
func zombie_count() -> int:
	return _zombie_nets.size() if net != null and net.is_server else _zombie_mirrors.size()


# Toys

## The map's toys on the wire, one behaviour per toy in toy order, and the TOYS event that names
## their net ids (kept for a joiner).
var _toy_nets: Array = []
var _toys_body: PackedByteArray = PackedByteArray()

## Client: which map the last TOYS was for. Its mirrors are registered at once and handed their
## toys when this end's toys for that map exist (`_pair_pending_toys`).
var _toys_map: StringName = &""

## Client: where the mirrors live, which is not under the toys: a client registers them the
## moment TOYS arrives, before its own map may be built, and keeps them through a map change.
var _toy_holder: Node3D = null


# Reporting

func describe() -> Dictionary:
	var out := {
		"server": net != null and net.is_server,
		"players": _behaviours.size(),
		"zombies": zombie_count(),
		"ready_peers": _ready_peers.size(),
		"unready_dropped": unready_dropped,
		"tick": _tick,
	}

	if not (net != null and net.is_server):
		out["local_player"] = local_player_id

	if link != null:
		out["link"] = link.describe()

	return out


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray([
		"bridge     %s" % ("server" if net != null and net.is_server else "client"),
		"players    %d" % _behaviours.size(),
		"peers      %d ready" % _ready_peers.size(),
		"tick       %d" % _tick,
	])

	if link != null:
		lines.append_array(link.describe_lines())

	return lines
