extends RefCounted

## Grenades in the hand: every type shares the thrown slot (def slot 5, key 4), the molotov, pipe bomb and bile jar
## this game adds to the catalogue, and the armed grenade (pin pulled or rag lit while the trigger is held; the fuse runs in the
## hand). No `class_name`.

const ZzPackList := preload("zz_packs.gd")
const ZzHazards := preload("zz_hazards.gd")

const THROWN := "res://addons/gs_weapon/behaviour/gs_weapon_thrown.gd"
const SELF := "res://game/zz_throwables.gd"
const SOURCE := &"zz_throwables"
const MOLOTOV := &"zz_molotov"
const PIPE := &"zz_pipe_bomb"
const BILE := &"zz_bile_jar"
const SLOT := 5
const TICK_RATE := 64
## The most grenades of different types one survivor holds when `weapons.thrown_capacity` is 0 (unlimited).
const UNLIMITED := 16


static func register() -> void:
	var me: Script = load(SELF)
	ZeePackSource.register(SOURCE, me, Callable(me, &"pack_defs"))


# hot-script: registration only, at load
static func art_rows() -> Dictionary: # perf-lint: allow untyped_array catalogue rows, read at registration
	return { # perf-lint: allow alloc built at registration
		MOLOTOV: {"model": "res://game/throwables/molotov.tscn", "motion": "thrown", "world_scale": 1.0}, # perf-lint: allow alloc built at registration
		PIPE: {"model": "res://game/throwables/pipe_bomb.tscn", "motion": "thrown", "world_scale": 1.0}, # perf-lint: allow alloc built at registration
		BILE: {"model": "res://game/throwables/bile_jar.tscn", "motion": "thrown", "world_scale": 1.0}, # perf-lint: allow alloc built at registration
	}


## Fresh defs on every call. The fuse equals the charge time: held to the end it goes off in the hand.
# hot-script: registration only, at load
static func pack_defs(table: Dictionary) -> Array[GSWeaponDef]: # perf-lint: allow untyped_array the pack source table, at registration
	var out: Array[GSWeaponDef] = [] # perf-lint: allow alloc built at registration
	out.append(_def(table, MOLOTOV, "Molotov", [&"thrown", &"molotov"], &"zz_molotov_ammo", # perf-lint: allow alloc built at registration
		float(ZzPackList.cfg("weapons.molotov_burn_limit", 7.0)), 14.0, 3.5, 10.0))
	out.append(_def(table, PIPE, "Pipe Bomb", [&"thrown", &"pipe_bomb", &"explosive"], &"zz_pipe_ammo", # perf-lint: allow alloc built at registration
		float(ZzPackList.cfg("weapons.pipe_fuse_limit", 6.0)), 15.0, 5.0, 320.0))
	# No fuse: it breaks where it lands and is never armed in the hand. The charge is only the wind-up.
	var jar := _def(table, BILE, "Bile Jar", [&"thrown", &"bile"], &"zz_bile_ammo", 1.0, 14.0, 4.0, 0.0) # perf-lint: allow alloc built at registration
	var _fuse := jar.params.erase(&"fuse_ticks")
	out.append(jar)
	return out


# hot-script: registration only, at load
static func _def(table: Dictionary, id: StringName, shown: String, tags: Array[StringName], ammo: StringName, # perf-lint: allow untyped_array the pack source table, at registration
		limit: float, speed: float, radius: float, damage: float) -> GSWeaponDef:
	var def := GSWeaponDef.new()
	def.authored_tick_rate = TICK_RATE
	def.id = id
	def.display_name = shown
	def.behaviour_path = THROWN
	def.slot = SLOT
	def.weight = 0.6
	def.fire_mode = GSWeaponDef.Fire.CHARGE
	def.use_interval_ticks = TICK_RATE
	def.tags = tags
	def.ammo_type = ammo
	def.magazine = 0
	def.reserve = 1
	def.reserve_max = 3
	def.cost_per_use = 1
	def.auto_reload = false
	def.reload_ticks = 0
	var fuse := maxi(1, int(round(limit * float(TICK_RATE))))
	def.charge_ticks = fuse
	def.charge_requires_min = false
	def.deploy_ticks = int(round(0.35 * float(TICK_RATE)))
	def.holster_ticks = int(round(0.25 * float(TICK_RATE)))
	def.params = {&"fuse_ticks": fuse, &"speed_scales_with_cook": false} # perf-lint: allow alloc built at registration
	var b := GSWeaponBallistics.new()
	b.damage = 0.0
	var blast: Variant = table.get(&"blast", null)
	if blast is GSDamageType:
		b.damage_type = blast
	b.radius = 0.12
	b.life_ticks = 12 * TICK_RATE
	b.max_range = 100.0
	b.splash_hurts_owner = true
	b.splash_radius = radius
	b.splash_damage = damage
	b.speed = speed
	b.min_speed = speed
	b.gravity_scale = 1.0
	def.tuning = b
	return def


## Gives every grenade with a fuse in [param catalogue] gs-weapon's max hold time, its own fuse: held that long it is let
## go of, which the behaviour spawns as cooked off, and the trigger still down does nothing until pressed again.
static func setup_fuse_release(catalogue: GSWeaponCatalogue) -> void:
	for def in catalogue.weapons:
		if is_fused(def):
			var seconds := float(def.charge_ticks) / float(def.authored_tick_rate)
			def.params = def.params.merged({&"charge_max_hold_sec": seconds}, true)


## Whether [param def] is a grenade that is armed while held: a charged thrown weapon with a fuse.
# hot-script: per command, a few reads of the GDScript gs-weapon arsenal, no native twin yet
static func is_fused(def: GSWeaponDef) -> bool:
	return def != null and def.fire_mode == GSWeaponDef.Fire.CHARGE and def.tags.has(&"thrown") \
		and int(def.params.get(&"fuse_ticks", 0)) > 0 # perf-lint: allow dynamic_call a typed Dictionary read, only with a charge weapon


## Whether [param arsenal] has a grenade armed right now.
# hot-script: per command, a few reads of the GDScript gs-weapon arsenal, no native twin yet
static func cooking(arsenal: GSWeaponArsenal) -> bool:
	return arsenal != null and arsenal.charging_since() >= 0 and is_fused(arsenal.current_def())


## [method GSWeaponArsenal.give], keeping every other grenade already carried (they stack in the one slot).
# hot-script: one-off pickup, key press, drop or blast events
static func give(arsenal: GSWeaponArsenal, id: StringName, full: bool = true) -> GSResult:
	var def := arsenal.catalogue.get_def(id)
	if def == null or def.slot != SLOT:
		return arsenal.give(id, full)
	var before := widen(arsenal)
	var out := arsenal.give(id, full)
	narrow(arsenal, before)
	return out


## Opens the arsenal's slots to the grenade capacity; hand the result back to [method narrow].
static func widen(arsenal: GSWeaponArsenal) -> int: # hot-script: one-off pickup or key press events
	if arsenal.carry == null:
		arsenal.carry = GSWeaponCarry.new()
		arsenal.carry.enabled = false
	var before := arsenal.carry.slot_capacity
	var most := int(ZzPackList.cfg("weapons.thrown_capacity", 0))
	arsenal.carry.slot_capacity = maxi(before, most if most > 0 else UNLIMITED)
	return before


# hot-script: one-off pickup, key press, drop or blast events
static func narrow(arsenal: GSWeaponArsenal, before: int) -> void:
	arsenal.carry.slot_capacity = before


## The next weapon in the hand's slot, passing over grenade types with none left.
# hot-script: one-off pickup, key press, drop or blast events
static func cycle(arsenal: GSWeaponArsenal, tick: int) -> bool:
	var slot := arsenal.current_slot()
	var moved := false
	for _i in arsenal.weapons_in(slot).size() - 1:
		if not arsenal.cycle_slot(tick):
			break
		moved = true
		var def := arsenal.current_def()
		if slot != SLOT or def.ammo_type == &"" or arsenal.ammo().count(def.ammo_type) > 0:
			break
	return moved


## The arm rule on a command before the arsenal reads it: an armed grenade keeps the hand (no switching it away).
## One held to the end of its fuse is let go of by the arsenal itself ([method setup_fuse_release]).
# hot-script: per command, a few reads of the GDScript gs-weapon arsenal, no native twin yet
static func rule_command(player: Object, command: GSWeaponCommand) -> GSWeaponCommand:
	if player.weapons == null:
		return command
	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	if arsenal.charging_since() >= 0 and is_fused(arsenal.current_def()):
		command.slot = arsenal.current_slot()
	return command


## The player's weapon tick, telling the game when it armed a grenade or put one away.
# hot-script: per command, a few reads of the GDScript gs-weapon arsenal, no native twin yet
static func simulate(game: Object, player: Object, command: GSWeaponCommand, tick: int) -> GSWeaponOutcome:
	var out: GSWeaponOutcome = player.weapons.simulate_tick(command, tick)
	watch(game, player)
	return out


## [method give] for a rig: a grenade goes in beside the ones already held.
# hot-script: one-off pickup, key press, drop or blast events
static func rig_give(rig: ZeeWeaponRig, id: StringName) -> GSResult:
	var def := rig.arsenal.catalogue.get_def(id)
	if def == null or def.slot != SLOT:
		return rig.give(id, true)
	var before := widen(rig.arsenal)
	var out := rig.give(id, true)
	narrow(rig.arsenal, before)
	return out


## Tells the game when a grenade is armed or put away. Call after the player's weapon tick.
# hot-script: per command, a few reads of the GDScript gs-weapon arsenal, no native twin yet
static func watch(game: Object, player: Object) -> void:
	var now := cooking(player.weapons.arsenal)
	if now != player.cooking:
		player.cooking = now
		game.grenade_armed.emit(player.player_id, now)


## A grenade that went off in the hand instead of being thrown. Returns false for an ordinary throw.
# hot-script: one-off pickup, key press, drop or blast events
static func cooked_off(game: Object, player: Object, spawn: GSWeaponSpawn, def: GSWeaponDef) -> bool:
	if spawn.fuse_ticks > 0 or spawn.velocity != Vector3.ZERO or not is_fused(def):
		return false
	if def.tags.has(&"molotov"):
		# The bottle bursts at the holder's feet.
		spawn.velocity = Vector3.DOWN * 6.0
		return false
	var amount := spawn.splash_damage if spawn.splash_damage > 0.0 else spawn.damage
	if def.tags.has(&"pipe_bomb"):
		amount = maxf(amount, 300.0)
	game.explode(spawn.origin, spawn.splash_radius, amount, player.entity_id, ZzHazards.GRENADE, 0.5)
	return true


## A holder who dies with a grenade armed drops it live. Call before the dead arsenal gives up its guns.
# hot-script: one-off pickup, key press, drop or blast events
static func drop_armed(game: Object, player: Object) -> void:
	if player.weapons == null or not cooking(player.weapons.arsenal):
		return
	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	var def := arsenal.current_def()
	var left := arsenal.ticks_for(def, def.charge_ticks) - (int(game.current_tick()) - arsenal.charging_since())
	var spawn := GSWeaponSpawn.new()
	spawn.id = def.id
	spawn.origin = player.feet() + Vector3.UP
	spawn.velocity = Vector3.DOWN
	spawn.fuse_ticks = maxi(left, 1)
	var b := def.tuning as GSWeaponBallistics
	if b != null:
		spawn.splash_radius = b.splash_radius
		spawn.splash_damage = b.splash_damage
		spawn.gravity_scale = b.gravity_scale
	game._throw(player, spawn)
	var _taken := arsenal.take(arsenal.current_slot())
	player.cooking = false
	game.grenade_armed.emit(player.player_id, false)


## [method GSWeaponUseKey.step] for [param player], a grenade picked up joining the ones carried instead of swapping one
## out. [param holding] remembers who has Use down, so the tap that lands on release is widened too.
# hot-script: a single lookup, only while Use is held or let go of
static func use_drop(drops: GSWeaponDrops, key: GSWeaponUseKey, player: Object, held: bool, delta: float,
		holding: Dictionary[int, bool]) -> bool:
	var arsenal: GSWeaponArsenal = player.weapons.arsenal
	var id: int = player.entity_id
	var before := 0
	if held or holding.has(id):
		if held:
			holding[id] = true
		else:
			var _gone := holding.erase(id)
		var found: Dictionary = drops.prompt_for(arsenal, player.eye_position(), player.aim_direction(), player.class_def) # perf-lint: allow untyped_array the addon's prompt
		var def: GSWeaponDef = arsenal.catalogue.get_def(StringName(str(found.get("weapon", "")))) # perf-lint: allow all only while Use is down
		if def != null and def.slot == SLOT:
			before = widen(arsenal)
	var used := key.step(drops, arsenal, player.eye_position(), player.aim_direction(), id, held, delta, player.class_def)
	if before > 0:
		narrow(arsenal, before)
	return used
