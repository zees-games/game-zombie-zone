extends RefCounted

## Hazard boxes (acid, floor-is-lava, fire, burnt-alive, electric, plague, flashbang).
## A box handler (`zz_box_<id>.gd`, extends `zz_box_effect.gd`) is listed here under its id and
## from then on drops; its numbers are its boxes.json row (`boxes.number` / `boxes.count`).

const HANDLERS := {
	"acid": preload("zz_box_acid.gd"),
	"floor-is-lava": preload("zz_box_lava.gd"),
	"fire": preload("zz_box_fire.gd"),
	"burnt-alive": preload("zz_box_burnt.gd"),
	"electric": preload("zz_box_electric.gd"),
	"plague": preload("zz_box_plague.gd"),
	"flashbang": preload("zz_box_flashbang.gd"),
}
