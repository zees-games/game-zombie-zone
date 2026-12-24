extends "zz_box_effect.gd"

## Great Depression: the shop (`zz_shop.gd`) and the carry limit (`zz_carry.gd`, the
## `weight_modifiers` cvar) read its stacks. Here only `price_jitter`, a draw per stack on top of
## `zz_box_depression_price` (1 = exactly that price).

func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_draw_price(boxes, fx)


func on_stack(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_draw_price(boxes, fx)


func _draw_price(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var jitter: float = boxes.number(StringName(str(fx["box"])), "price_jitter", 1.0, 1.0)  # perf-lint: allow all once per box open
	fx["data"]["price"] = float(fx["data"].get("price", 1.0)) * jitter  # perf-lint: allow all once per box open
