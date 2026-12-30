extends RefCounted
## A turned survivor's hold on a zombie body: the server feeds their latest command to the body's [GSNpcDrive]
## each tick and the zombie's brain turns it into a walk and a swing ([method ZzZombieBrain._npc_driven]).
## Server-authoritative (ZzEvents POSSESS names it); it ends when the body dies, and the player spectates.

const ZzNetCommand := preload("net/zz_net_command.gd")
const ZzPlayer := preload("zz_player.gd")

const CHANNEL := "zz.possession"

## Held bodies, player id to npc instance id.
var holds: Dictionary = {}

var game = null

var _native: Variant = ClassDB.instantiate(&"GSSimZzHolds") if ClassDB.class_exists(&"GSSimZzHolds") else null

## Called with (player_id, npc instance id or 0) when a hold starts or ends; the net layer tells the player.
signal changed(player_id: StringName, npc_id: int)


func _init(p_game: Object) -> void:
	game = p_game


func is_holding(player_id: StringName) -> bool:
	return holds.has(player_id)


func body_of(player_id: StringName) -> int:
	return int(holds.get(player_id, 0))


## The player takes [param npc]. False if its brain cannot be driven.
func possess(player: Object, npc: GSNpcInstance) -> bool:
	if npc == null or npc.brain == null or not npc.brain.has_method(&"_npc_driven"):
		return false

	var drive := GSNpcDrive.new()
	drive.grab(player.player_id)
	npc.brain.drive = drive
	# Never reclaimed for having nobody near: a person is behind it.
	npc.engaged_at = INF
	holds[player.player_id] = npc.instance_id
	changed.emit(player.player_id, npc.instance_id)
	return true


func release(player_id: StringName) -> void:
	var id := body_of(player_id)

	if id == 0:
		return

	holds.erase(player_id)
	var npc: GSNpcInstance = game.horde.spawner.get_npc(id) if game.horde != null else null

	if npc != null and npc.brain != null and npc.brain.drive != null:
		npc.brain.drive.release()

	changed.emit(player_id, 0)


func tick(_delta: float) -> void:
	if holds.is_empty() or _native == null:
		return

	var spawner: GSNpcSpawner = game.horde.spawner if game.horde != null else null
	var npcs: Dictionary = {}  # perf-lint: allow all handed to gs-sim
	if spawner != null:
		npcs = spawner._npcs

	# The drive is fed natively; a body that is gone comes back here for the rules.
	var lost: Array = _native.possessed(holds, game.players, npcs, ZzNetCommand.BUTTON_FIRE, ZzNetCommand.BUTTON_SHOVE)  # perf-lint: allow untyped_array an answer of gs-sim

	for player_id: StringName in lost:
		var player: Object = game.players.get(player_id)
		var last: Vector3 = player.global_position if player != null else Vector3.ZERO
		release(player_id)

		# The body is gone and the player with it: the death camera starts over where the
		# body fell, instead of carrying on from where the player first died.
		if player != null and player.life == ZzPlayer.Life.DEAD and game.spectate != null and game.authoritative:
			game.spectate.on_died(player_id, &"", false, last, game.map.kill_height() + 8.0, game.current_tick())


## How far a driven body's camera keeps off a wall it was pulled in by.
const CAMERA_WALL_MARGIN := 0.3


## Where the follow camera of a driven body may sit: `want`, or short of the first wall on the way from
## `focus` (kept CAMERA_WALL_MARGIN off it), so the lens never ends up inside a hull or a beam.
static func camera_at(camera: Camera3D, mask: int, focus: Vector3, look: Basis, back: float, exclude: Array[RID] = []) -> Transform3D:
	return Transform3D(look, camera_spot(camera.get_world_3d().direct_space_state, mask, focus, focus + look.z * back, exclude))


## The spot, from [param focus] toward [param want], the lens may sit at: [param want] unless a wall is in the way.
static func camera_spot(space: PhysicsDirectSpaceState3D, mask: int, focus: Vector3, want: Vector3, exclude: Array[RID] = []) -> Vector3:
	if space == null:
		return want

	var query := PhysicsRayQueryParameters3D.create(focus, want, mask)
	query.exclude = exclude
	var hit := space.intersect_ray(query)

	if hit.is_empty():
		return want

	var room := maxf(0.0, focus.distance_to(hit["position"]) - CAMERA_WALL_MARGIN)
	return focus + (want - focus).normalized() * room
