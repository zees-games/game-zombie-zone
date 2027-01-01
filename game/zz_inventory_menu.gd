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
	GSSimZzInventoryPreviewNode.pack_drag(self, _pack.get_parent())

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
	_popup.id_pressed.connect(GSSimStatic.of(&"GSSimZzInventoryPreviewNode", &"popup_action").bind(self))
	add_child(_popup)
	_timer = Timer.new()
	_timer.wait_time = LOOK_EVERY
	_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_preview.bind_refresh(_timer, self)
	add_child(_timer)


# hot-script: inventory UI, runs on open, change or a click, never per tick
func open() -> void:
	GSSimZzInventoryPreviewNode.load_order(self)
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


# hot-script: menu runs when a screen is built or refreshed. Per-tick work here: WRITE IT IN RUST.
func refresh() -> void:
	_preview.refresh_menu(self)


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
