extends RefCounted

const ZzEvents := preload("zz_events.gd")

## What is left in script of [ZzEvents]' text-bodied messages: the fitting request. gs-sim writes and reads the rest.

## The width of a chat line's kind field, as gs-sim writes it.
const CHAT_KIND_BITS := 4


## Whether every [enum GSChatMessage.Kind] fits in [constant CHAT_KIND_BITS]. gs-chat owns
## that enum, so it can grow under this game; headless_net reads this.
static func chat_kinds_fit() -> bool:
	return GSChatMessage.KIND_NAMES.size() <= (1 << CHAT_KIND_BITS)


## A fitting asked for: the weapon and its [method GSWeaponAttachments.encode] code, which both
## sides compute from the same catalogue (the build's packs). Ids would not fit [ZzRequest]'s body.
static func write_fit(weapon_id: StringName, code: int) -> PackedByteArray:
	var w := GSNetWriter.new()
	w.write_string(String(weapon_id), ZzEvents.ID_BYTES)
	w.write_varint(maxi(code, 0))
	return w.to_bytes()
