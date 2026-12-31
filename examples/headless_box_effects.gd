extends "zz_suite.gd"

const ZzEvents := preload("../game/net/zz_events.gd")
const ZzHazards := preload("../game/zz_hazards.gd")
const ZzLoot := preload("../game/zz_loot.gd")
const ZzNpcs := preload("../game/zz_npcs.gd")
const ZzController := preload("../game/zz_controller.gd")
const ZzBoxTurret := preload("../game/zz_box_turret.gd")

## The revamped boxes, each opened in a quiet world with its numbers pinned (min == max). Counts sections AND checks.

const SECTIONS := 9
const CHECKS := 31

const SPOT := Vector3(0.0, 0.05, 14.0)
const AWAY := Vector3(0.0, 0.0, -8.0)


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	load("res://game/zz_packs.gd").root = "res://addons"
	_run.call_deferred()


func _run() -> void:
	print("zombiezone box effects")
	print("")
	await _test_life_boxes()
	await _test_round_boxes()
	await _test_thrown_loot()
	await _test_bombs()
	await _test_crate_physics()
	await _test_refill()
	await _test_areas_and_wire()
	await _test_time_bomb_ticks()
	await _test_bot_stands_in_shocks()

	for world in _worlds.duplicate():
		await _dispose(world)

	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


static func _setup(c: ZzConfig) -> void:
	_quiet(c)
	c.director_enabled = false
	c.weight_enabled = true


## Two survivors, the opener at SPOT and a buddy well outside any radius.
func _pair_world(bots: bool = false) -> ZzGame:
	var game := await _world(_setup)

	for i in 2:
		var player := game.add_player(StringName("u%d" % (100 + i)), "Survivor%d" % i)
		player.is_bot = bots

	game.start()
	await _sim(game, 0.25)
	game.survivors()[0].place_at(SPOT, 0.0)
	game.survivors()[1].place_at(SPOT + AWAY, 0.0)
	await _sim(game, 0.25)
	return game


func _pin(game: ZzGame, id: StringName, key: String, value: float) -> void:
	(game.boxes.types[id]["params"] as Dictionary)[key] = [value, value]


## Crates are engine bodies: they move on physics frames, of which [method _sim] runs one in eight ticks.
func _fall(game: ZzGame, seconds: float) -> void:
	for i in int(seconds * float(Engine.physics_ticks_per_second)):
		await get_tree().physics_frame
		game.simulate(TICK)


## Opened as a bonus, so the chaos rolls leave it alone.
func _open(game: ZzGame, id: StringName) -> void:
	game.boxes.open(id, game.survivors()[0], SPOT, true)


func _test_life_boxes() -> void:
	_section("heal, help, back from the dead, 9 lives")
	var game := await _pair_world()
	var me := game.survivors()[0]
	var buddy := game.survivors()[1]
	me.health.health = 30.0
	_open(game, &"heal")
	await _sim(game, 0.2)
	_check(is_equal_approx(me.health.health, me.health.max_health), "Heal fills the opener at once", str(me.health.health))
	_hurt(game, me, 1000.0)
	_check(me.is_down(), "a heavy hit downs the opener")
	_open(game, &"help")
	await _sim(game, 0.2)
	_check(me.is_up(), "Help stands a downed opener up")
	_pin(game, &"back-from-the-dead", "fraction", 1.0)
	game._die(buddy, &"", &"test")
	_open(game, &"back-from-the-dead")
	await _sim(game, 0.2)
	_check(buddy.is_alive(), "Back From The Dead brings a dead survivor back")
	_pin(game, &"9-lives", "delay", 1.0)
	_open(game, &"9-lives")
	game._die(me, &"", &"test")
	await _sim(game, 0.5)
	_check(not me.is_alive(), "9 Lives waits out its delay")
	await _sim(game, 1.0)
	_check(me.is_alive() and not game.boxes.is_active(&"9-lives", me.player_id), "9 Lives brings its holder back and spends the stack")
	_test_own_instakill(game)
	_finished()


func _test_own_instakill(game: ZzGame) -> void:
	var me := game.survivors()[0]
	game.boxes.types[&"instant-kill"]["params"]["impacts"] = ["self"]
	game.boxes.run([{"do": "effect", "name": "instakill"}], {"opener": me, "at": SPOT, "box": &"instant-kill"})
	_check(game.boxes.zombie_damage(ZzNpcs.COMMON, 50.0, 1.0, me.player_id) > 50.0
		and is_equal_approx(game.boxes.zombie_damage(ZzNpcs.COMMON, 50.0, 1.0, &"somebody-else"), 1.0),
		"an opener's own Instakill boosts only their shots")
	var spit := game.horde.spawner.spawn(ZzNpcs.SPITTER, SPOT + AWAY, &"test")
	var hit := GSDamage.make(me.entity_id, 0, 160.0, null)
	hit.base_amount = 40.0
	var rated := spit.def.max_health / (spit.node.get_node(^"Health") as GSHealth).max_health
	var held := game.horde.limb_damage(spit, hit)
	hit.attacker = 0
	_check(is_equal_approx(held, 40.0 * rated) and is_equal_approx(game.horde.limb_damage(spit, hit), 160.0 * rated),
		"and the boost does not reach the limbs its holder hits", "%.1f" % held)


func _test_round_boxes() -> void:
	_section("lifeline and hit the gym last the round; turret numbers are the box's")
	var game := await _pair_world()
	var me := game.survivors()[0]
	_open(game, &"lifeline")
	_open(game, &"hit-the-gym")
	await _sim(game, 0.5)
	_check(game.boxes.is_active(&"lifeline"), "Lifeline is on for the game")
	_check(me.controller.has_modifier(ZzController.CRAWL_BOOST), "and every survivor holds the crawl modifier")
	var admin: GDScript = load("res://addons/gs_player_controller/fp/core/gs_fps_admin_modifiers.gd")
	var missing: Array = admin.definitions().filter(func(m): return not me.controller.motor.modifier_defs.has(m.id)).map(func(m): return m.id)
	_check(missing.is_empty(), "the game's modifiers leave every admin modifier a slot", str(missing))
	_check(me.weapons.arsenal.carry != game.carry.carry, "Hit The Gym gives its holder a carry limit of their own")
	game.boxes.end_round()
	await _sim(game, 0.1)
	_check(not game.boxes.is_active(&"lifeline") and not me.controller.has_modifier(ZzController.CRAWL_BOOST), "the round's end takes Lifeline off")
	_check(me.weapons.arsenal.carry == game.carry.carry, "and hands the shared carry limit back")

	for key: String in ZzBoxTurret.KEYS:
		_pin(game, &"turret", key, 7.0)

	var action := ZzBoxTurret.make_action(game.boxes, {"do": "turret", "seconds": 1.0}, {"box": &"turret"})
	_check(ZzBoxTurret.KEYS.all(func(k: String) -> bool: return is_equal_approx(float(action[k]), 7.0)), "the turret box's numbers win over the outcome's", str(action))
	_finished()


func _test_thrown_loot() -> void:
	_section("med supplies and more wishes throw loot")
	var game := await _pair_world()
	_pin(game, &"med-supplies", "medkits", 2.0)
	_pin(game, &"med-supplies", "pills", 3.0)
	_pin(game, &"med-supplies", "defibs", 1.0)
	var kinds: Array[StringName] = [ZzLoot.MEDKIT, ZzLoot.PILLS, ZzLoot.DEFIB]
	var before := kinds.map(func(k: StringName) -> int: return game.loot.count_of(k))
	_open(game, &"med-supplies")
	var thrown := [0, 1, 2].map(func(i: int) -> int: return game.loot.count_of(kinds[i]) - int(before[i]))
	_check(thrown == [2, 3, 1], "Med Supplies throws what its numbers say", str(thrown))
	_pin(game, &"more-wishes", "boxes", 3.0)
	var boxes_before := game.loot.count_of(ZzLoot.BOX)
	_open(game, &"more-wishes")
	_check(game.loot.count_of(ZzLoot.BOX) - boxes_before == 3, "More Wishes launches that many boxes")
	_finished()


func _test_bombs() -> void:
	_section("a launched crate falls; a bomb waits for its fuse")
	var game := await _pair_world()
	var me := game.survivors()[0]
	var high := SPOT + Vector3(6.0, 4.0, 0.0)
	var crate: int = game.crates.launch(high, Vector3.ZERO, ZzLoot.BOX, &"heal")
	await _fall(game, 2.0)
	var rested: Vector3 = game.loot.position_of(crate)
	_check(rested.y < high.y - 2.0 and rested.y > -1.0, "a launched crate comes down on the floor and stays in the map", str(rested))
	var _bomb: int = game.crates.bomb(me.feet() + Vector3(0.0, 0.5, 0.0), Vector3.ZERO, 1.0, 4.0, 40.0)
	var health := me.health.health
	await _sim(game, 0.5)
	_check(game.loot.count_of(ZzLoot.BOMB) == 1 and is_equal_approx(me.health.health, health), "a bomb is harmless until its fuse runs out")
	await _sim(game, 1.0)
	_check(game.loot.count_of(ZzLoot.BOMB) == 0 and me.health.health < health, "then it goes off and hurts", str(me.health.health))
	_finished()


func _test_crate_physics() -> void:
	_section("a shot slides a crate along the floor; a hard throw does not go through it")
	var game := await _pair_world()
	var crate: int = game.crates.launch(SPOT + Vector3(6.0, 1.0, 0.0), Vector3.ZERO, ZzLoot.BOX, &"heal")
	await _fall(game, 2.0)
	var from: Vector3 = game.loot.position_of(crate)
	var aim := from + Vector3(0.0, 0.2, 0.0)
	var origin := aim + Vector3(-2.0, 1.5, 0.0)
	var hit: int = game.ballistics.native.crate_shoot(game, origin, aim - origin, 10.0, 40.0)
	await _fall(game, 1.5)
	var to: Vector3 = game.loot.position_of(crate)
	_check(hit >= 0 and to.x - from.x > 0.2, "a shot from above and behind pushes it on", "%s to %s" % [from, to])
	_check(to.y > -0.1 and to.y < from.y + 0.5, "along the floor, not into it", str(to))
	var thrown: int = game.crates.launch(SPOT + Vector3(9.0, 3.0, 0.0), Vector3(0.0, -30.0, 0.0), ZzLoot.BOX, &"heal")
	await _fall(game, 2.0)
	_check(game.loot.exists(thrown) and game.loot.position_of(thrown).y > -0.1, "thrown straight down, it stays on top",
		str(game.loot.position_of(thrown)))
	_finished()


func _test_refill() -> void:
	_section("refill fills every survivor's reserve")
	var game := await _pair_world()
	var buddy := game.survivors()[1]
	var held: GSWeaponSlot = buddy.weapons.arsenal.current()
	var pool: StringName = held.def.ammo_type
	var ammo: GSWeaponAmmo = buddy.weapons.arsenal.ammo()
	ammo.set_count(pool, 0)
	_check(ammo.cap(pool) > 0 and ammo.count(pool) == 0, "an emptied reserve", "%s %d" % [pool, ammo.count(pool)])
	_open(game, &"refill")
	_check(ammo.count(pool) == ammo.cap(pool), "is full again, the other survivor's too", "%d of %d" % [ammo.count(pool), ammo.cap(pool)])
	_finished()


func _test_areas_and_wire() -> void:
	_section("fire tells the clients its flame height")
	var game := await _pair_world()
	_pin(game, &"fire", "flame_height", 3.0)
	_pin(game, &"fire", "satellites", 0.0)
	var told: Array = []
	game.hazards.area_added.connect(func(_id: int, kind: StringName, _at: Vector3, _r: float, _s: float, h: float) -> void: told.append([kind, h]))
	_open(game, &"fire")
	_check(told == [[ZzHazards.BOX_FIRE, 3.0]], "the area is announced with the rolled height", str(told))
	var read := GSSimZzWire.read_hazard(GSNetReader.new(GSSimZzWire.write_hazard(4, ZzHazards.BOX_FIRE, SPOT, 6.0, 10.0, 3.0)))
	_check(bool(read["ok"]) and read["id"] == 4 and read["kind"] == ZzHazards.BOX_FIRE and absf(float(read["height"]) - 3.0) < 0.1, "and the height survives the wire", str(read))
	_finished()


func _test_time_bomb_ticks() -> void:
	_section("a time bomb ticks in one piece until the bang")
	var game := await _pair_world()
	game.boxes.types[&"time-bomb"]["duration"] = {"mode": "seconds", "min": 3.0, "max": 3.0}
	_pin(game, &"time-bomb", "explosions", 1.0)
	var told: Array = []
	var ended: Array = []
	game.hazards.area_added.connect(func(id: int, kind: StringName, _at: Vector3, _r: float, _s: float, _h: float) -> void:
		if kind == ZzHazards.TICKING:
			told.append(id))
	game.hazards.area_ended.connect(func(id: int) -> void: ended.append(id))
	_open(game, &"time-bomb")
	await _sim(game, 2.5)
	_check(told.size() == 1 and ended.is_empty(), "the fuse is one area, never renewed", "%s ended %s" % [told, ended])
	await _sim(game, 1.0)
	_check(told.size() == 1 and ended.has(told[0]), "and the bang takes it away", "%s ended %s" % [told, ended])
	_finished()


func _test_bot_stands_in_shocks() -> void:
	_section("a stand-in does not walk in the electric area")
	var game := await _pair_world(true)
	var bot := game.survivors()[0]
	var buddy := game.survivors()[1]
	buddy.is_bot = false
	buddy.place_at(SPOT + Vector3(0.0, 0.0, -14.0), 0.0)
	var from := bot.feet()
	await _sim(game, 2.0)
	_check(bot.feet().distance_to(from) > 1.0, "free, it walks to its team", str(bot.feet().distance_to(from)))
	bot.place_at(SPOT, 0.0)
	var _id := game.hazards.add(ZzHazards.BOX_ELECTRIC, SPOT, 6.0, 30.0, 0.0, 0)
	await _sim(game, 0.5)
	from = bot.feet()
	await _sim(game, 2.0)
	_check(bot.feet().distance_to(from) < 0.3, "inside the area it stands still", str(bot.feet().distance_to(from)))
	_finished()
