extends RefCounted

## The number keys. 1 melee, 2 sidearm, 3 the primary and heavy guns, 4 every grenade, and 5 to 9 the carried
## supplies (med kit, pain pills), each on a slot the player chooses.
##
## A weapon's own slot number (its def's: 1 to 5) is what goes on the wire, so keys 3 and 4 are a client matter.
## A supply in hand is client state too: primary fire uses it and aim hands one to the friend looked at, with the
## same action bits the G, P, K and N keys send.
##
## [b]The contract for an inventory menu:[/b] [member assigned] is `{slot (5..9): item id}`, one slot per item;
## change it through [method assign], which saves it. Counts are [method count]. A weapon moved off its own key
## is in [member moved] (`{weapon id: key 1..4}`), changed through [method move]. The wire still carries the
## def's slot: which key asks for a weapon is this client's own.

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
const WEAPON_KEYS := 4

signal held_changed(item: StringName)

var assigned: Dictionary[int, StringName] = {5: MEDKIT, 6: PILLS}
## Weapons on a key other than their own.
var moved: Dictionary[StringName, int] = {}
## The item in the hand, or &"".
var held: StringName = &"":
	set(value):
		if value != held:
			held = value
			held_changed.emit(value)


func _init() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	assigned = {}
	for item: StringName in ITEMS:
		var slot := int(file.get_value("slots", String(item), 0))
		if slot >= FIRST and slot <= LAST:
			assigned[slot] = item
	if file.has_section("weapons"):
		for id in file.get_section_keys("weapons"):
			var key := int(file.get_value("weapons", id, 0))
			if key >= 1 and key <= WEAPON_KEYS:
				moved[StringName(id)] = key


## Puts [param item] on [param slot], taking it off the one it was on; a slot outside 5 to 9 only takes it off.
# hot-script: menu, key press and HUD redraw on change only
func assign(item: StringName, slot: int) -> void:
	var old := slot_of(item)
	if old != 0:
		var _gone := assigned.erase(old)
	if slot >= FIRST and slot <= LAST:
		assigned[slot] = item
	_save()


## Puts the weapon [param id] on [param key] (1 to 4). One other weapon there takes the key it leaves (a swap);
## with several there it joins them, and the key cycles through them all.
# hot-script: menu, key press and HUD redraw on change only
func move(id: StringName, key: int, arsenal: GSWeaponArsenal) -> void:
	if key < 1 or key > WEAPON_KEYS or arsenal == null:
		return
	var from := 0
	var there: Array[GSWeaponDef] = [] # perf-lint: allow alloc a menu drag
	var own := {} # perf-lint: allow all a menu drag
	for slot: int in arsenal.slots():
		for w: GSWeaponSlot in arsenal.weapons_in(slot):
			own[w.id()] = key_of(slot)
			if w.id() == id:
				from = key_for(id, slot)
			elif key_for(w.id(), slot) == key:
				there.append(w.def)
	if from == 0 or from == key:
		return
	_put(id, key, own[id])
	if there.size() == 1:
		_put(there[0].id, from, own[there[0].id])
	_save()


# hot-script: menu, key press and HUD redraw on change only
func _put(id: StringName, key: int, own: int) -> void:
	if key == own:
		var _gone := moved.erase(id)
	else:
		moved[id] = key


## The key that picks the weapon [param id], whose def's slot is [param slot].
# hot-script: menu, key press and HUD redraw on change only
func key_for(id: StringName, slot: int) -> int:
	return moved.get(id, key_of(slot))


## The weapon [param key] brings up once any has been moved: the one after what is in the hand when that is on
## the key, else the first; &"" when none carried is on it.
# hot-script: a key press
func pick(key: int, arsenal: GSWeaponArsenal) -> StringName:
	var there: Array[StringName] = [] # perf-lint: allow alloc a key press
	for slot: int in arsenal.slots():
		var ids: Array[StringName] = [] # perf-lint: allow alloc a key press
		for w: GSWeaponSlot in arsenal.weapons_in(slot):
			if key_for(w.id(), slot) == key:
				ids.append(w.id())
		# The arsenal turns a slot's list as it cycles; a sorted one cannot skip a weapon.
		ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
		there.append_array(ids)
	if there.is_empty():
		return &""
	var current := arsenal.current()
	var at := there.find(current.id()) if current != null else -1
	return there[(at + 1) % there.size()]


# hot-script: menu, key press and HUD redraw on change only
func _save() -> void:
	var file := ConfigFile.new()
	for at: int in assigned:
		file.set_value("slots", String(assigned[at]), at)
	for id: StringName in moved:
		file.set_value("weapons", String(id), moved[id])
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
