extends RefCounted

const ZzWeapons := preload("zz_weapons.gd")

## The trader's menu: what is for sale, at what price, and the purchase. Server side.
##
## The catalogue is built from the weapons the game has (every pack), the supplies and the box types, then bent by the `game: shop:` block of `gs_weapon/spawner.yml` (docs/operators.md): `menu`, `radius`, `price_multiplier`, `categories`, `disabled`, `items`, `supplies`, `boxes`, `ammo`. A client is sent the list as JSON and asks to buy by id; the price and the reach are decided here, never on the client.

const DEFAULT_CATEGORIES: Array = ["weapons", "grenades", "ammo", "supplies", "entities"]
const MAX_ITEMS := 400

var game = null


func _init(p_game: Object) -> void:
	game = p_game


func menu_enabled() -> bool:
	return GSSimZzTick.shop_enabled(self)


func radius() -> float:
	return GSSimZzTick.shop_radius(self)


func multiplier() -> float:
	return GSSimZzTick.shop_multiplier(self)


func items() -> Array:
	return GSSimZzTick.shop_items(self)


func state_json() -> String:
	return GSSimZzTick.shop_state(self)


func in_reach(player) -> bool:
	return GSSimZzTick.shop_reach(self, player)


func buy(player, item_id: String) -> bool:
	return GSSimZzTick.shop_buy(self, player, item_id)
