extends RefCounted

## Builds gs-sim's GSSimZzHands: the per-tick rules of what is in a survivor's hands (grenades armed and overcooked,
## the use key over a dropped weapon, a held bot's shove, the supply keys), with this game's numbers.

const ZzItemSlots := preload("zz_item_slots.gd")
const ZzNative := preload("zz_native.gd")
const ZzNetCommand := preload("net/zz_net_command.gd")
const ZzPackList := preload("zz_packs.gd")
const ZzPins := preload("zz_pins.gd")
const ZzThrowables := preload("zz_throwables.gd")


static func create() -> RefCounted:
	var native := ZzNative.create(&"GSSimZzHands") as RefCounted
	if native != null:
		var most := int(ZzPackList.cfg("weapons.thrown_capacity", 0))
		native.call(&"configure", {
			"charge": GSWeaponDef.Fire.CHARGE, "slot": ZzThrowables.SLOT,
			"most": most if most > 0 else ZzThrowables.UNLIMITED, "carry": GSWeaponCarry,
			"medkit": ZzItemSlots.MEDKIT,
			"acts": PackedInt64Array([ZzNetCommand.ACT_HEAL, ZzNetCommand.ACT_PILLS,
				ZzNetCommand.ACT_GIVE_KIT, ZzNetCommand.ACT_GIVE_PILLS]),
			"hold": ZzPins.HOLD, "grab": ZzPins.GRAB,
		})
	return native
