extends VBoxContainer

## Who opened what, bottom right over the loadout bar, in the console look of the other HUD panels
## (zz_hud.gd). The newest line is at the bottom; each goes after [constant SECONDS].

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
	GSSimZzFrame.toast(self, title, who, colour)
