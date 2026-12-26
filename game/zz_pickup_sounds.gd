extends RefCounted

## What picking a thing up sounds like: recorded handling from gs-audio's stock, chosen by
## what was picked up. One-off events only, nothing per tick.
##
## Own guns and ammunition are heard where the server hands them over (`armed`, `ammo`);
## everything else when the loot leaves the floor with a taker.

const ZzAudio := preload("zz_audio.gd")
const ZzLoot := preload("zz_loot.gd")
const ZzWeapons := preload("zz_weapons.gd")


## The catalogue ids layered for a taken [param kind]; [param own] picks the local rig's gear.
static func layers(kind: StringName, item: StringName, own: bool) -> Array[StringName]:
	match kind:
		ZzLoot.WEAPON:
			return weapon(item, own)
		ZzLoot.AMMO:
			return ammo(own)
		ZzLoot.THROWABLE:
			return [_gear(&"melee", own)]
		ZzLoot.MEDKIT:
			return [_gear(&"tactical", own)]
		ZzLoot.PILLS:
			return [_gear(&"light", own)]
		ZzLoot.DEFIB, ZzLoot.BACKPACK:
			return [_gear(&"tactical", own), _gear(&"heavy", own)]
		ZzLoot.BOMB:
			return [_gear(&"heavy", own)]
		_:
			# A box has its own sounds.
			return []


static func weapon(item: StringName, own: bool) -> Array[StringName]:
	match ZzWeapons.tier_of(item):
		&"sidearm":
			return [_gear(&"pistol", own), &"weapon_equip_light"]
		&"melee":
			return [_gear(&"melee", own)]
		&"thrown":
			return [_gear(&"light", own)]
		&"heavy":
			return [_gear(&"heavy", own), &"weapon_equip_heavy"]
		_:
			return [_gear(&"rifle", own), &"weapon_equip"]


static func ammo(own: bool) -> Array[StringName]:
	return [_gear(&"pistol", own), &"weapon_reload_in"]


static func play(audio: ZzAudio, ids: Array[StringName], at: Vector3) -> void:
	if audio == null:
		return

	for id in ids:
		var _heard := audio.at(id, at)


## A piece of loot is about to be removed; [param by] is the taker's session, 0 for nobody.
static func taken(audio: ZzAudio, node: Node3D, by: int, watch_id: int) -> void:
	if audio == null or by == 0 or node == null or not is_instance_valid(node):
		return

	var kind: StringName = node.get_meta(&"kind", &"")
	var own := by == watch_id

	if own and (kind == ZzLoot.WEAPON or kind == ZzLoot.AMMO or kind == ZzLoot.THROWABLE):
		return

	play(audio, layers(kind, node.get_meta(&"item", &""), own), node.global_position)


static func _gear(gear_class: StringName, own: bool) -> StringName:
	return StringName("gear_%s%s" % [gear_class, "_own" if own else ""])
