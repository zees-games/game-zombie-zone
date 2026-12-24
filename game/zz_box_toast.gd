extends VBoxContainer

## Who opened what, bottom right over the loadout bar, in the console look of the other HUD panels
## (zz_nav_meter.gd). The newest line is at the bottom; each goes after [constant SECONDS].

const SECONDS := 6.0
const KEPT := 4
## Above the loadout bar and the fire mode (`zz_hud.gd` CORNER_TOP).
const BOTTOM := 24.0 + GSLoadoutBar.SLOT_H + GSLoadoutBar.WEIGHT_H + 8.0 + 118.0


func _init() -> void:
	name = "BoxToasts"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 6)
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = -360.0
	offset_right = -24.0
	offset_top = -BOTTOM - 200.0
	offset_bottom = -BOTTOM


func make_toast(title: String, who: String, colour: Color) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_END

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.06, 0.78)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	style.border_width_right = 4
	style.border_color = colour
	panel.add_theme_stylebox_override("panel", style)

	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(rows)

	for text: Array in [[title, 17, colour.lightened(0.15)], ["opened by %s" % who, 14, Color(0.82, 0.84, 0.86)]]:
		var label := Label.new()
		label.text = text[0]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.add_theme_font_size_override("font_size", text[1])
		label.add_theme_color_override("font_color", text[2])
		rows.add_child(label)

	add_child(panel)

	while get_child_count() > KEPT:
		var oldest := get_child(0)
		remove_child(oldest)
		oldest.queue_free()

	# The tween is the panel's own, so it goes with it.
	var fade := panel.create_tween()
	var _wait := fade.tween_interval(SECONDS)
	var _out := fade.tween_property(panel, "modulate:a", 0.0, 0.5)
	var _gone := fade.tween_callback(panel.queue_free)
