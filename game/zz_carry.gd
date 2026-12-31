extends RefCounted

## ZZ's carry-weight rules: one [GSWeaponCarry] (gs-weapon owns the logic) fed from `zz_weight_*` and from the boxes.
##
## The server's carry refuses and drops; a client's ([member mirror]) only stows several weapons
## per slot like the server, because the weights it shows come from the server's CARRY event.

const ZzClasses := preload("zz_classes.gd")
const ZzConfig := preload("zz_config.gd")
const ZzPlayerState := preload("zz_player_state.gd")
const ZzPacks := preload("zz_packs.gd")
## Weight by tier (kilograms, the scale of the packs' ymls) when no yml names the weapon.
const TIER_WEIGHT := {&"sidearm": 1.0, &"primary": 4.0, &"heavy": 7.0, &"melee": 1.5, &"thrown": 0.4}

var carry := GSWeaponCarry.new()

## A client's copy: stows several per slot, never refuses on weight.
var mirror: bool = false

## Where the kit weights are read (`zz_weight_medkit`, `zz_weight_pills`); set by [method configured].
var kits: ZzConfig = null

## Tells when the rules moved and whose load to weigh again (`GSSimZzCarryWatch`).
var watch: RefCounted = preload("zz_native.gd").create(&"GSSimZzCarryWatch")

var _prices := PackedInt32Array()


## Takes the live config the kit weights are read from.
func configured(config: ZzConfig) -> RefCounted:
	kits = config
	return self


# Weapon weights

## Gives every def of [param catalogue] that no profile weighed (`weight:` in `cfg/addon/zee_weapons/weapon/<id>.yml`,
## which the workbench edits) the default of its tier.
func tune_catalogue(catalogue: GSWeaponCatalogue) -> void:
	for id in catalogue.ids():
		var def := catalogue.get_def(id)
		if def.weight <= 0.0:
			def.weight = default_weight(def)


static func default_weight(def: GSWeaponDef) -> float:
	for tier: StringName in TIER_WEIGHT:
		if def.tags.has(tier):
			return TIER_WEIGHT[tier]
	return 5.0


# What a player carries

## Weapons and kits together, against [param arsenal]'s limit.
func loaded(player: ZzPlayerState, arsenal: GSWeaponArsenal) -> float:
	if not carry.enabled or kits == null:
		return arsenal.carried_weight()
	return arsenal.carried_weight() + player.medkits * maxf(kits.weight_medkit, 0.0) + player.pills * maxf(kits.weight_pills, 0.0)


## Whether one more [param item] ("medkit" or "pills") stays within the limit.
# hot-script: runs only when a kit is picked up or bought
func kit_fits(player: ZzPlayerState, item: String) -> bool:
	var arsenal: GSWeaponArsenal = player.weapons.arsenal if player.weapons != null else null
	if arsenal == null or not carry.enabled or kits == null:
		return true
	var extra := maxf(kits.weight_medkit if item == "medkit" else kits.weight_pills, 0.0)
	return loaded(player, arsenal) + extra <= arsenal.capacity() + 0.001


## Kilograms of one of each kit item, for the backpack view.
func describe_kits() -> Dictionary[String, float]:
	var out: Dictionary[String, float] = {}
	if kits != null:
		out["medkit"] = kits.weight_medkit
		out["pills"] = kits.weight_pills
	return out


## The owner's view, for the CARRY event and the HUD: weight, limit, backpack and the weapons by slot (in hand first).
func state_json(player: Object) -> String: # hot-script: runs only when the carried load changes
	return GSSimZzCarryWatch.state_json(self, player)
