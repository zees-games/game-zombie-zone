extends Node
## Simulated bullets (sv_ballistics_*): on the authority gs-weapon's bridge over the combat manager, on a
## client mirrors of the server's bullets, and tracers for either. Off (sv_ballistics_enabled 0) is hitscan.

const PATH := "res://game/zz_ballistics.gd"
const ZzNative := preload("zz_native.gd")
const NATIVE_WORLD := "res://addons/gs_weapon/runtime/gs_weapon_bullet_world.gd"


## The game's own, taken at attach (the game script preloads this one, so it is not typed here).
var combat: GSCombatManager = null
var rules: GSWeaponBallisticsRules = null
var catalogue: GSWeaponCatalogue = null
var tick_rate: int = 64
var ammo_types: GSWeaponAmmoTypes = null
var authoritative: bool = true
## The game node: gs-sim tells it what a shot touches.
var game: Node = null
## Null on a client and without gs-weapon's ballistics rules.
var bridge: GSWeaponBulletBridge = null
var mirrors: GSWeaponBullets = null
var tracers: GSWeaponTracers = null
## gs-sim's GSSimZzBallistics, a child: the flight's step, the shots and a client's mirrors.
var native: Node = null
var _world: RefCounted = null


## Call once the combat manager is built, before the rule cvars are bound. Brings the weather, whose wind moves these.
static func attach(game: Node) -> void:
	preload("zz_weather.gd").attach(game as Node3D)
	var feel := game.get(&"combat_feel") as GSGameCombatFeel
	var flight := feel.ballistics as GSWeaponBallisticsRules
	if flight != null:
		flight.enabled = true
	var node: Node = (load(PATH) as GDScript).new()
	node.name = "Ballistics"
	node.set(&"rules", flight)
	node.set(&"combat", game.get(&"combat"))
	node.set(&"catalogue", game.call(&"weapon_catalogue"))
	node.set(&"tick_rate", game.get(&"tick_rate"))
	node.set(&"authoritative", game.get(&"authoritative"))
	node.set(&"ammo_types", game.get(&"ammo_types"))
	node.set(&"game", game)
	game.set(&"ballistics", node)
	var _linked := game.connect(&"world_clearing", Callable(node, &"_clear"))
	game.add_child(node)


func _ready() -> void:
	if authoritative and rules != null:
		bridge = GSWeaponBulletBridge.new()
		bridge.name = "Bullets"
		add_child(bridge)
		bridge.setup(combat, rules, tick_rate)
	native = ZzNative.create(&"GSSimZzBallistics") as Node
	if native != null:
		add_child(native)
		native.call(&"setup", self, tick_rate, authoritative)
		if bridge != null:
			bridge.ammo_types = ammo_types
			var _spawned := bridge.bullet_spawned.connect(Callable(native, &"on_spawned"))
			# After the bridge's own handlers, so the damage is dealt first.
			var _hit := bridge.bullets.hit.connect(Callable(native, &"on_hit"))
			var _expired := bridge.bullets.expired.connect(Callable(native, &"on_expired"))


## A client's bullets, built by [member native] when the server announces the first one.
func _build_mirrors() -> void:
	mirrors = GSWeaponBullets.new()
	mirrors.name = "BulletMirrors"
	mirrors.tick_rate = tick_rate
	var cast := Callable(native, &"mirror_cast")
	mirrors.cast_fn = cast
	if GSAddonApi.build_level("gs_weapon") >= 95:
		_world = (load(NATIVE_WORLD) as GDScript).new()
		mirrors.call(&"use_world", _world, cast)
	mirrors.expired.connect(Callable(native, &"forget"))
	mirrors.hit.connect(Callable(native, &"forget_hit"))
	add_child(mirrors)
	_trace(mirrors)


## Nothing drawn on a headless server or from a server's own sim thread.
# hot-script: once per set of bullets
func _trace(bullets: GSWeaponBullets) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	tracers = GSWeaponTracers.new()
	tracers.name = "Tracers"
	add_child(tracers)
	tracers.follow(bullets)


## Bullets of the old map do not fly on into the new one.
func _clear() -> void:
	for flying: GSWeaponBullets in [bridge.bullets if bridge != null else null, mirrors]:
		if flying != null:
			for id: int in flying.get(&"_ids").duplicate():
				var _gone := flying.despawn(id)
	if native != null:
		native.call(&"clear")
