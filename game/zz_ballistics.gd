extends Node
## Simulated bullets (sv_ballistics_*): on the authority gs-weapon's bridge over the combat manager, on a
## client mirrors of the server's bullets, and tracers for either. Off (sv_ballistics_enabled 0) is hitscan.

const PATH := "res://game/zz_ballistics.gd"
const NATIVE_WORLD := "res://addons/gs_weapon/runtime/gs_weapon_bullet_world.gd"

## Authority: a flown bullet of [param shot] stopped or ran out at [param end]; [param normal] is the map surface's, or zero
## when it hit a body or nothing. What the map toys and the decals follow in place of the muzzle's ray.
signal landed(shot: GSShot, end: Vector3, normal: Vector3)

## The game's own, taken at attach (the game script preloads this one, so it is not typed here).
var combat: GSCombatManager = null
var rules: GSWeaponBallisticsRules = null
var catalogue: GSWeaponCatalogue = null
var tick_rate: int = 64
var ammo_types: GSWeaponAmmoTypes = null
var authoritative: bool = true
## Null on a client and without gs-weapon's ballistics rules.
var bridge: GSWeaponBulletBridge = null
var mirrors: GSWeaponBullets = null
var tracers: GSWeaponTracers = null
## Server bullet id -> mirror id.
var _ids: Dictionary[int, int] = {}
## A client's flight clock, in ticks, and the part of a tick not yet flown.
var _clock: int = 0
var _owed: float = 0.0
var _world: RefCounted = null
## Bridge bullet id -> the shot it flies for, and its muzzle direction.
var _shots: Dictionary[int, GSShot] = {}
var _along: Dictionary[int, Vector3] = {}
var _firing: GSShot = null


## Call once the combat manager is built, before the rule cvars are bound. Brings the weather, whose wind moves these.
static func attach(game: Node) -> void:
	preload("zz_weather.gd").attach(game as Node3D)
	var feel := game.get(&"combat_feel") as GSGameCombatFeel
	var flight := feel.ballistics as GSWeaponBallisticsRules
	if flight == null:
		return
	flight.enabled = true
	var node: Node = (load(PATH) as GDScript).new()
	node.name = "Ballistics"
	node.set(&"rules", flight)
	node.set(&"combat", game.get(&"combat"))
	node.set(&"catalogue", game.call(&"weapon_catalogue"))
	node.set(&"tick_rate", game.get(&"tick_rate"))
	node.set(&"authoritative", game.get(&"authoritative"))
	node.set(&"ammo_types", game.get(&"ammo_types"))
	game.set(&"ballistics", node)
	var _linked := game.connect(&"world_clearing", Callable(node, &"_clear"))
	var _marked := node.connect(&"landed", Callable(game, &"_on_bullet_landed"))
	game.add_child(node)


func _ready() -> void:
	set_physics_process(not authoritative)
	if authoritative:
		bridge = GSWeaponBulletBridge.new()
		bridge.name = "Bullets"
		add_child(bridge)
		bridge.setup(combat, rules, tick_rate)
		bridge.ammo_types = ammo_types
		bridge.bullet_spawned.connect(_on_spawned)
		# After the bridge's own handlers, so the damage is dealt first.
		bridge.bullets.hit.connect(_on_bullet_hit)
		bridge.bullets.expired.connect(_on_bullet_expired)


## A client has no sim tick to hang its mirrors on; the authority's flight is stepped by the game.
# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func _physics_process(delta: float) -> void:
	if mirrors == null or mirrors.count() == 0:
		_owed = 0.0
		return
	_owed += delta * tick_rate
	while _owed >= 1.0:
		_owed -= 1.0
		_clock += 1
		step(_clock)


## [method GSCombatManager.resolve_shot] with the shot's bullets flown when [param def] has flight data.
# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func resolve_shot(shot: GSShot, def: GSWeaponDef) -> GSShot:
	if bridge == null:
		return combat.resolve_shot(shot)
	_firing = shot
	var resolved := bridge.resolve_shot(shot, def.tuning as GSWeaponBallistics if def != null else null)
	_firing = null
	return resolved


## Whether [method resolve_shot] flies [param shot], so what it touches is told by [signal landed] and not now.
# hot-script: once per shot, thin glue over gs-weapon's rules
func flies(shot: GSShot, def: GSWeaponDef) -> bool:
	return bridge != null and shot.deferred and def != null and GSWeaponBallisticsRules.simulates(rules, def.tuning as GSWeaponBallistics)


# hot-script: once per bullet fired
func _on_spawned(id: int, _owner_id: int, _weapon_id: StringName, _origin: Vector3, velocity: Vector3) -> void:
	if _firing != null:
		_shots[id] = _firing
		_along[id] = velocity.normalized()


# hot-script: once per bullet that hits
func _on_bullet_hit(id: int, _owner_id: int, info: Variant, _distance: float, _mult: float, _tuning: GSWeaponBallistics) -> void:
	if not _shots.has(id):
		return
	var shot := _shots[id]
	_shots.erase(id)
	_along.erase(id)
	var hit := info.get("trace") as GSHitbox.Hit
	landed.emit(shot, info.get("position", shot.origin), hit.normal if hit != null and hit.blocked else Vector3.ZERO)


# hot-script: once per bullet that ran out
func _on_bullet_expired(id: int) -> void:
	if not _shots.has(id):
		return
	var shot := _shots[id]
	var along := _along[id]
	_shots.erase(id)
	_along.erase(id)
	landed.emit(shot, shot.origin + along * shot.max_range, Vector3.ZERO)


## One tick of the flight: the authority's bullets, or a client's mirrors.
# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func step(now_tick: float) -> void:
	if bridge != null:
		if bridge.bullets.count() > 0:
			if tracers == null:
				_trace(bridge.bullets)
			bridge.tick(now_tick)
	elif mirrors != null and mirrors.count() > 0:
		if _world != null:
			_world.set(&"combat", combat)  # perf-lint: allow dynamic_call native world from a newer gs-weapon, loaded by path
		mirrors.step(now_tick)


## Client: a bullet the server announced flies the same path here, for its tracer.
# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func mirror(server_id: int, weapon_id: StringName, origin: Vector3, velocity: Vector3, owner_id: int) -> void:
	if bridge != null or not catalogue.has(weapon_id) or velocity.length_squared() < 0.000001:
		return
	var tuning := catalogue.get_def(weapon_id).tuning as GSWeaponBallistics
	if tuning == null:
		return
	if mirrors == null:
		mirrors = GSWeaponBullets.new()
		mirrors.name = "BulletMirrors"
		mirrors.tick_rate = tick_rate
		mirrors.cast_fn = _mirror_cast
		if GSAddonApi.build_level("gs_weapon") >= 95:
			_world = (load(NATIVE_WORLD) as GDScript).new()
			mirrors.call(&"use_world", _world, _mirror_cast)  # perf-lint: allow dynamic_call once, when the mirrors are built
		mirrors.expired.connect(_forget)
		mirrors.hit.connect(func(id: int, _o: int, _i: Dictionary, _d: float, _m: float, _t: GSWeaponBallistics) -> void:
			_forget(id))
		add_child(mirrors)
		_trace(mirrors)
	mirrors.rules = rules
	var id := mirrors.spawn(owner_id, origin, velocity, tuning)
	if id > 0:
		_ids[server_id] = id


## Client: the server ended bullet [param server_id].
# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func end_mirror(server_id: int) -> void:
	if mirrors != null and _ids.has(server_id):
		var _gone := mirrors.despawn(int(_ids[server_id]))
	_ids.erase(server_id)


## Nothing drawn on a headless server or from a server's own sim thread.
# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func _trace(bullets: GSWeaponBullets) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	tracers = GSWeaponTracers.new()
	tracers.name = "Tracers"
	add_child(tracers)
	tracers.follow(bullets)


# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func _forget(mirror_id: int) -> void:
	var server_id: Variant = _ids.find_key(mirror_id)
	if server_id != null:
		_ids.erase(server_id)


## Bullets of the old map do not fly on into the new one.
func _clear() -> void:
	for flying: GSWeaponBullets in [bridge.bullets if bridge != null else null, mirrors]:
		if flying != null:
			for id: int in flying.get(&"_ids").duplicate():
				var _gone := flying.despawn(id)
	_ids.clear()
	_shots.clear()
	_along.clear()


# hot-script: thin glue, gs-weapon's bullet world flies the bullets
func _mirror_cast(from: Vector3, to: Vector3, owner_id: int) -> Dictionary:  # perf-lint: allow untyped_array the cast_fn contract of GSWeaponBullets
	var offset := to - from
	var dist := offset.length()
	if dist <= 0.0 or combat == null:
		return {}  # perf-lint: allow alloc the cast_fn contract of GSWeaponBullets
	var shooter := combat.hitboxes_of(owner_id)
	combat.trace.exclude = [shooter] if shooter != null else []  # perf-lint: allow all cosmetic client mirror without the native world
	var hit := combat.trace.ray(from, offset / dist, dist, combat.hitbox_sets())
	return {"position": hit.point} if hit.ok() else {}  # perf-lint: allow all the cast_fn contract of GSWeaponBullets
