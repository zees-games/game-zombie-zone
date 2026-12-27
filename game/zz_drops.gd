extends RefCounted

const ZzLoot := preload("zz_loot.gd")
const ZzNpcs := preload("zz_npcs.gd")
const ZzWeapons := preload("zz_weapons.gd")
const ZzLootRules := preload("zz_loot_rules.gd")

## What a dead zombie leaves lying: ammunition from a common; ammunition, health, weapons, boxes and
## backpacks from a mutant (every special and the brute). Box boxes of [ZzBoxes]' own drop chance are separate.
##
## [b]Rates and counts are cvars[/b] (`zz_drop_*`, the "Items" group). `cfg/addon/zombie_zone/drops.yml`
## (and the operator's tiers, `ZOMBIE_ZONE_DROPS_*`, `--zombie_zone.drops.*`), read by gs-core's
## [GSAddonConfig], holds per-type tables: a `types.<kind>` or `classes.<class>` `chance`, `min`, `max`
## or `ammo_fraction` there replaces the cvar. The `windfall` and `famine` boxes scale chance and count.

const CHANNEL := "zz.drops"
const ADDON := "zombie_zone"

const AMMO_CATEGORY := &"ammo"
const HEALTH_CATEGORY := &"health"
const WEAPON_CATEGORY := &"weapon"
const BOX_CATEGORY := &"box"
const BACKPACK_CATEGORY := &"backpack"
## Box effects whose `chance` and `count` scale the drops while they last.
const BOXES: Array[StringName] = [&"windfall", &"famine"]
## Draws of the weapon list before ammo is laid instead.
const WEAPON_TRIES := 12

## item -> [loot kind, category]. Pills are the small health; a medkit is the rare big one.
const ITEMS := {
	&"ammo": [ZzLoot.AMMO, AMMO_CATEGORY],
	&"pills": [ZzLoot.PILLS, HEALTH_CATEGORY],
	&"medkit": [ZzLoot.MEDKIT, HEALTH_CATEGORY],
	&"defib": [ZzLoot.DEFIB, HEALTH_CATEGORY],
	&"weapon": [ZzLoot.WEAPON, WEAPON_CATEGORY],
	&"box": [ZzLoot.BOX, BOX_CATEGORY],
	&"backpack": [ZzLoot.BACKPACK, BACKPACK_CATEGORY],
}

const DEFAULTS := {
	"drops": {
		"enabled": true,
		"items": {"ammo": 1.0, "pills": 1.0, "medkit": 0.25, "defib": 0.06, "weapon": 1.0, "box": 1.0, "backpack": 1.0},
		"classes": {
			"common": {"items": {"ammo": 1.0, "pills": 1.0, "medkit": 0.05, "defib": 0.01}},
		},
		"types": {
			"leaper": {"categories": {"ammo": 1.0, "health": 0.9}},
			"strangler": {"categories": {"ammo": 0.8, "health": 1.4}},
			"bloater": {"categories": {"ammo": 0.7, "health": 1.2}},
			"ram": {"categories": {"ammo": 1.2, "health": 1.0}},
			"spitter": {"categories": {"ammo": 1.1, "health": 0.9}},
			"rider": {"categories": {"ammo": 1.0, "health": 1.1}},
			"screamer": {"categories": {"ammo": 1.3, "health": 0.8}},
			"crawler": {"categories": {"ammo": 0.9, "health": 1.0}},
			"riot": {"categories": {"ammo": 1.5, "health": 0.8}},
			"mutant": {"categories": {"ammo": 1.2, "health": 1.4}},
			"brute": {"categories": {"ammo": 1.2, "health": 1.4}, "items": {"medkit": 0.6, "defib": 0.25}},
		},
	},
}

var game = null
## The merged `drops` block (defaults < yml < environment < command line).
var config: Dictionary = DEFAULTS["drops"].duplicate(true)
## Loot ids this laid and that still lie.
var lying: Array[int] = []

var _rng := RandomNumberGenerator.new()


func _init(p_game: Object) -> void:
	game = p_game
	_rng.seed = 4177


## Reads the cfg tiers; without files the defaults stand.
func load_config() -> void:
	var res := GSAddonConfig.load_dir(ADDON, DEFAULTS)

	if not res.ok:
		GSLog.warn(CHANNEL, "the drop settings do not load, defaults used", {"why": res.error.message})
		return

	var block: Variant = (res.value as Dictionary).get("drops", null)

	if block is Dictionary:
		config = block


## The class a kind falls under: `common` (a sleeper is one), else `mutant`.
static func class_of(kind: StringName) -> StringName:
	return &"common" if kind == ZzNpcs.COMMON or kind == ZzNpcs.SLEEPER else &"mutant"


## One setting for [param kind]: its own entry, its class's, then the top level, then [param fallback].
func setting(kind: StringName, key: String, fallback: Variant) -> Variant:
	for scope: Variant in [
		(config.get("types", {}) as Dictionary).get(String(kind), null),
		(config.get("classes", {}) as Dictionary).get(String(class_of(kind)), null),
		config,
	]:
		if scope is Dictionary and (scope as Dictionary).has(key):
			return (scope as Dictionary)[key]

	return fallback


## A weight table for [param kind] (`categories` or `items`): entries merge from the top level down
## to the kind's own, so an override names only what it changes.
func weights(kind: StringName, key: String) -> Dictionary:
	var out := {}

	for scope: Variant in [
		config,
		(config.get("classes", {}) as Dictionary).get(String(class_of(kind)), null),
		(config.get("types", {}) as Dictionary).get(String(kind), null),
	]:
		if scope is Dictionary and (scope as Dictionary).get(key) is Dictionary:
			out.merge((scope as Dictionary)[key], true)

	return out


## The weight of each item for [param kind]: its category's cvar, times the yml's category and item weights.
func item_weights(kind: StringName) -> Dictionary:
	var cats := weights(kind, "categories")
	var items := weights(kind, "items")
	var out := {}

	for item: StringName in ITEMS:
		var category: StringName = ITEMS[item][1]
		out[item] = _category_cvar(kind, category) * maxf(float(cats.get(String(category), 1.0)), 0.0) * maxf(float(items.get(String(item), 0.0)), 0.0)

	return out


# hot-script: once per dropped item, game rules on a death event
func _category_cvar(kind: StringName, category: StringName) -> float:
	var named := "drop_%s_%s_weight" % [class_of(kind), category]  # perf-lint: allow string_build once per death, not per tick
	var value: Variant = game.config.get(named)
	return 0.0 if value == null else maxf(float(value), 0.0)


## The class's cvar `zz_drop_<class>_<key>`.
# hot-script: once or twice per kill, game rules on a death event
func _cvar(kind: StringName, key: String) -> Variant:
	return game.config.get("drop_%s_%s" % [class_of(kind), key])  # perf-lint: allow string_build once per death, not per tick


## The product of the running drop boxes' [param key].
# hot-script: once per kill, game rules on a death event
func _box_scale(key: String) -> float:
	var out := 1.0

	if game.boxes != null:
		for box: StringName in BOXES:
			out *= float(game.boxes.data_of(box).get(key, 1.0))

	return maxf(out, 0.0)


## Drop events expected per kill of [param kind] (chance times the global multiplier and the boxes).
# hot-script: once per kill, game rules on a death event
func rolls_for(kind: StringName) -> float:
	if not bool(config.get("enabled", true)):
		return 0.0

	var multiplier := float(config.get("multiplier", game.config.drop_multiplier))
	return maxf(float(setting(kind, "chance", _cvar(kind, "chance"))), 0.0) * maxf(multiplier, 0.0) * _box_scale("chance")


## A zombie of [param kind] died at [param at]: lays what it drops. Returns the loot ids.
func on_kill(kind: StringName, at: Vector3) -> Array[int]:
	var laid: Array[int] = []

	if game.loot == null:
		return laid

	var rolls := rolls_for(kind)
	var events := int(floorf(rolls))

	if _rng.randf() < rolls - floorf(rolls):
		events += 1

	if events <= 0:
		return laid

	var lo := maxi(int(setting(kind, "min", _cvar(kind, "min"))), 0)
	var hi := maxi(int(setting(kind, "max", _cvar(kind, "max"))), lo)
	var scale := _box_scale("count")

	for _e in events:
		for _i in roundi(float(_rng.randi_range(lo, hi)) * scale):
			var id := _lay(kind, at, laid.size())

			if id >= 0:
				laid.append(id)

	return laid


# hot-script: once per dropped item, game rules on a death event
func _lay(kind: StringName, at: Vector3, index: int) -> int:
	var table := item_weights(kind)
	var total := 0.0

	for item: StringName in table:
		total += float(table[item])

	if total <= 0.0:
		return -1

	var roll := _rng.randf() * total
	var chosen: StringName = &"ammo"

	for item: StringName in table:
		roll -= float(table[item])
		chosen = item

		if roll <= 0.0:
			break

	var loot = game.loot
	var item := &""
	var box := &""

	if chosen == &"weapon":
		item = _weapon()
		chosen = &"ammo" if item == &"" else chosen
	elif chosen == &"box":
		box = game.boxes.random_type(&"special", _rng) if game.boxes != null and game.config.boxes_enabled else &""
		chosen = &"ammo" if box == &"" else chosen
	elif chosen == &"backpack":
		item = &"1"
		chosen = chosen if game.carry.carry.enabled else &"ammo"

	var cap := int(config.get("max_lying", game.config.drop_max_lying))
	lying = lying.filter(func(i: int) -> bool: return loot.exists(i))

	while cap > 0 and lying.size() >= cap:
		loot.remove(lying.pop_front())

	# Scatter a pile round the body so several are each something to look at.
	var angle := float(index) * 2.4 + _rng.randf() * 0.6
	var spot := at + Vector3(cos(angle), 0.0, sin(angle)) * (0.0 if index == 0 else 0.6)
	var life := float(config.get("despawn_seconds", game.config.drop_despawn_seconds))
	var id := -1

	if chosen == &"box":
		id = game.boxes.drop(box, spot)
	else:
		var ground: Vector3 = game.ray_hit(spot + Vector3(0.0, 1.0, 0.0), spot + Vector3(0.0, -4.0, 0.0))
		var loot_kind: StringName = ITEMS[chosen][0]
		var def := ZzWeapons.def_of(item) if chosen == &"weapon" else null

		if def != null and def.tags.has(ZeeWeaponIds.TAG_THROWN):
			loot_kind = ZzLoot.THROWABLE

		id = loot.add(loot_kind, item, ground if ground != Vector3.INF else spot, life if life > 0.0 else -1.0)

	if id < 0:
		return -1

	if chosen == &"ammo":
		loot.entries[id]["fraction"] = clampf(float(setting(kind, "ammo_fraction", _cvar(kind, "ammo_fraction"))), 0.0, 1.0)

	lying.append(id)
	return id


## A weapon a mutant may drop, or nothing when every draw was one the shop sells.
# hot-script: once per mutant weapon drop, game rules on a death event
func _weapon() -> StringName:
	var defs := ZzWeapons.offered_defs()

	for _i in (WEAPON_TRIES if not defs.is_empty() else 0):
		var id: StringName = defs[_rng.randi() % defs.size()].id

		if id != &"fists" and (game.config.drop_mutant_sold_weapons or ZzLootRules.may_lie(game, id)):
			return id

	return &""
