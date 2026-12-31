extends RefCounted

## The game's own smoke and fire clouds (game/grenades/zz_grenade_cloud.gd), shown for hazards and grenades.

const ZzGrenadeCloud := preload("grenades/zz_grenade_cloud.gd")


## Registers the cloud effects on [param catalogue].
static func add_defs(catalogue: GSFxCatalogue) -> void:
	ZzGrenadeCloud.add_defs(catalogue)
