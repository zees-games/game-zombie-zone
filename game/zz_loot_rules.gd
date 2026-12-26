extends RefCounted

## What a map may lay on the ground, and where its ammo stations stand. Server side, at round start and on a respawn: never per tick.

const ZzWeapons := preload("zz_weapons.gd")
const ZzMapDoc := preload("zz_map_doc.gd")

const GUNS: Array[StringName] = [&"weapon", &"throwable"]


## Whether the shop asks points for weapon [param id].
static func sold(game, id: StringName) -> bool:
	if game.spawners == null or not game.spawners.trader_enabled():
		return false

	var block: Dictionary = game.spawners.shop_block()
	var disabled: Variant = block.get("disabled", [])

	if disabled is Array and (disabled as Array).has(String(id)):
		return false

	var prices: Variant = block.get("prices", {})
	var price: Variant = (prices as Dictionary).get(String(ZzWeapons.tier_of(id)), 0) if prices is Dictionary else 0
	var items: Variant = block.get("items", {})

	if items is Dictionary and (items as Dictionary).has(String(id)):
		var over: Variant = (items as Dictionary)[String(id)]

		if over is Dictionary:
			if not bool((over as Dictionary).get("enabled", true)):
				return false
			price = (over as Dictionary).get("price", price)
		else:
			price = over

	return game.spawners._clean_price(price) > 0


static func may_lie(game, id: StringName) -> bool:
	return game.config.loot_sold_weapons or not sold(game, id)


## Whether the map (its items, its spawners) may lay this at [param at] for [param price] points.
static func keeps(game, kind: StringName, id: StringName, at: Vector3, price: int = 0) -> bool:
	var gun := GUNS.has(kind)

	if not gun and kind != &"ammo":
		return true

	var config = game.config

	if gun and not (config.loot_sold_weapons or (price <= 0 and not sold(game, ZzWeapons.resolve(id)))):
		return false

	if config.loot_sensible_places and not in_place(game.map_doc, at, config.loot_place_radius):
		return false

	var cap: int = config.loot_weapons if gun else config.loot_ammo_piles

	if cap <= 0:
		return true

	var lying := 0

	for e: Dictionary in game.loot.entries.values():
		if e.has("map") and GUNS.has(e["kind"]) == gun:
			lying += 1

	return lying < cap


## Marks entry [param id] as the map's own: it counts against the caps, and an ammo pile is used up.
static func mark(game, id: int) -> void:
	var e: Dictionary = game.loot.entries.get(id, {})

	if e.get("kind", &"") == &"ammo":
		e["map"] = true
		e["fraction"] = game.config.loot_ammo_fraction
	elif GUNS.has(e.get("kind", &"")):
		e["map"] = true


static func in_place(doc: Dictionary, at: Vector3, radius: float) -> bool:
	var areas: Dictionary = doc.get("areas", {})

	for side: String in ["start", "end"]:
		for area: Dictionary in areas.get(side, []):
			if ZzMapDoc.area_box(area).grow(radius).has_point(at):
				return true

	for spot: Vector3 in places(doc):
		if spot.distance_to(at) <= radius:
			return true

	return false


## The map's armouries: its caches, its traders, then its survivor spawns.
static func places(doc: Dictionary) -> Array[Vector3]:
	var out: Array[Vector3] = []

	for raw: Array in doc.get("caches", []):
		out.append(ZzMapDoc.v3(raw))

	for raw: Variant in doc.get("traders", []):
		if raw is Dictionary and (raw as Dictionary).has("at"):
			out.append(ZzMapDoc.v3((raw as Dictionary)["at"]))

	var spawns: Dictionary = doc.get("spawns", {})

	for raw: Dictionary in spawns.get("survivors", []):
		out.append(ZzMapDoc.v3(raw["at"]))

	return out


## The map's unlimited refill points, spread over its armouries from the start.
static func lay_stations(game) -> void:
	var types := PackedStringArray()

	for part: String in str(game.config.ammo_station_types).split(",", false):
		types.append(part.strip_edges())

	if types.is_empty():
		return

	var laid: Array[Vector3] = []

	for spot: Vector3 in places(game.map_doc):
		if laid.size() >= int(game.config.ammo_stations):
			return

		if laid.any(func(other: Vector3) -> bool: return other.distance_to(spot) < 12.0):
			continue

		var at := spot + Vector3(1.2, 0.0, 0.0)
		var up := Vector3(0.0, 0.5, 0.0)

		if game.ray_hit(spot + up, at + up) != Vector3.INF:
			at = spot

		var id: int = game.loot.add(&"ammo", &"station", game.loot.rest(&"ammo", at))
		game.loot.entries[id]["types"] = types
		laid.append(spot)
