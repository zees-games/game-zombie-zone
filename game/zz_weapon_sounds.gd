extends RefCounted

## Which sound each pack weapon makes in the hands. zee's rig draws them and knows its own blasters only, so anything it
## was not told about came up, clicked and reloaded as a rifle. [method register] tells it once; the report itself is
## [ZzAudio]'s (layered for guns, [constant OWN_REPORT] for the bows), and the rig's own is muted (`zz_client.gd`).

const ZzShotSound := preload("zz_shot_sound.gd")

## The medieval pack's weapons (the modern pack publishes its own table, `ZzWeaponSound.CLASSES`).
const MEDIEVAL := {
	&"longsword": &"swing", &"dagger": &"swing", &"battle_axe": &"swing", &"war_axe": &"swing",
	&"double_axe": &"swing", &"spear": &"swing", &"mace": &"bash", &"round_shield": &"bash",
	&"bow": &"swing", &"crossbow": &"light",
}
## Drawn with a blade's ring instead of the generic equip.
const BLADES: Array[StringName] = [&"zz_axe", &"zz_machete", &"zz_knife", &"longsword", &"dagger", &"battle_axe", &"war_axe", &"double_axe"]
## Weapons whose report is one stock recording, not a gun's layered shot: id -> gs-audio stock sound.
const OWN_REPORT := {&"bow": &"bow_fire", &"crossbow": &"crossbow_fire"}


static var _classes: Dictionary[StringName, StringName] = {}


## Every pack weapon id this game knows a class for.
static func classes() -> Dictionary[StringName, StringName]:
	if _classes.is_empty():
		var modern := ZzShotSound._pack_classes()
		for id: StringName in modern:
			_classes[id] = modern[id]
		for id: StringName in MEDIEVAL:
			_classes[id] = MEDIEVAL[id]
	return _classes


static func register() -> void:
	var table := classes()
	for id: StringName in table:
		ZeeWeaponSound.set_class(id, table[id])
	for id in BLADES:
		ZeeWeaponSound.set_stage_stream(id, ZeeWeaponSound.EQUIP, stock(&"draw_blade"))
	ZeeWeaponSound.set_stage_stream(&"crossbow", ZeeWeaponSound.RELOAD_OUT, stock(&"bow_draw"))
	ZeeWeaponSound.set_stage_stream(&"crossbow", ZeeWeaponSound.RELOAD_IN, stock(&"crossbow_load"))


static func is_melee(id: StringName) -> bool:
	# The table first: a server never calls [method register].
	var held: StringName = classes()[id] if classes().has(id) else ZeeWeaponSound.class_for(id, &"")
	return (id in BLADES or held in [ZeeWeaponSound.SWING, ZeeWeaponSound.BASH]) and id != &"bow"


## Every variant of a gs-audio stock sound, one picked per play; null without the stock (zee then plays its own).
static func stock(sound: StringName) -> AudioStream:
	var count := GSWeaponSound.count(sound)
	if count == 0:
		return null
	var out := AudioStreamRandomizer.new()
	for i in count:
		out.add_stream(-1, GSWeaponSound.pick(sound, i))
	return out
