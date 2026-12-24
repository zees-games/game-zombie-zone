extends "zz_config_base.gd"

## The box revamp's rules (multi-drops, scatter, chaos, per-box ranges), in the "Boxes" group with
## the rest of them in `zz_config.gd`, which extends this.

@export_group("Boxes")

## The top of each drop chance's range (-1: exactly the value above).
@export var box_drop_common_max: float = -1.0
@export var box_drop_special_max: float = -1.0
@export var box_drop_brute_max: float = -1.0
## A special's chance of dropping several boxes, and how many then.
@export var box_special_multi: float = 0.35
@export var box_special_multi_max: float = -1.0
@export var box_special_count_min: int = 2
@export var box_special_count_max: int = 4
## Boxes off a brute: the best of `box_brute_bias` draws from the range, so usually many.
@export var box_brute_count_min: int = 0
@export var box_brute_count_max: int = 8
@export var box_brute_bias: int = 2
## Metres the extra boxes of a multi-drop land from the body.
@export var box_scatter_min: float = 0.6
@export var box_scatter_max: float = 2.2
## Chaos on opening, each a chance (0: off), -1 tops as above: it is another box, every number
## rolls at its top, a second box goes off with it.
@export var box_chaos_wild: float = 0.03
@export var box_chaos_wild_max: float = -1.0
@export var box_chaos_extreme: float = 0.08
@export var box_chaos_extreme_max: float = -1.0
@export var box_chaos_double: float = 0.04
@export var box_chaos_double_max: float = -1.0
## "<box id>.<number>.min|max" -> value, over the box's own numbers (the zz_box_<id>_* cvars).
@export var box_params: Dictionary[String, float] = {}
