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
var _rows: Dictionary = {}
var _signature: int = 0
var _normal: StyleBoxFlat
var _hover: StyleBoxFlat
var _selected: StyleBoxFlat


func _init() -> void:
	name = "ShopMenu"
	_look = GSUiTheme.default_theme()
	theme = _look.build(1.0)
	_normal = GSEditorStyle.row(_look)
	_hover = GSEditorStyle.row(_look, true)
	_selected = GSEditorStyle.row(_look, true)
	_selected.set_border_width_all(2)
	_selected.border_color = _look.accent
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


func open(p_items: Array, p_money: int, p_state_fn: Callable) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	GSSimZzFrame.open_trader(self, p_items, p_money, p_state_fn)


func close() -> void:
	visible = false


func is_open() -> bool:
	return visible


func refresh(p_items: Array, p_money: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	GSSimZzFrame.refresh_trader(self, p_items, p_money)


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
	_buy.pressed.connect(GSSimStatic.of(&"GSSimZzFrame", &"buy_selected").bind(self))
	detail.add_child(_buy)


# hot-script: trader menu UI, redrawn on change only
func _picture_rect(height: float) -> TextureRect:
	var rect: TextureRect = TextureRect.new()
	rect.custom_minimum_size = Vector2(0.0, height)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect
