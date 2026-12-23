extends RefCounted

## Sentry turrets a box deploys: the server's, announced once and fired from there.
##
## [b]The decision is gs-combat's [GSSentry]; this file is the rules.[/b] Where a turret may
## stand ([method deploy] asks [method GSSentry.find_spot]), how many a survivor may have out,
## what it shoots (the horde, never a survivor: it has no friendly fire to be wrong about), and
## how a shot becomes damage (the same gs-combat path as a survivor's, credited to its owner, so
## the score, the drop and the body falling are not a second implementation).
##
## A client is told three things and draws from them: [signal placed] (where, which way, for how
## long), [signal fired] (at what point, for the muzzle flash and the barrel's yaw) and
## [signal ended]. Nothing is sent per tick.

const CHANNEL := "zz.turrets"

const _CONFIG := preload("zz_config.gd")


## What a turret does when the box's action leaves a number out: [ZzConfig]'s `turret_*` fields (`zz_turret_*` cvars).
func defaults() -> Dictionary:
	var c = _cfg()
	return {"seconds": c.turret_seconds, "ammo": c.turret_ammo, "damage": c.turret_damage,
		"reach": c.turret_reach, "interval": c.turret_interval}


## The config in force (the game's, else the defaults).
func _cfg():
	var c = game.config if game != null else null
	return c if c != null else _CONFIG.new()


signal placed(id: int, at: Vector3, yaw: float, seconds: float)
signal fired(id: int, target: Vector3)
signal ended(id: int)

## The game (`zz_game.gd`), untyped: it preloads this file.
var game = null

## id -> {sentry: GSSentry, owner: int (entity), owner_key: StringName, damage: float}
var turrets: Dictionary = {}

var _next_id: int = 1


func _init(p_game: Object) -> void:
	game = p_game


## Puts a turret where [param player] is looking, or at their feet when that spot is no good.
## Returns the id, or 0 with [param why] saying what was wrong (a [GSResult] failure's detail).
func deploy(player, params: Dictionary) -> GSResult:
	var cfg = _cfg()
	var defs := defaults()
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state if game.get_world_3d() != null else null

	if space == null:
		return GSResult.fail(GSError.CODE_STATE, "No world to stand it in.")

	var eye: Vector3 = player.feet() + Vector3(0.0, 1.5, 0.0)
	var facing := Vector3(-sin(deg_to_rad(player.controller.state.yaw)), 0.0, -cos(deg_to_rad(player.controller.state.yaw)))
	var mask: int = game.world_mask()
	var spot := GSSentry.find_spot(space, eye, facing, mask, cfg.turret_place_reach)

	if not spot.ok:
		spot = GSSentry.find_spot(space, eye, Vector3.DOWN + facing * 0.01, mask, cfg.turret_foot_reach)

	if not spot.ok:
		return spot.wrap("A turret cannot stand there.")

	var at: Vector3 = spot.value["position"]
	var seconds := float(params.get("seconds", defs["seconds"]))
	var sentry := GSSentry.new(at, game.now(), deg_to_rad(player.controller.state.yaw))
	sentry.lifetime = seconds
	sentry.ammo = int(params.get("ammo", defs["ammo"]))
	sentry.reach = float(params.get("reach", defs["reach"]))
	sentry.interval = float(params.get("interval", defs["interval"]))
	sentry.muzzle_height = cfg.turret_muzzle_height
	_make_room(player.entity_id)

	var id := _next_id
	_next_id += 1
	turrets[id] = {"sentry": sentry, "owner": player.entity_id, "owner_key": player.player_id,
		"damage": float(params.get("damage", defs["damage"]))}
	placed.emit(id, at, sentry.yaw, seconds)
	GSLog.info(CHANNEL, "a turret was deployed", {"by": String(player.player_id), "at": at})
	return GSResult.success(id)


func tick(delta: float) -> void:
	if turrets.is_empty():
		return

	var now: float = game.now()

	for id: int in turrets.keys():
		var t: Dictionary = turrets[id]
		var sentry: GSSentry = t["sentry"]

		if sentry.expired(now):
			remove(id)
			continue

		var candidates := _candidates(sentry)
		var shot := sentry.step(delta, now, candidates, game.clear_between)

		if shot.is_empty():
			continue

		_hit(t, shot["fire"], shot["to"])
		fired.emit(id, shot["to"])


func remove(id: int) -> void:
	if turrets.erase(id):
		ended.emit(id)


func clear() -> void:
	for id: int in turrets.keys():
		ended.emit(id)

	turrets.clear()


func count_for(owner: int) -> int:
	var n := 0

	for id: int in turrets:
		if int(turrets[id]["owner"]) == owner:
			n += 1

	return n


func _make_room(owner: int) -> void:
	var cap: int = maxi(1, _cfg().turret_max_per_owner)

	while count_for(owner) >= cap:
		var oldest := 0

		for id: int in turrets:
			if int(turrets[id]["owner"]) == owner and (oldest == 0 or id < oldest):
				oldest = id

		remove(oldest)


func _candidates(sentry: GSSentry) -> Array:
	var out: Array = []
	var chest := Vector3(0.0, _cfg().turret_chest_height, 0.0)

	if game.horde == null:
		return out

	var near: Array[GSNpcInstance] = game.horde.zombies_near(sentry.position, sentry.reach)
	var points := PackedVector3Array()
	points.resize(near.size())
	for i in near.size():
		points[i] = near[i].position() + chest

	# Nearest first: the sentry's pick then asks for no line of sight past the first zombie it sees.
	var sorted: bool = game.survivors_lane.live and near.size() > 1
	var order: PackedInt32Array = game.survivors_lane.nearest_first(points, sentry.muzzle(), sentry.min_range, sentry.reach) \
		if sorted else PackedInt32Array(range(near.size()))
	for i in order:
		var entity: int = game.horde.entity_id_for(near[i])

		if entity != 0:
			out.append({"id": entity, "at": points[i]})

	return out


func _hit(t: Dictionary, target: Dictionary, point: Vector3) -> void:
	var victim := int(target["id"])
	var hit := GSDamage.make(int(t["owner"]), victim, float(t["damage"]), game.combat.damage_type(&"strike"))
	hit.point = point
	hit.direction = (point - (t["sentry"] as GSSentry).muzzle()).normalized()
	hit.tick = int(float(game.now()) * float(game.tick_rate))
	hit.weapon_id = &"turret"
	var _applied: Variant = game.combat.apply_damage(hit)


func describe() -> Dictionary:
	var rows: Array = []

	for id: int in turrets:
		rows.append({"id": id, "owner": String(turrets[id]["owner_key"]), "sentry": (turrets[id]["sentry"] as GSSentry).describe()})

	return {"turrets": rows}
