extends RefCounted

## A survivor's attachment fittings, one per weapon id (not slot; they outlive the weapon being dropped): what the
## fitting screen saves, what a client asks for, put on an arsenal. [method apply_to] keeps only what
## [method GSWeaponAttachments.conform] keeps; the server validates (`ZzGame.fit_weapon`). Text form: `m4:optic=x;ak:...`.

const SETTING := &"weapon_fittings"
## The setting's length cap, and so how much [method parse] reads.
const MAX_TEXT := 2048
const MAX_WEAPONS := 64
const MAX_MOUNTS := 8
static var _fittings := GSSimArsenalTurn.new()


## Weapon id -> [GSWeaponFitting] from [param text]; malformed parts are skipped.
static func parse(text: String) -> Dictionary:
	return GSSimZzInventoryPreviewNode.parse_fittings(text)


## The inverse of parse, in id order. An empty fitting is left out.
static func format(fittings: Dictionary) -> String:
	return GSSimZzInventoryPreviewNode.format_fittings(fittings)


## Fits every weapon in hand in [param arsenal] that [param fittings] names and does not
## already wear it. Returns how many changed. Idempotent: fitting emits `carried_changed`,
## and the second pass finds nothing to do.
static func apply_to(arsenal: GSWeaponArsenal, fittings: Dictionary) -> int:
	return GSSimArsenalTurn.apply_saved_fittings(arsenal, fittings)


## Keeps [param arsenal] wearing [param fittings] (held by reference: change the dictionary,
## not the variable) as weapons are given, picked up and swapped off the shelf.
static func watch(arsenal: GSWeaponArsenal, fittings: Dictionary) -> void:
	_fittings.watch_fittings(arsenal, fittings)


