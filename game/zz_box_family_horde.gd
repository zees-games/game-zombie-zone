extends RefCounted

## Horde boxes: a `zz_box_<id>.gd` handler (extends `zz_box_effect.gd`) listed here under the box's id
## drops. Its numbers are its boxes.json row. Instant Kill is listed by the registry itself.

const HANDLERS := {
	"horde": preload("zz_box_horde.gd"),
	"angry": preload("zz_box_angry.gd"),
	"hard": preload("zz_box_hard.gd"),
	"ambush": preload("zz_box_ambush.gd"),
	"swarm": preload("zz_box_swarm.gd"),
	"careful-what-you-wish-for": preload("zz_box_careful.gd"),
	"depression": preload("zz_box_depression.gd"),
}
