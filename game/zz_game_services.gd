extends "zz_game_state.gd"
## The authoritative game's services: what a round's server owns beside the world itself.


## Builds the services only a server runs: pins, hazards, turrets, loot, crates, spawners, shop, drops, boxes and bots.
func _build_services(box_profiles: GSProfileSet) -> void:
	pins = ZzPins.new(self)
	hazards = ZzHazards.new(self)
	sky = ZzSkySystems.new(self)
	turrets = ZzTurrets.new(self)
	hazards.exploded.connect(func(at: Vector3, radius: float, kind: StringName) -> void:
		exploded.emit(at, radius, kind))
	loot = ZzLoot.new(self)
	crates = ZzCrates.new(self)
	var _cm := crates.moved_many.connect(func(batch: Array) -> void: loot.moved_many.emit(batch))
	spawners = ZzSpawners.new(self)
	spawners.load_config()
	shop = ZzShop.new(self)
	loot.removed.connect(spawners.on_loot_removed)
	drops = ZzDrops.new(self)
	map_objects = ZzMapObjects.new(self)
	drops.load_config()
	boxes = ZzBoxes.new(self)
	var _loaded_boxes := boxes.load_file(config.box_file)
	var _box_profiles := boxes.overlay_profiles(box_profiles)
	bots = ZzBots.new(self)


## Told when a downloaded map pack joins the catalogue; [ZzGame] overrides it.
func _maps_arrived() -> void:
	pass


## Builds the map catalogue: the content index's subscribed maps, the map directory, then [param solo_dirs].
func _load_catalogue() -> void:
	catalogue = ZzCatalogue.new()
	# Subscribed (solo) pack maps are map documents and join the catalogue; online none.
	catalogue.follow_content(content_index if content_index != null else GSContentIndex.shared(),
		ZzWorkshop.accepted_map_kinds())
	var _loaded := catalogue.load_from(config.map_directory)
	# With no server: the map packs on disk, and each one downloaded later.
	GSGameMapPacks.follow(catalogue.add_directory, "maps", _maps_arrived)
