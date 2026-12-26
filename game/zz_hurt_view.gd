extends RefCounted

## The client's side of being hurt and of shoving: blood on the screen, the grunt, the arm that pushes.
## Wired in place of the client's own hurt connections; [param on_hurt] is the client's handler.

const ZzBodyCues := preload("zz_body_cues.gd")
const ZzClientState := preload("zz_client_state.gd")
const ZzHudBlood := preload("zz_hud_blood.gd")
const ZzNetBridge := preload("net/zz_net_bridge.gd")
const ZzPlayer := preload("zz_player.gd")


# hot-script: signal wiring, once per match
static func wire_offline(client: ZzClientState, on_hurt: Callable) -> void:
	client.game.player_hurt.connect(func(id: StringName, amount: float, from: Vector3) -> void:
		if id == &"local":
			on_hurt.call(amount, from)  # perf-lint: allow dynamic_call the client's handler, once per hit
			_hurt(client, amount, from)
		else:
			ZzBodyCues.grunt_at(client.audio, client.game.players.get(id) as ZzPlayer))
	client.game.player_shoved.connect(func(id: StringName) -> void:
		_shoved(client, id == &"local", client.game.players.get(id) as ZzPlayer))


# hot-script: signal wiring, once per connection
static func wire_bridge(client: ZzClientState, on_hurt: Callable) -> void:
	client.bridge.hurt_received.connect(on_hurt)
	client.bridge.hurt_received.connect(func(amount: float, from: Vector3) -> void: _hurt(client, amount, from))
	client.bridge.body_heard.connect(func(session_id: int, what: int) -> void:
		var who := client.game.players.get(ZzNetBridge.player_key(session_id)) as ZzPlayer
		if what == ZzBodyCues.SHOVE:
			_shoved(client, session_id == client._watch_id, who)
		elif session_id != client._watch_id:
			ZzBodyCues.grunt_at(client.audio, who))


# hot-script: one-off event, a hit taken
static func _hurt(client: ZzClientState, amount: float, from: Vector3) -> void:
	var player := client.player
	if player == null:
		return
	# A hit that downs or kills leaves the moment to the down or death cry.
	if not player.is_down() and player.is_alive():
		ZzBodyCues.grunt_own(client.audio, player)
	# From somewhere else than your own feet: something clawed you, and it shows.
	if client.hud != null and from.distance_to(player.feet()) > 0.7 and client.settings.settings.get_bool(&"gore", true):
		ZzHudBlood.splatter(client.hud, amount)


## [param who] is null for one not here yet. Your own shove moves your weapon.
# hot-script: one-off event, a shove
static func _shoved(client: ZzClientState, mine: bool, who: ZzPlayer) -> void:
	if mine and client.view_model != null:
		client.view_model.on_swing()
	ZzBodyCues.shove_seen(who)
