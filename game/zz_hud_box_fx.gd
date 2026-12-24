extends RefCounted

## What the support boxes do to a client's own HUD, read off the effect rows it already has:
## Real Life takes every HUD piece away (the scope's view stays; menus, scoreboard and chat are
## not the HUD's), I'm The Upgrade narrows the sight a little.

const RUSH := 0.35


## Call each frame, after the HUD has drawn.
static func apply(hud) -> void:  # perf-lint: allow all the HUD, which preloads this file
	var since := Time.get_ticks_msec() / 1000.0 - float(hud._effects_at)
	var real := false
	var upgraded := false

	for row: Dictionary in hud._effect_rows:
		var id := str(row.get("id", ""))  # perf-lint: allow string_build the row ids are Variant
		if (id == "real-life" or id == "im-the-upgrade") and hud._effect_on(row, since):
			real = real or id == "real-life"
			upgraded = upgraded or id == "im-the-upgrade"

	if hud.senses != null:
		hud.senses.set_rush(RUSH if upgraded else 0.0)

	# The visibility layer, not `visible`: every piece keeps deciding that for itself underneath.
	var layer := 0 if real else 1

	for child in hud._root.get_children():
		var item := child as CanvasItem
		if item != null and item != hud.scope and item.visibility_layer != layer:
			item.visibility_layer = layer
