extends PanelContainer

## The inventory (I) in the console look: the weight you carry, the number-key slots, the backpack (picture, exact kg and share of the load per thing), your avatar and the chosen weapon, and what fits on it. Drag a weapon onto its slot to take it in hand or onto another of 1 to 4 to move it there, the med kit or pills onto 5 to 9, a row onto a row to reorder; right click for the actions. It only shows and asks: the client sends, and the server decides ([ZzWeaponLayer.gear], `ask_fit`).

signal equip_requested(weapon_id: StringName)
signal drop_requested(weapon_id: StringName)
## [param slot] 0 takes the item off its key.
signal assign_requested(item: StringName, slot: int)
signal fit_requested(weapon_id: StringName, mount: StringName, attachment: StringName)
signal close_requested()

const ZzWeapons := preload("zz_weapons.gd")
const ZzPacks := preload("zz_packs.gd")
const ZzItemSlots := preload("zz_item_slots.gd")
const ZzWeaponPictures := preload("zz_weapon_pictures.gd")
const ZzWeaponIcons := preload("zz_weapon_icons.gd")
const ZzInventoryPreview := preload("zz_inventory_preview.gd")

const ORDER_FILE := "user://zz_inventory.cfg"
const ITEM_NAMES: Dictionary[StringName, String] = {&"medkit": "Med kit", &"pills": "Pills"}
const SLOT_TITLES: Array[String] = ["Melee", "Sidearm", "Primary", "Grenades", "Item", "Item", "Item", "Item", "Item"]
## Slot 1 is never dropped ([ZzWeaponLayer.KEEP_SLOTS]).
const KEPT_KEY := 1
const DRAG := "zz_inv"
## How often the open menu looks again (pickups, the server's answers); it redraws only on a change.
const LOOK_EVERY := 0.2

## () -> Dictionary: `guns` `[[id, slot, kg, fit]]`, `iw`, `on`, `l`, `counts`, `assigned`, `held`; empty closes the menu.
var state_fn: Callable = Callable()
## (weapon id, fit code) -> the GSWeaponFitting it wears.
var fitting_fn: Callable = Callable()
## () -> `[atlas, team colour, look seed]` of your avatar.
var avatar_fn: Callable = Callable()

var _look: GSUiTheme = null
var _state: Dictionary = {}  # perf-lint: allow all inventory UI, only while the menu is open
var _order: Array[String] = []
var _selected: StringName = &""
var _signature: int = 0

var _total: Label = null
var _load: ProgressBar = null
var _slots: VBoxContainer = null
var _pack: VBoxContainer = null
var _preview: ZzInventoryPreview = null
var _title: Label = null
var _actions: HFlowContainer = null
var _fits: VBoxContainer = null
var _popup: PopupMenu = null
var _popup_for: StringName = &""
var _timer: Timer = null


func _init() -> void:
	name = "InventoryMenu"
	_look = GSUiTheme.default_theme()
	theme = _look.build(1.0)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(1100.0, 620.0)
	offset_left = -550.0
	offset_right = 550.0
	offset_top = -310.0
	offset_bottom = 310.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	add_theme_stylebox_override("panel", GSEditorStyle.plate(_look, 14.0))

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	_build_head(column)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	column.add_child(split)

	_slots = _column(split, "KEYS", 170.0, false)
	_pack = _column(split, "BACKPACK", 400.0, true)
	# Dropping a slotted item on the backpack takes it off its key.
	(_pack.get_parent() as Control).set_drag_forwarding(Callable(), _can_drop.bind("pack"), _drop.bind("pack"))

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	split.add_child(right)
	_title = GSEditorStyle.text("", _look.text, _look.heading_size)
	_title.clip_text = true
	right.add_child(_title)
	_preview = ZzInventoryPreview.new()
	right.add_child(_preview)
	_actions = HFlowContainer.new()
	right.add_child(_actions)
	_fits = _column(right, "ATTACHMENTS", 476.0, true)

	column.add_child(GSEditorStyle.text("Drag a weapon to a key 1-4, the med kit or pills to 5-9, a row to reorder. Right click for actions. I or Esc closes.", _look.text_faint, _look.font_size - 2))

	_popup = PopupMenu.new()
	_popup.id_pressed.connect(_on_popup)
	add_child(_popup)
	_timer = Timer.new()
	_timer.wait_time = LOOK_EVERY
	_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_timer.timeout.connect(refresh)
	add_child(_timer)


# hot-script: inventory UI, runs on open, change or a click, never per tick
func open() -> void:
	_load_order()
	visible = true
	# Above the HUD's notices, which are later siblings.
	move_to_front()
	_signature = 0
	_preview.set_live(true)
	_timer.start()
	refresh()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func close() -> void:
	visible = false
	_popup.hide()
	_timer.stop()
	_preview.set_live(false)


## Looks again and redraws what changed. Not mid-drag: a row freed under the pointer is a drop that never lands.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func refresh() -> void:
	if not visible or not state_fn.is_valid() or (is_inside_tree() and get_viewport().gui_is_dragging()):
		return
	_state = state_fn.call()  # perf-lint: allow all inventory UI, only while the menu is open
	if _state.is_empty():
		close_requested.emit()
		return
	var fits: Array[String] = []  # perf-lint: allow all inventory UI, only while the menu is open
	for row: Array in _guns():
		var fitting: GSWeaponFitting = fitting_fn.call(StringName(str(row[0])), int(row[3]))  # perf-lint: allow all inventory UI, only while the menu is open
		fits.append(fitting.key() if fitting != null else "")
	var now := [_state, fits, _selected, _order].hash()  # perf-lint: allow all inventory UI, only while the menu is open
	if now == _signature:
		return
	_signature = now
	_rebuild()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(GSWeaponAttachMenu.ACTION):
		close_requested.emit()
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null:
		return
	var number := key.physical_keycode - KEY_0
	if number >= ZzItemSlots.FIRST and number <= ZzItemSlots.LAST and ITEM_NAMES.has(_selected):
		_assign(_selected, number)
		get_viewport().set_input_as_handled()


# --- What there is ---------------------------------------------------------


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _guns() -> Array:  # perf-lint: allow untyped_array the server's parsed JSON
	return _state.get("guns", [])  # perf-lint: allow all inventory UI, only while the menu is open


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _row_of(id: StringName) -> Array:  # perf-lint: allow untyped_array the server's parsed JSON
	for row: Array in _guns():
		if StringName(str(row[0])) == id:  # perf-lint: allow all inventory UI, only while the menu is open
			return row
	return []  # perf-lint: allow all inventory UI, only while the menu is open


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _count(item: StringName) -> int:
	return int((_state.get("counts", {}) as Dictionary).get(String(item), 0))  # perf-lint: allow all inventory UI, only while the menu is open


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _kg(id: StringName) -> float:
	if ITEM_NAMES.has(id):
		return float((_state.get("iw", {}) as Dictionary).get(String(id), 0.0)) * _count(id)  # perf-lint: allow all inventory UI, only while the menu is open
	var row := _row_of(id)
	return float(row[2]) if not row.is_empty() else 0.0


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _total_kg() -> float:
	var total := 0.0
	for id: StringName in _carried():
		total += _kg(id)
	return total


## Everything in the backpack, in your order; what is new goes to the end.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _carried() -> Array[StringName]:
	var have: Array[StringName] = []  # perf-lint: allow all inventory UI, only while the menu is open
	for row: Array in _guns():
		have.append(StringName(str(row[0])))  # perf-lint: allow all inventory UI, only while the menu is open
	for item: StringName in ITEM_NAMES:
		if _count(item) > 0:
			have.append(item)
	var out: Array[StringName] = []  # perf-lint: allow all inventory UI, only while the menu is open
	for id in _order:
		if have.has(StringName(id)):  # perf-lint: allow all inventory UI, only while the menu is open
			out.append(StringName(id))  # perf-lint: allow all inventory UI, only while the menu is open
	for id in have:
		if not out.has(id):
			out.append(id)
	return out


## The number key a thing is on, or 0.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _key_of(id: StringName) -> int:
	if ITEM_NAMES.has(id):
		var assigned: Dictionary = _state.get("assigned", {})  # perf-lint: allow all inventory UI, only while the menu is open
		for slot: int in assigned:
			if assigned[slot] == id:
				return slot
		return 0
	var row := _row_of(id)
	if row.is_empty():
		return 0
	var moved: Dictionary = _state.get("moved", {})  # perf-lint: allow all inventory UI, only while the menu is open
	return moved.get(id, ZzItemSlots.key_of(int(row[1])))


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _name_of(id: StringName) -> String:
	if ITEM_NAMES.has(id):
		return ITEM_NAMES[id]
	var def := ZzWeapons.def_of(id)
	return def.display_name if def != null and def.display_name != "" else String(id).capitalize()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _picture_of(id: StringName) -> Texture2D:
	if ITEM_NAMES.has(id):
		return null
	var made: Texture2D = ZzWeaponPictures.texture(id)
	return made if made != null else ZzWeaponIcons.shared.menu_texture(id)


# --- Drawing ---------------------------------------------------------------


func _build_head(column: VBoxContainer) -> void:
	var band := PanelContainer.new()
	band.add_theme_stylebox_override("panel", GSEditorStyle.header(_look))
	column.add_child(band)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	band.add_child(head)
	var heading: Label = GSEditorStyle.text("INVENTORY", _look.header_text, _look.heading_size + 4)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(heading)
	_load = _bar(260.0, _look.accent)
	_load.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_load)
	_total = GSEditorStyle.tag(_look, "", _look.accent)
	_total.add_theme_font_size_override("font_size", _look.heading_size)
	head.add_child(_total)


## A titled, scrolling column; returns the box its rows go in.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _column(into: Container, title: String, width: float, expand: bool) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if expand:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	into.add_child(column)
	column.add_child(GSEditorStyle.text(title, _look.text_dim, _look.font_size - 2))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = width
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_theme_constant_override("separation", 4)
	scroll.add_child(box)
	return box


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _bar(width: float, fill: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(width, 10.0)
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", GSEditorStyle.box_of(Color(0.0, 0.0, 0.0, 0.45), _look.radius_chip, 0.0))
	bar.add_theme_stylebox_override("fill", GSEditorStyle.box_of(fill, _look.radius_chip, 0.0))
	return bar


func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _rebuild() -> void:
	var had := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var keep := String(had.get_meta(&"key", "")) if had != null else ""

	var carried := _carried()
	if _selected == &"" or not carried.has(_selected):
		var held := StringName(str(_state.get("held", "")))  # perf-lint: allow all inventory UI, only while the menu is open
		_selected = held if carried.has(held) else (carried[0] if not carried.is_empty() else &"")

	_draw_total()
	_draw_slots(carried)
	_draw_pack(carried)
	_draw_chosen()

	if keep != "":
		for button: Node in find_children("*", "Button", true, false):  # perf-lint: allow all inventory UI, only while the menu is open
			if String(button.get_meta(&"key", "")) == keep:
				(button as Button).grab_focus()
				break


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _draw_total() -> void:
	var total := _total_kg()
	var limit := float(_state.get("l", 0.0))
	_total.text = "%.2f kg" % total  # perf-lint: allow all inventory UI, only while the menu is open
	_load.visible = bool(_state.get("on", false)) and limit > 0.0
	if _load.visible:
		# What the limit counts is the server's figure, kits included.
		var counted := float(_state.get("w", 0.0))
		_total.text += "   load %.1f / %.1f kg" % [counted, limit]  # perf-lint: allow all inventory UI, only while the menu is open
		_load.max_value = limit
		_load.value = counted
		_load.add_theme_stylebox_override("fill", GSEditorStyle.box_of(_look.danger if counted > limit else _look.good, _look.radius_chip, 0.0))


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _draw_slots(carried: Array[StringName]) -> void:
	_clear(_slots)
	var assigned: Dictionary = _state.get("assigned", {})  # perf-lint: allow all inventory UI, only while the menu is open
	var held := StringName(str(_state.get("held", "")))  # perf-lint: allow all inventory UI, only while the menu is open
	for key in range(1, ZzItemSlots.LAST + 1):
		var there: Array[StringName] = []  # perf-lint: allow all inventory UI, only while the menu is open
		if key >= ZzItemSlots.FIRST:
			if assigned.has(key):
				there.append(assigned[key])
		else:
			for id in carried:
				if not ITEM_NAMES.has(id) and _key_of(id) == key:
					there.append(id)

		var shown: StringName = held if there.has(held) else (there[0] if not there.is_empty() else &"")
		var text := SLOT_TITLES[key - 1]
		if shown != &"":
			text = _name_of(shown)
			if ITEM_NAMES.has(shown):
				text += " x%d" % _count(shown)  # perf-lint: allow all inventory UI, only while the menu is open
			elif there.size() > 1:
				text += " +%d" % (there.size() - 1)  # perf-lint: allow all inventory UI, only while the menu is open

		var tile := _button("slot:%d" % key, "%d  %s" % [key, text], shown != &"" and shown == _selected)  # perf-lint: allow all inventory UI, only while the menu is open
		tile.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tile.clip_text = true
		tile.custom_minimum_size.y = 44.0
		if shown == &"":
			tile.toggle_mode = false
			tile.add_theme_color_override("font_color", _look.text_faint)
		tile.set_drag_forwarding(_drag.bind(shown), _can_drop.bind("slot:%d" % key), _drop.bind("slot:%d" % key))  # perf-lint: allow all inventory UI, only while the menu is open
		if shown != &"":
			tile.pressed.connect(_select.bind(shown))  # perf-lint: allow all inventory UI, only while the menu is open
			tile.gui_input.connect(_on_row_input.bind(shown))  # perf-lint: allow all inventory UI, only while the menu is open
		_slots.add_child(tile)


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _draw_pack(carried: Array[StringName]) -> void:
	_clear(_pack)
	var total := _total_kg()
	var held := StringName(str(_state.get("held", "")))  # perf-lint: allow all inventory UI, only while the menu is open
	for id in carried:
		var share := _kg(id) / total * 100.0 if total > 0.0 else 0.0
		var row := _button("row:%s" % id, "", id == _selected)  # perf-lint: allow all inventory UI, only while the menu is open
		row.custom_minimum_size.y = 66.0
		row.set_drag_forwarding(_drag.bind(id), _can_drop.bind("row:%s" % id), _drop.bind("row:%s" % id))  # perf-lint: allow all inventory UI, only while the menu is open
		row.pressed.connect(_select.bind(id))  # perf-lint: allow all inventory UI, only while the menu is open
		row.gui_input.connect(_on_row_input.bind(id))  # perf-lint: allow all inventory UI, only while the menu is open
		_pack.add_child(row)

		var line := HBoxContainer.new()
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		line.add_theme_constant_override("separation", 10)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(line)

		var picture := TextureRect.new()
		picture.texture = _picture_of(id)
		picture.custom_minimum_size = Vector2(92.0, 48.0)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(picture)

		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(words)
		var title := _name_of(id)
		if ITEM_NAMES.has(id):
			title += " x%d" % _count(id)  # perf-lint: allow all inventory UI, only while the menu is open
		if _key_of(id) > 0:
			title = "[%d] %s" % [_key_of(id), title]  # perf-lint: allow all inventory UI, only while the menu is open
		if id == held:
			title += "  (in hand)"  # perf-lint: allow all inventory UI, only while the menu is open
		var named: Label = GSEditorStyle.text(title, _look.accent if id == held else _look.text, _look.font_size)
		named.clip_text = true
		words.add_child(named)
		var weighed := HBoxContainer.new()
		weighed.add_theme_constant_override("separation", 8)
		weighed.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(weighed)
		var bar := _bar(0.0, _look.accent)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.value = share
		weighed.add_child(bar)
		weighed.add_child(GSEditorStyle.text("%d%%   %.2f kg" % [roundi(share), _kg(id)], _look.text_dim, _look.font_size - 2))  # perf-lint: allow all inventory UI, only while the menu is open


## The right side: the chosen thing, the avatar holding it, its actions and what fits it.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _draw_chosen() -> void:
	_title.text = _name_of(_selected) if _selected != &"" else "Nothing carried"
	var row := _row_of(_selected)
	var shown := _selected if not row.is_empty() else StringName(str(_state.get("held", "")))  # perf-lint: allow all inventory UI, only while the menu is open
	var shown_row := _row_of(shown)
	var fitting: GSWeaponFitting = fitting_fn.call(shown, int(shown_row[3])) if not shown_row.is_empty() else null  # perf-lint: allow all inventory UI, only while the menu is open
	var who: Array = avatar_fn.call()  # perf-lint: allow all inventory UI, only while the menu is open
	_preview.show_weapon(shown if not shown_row.is_empty() else &"", fitting, str(who[0]), who[1], int(who[2]))  # perf-lint: allow all inventory UI, only while the menu is open

	_clear(_actions)
	_clear(_fits)
	for action in _actions_of(_selected):
		var button := _button("act:%d" % int(action[0]), str(action[1]), false)  # perf-lint: allow all inventory UI, only while the menu is open
		button.pressed.connect(_act.bind(int(action[0]), _selected))  # perf-lint: allow all inventory UI, only while the menu is open
		_actions.add_child(button)

	if row.is_empty():
		return
	var base := ZzWeapons.def_of(_selected)
	var catalogue := ZzPacks.attachment_catalogue()
	var choices: Dictionary = catalogue.choices_for(base) if base != null else {}  # perf-lint: allow all inventory UI, only while the menu is open
	var mounts: Array[StringName] = []  # perf-lint: allow all inventory UI, only while the menu is open
	for mount: StringName in choices:
		if not (choices[mount] as Array).is_empty():
			mounts.append(mount)
	mounts.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	if mounts.is_empty():
		_fits.add_child(GSEditorStyle.text("Nothing fits this weapon.", _look.text_faint, _look.font_size))
		return
	for mount in mounts:
		_fits.add_child(GSEditorStyle.text(String(mount).capitalize(), _look.text_dim, _look.font_size - 2))
		var line := HFlowContainer.new()
		_fits.add_child(line)
		var ids: Array[StringName] = [&""]  # perf-lint: allow all inventory UI, only while the menu is open
		for id: StringName in choices[mount]:
			ids.append(id)
		for id in ids:
			var attachment := catalogue.get_attachment(id)
			var text := "None" if attachment == null else (attachment.display_name if attachment.display_name != "" else String(id))
			var button := _button("fit:%s:%s" % [mount, id], text, fitting.attachment_on(mount) == id)  # perf-lint: allow all inventory UI, only while the menu is open
			if attachment != null:
				button.tooltip_text = _stats(catalogue, base, fitting, mount, id, attachment.description)
			button.pressed.connect(_fit.bind(_selected, mount, id))  # perf-lint: allow all inventory UI, only while the menu is open
			line.add_child(button)


## What an attachment says for itself and what it changes against what is fitted now.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _stats(catalogue: GSWeaponAttachments, base: GSWeaponDef, fitting: GSWeaponFitting, mount: StringName, id: StringName, about: String) -> String:
	if fitting.attachment_on(mount) == id:
		return about
	var changed := catalogue.toggle(base, fitting.duplicate_fitting(), mount, id)
	if not changed.ok:
		return changed.error.message
	var now := catalogue.apply(base, fitting)
	var then := catalogue.apply(base, changed.value)
	if not now.ok or not then.ok:
		return about
	var lines := "\n".join(GSWeaponAttachMenu.stat_lines(GSWeaponAttachments.stat_delta(now.value, then.value)))
	return lines if about == "" else "%s\n%s" % [about, lines]  # perf-lint: allow all inventory UI, only while the menu is open


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _button(key: String, text: String, chosen: bool) -> Button:
	var button: Button = GSEditorStyle.button(_look, text)
	button.set_meta(&"key", key)
	button.toggle_mode = true
	button.set_pressed_no_signal(chosen)
	button.focus_mode = Control.FOCUS_ALL
	return button


# --- Asking ----------------------------------------------------------------


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _select(id: StringName) -> void:
	_selected = id
	_signature = 0
	refresh()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _fit(weapon_id: StringName, mount: StringName, id: StringName) -> void:
	# The pressed row already on: a press leaves it on rather than toggling it off.
	var row := _row_of(weapon_id)
	var fitting: GSWeaponFitting = fitting_fn.call(weapon_id, int(row[3])) if not row.is_empty() else null  # perf-lint: allow all inventory UI, only while the menu is open
	if fitting != null and fitting.attachment_on(mount) != id:
		fit_requested.emit(weapon_id, mount, id)
	_signature = 0
	refresh()


## Ids of the actions: 0 equip, 1 drop, 2 off its key, 5-9 put on that key.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _actions_of(id: StringName) -> Array:  # perf-lint: allow all inventory UI, only while the menu is open
	var out := []  # perf-lint: allow all inventory UI, only while the menu is open
	if id == &"":
		return out
	if ITEM_NAMES.has(id):
		for slot in range(ZzItemSlots.FIRST, ZzItemSlots.LAST + 1):
			if _key_of(id) != slot:
				out.append([slot, "Key %d" % slot])  # perf-lint: allow all inventory UI, only while the menu is open
		if _key_of(id) > 0:
			out.append([2, "Take off key"])  # perf-lint: allow all inventory UI, only while the menu is open
		if _count(id) > 0:
			out.append([1, "Drop"])  # perf-lint: allow all inventory UI, only while the menu is open
		return out
	if StringName(str(_state.get("held", ""))) != id:  # perf-lint: allow all inventory UI, only while the menu is open
		out.append([0, "Equip"])  # perf-lint: allow all inventory UI, only while the menu is open
	var row := _row_of(id)
	if row.is_empty() or int(row[1]) != KEPT_KEY:
		out.append([1, "Drop"])  # perf-lint: allow all inventory UI, only while the menu is open
	return out


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _act(action: int, id: StringName) -> void:
	match action:
		0:
			equip_requested.emit(id)
		1:
			drop_requested.emit(id)
		2:
			assign_requested.emit(id, 0)
		_:
			assign_requested.emit(id, action)
	_signature = 0
	refresh()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _assign(item: StringName, slot: int) -> void:
	assign_requested.emit(item, slot)
	_signature = 0
	refresh()


func _on_row_input(event: InputEvent, id: StringName) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_RIGHT:
		return
	accept_event()
	_select(id)
	_popup_for = id
	_popup.clear()
	for action in _actions_of(id):
		_popup.add_item(str(action[1]), int(action[0]))
	if _popup.item_count > 0:
		_popup.position = Vector2i(get_screen_transform() * get_local_mouse_position())
		_popup.reset_size()
		_popup.popup()


func _on_popup(action: int) -> void:
	_act(action, _popup_for)


# --- Dragging --------------------------------------------------------------


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _drag(_at: Vector2, id: StringName) -> Variant:
	if id == &"":
		return null
	var ghost: Label = GSEditorStyle.tag(_look, _name_of(id), _look.accent)
	set_drag_preview(ghost)
	return {DRAG: id}  # perf-lint: allow all inventory UI, only while the menu is open


## [param on] is "slot:N", "row:<id>" or "pack".
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _can_drop(_at: Vector2, data: Variant, on: String) -> bool:
	if not data is Dictionary or not (data as Dictionary).has(DRAG):
		return false
	var id: StringName = data[DRAG]
	if on == "pack":
		return ITEM_NAMES.has(id)
	if on.begins_with("row:"):
		return StringName(on.substr(4)) != id  # perf-lint: allow all inventory UI, only while the menu is open
	var slot := int(on.substr(5))
	return slot >= ZzItemSlots.FIRST if ITEM_NAMES.has(id) else slot <= ZzItemSlots.WEAPON_KEYS


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _drop(_at: Vector2, data: Variant, on: String) -> void:
	var id: StringName = data[DRAG]
	_selected = id
	if on == "pack":
		assign_requested.emit(id, 0)
	elif on.begins_with("row:"):
		var carried := _carried()
		var to := carried.find(StringName(on.substr(4)))  # perf-lint: allow all inventory UI, only while the menu is open
		carried.erase(id)
		carried.insert(clampi(to, 0, carried.size()), id)
		_order.clear()
		for one in carried:
			_order.append(String(one))
		_save_order()
	elif ITEM_NAMES.has(id) or int(on.substr(5)) != _key_of(id):
		assign_requested.emit(id, int(on.substr(5)))
	else:
		equip_requested.emit(id)
	_signature = 0
	# The drag is still on while it is dropped, and nothing redraws mid-drag.
	refresh.call_deferred()  # perf-lint: allow all inventory UI, only while the menu is open


func _load_order() -> void:
	var file := ConfigFile.new()
	if file.load(ORDER_FILE) != OK:
		return
	_order.assign(Array(file.get_value("inventory", "order", PackedStringArray()) as PackedStringArray))


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _save_order() -> void:
	var file := ConfigFile.new()
	file.set_value("inventory", "order", PackedStringArray(_order))
	var _saved := file.save(ORDER_FILE)
