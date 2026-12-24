extends RefCounted

## Hazard boxes (acid, floor-is-lava, fire, burnt-alive, electric, plague, flashbang).
##
## A box is built by writing a handler (`zz_box_<id>.gd`, extends `zz_box_effect.gd`) and listing it
## here under the box's id: `"acid": preload("zz_box_acid.gd")`. From then on it drops. Its numbers
## are its row in boxes/boxes.json; read them with `boxes.number(fx["box"], key)` / `boxes.count`.

const HANDLERS := {
	"acid": preload("zz_box_acid.gd"),
	"floor-is-lava": preload("zz_box_lava.gd"),
	"fire": preload("zz_box_fire.gd"),
	"burnt-alive": preload("zz_box_burnt.gd"),
	"electric": preload("zz_box_electric.gd"),
	"plague": preload("zz_box_plague.gd"),
	"flashbang": preload("zz_box_flashbang.gd"),
}
