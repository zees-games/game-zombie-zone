extends RefCounted

## The number keys. 1 melee, 2 sidearm, 3 the primary and heavy guns, 4 every grenade, and 5 to 9 the carried
## supplies (med kit, pain pills), each on a slot the player chooses.
##
## A weapon's own slot number (its def's: 1 to 5) is what goes on the wire, so keys 3 and 4 are a client matter.
## A supply in hand is client state too: primary fire uses it and aim hands one to the friend looked at, with the
## same action bits the G, P, K and N keys send.
##
## [b]The contract for an inventory menu:[/b] [member assigned] is `{slot (5..9): item id}`, one slot per item;
## change it through [method assign], which saves it. Counts are [method count].

const ZzThrowables := preload("zz_throwables.gd")
const ZzPlayer := preload("zz_player.gd")

const MEDKIT := &"medkit"
const PILLS := &"pills"
const ITEMS: Array[StringName] = [MEDKIT, PILLS]
const FIRST := 5
const LAST := 9
const PRIMARY := 3
const HEAVY := 4
const PATH := "user://zz_item_slots.cfg"

var assigned: Dictionary[int, StringName] = {5: MEDKIT, 6: PILLS}
## The item in the hand, or &"".
var held: StringName = &""


func _init() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	assigned = {}
	for item: StringName in ITEMS:
		var slot := int(file.get_value("slots", String(item), 0))
		if slot >= FIRST and slot <= LAST:
			assigned[slot] = item


## Puts [param item] on [param slot], taking it off the one it was on; a slot outside 5 to 9 only takes it off.
# hot-script: menu, key press and HUD redraw on change only
func assign(item: StringName, slot: int) -> void:
	var old := slot_of(item)
	if old != 0:
		var _gone := assigned.erase(old)
	if slot >= FIRST and slot <= LAST:
		assigned[slot] = item
	var file := ConfigFile.new()
	for at: int in assigned:
		file.set_value("slots", String(assigned[at]), at)
	var _saved := file.save(PATH)


## The slot [param item] is on, or 0.
# hot-script: menu, key press and HUD redraw on change only
func slot_of(item: StringName) -> int:
	for at: int in assigned:
		if assigned[at] == item:
			return at
	return 0


# hot-script: menu, key press and HUD redraw on change only
static func count(player: ZzPlayer, item: StringName) -> int:
	return player.medkits if item == MEDKIT else player.pills


## The key that picks a weapon of def slot [param slot].
# hot-script: menu, key press and HUD redraw on change only
static func key_of(slot: int) -> int:
	if slot == HEAVY:
		return PRIMARY
	return HEAVY if slot == ZzThrowables.SLOT else slot


## The def slot key [param key] (1 to 4) asks for, from [param wanted] (the slot last asked for, 0 for none).
# hot-script: menu, key press and HUD redraw on change only
static func slot_for(key: int, wanted: int, arsenal: GSWeaponArsenal) -> int:
	if key == HEAVY:
		return ZzThrowables.SLOT
	if key != PRIMARY or arsenal == null:
		return key
	var from := wanted if wanted != 0 else arsenal.current_slot()
	if from == PRIMARY:
		return HEAVY if not arsenal.weapons_in(HEAVY).is_empty() else PRIMARY
	if from == HEAVY:
		return PRIMARY if not arsenal.weapons_in(PRIMARY).is_empty() else HEAVY
	return HEAVY if arsenal.weapons_in(PRIMARY).is_empty() and not arsenal.weapons_in(HEAVY).is_empty() else PRIMARY
