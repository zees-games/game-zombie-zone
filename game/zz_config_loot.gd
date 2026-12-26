extends "zz_config_boxes.gd"

## What lies on the ground (the rules are `zz_loot_rules.gd`), in the "Items" group; `zz_config.gd` extends this.

@export_group("Items")

## Whether a weapon the shop sells may lie on the ground (a map's own, a spawner's, a cache's, a trader shelf's, a drop).
@export var loot_sold_weapons: bool = false
## A map's ammo and weapons lie only in or near safe areas, caches, traders and survivor spawns.
@export var loot_sensible_places: bool = true
## Metres from such a place that still count.
@export var loot_place_radius: float = 4.0
## The most ammo piles a map lays at its start (0: no limit), and what one gives, as a share of every pool's cap; a pile is used once.
@export var loot_ammo_piles: int = 2
@export var loot_ammo_fraction: float = 0.5
## The most weapons and throwables a map lays at its start (0: no limit).
@export var loot_weapons: int = 4
## Ammo stations per map (0: none), the ammo types they refill (never used up) and the share of a pool's cap per use.
@export var ammo_stations: int = 2
@export var ammo_station_types: String = "darts_light,shells"
@export var ammo_station_fraction: float = 1.0
