extends RefCounted

const ZzConfig := preload("zz_config.gd")
const ZzLoot := preload("zz_loot.gd")
const ZzBoxSettle := preload("zz_box_settle.gd")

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
## Set while [method launch] adds its own loot entry, so the loot-added handler leaves the body to it.
var _launching: bool = false
var _rng := RandomNumberGenerator.new()
## Who pushes the crates and which of them moved, asked of gs-sim (`GSSimZzWalkers`).
var _walkers: Object = preload("zz_native.gd").create(&"GSSimZzWalkers")


func _init(p_game: Object) -> void:
	game = p_game
	var loot = game.loot
	var _a: int = loot.added.connect(GSSimZzTicks.crate_added.bind(self))
	var _r: int = loot.removed.connect(GSSimZzTicks.crate_removed.bind(self))
	game.add_child(ZzBoxSettle.new(self))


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
	var _l := _box.lost.connect(GSSimZzTicks.crate_lost.bind(self))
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


## Puts a loot entry at [param at] and throws it at [param velocity]: a box (`ZzLoot.BOX`, [param item]
## its type), any other loot kind (whether or not `crate_kinds` names it), or a bomb. It flies, slides,
## settles and stays usable. [param lifetime] 0 or less: never expires. Server side; the loot id.
## With physics off or `crate_max_bodies` reached it lies still on the floor under [param at].
func launch(at: Vector3, velocity: Vector3, kind: StringName = ZzLoot.BOX, item: StringName = &"",
		lifetime: float = -1.0) -> int:
	return GSSimZzTicks.launch_crate(self, at, velocity, kind, item, lifetime)


## A bomb thrown from [param at]: it slides along the floor and goes off [param fuse] seconds from now,
## [param damage] at the centre of [param radius] to survivors and zombies. Server side; the loot id.
func bomb(at: Vector3, velocity: Vector3, fuse: float, radius: float, damage: float, owner: int = 0) -> int:
	var id := launch(at, velocity, ZzLoot.BOMB)
	if id >= 0:
		var live := Bomb.new()
		live.at_time = GSSimZzTicks.crate_time(self) + fuse
		live.radius = radius
		live.damage = damage
		live.owner = owner
		_bombs[id] = live
	return id


## One server tick: due bombs, survivors and zombies push, the box steps, the loot follows the bodies, and the
## moved ones go out at `crate_sync_hz`.
# native-twin: GSSimZzTicks.crates_tick
func tick(delta: float) -> void:
	_ticks.crates_tick(self, delta, MOVE_EPSILON, _lost_modes)


var _pending: Dictionary = {}
var _ticks: Object = preload("zz_native.gd").create(&"GSSimZzTicks")
var _lost_modes := Vector2i(GSPropBodyBox.LostMode.REMOVE, GSPropBodyBox.LostMode.LAST_REST)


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
