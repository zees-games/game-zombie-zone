extends RefCounted

## The turret box: the box's own min/max numbers (cvars, profile) win over what the outcome wrote.

const KEYS: Array[String] = ["seconds", "ammo", "damage", "reach", "interval"]


static func make_action(boxes, action: Dictionary, ctx: Dictionary) -> Dictionary:  # perf-lint: allow all once per turret box opened
	var box := StringName(str(ctx.get("box", "")))
	var params: Dictionary = (boxes.types.get(box, {}) as Dictionary).get("params", {})  # perf-lint: allow all box framework is untyped; box event
	var out := action.duplicate()

	for key: String in KEYS:
		if params.has(key):
			out[key] = boxes.number(box, key)

	return out
