extends PanelContainer

## The trader's menu in the console look ([GSUiTheme], [GSEditorStyle]): category tabs, a grid of cards (a picture of the weapon, its name, its price), a detail pane with a large picture and the buy button, and the money you hold. Mouse, keyboard and gamepad (every card is a focusable button; a second click on the selected card buys). It only shows and asks; the server prices and sells ([ZzShop]).

signal buy_requested(item_id: String)
signal close_requested()

const ZzWeaponPictures := preload("zz_weapon_pictures.gd")
const ZzWeaponIcons := preload("zz_weapon_icons.gd")

const CATEGORY_TITLES: Dictionary[String, String] = {"weapons": "Weapons", "grenades": "Grenades", "ammo": "Ammo", "supplies": "Supplies", "entities": "Deployables"}
const CATEGORY_ORDER: Array[String] = ["weapons", "grenades", "ammo", "supplies", "entities"]
const COLUMNS := 2
const CARD_PICTURE := 116.0

## items: the server's list. money: points held. state_fn(item) returns "" or why it is not buyable ("Owned", "Full").
var items: Array = []  # perf-lint: allow untyped_array parsed from the server's JSON
var money: int = 0
var state_fn: Callable = Callable()
var category: String = "weapons"
var selected: String = ""

var _look: GSUiTheme = null
var _money_label: Label = null
var _tabs: HBoxContainer = null
var _scroll: ScrollContainer = null
var _list: GridContainer = null
var _picture: TextureRect = null
var _title: Label = null
var _kind: Label = null
var _body: Label = null
var _price: Label = null
var _buy: Button = null
var _rows: Dictionary[String, Button] = {}
var _signature: int = 0


func _init() -> void:
	name = "ShopMenu"
	_look = GSUiTheme.default_theme()
	theme = _look.build(1.0)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(940.0, 560.0)
	offset_left = -470.0
	offset_right = 470.0
	offset_top = -280.0
	offset_bottom = 280.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	add_theme_stylebox_override("panel", GSEditorStyle.plate(_look, 14.0))

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	_build_head(column)

	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 6)
	column.add_child(_tabs)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	column.add_child(split)
	_build_grid(split)
	_build_detail(split)

	column.add_child(GSEditorStyle.text("Click a card, then Buy (or click it again). Esc closes. Walk away and it closes itself.", _look.text_faint, _look.font_size - 2))


## Starts drawing the pictures of what is for sale, so they are there when the menu opens.
# hot-script: trader menu UI, redrawn on change only
func warm(p_items: Array) -> void:  # perf-lint: allow all parsed server JSON, on a redraw only
	for it: Dictionary in p_items:  # perf-lint: allow all parsed server JSON, on a redraw only
		ZzWeaponPictures.texture(StringName(str(it.get("w", ""))))  # perf-lint: allow all parsed server JSON, on a redraw only


## Opens on [param p_items] with [param p_money] held.
func open(p_items: Array, p_money: int, p_state_fn: Callable) -> void:  # perf-lint: allow untyped_array parsed from the server's JSON
	items = p_items
	money = p_money
	state_fn = p_state_fn
	visible = true
	# Above the HUD's notices, which are later siblings.
	move_to_front()
	_signature = 0
	_rebuild()
	grab_focus_on_first()


func close() -> void:
	visible = false


func is_open() -> bool:
	return visible


## Redraws prices and states without losing the selection (a purchase, a new balance). The client calls this every frame; nothing is rebuilt unless what is shown changed, because a card freed between a press and its release is a click that never lands.
func refresh(p_items: Array, p_money: int) -> void:  # perf-lint: allow untyped_array parsed from the server's JSON
	items = p_items
	money = p_money
	if visible and _current_signature() != _signature:
		_rebuild()


func grab_focus_on_first() -> void:
	if _rows.has(selected):
		_rows[selected].grab_focus()
	elif _list.get_child_count() > 0:
		(_list.get_child(0) as Control).grab_focus()


func _build_head(column: VBoxContainer) -> void:
	var band: PanelContainer = PanelContainer.new()
	band.add_theme_stylebox_override("panel", GSEditorStyle.header(_look))
	column.add_child(band)
	var head: HBoxContainer = HBoxContainer.new()
	band.add_child(head)
	var heading: Label = GSEditorStyle.text("TRADER", _look.header_text, _look.heading_size + 4)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(heading)
	_money_label = GSEditorStyle.tag(_look, "", _look.accent)
	_money_label.add_theme_font_size_override("font_size", _look.heading_size)
	head.add_child(_money_label)


func _build_grid(split: HBoxContainer) -> void:
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	split.add_child(_scroll)
	_list = GridContainer.new()
	_list.columns = COLUMNS
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("h_separation", 8)
	_list.add_theme_constant_override("v_separation", 8)
	_scroll.add_child(_list)


func _build_detail(split: HBoxContainer) -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(380.0, 0.0)
	panel.add_theme_stylebox_override("panel", GSEditorStyle.row(_look))
	split.add_child(panel)
	var detail: VBoxContainer = VBoxContainer.new()
	detail.add_theme_constant_override("separation", 8)
	panel.add_child(detail)

	_picture = _picture_rect(207.0)
	detail.add_child(_picture)
	_title = GSEditorStyle.text("", _look.text, _look.heading_size + 2)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(_title)
	_kind = GSEditorStyle.text("", _look.accent, _look.font_size - 2, _look.table_font())
	detail.add_child(_kind)
	_body = GSEditorStyle.text("", _look.text_dim)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_child(_body)
	_price = GSEditorStyle.text("", _look.text, _look.heading_size + 2)
	detail.add_child(_price)
	_buy = GSEditorStyle.button(_look, "Buy")
	_buy.custom_minimum_size = Vector2(0.0, 46.0)
	_buy.add_theme_color_override("font_color", _look.text_on_accent)
	_buy.add_theme_color_override("font_hover_color", _look.text_on_accent)
	_buy.add_theme_color_override("font_pressed_color", _look.text_on_accent)
	_buy.add_theme_color_override("font_focus_color", _look.text_on_accent)
	_buy.add_theme_stylebox_override("normal", GSEditorStyle.box_of(_look.good, _look.radius_chip, 6.0))
	_buy.add_theme_stylebox_override("hover", GSEditorStyle.box_of(_look.good.lightened(0.12), _look.radius_chip, 6.0))
	_buy.add_theme_stylebox_override("pressed", GSEditorStyle.box_of(_look.good.darkened(0.2), _look.radius_chip, 6.0))
	_buy.pressed.connect(_ask_to_buy)
	detail.add_child(_buy)


# hot-script: trader menu UI, redrawn on change only
func _picture_rect(height: float) -> TextureRect:
	var rect: TextureRect = TextureRect.new()
	rect.custom_minimum_size = Vector2(0.0, height)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## The weapon's model picture, else its sprite, else nothing.
# hot-script: trader menu UI, redrawn on change only
func _show_picture(rect: TextureRect, it: Dictionary) -> void:  # perf-lint: allow all parsed server JSON, on a redraw only
	var weapon: StringName = StringName(str(it.get("w", "")))  # perf-lint: allow all parsed server JSON, on a redraw only
	var picture: Texture2D = ZzWeaponPictures.texture(weapon)
	if picture != null:
		rect.texture = picture
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		return
	rect.texture = ZzWeaponIcons.shared.texture(weapon) if weapon != &"" else null
	ZzWeaponIcons.shared.filter(rect, rect.texture != null)


func _ask_to_buy() -> void:
	if selected != "":
		buy_requested.emit(selected)


# hot-script: trader menu UI, redrawn on change only
func _state_of(it: Dictionary) -> String:  # perf-lint: allow all parsed server JSON, on a redraw only
	return str(state_fn.call(it)) if state_fn.is_valid() and not it.is_empty() else ""  # perf-lint: allow all parsed server JSON, on a redraw only


func _current_signature() -> int:
	var states: Array[String] = []  # perf-lint: allow alloc only while the menu is open
	for it: Dictionary in items:
		if str(it.get("cat", "")) == category:  # perf-lint: allow string_build only while the menu is open
			states.append(_state_of(it))
	return hash([items.hash(), money, category, states])  # perf-lint: allow alloc only while the menu is open


func _categories() -> Array[String]:
	var have: Dictionary[String, bool] = {}
	for it: Dictionary in items:
		have[str(it.get("cat", ""))] = true  # perf-lint: allow string_build on a rebuild
	var out: Array[String] = []
	for c: String in CATEGORY_ORDER:
		if have.has(c):
			out.append(c)
	for c: String in have:
		if not out.has(c):
			out.append(c)
	return out


# hot-script: trader menu UI, redrawn on change only
func _rebuild() -> void:
	var all: Array[String] = _categories()
	if not all.has(category):
		category = all[0] if not all.is_empty() else ""
	_build_tabs(all)
	_show_category(category)
	_signature = _current_signature()


func _build_tabs(all: Array[String]) -> void:
	for child: Node in _tabs.get_children():
		_tabs.remove_child(child)
		child.queue_free()
	for c: String in all:
		var tab: Button = GSEditorStyle.button(_look, str(CATEGORY_TITLES.get(c, c.capitalize())))  # perf-lint: allow string_build on a rebuild
		tab.toggle_mode = true
		tab.button_pressed = c == category
		tab.pressed.connect(_pick_category.bind(c))  # perf-lint: allow dynamic_call once per tab built
		_tabs.add_child(tab)


func _pick_category(c: String) -> void:
	category = c
	selected = ""
	_scroll.scroll_vertical = 0
	_rebuild()


func _show_category(c: String) -> void:
	category = c
	_money_label.text = "%d points" % money  # perf-lint: allow string_build on a rebuild
	var kept_scroll: int = _scroll.scroll_vertical

	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()

	var first: String = ""
	for it: Dictionary in items:
		if str(it.get("cat", "")) != c:  # perf-lint: allow string_build on a rebuild
			continue
		var id: String = str(it["id"])  # perf-lint: allow string_build on a rebuild
		_list.add_child(_card(id, it))
		if first == "":
			first = id

	if selected == "" or not _rows.has(selected):
		selected = first
	_select(selected)
	_scroll.set_deferred("scroll_vertical", kept_scroll)  # perf-lint: allow dynamic_call after layout, on a rebuild


func _card(id: String, it: Dictionary) -> Button:
	var why: String = _state_of(it)
	var price: int = int(it.get("price", 0))
	var pictured: bool = str(it.get("w", "")) != ""  # perf-lint: allow string_build on a rebuild

	var row: Button = Button.new()
	row.custom_minimum_size = Vector2(0.0, CARD_PICTURE + 58.0 if pictured else 62.0)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.focus_mode = Control.FOCUS_ALL
	row.add_theme_stylebox_override("hover", GSEditorStyle.row(_look, true))
	row.add_theme_stylebox_override("pressed", GSEditorStyle.row(_look, true))
	row.pressed.connect(_clicked.bind(id))  # perf-lint: allow dynamic_call once per card built

	var inside: VBoxContainer = VBoxContainer.new()
	inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	inside.alignment = BoxContainer.ALIGNMENT_CENTER
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(inside)
	if pictured:
		var picture: TextureRect = _picture_rect(CARD_PICTURE)
		_show_picture(picture, it)
		inside.add_child(picture)

	var line: HBoxContainer = HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inside.add_child(line)
	var named: Label = GSEditorStyle.text(str(it.get("name", id)), _look.text)  # perf-lint: allow string_build on a rebuild
	named.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	named.clip_text = true
	line.add_child(named)
	line.add_child(GSEditorStyle.text(str(price), _look.danger if why == "" and price > money else _look.accent, _look.font_size + 3))  # perf-lint: allow string_build on a rebuild
	if why != "":
		inside.add_child(GSEditorStyle.text(why, _look.text_dim, _look.font_size - 2))
		row.modulate = Color(1.0, 1.0, 1.0, 0.55)
	_rows[id] = row
	return row


func _clicked(id: String) -> void:
	if id == selected and visible:
		var item: Dictionary = _item(id)  # perf-lint: allow all parsed server JSON, on a redraw only
		if _state_of(item) == "" and int(item.get("price", 0)) <= money:
			buy_requested.emit(id)
			return
	_select(id)


func _item(id: String) -> Dictionary:
	for it: Dictionary in items:
		if str(it["id"]) == id:  # perf-lint: allow string_build on a click or a rebuild
			return it
	return {}  # perf-lint: allow alloc on a click or a rebuild


# hot-script: trader menu UI, redrawn on change only
func _select(id: String) -> void:
	selected = id
	for rid: String in _rows:
		var box: StyleBoxFlat = GSEditorStyle.row(_look, rid == id)
		if rid == id:
			box.set_border_width_all(2)
			box.border_color = _look.accent
		_rows[rid].add_theme_stylebox_override("normal", box)

	var it: Dictionary = _item(id)  # perf-lint: allow all parsed server JSON, on a redraw only
	if it.is_empty():
		_picture.texture = null
		_title.text = ""
		_kind.text = ""
		_body.text = ""
		_price.text = ""
		_buy.disabled = true
		return

	var why: String = _state_of(it)
	var price: int = int(it.get("price", 0))
	_show_picture(_picture, it)
	_picture.visible = _picture.texture != null
	_title.text = str(it.get("name", id))  # perf-lint: allow all parsed server JSON, on a redraw only
	_kind.text = str(CATEGORY_TITLES.get(str(it.get("cat", "")), "")).to_upper()  # perf-lint: allow all parsed server JSON, on a redraw only
	_body.text = str(it.get("desc", ""))  # perf-lint: allow all parsed server JSON, on a redraw only
	_price.text = "%d points" % price  # perf-lint: allow string_build on a click or a rebuild
	_price.add_theme_color_override("font_color", _look.accent if price <= money else _look.danger)
	_buy.disabled = why != "" or price > money
	_buy.text = why if why != "" else ("Buy" if price <= money else "Not enough points")
