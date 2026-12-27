extends RefCounted

## What picking a thing up sounds like: recorded handling from gs-audio's stock, chosen by
## what was picked up. One-off events only, nothing per tick.
##
## Own guns and ammunition are heard where the server hands them over (`armed`, `ammo`);
## everything else when the loot leaves the floor with a taker.

const ZzAudio := preload("zz_audio.gd")
const ZzLoot := preload("zz_loot.gd")
const ZzWeapons := preload("zz_weapons.gd")
const ZzWorldView := preload("zz_world_view.gd")


## The catalogue ids layered for a taken [param kind]; [param own] picks the local rig's gear.
# hot-script: one-off pickup event
static func layers(kind: StringName, item: StringName, own: bool) -> Array[StringName]:
	match kind:
		ZzLoot.WEAPON:
			return weapon(item, own)
		ZzLoot.AMMO:
			return ammo(own)
		ZzLoot.THROWABLE:
			return [_gear(&"melee", own)]  # perf-lint: allow alloc one-off pickup
		ZzLoot.MEDKIT:
			return [_gear(&"tactical", own)]  # perf-lint: allow alloc one-off pickup
		ZzLoot.PILLS:
			return [_gear(&"light", own)]  # perf-lint: allow alloc one-off pickup
		ZzLoot.DEFIB, ZzLoot.BACKPACK:
			return [_gear(&"tactical", own), _gear(&"heavy", own)]  # perf-lint: allow alloc one-off pickup
		ZzLoot.BOMB:
			return [_gear(&"heavy", own)]  # perf-lint: allow alloc one-off pickup
		_:
			# A box has its own sounds.
			return []  # perf-lint: allow alloc one-off pickup


# hot-script: one-off pickup event
static func weapon(item: StringName, own: bool) -> Array[StringName]:
	match ZzWeapons.tier_of(item):
		&"sidearm":
			return [_gear(&"pistol", own), &"weapon_equip_light"]  # perf-lint: allow alloc one-off pickup
		&"melee":
			return [_gear(&"melee", own)]  # perf-lint: allow alloc one-off pickup
		&"thrown":
			return [_gear(&"light", own)]  # perf-lint: allow alloc one-off pickup
		&"heavy":
			return [_gear(&"heavy", own), &"weapon_equip_heavy"]  # perf-lint: allow alloc one-off pickup
		_:
			return [_gear(&"rifle", own), &"weapon_equip"]  # perf-lint: allow alloc one-off pickup


# hot-script: one-off pickup event
static func ammo(own: bool) -> Array[StringName]:
	return [_gear(&"pistol", own), &"weapon_reload_in"]  # perf-lint: allow alloc one-off pickup


## Ammunition the server has just handed the local survivor.
# hot-script: one-off pickup event
static func own_ammo(audio: ZzAudio, survivor: Node3D) -> void:
	if survivor != null:
		play(audio, ammo(true), survivor.global_position)


# hot-script: one-off pickup event
static func play(audio: ZzAudio, ids: Array[StringName], at: Vector3) -> void:
	if audio == null:
		return

	for id in ids:
		var _heard := audio.at(id, at)


## Takes a piece of loot off the floor, with its sound when somebody took it: [param by] is the taker's session, 0 for nobody.
# hot-script: one-off pickup event
static func taken(audio: ZzAudio, view: ZzWorldView, id: int, by: int, watch_id: int) -> void:
	var node := view.loot_node(id)

	if audio != null and by != 0 and node != null and is_instance_valid(node):
		var kind: StringName = node.get_meta(&"kind", &"")
		var own := by == watch_id

		# Own guns and ammunition have been heard already, from the server's hand-over.
		if not (own and (kind == ZzLoot.WEAPON or kind == ZzLoot.AMMO or kind == ZzLoot.THROWABLE)):
			play(audio, layers(kind, node.get_meta(&"item", &""), own), node.global_position)

	view.remove_loot(id)


# hot-script: one-off pickup event
static func _gear(gear_class: StringName, own: bool) -> StringName:
	return StringName("gear_%s%s" % [gear_class, "_own" if own else ""])  # perf-lint: allow all one-off pickup
