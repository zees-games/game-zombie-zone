extends RefCounted

const ZzConfig := preload("zz_config.gd")
const ZzLoot := preload("zz_loot.gd")

## Ammo piles and boxes as real rigid bodies (gs-props' `crate` toy, kept apart from the map's toys).
## The server simulates and sends the awake ones ([signal moved_many]); the loot entry follows.
## Box outcomes that throw things use [method launch] and [method bomb].

const CHANNEL := "zz.crates"
const TOY := &"crate"

## Fastest a crate sinks or climbs while it counts as "moved" for the wire, metres.
const MOVE_EPSILON := 0.01
## A bomb's edge, metres.
const BOMB_SIZE := 0.3


class Bomb:
	var at_time: float
	var radius: float
	var damage: float
	var owner: int

## A batch of `[id, at, basis]` for the crates that moved since the last one.
signal moved_many(batch: Array)

var game = null

var _box: GSPropBodyBox = null
var _toys: Dictionary = {}
var _sent: Dictionary = {}
var _since_sync: float = 0.0
## Live bombs by loot id.
var _bombs: Dictionary[int, Bomb] = {}
## Set while [method launch] adds its own loot entry, so [method _on_added] leaves the body to it.
var _launching: bool = false
var _rng := RandomNumberGenerator.new()


func _init(p_game: Object) -> void:
	game = p_game
	var loot = game.loot
	var _a: int = loot.added.connect(_on_added)
	var _r: int = loot.removed.connect(_on_removed)


func enabled() -> bool:
	return game.config.physics_crates and game.authoritative


## How many crates are simulating now.
func active() -> int:
	return _box.awake_count() if _ready() else 0


func count() -> int:
	return _toys.size()


func toy_of(id: int) -> GSPropBody:
	return _toys.get(id)


## The loot id a toy stands for, or -1.
func id_of(toy: GSPropBody) -> int:
	for id: int in _toys:
		if _toys[id] == toy:
			return id
	return -1


func _ready() -> bool:
	return _box != null and is_instance_valid(_box) and _box.is_inside_tree()


func _kinds() -> PackedStringArray:
	return String(game.config.crate_kinds).split(",", false)


## The box, on the current map; rebuilt when the map was.
func _ensure() -> bool:
	if _ready():
		return true
	if game.map == null or not game.map.is_inside_tree():
		return false
	_toys.clear()
	_sent.clear()
	_box = GSPropBodyBox.new()
	_box.name = "Crates"
	_box.authoritative = true
	_box.draw = false
	_box.rules = GSPropBodyRules.new()
	_box.gravity = game.config.gravity
	_box.kill_y = game.map.kill_height()
	var _l := _box.lost.connect(_on_lost)
	var physics = game.physics
	if physics != null:
		_box.loose_layer = physics.layer_mask(&"toy")
		_box.loose_mask = physics.collision_mask(&"toy")
		_box.solid_layer = physics.layer_mask(&"prop")
		_box.solid_mask = physics.collision_mask(&"prop")
		_box.aim_mask = physics.layer_mask(&"world") | physics.layer_mask(&"prop") | physics.layer_mask(&"toy") | physics.layer_mask(&"barricade")
	game.map.add_child(_box)
	var built := _box.build([])
	if not built.ok:
		GSLog.warn(CHANNEL, "the crate box would not build", {"why": built.error.message})
		return false
	return true


func _apply_rules() -> void:
	var cfg: ZzConfig = game.config
	_box.rules.enabled = cfg.physics_crates
	_box.rules.max_awake = maxi(cfg.crate_max_active, 1)
	_box.rules.push_scale = cfg.crate_push
	_box.sleep_after = cfg.crate_sleep_seconds
	_box.fall_limit = cfg.crate_fall_limit
	_box.lost_mode = GSPropBodyBox.LostMode.REMOVE if cfg.crate_lost == 1 else GSPropBodyBox.LostMode.LAST_REST


func _on_added(id: int, kind: StringName, _item: StringName, at: Vector3) -> void:
	if _launching or not _kinds().has(String(kind)) or not _can_simulate():
		return
	var _toy := _add_body(id, kind, at)


func _can_simulate() -> bool:
	return enabled() and _toys.size() < game.config.crate_max_bodies and _ensure()


func _add_body(id: int, kind: StringName, at: Vector3) -> GSPropBody:
	_apply_rules()
	var def: Dictionary = _box.catalogue.get_def(TOY).duplicate(true)  # perf-lint: allow all once per body; gs-props defs are untyped
	def["mass"] = maxf(game.config.crate_mass, 0.25)
	# The size the client draws that kind at (ZzWorldView.add_loot).
	if kind == ZzLoot.BOMB:
		def["size"] = Vector3.ONE * BOMB_SIZE
	else:
		def["size"] = Vector3(0.73, 0.44, 0.3) if kind == &"ammo" else Vector3(0.55, 0.45, 0.55)
	var toy := _box.add_toy(TOY, at, 0.0, def)
	if toy != null:
		# A shot or a blast crosses a thin floor or wall between two steps without this.
		toy.body.continuous_cd = true
		_toys[id] = toy
		_sent[id] = true
	return toy


## Puts a loot entry at [param at] and throws it at [param velocity]: a box (`ZzLoot.BOX`, [param item]
## its type), any other loot kind (whether or not `crate_kinds` names it), or a bomb. It flies, slides,
## settles and stays usable. [param lifetime] 0 or less: never expires. Server side; the loot id.
## With physics off or `crate_max_bodies` reached it lies still on the floor under [param at].
func launch(at: Vector3, velocity: Vector3, kind: StringName = ZzLoot.BOX, item: StringName = &"",
		lifetime: float = -1.0) -> int:
	if not game.authoritative or (kind == ZzLoot.BOX and not game.config.boxes_enabled):
		return -1
	var loot: ZzLoot = game.loot
	if kind == ZzLoot.BOX:
		while loot.count_of(ZzLoot.BOX) >= game.config.max_boxes:
			loot.remove(loot.oldest(ZzLoot.BOX))
	var moving := _can_simulate()
	var where := at
	if not moving:
		var ground: Vector3 = game.ray_hit(at + Vector3(0.0, 0.5, 0.0), at + Vector3(0.0, -50.0, 0.0))
		if ground != Vector3.INF:
			where = ground
	_launching = true
	loot.in_flight = moving
	var id: int = loot.add(kind, item, where)
	loot.in_flight = false
	_launching = false
	if lifetime > 0.0:
		loot.expire_after(id, lifetime)
	if moving:
		var toy := _add_body(id, kind, where)
		if toy != null and toy.body != null:
			if kind == ZzLoot.BOMB:
				var slick := PhysicsMaterial.new()
				slick.friction = _between(game.config.crate_bomb_friction_min, game.config.crate_bomb_friction_max)
				toy.body.physics_material_override = slick
			# Through the box, so the awake cap knows it was just touched.
			var _hit := _box.hit(toy.body, toy.body.global_position, velocity, velocity.length() * toy.body.mass)
	return id


## A bomb thrown from [param at]: it slides along the floor and goes off [param fuse] seconds from now,
## [param damage] at the centre of [param radius] to survivors and zombies. Server side; the loot id.
func bomb(at: Vector3, velocity: Vector3, fuse: float, radius: float, damage: float, owner: int = 0) -> int:
	var id := launch(at, velocity, ZzLoot.BOMB)
	if id >= 0:
		var live := Bomb.new()
		live.at_time = game.now() + fuse
		live.radius = radius
		live.damage = damage
		live.owner = owner
		_bombs[id] = live
	return id


func _between(low: float, high: float) -> float:
	return _rng.randf_range(low, maxf(low, high))


func _tick_bombs() -> void:
	var now: float = game.now()
	for id: int in _bombs.keys():
		# An earlier one's blast may have ended the round and cleared this one.
		if not _bombs.has(id):
			continue
		var live: Bomb = _bombs[id]
		if now < live.at_time:
			continue
		var at: Vector3 = game.loot.position_of(id)
		game.loot.remove(id)
		game.explode(at, live.radius, live.damage, live.owner, &"box", 1.0)


## A crate fell out of the map. The box puts it back where it last rested, or where it was made if it
## never has; one made over nothing (thrown over a pit) is removed with its loot entry.
func _on_lost(toy: GSPropBody) -> void:
	var id := id_of(toy)
	if id < 0:
		return
	var back := _box.lost_mode == GSPropBodyBox.LostMode.LAST_REST
	if back and not _box.has_rested(toy):
		var from := toy.rest.origin
		back = game.ray_hit(from + Vector3(0.0, 0.5, 0.0), from + Vector3(0.0, -4.0, 0.0)) != Vector3.INF
	GSLog.debug(CHANNEL, "a crate fell out of the map", {"id": id, "recovered": back})
	if not back:
		game.loot.remove(id)


func _on_removed(id: int, _by: StringName) -> void:
	var toy: Variant = _toys.get(id)
	_toys.erase(id)
	_sent.erase(id)
	_bombs.erase(id)
	# A map change frees the box and its toys before the loot is cleared.
	if is_instance_valid(toy) and _ready():
		_box.remove_toy(toy as GSPropBody)


## One server tick: survivors and zombies push, the box steps, the loot follows the bodies, and the
## moved ones go out at `crate_sync_hz`.
func tick(delta: float) -> void:
	if not _bombs.is_empty():
		_tick_bombs()
	if _toys.is_empty() or not _ready():
		return
	_apply_rules()
	if not _box.rules.enabled:
		return
	_push_survivors()
	if game.config.crate_zombie_push and game.horde != null and game.horde.spawner != null:
		_push_zombies()
	_box.advance(delta)

	var loot = game.loot
	_looked = (_looked + 1) % maxi(_toys.size(), 1)
	var turn := 0
	for id: int in _toys.keys():
		var toy: GSPropBody = _toys[id]
		if not is_instance_valid(toy) or toy.body == null or not loot.exists(id):
			continue
		if turn == _looked:
			_wake_unsupported(toy)
		turn += 1
		var at := toy.body.global_position - Vector3(0.0, float(toy.def["size"].y) * 0.5, 0.0)
		var e: Dictionary = loot.entries[id]
		# A resting crate sends nothing; a turning one does, though it has not changed place.
		if (e["at"] as Vector3).distance_to(at) > MOVE_EPSILON or not _sent.has(id) or toy.body.angular_velocity.length_squared() > 0.01:
			e["at"] = at
			_pending[id] = true
	_since_sync += delta
	if not _pending.is_empty() and _since_sync >= 1.0 / maxf(game.config.crate_sync_hz, 1.0):
		_since_sync = 0.0
		_flush()


var _looked: int = 0
var _self_only: Array[RID] = [RID()]


## A sleeping body does not wake when what holds it up is destroyed, taken away, or was never
## there (the awake cap stops one mid-air), so each tick one looks under itself and stirs if bare.
func _wake_unsupported(toy: GSPropBody) -> void:
	var body := toy.body
	if not body.sleeping:
		return
	var size: Vector3 = toy.def["size"]
	_self_only[0] = body.get_rid()
	_ray.from = body.global_position
	_ray.to = _ray.from + Vector3.DOWN * (size.length() * 0.5 + 0.05)
	_ray.collision_mask = game.world_mask() | _box.loose_layer | _box.solid_layer
	_ray.exclude = _self_only
	var space := _box.get_world_3d().direct_space_state  # perf-lint: allow singleton_lookup one ray a tick, only with crates about
	if space.intersect_ray(_ray).is_empty():
		var _hit := _box.hit(body, body.global_position, Vector3.DOWN, 0.5 * body.mass)


var _pending: Dictionary = {}
var _ray := PhysicsRayQueryParameters3D.new()
var _no_exclude: Array[RID] = []


func _flush() -> void:
	var batch: Array = []
	for id: int in _pending.keys():
		var toy: GSPropBody = _toys.get(id)
		if toy == null or not is_instance_valid(toy) or toy.body == null:
			continue
		var at: Vector3 = game.loot.entries[id]["at"] if game.loot.exists(id) else toy.body.global_position
		batch.append([id, at, toy.body.global_basis.get_rotation_quaternion()])
		_sent[id] = true
	_pending.clear()
	if not batch.is_empty():
		moved_many.emit(batch)


## This tick's walkers against the toys, kept between ticks.
var _push_rows := preload("zz_push_rows.gd").new()


func _push_survivors() -> void:
	_push_rows.clear()
	for pid: StringName in game.players:
		var player = game.players[pid]
		if not player.is_alive() or player.watching:
			continue
		var state = player.controller.state
		var tunables = player.controller.tunables
		var radius: float = tunables.radius if tunables != null else 0.35
		var height: float = lerpf(tunables.stand_height, tunables.crouch_height, state.crouch_fraction) if tunables != null else 1.8
		_push_rows.add(state.position, state.velocity, radius, height)
	_push_rows.push(_box)


func _push_zombies() -> void:
	_push_rows.clear()
	for npc in game.horde.spawner.all_npcs():
		if not npc.is_alive():
			continue
		var v = npc.node.get(&"velocity")
		if not (v is Vector3) or (v as Vector3).length_squared() < 0.04:
			continue
		_push_rows.add(npc.position(), v, 0.34, 1.7)
	_push_rows.push(_box)


## A survivor's shot along [param direction] from [param origin]; the first crate on it is pushed
## along whatever it rests or leans on. Its loot toy's index, or -1.
func shoot(origin: Vector3, direction: Vector3, reach: float, damage: float) -> int:
	if _toys.is_empty() or damage <= 0.0 or not _ready() or not _box.rules.enabled:
		return -1
	var space := _box.get_world_3d().direct_space_state  # perf-lint: allow singleton_lookup a ray needs it, only with crates about
	var walls: int = game.world_mask()
	_ray.from = origin
	_ray.to = origin + direction.normalized() * reach
	_ray.collision_mask = walls | _box.loose_layer | _box.solid_layer
	_ray.exclude = _no_exclude
	var found := space.intersect_ray(_ray)
	if found.is_empty():
		return -1
	var toy := GSPropBodyBox.toy_of(found["collider"])
	# A map toy on the ray is [method ZzGame.push_toy]'s, which scales it by `props/forces.json`.
	var id := -1 if toy == null or toy.body == null else id_of(toy)
	if id < 0:
		return -1
	# Fired down into the floor, the push would only press it there: keep what runs along the surface.
	var along := direction.normalized()
	_ray.from = toy.body.global_position
	_ray.to = _ray.from + Vector3.DOWN * (float(toy.def["size"].y) * 0.5 + 0.25)
	_ray.collision_mask = walls
	_ray.exclude = [toy.body.get_rid()]  # perf-lint: allow alloc once a shot that hit a crate
	var ground := space.intersect_ray(_ray)
	if not ground.is_empty():
		var normal: Vector3 = ground["normal"]
		if along.dot(normal) < 0.0:
			along = along.slide(normal)
		if along.length_squared() < 0.01:
			along = normal
	var speed := clampf(damage * GSPropBodyBox.SHOT_SPEED_PER_DAMAGE, GSPropBodyBox.SHOT_SPEED_MIN,
		GSPropBodyBox.SHOT_SPEED_MAX) * _factor(id, "shot_push", game.config.crate_shot_push_min, game.config.crate_shot_push_max)
	var mass := clampf(toy.body.mass, 0.25, GSPropBodyBox.SHOT_MASS_CAP)
	return _box.hit(found["collider"], found["position"], along, speed * mass)


## A blast at [param at]: every crate within [param radius] is thrown away from it.
func blast(at: Vector3, radius: float, speed: float) -> int:
	if _toys.is_empty() or not _ready() or not _box.rules.enabled:
		return 0
	# gs-props pushes by the toy's `mass` (each toy has its own def), so scaling that for the call
	# gives every box type its own force.
	var masses: Dictionary[int, float] = {}  # perf-lint: allow all once per blast
	var any := false

	for id: int in _toys:
		var toy: GSPropBody = _toys[id]
		var factor := _factor(id, "blast_force", game.config.crate_blast_min, game.config.crate_blast_max)
		masses[id] = float(toy.def["mass"])
		toy.def["mass"] = masses[id] * factor
		any = any or factor > 0.0

	var moved := _box.blast(at, radius, speed) if any else 0

	for id: int in masses:
		if _toys.has(id):
			(_toys[id] as GSPropBody).def["mass"] = masses[id]

	return moved


## A crate's own `key` [min, max] when it holds a box whose profile sets it, else the cvar pair.
func _factor(id: int, key: String, low: float, high: float) -> float:
	var item: StringName = (game.loot.entries.get(id, {}) as Dictionary).get("item", &"")  # perf-lint: allow all a shot or a blast, not per tick

	if game.boxes != null and game.boxes.types.has(item):
		return game.boxes.number(item, key, low, high)

	return _between(low, high)


func describe() -> Dictionary:
	return {"crates": _toys.size(), "active": active(), "on": enabled()}
