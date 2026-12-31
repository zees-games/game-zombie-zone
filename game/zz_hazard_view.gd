extends Node3D

## What the hazard boxes look and sound like: the floors ([method area], under the node [ZzWorldView] makes for
## the hazard) and, on a node of its own, what clings to a survivor who is burning, electrocuted or plagued.

const ZzHazards := preload("zz_hazards.gd")
const ZzBoxSfx := preload("zz_box_sfx.gd")
const ZzNative := preload("zz_native.gd")

const FX_META := &"box_fx"
## Flames of an area that came with no height of its own.
const FIRE_HEIGHT := 2.8
const BALL_HEIGHT := 1.5
const STRIKE_EVERY := 0.25
const FADE_SEC := 3.0
const PLAGUE_GREEN := Color(0.45, 0.6, 0.12)

enum { BURNING, ZAPPED, PLAGUED }

var _game: Object = null
## Dresses the survivors and carries the areas that ride one (gs-sim).
var _worn: Object = ZzNative.create(&"GSSimZzWorn")


## Puts a view under [param world] that dresses the survivors of [param game].
static func see(world: Node, game: Object) -> void:
	var view: Node3D = new()
	view.name = "BoxBodies"
	view.set(&"_game", game)  # perf-lint: allow dynamic_call once per world
	world.add_child(view)
	GSSimZzMapLook.attach_hazards(view, game.SURVIVORS)


# native-twin: GSSimZzWorn.ride
func _ride(node: Node3D) -> void:
	if _worn != null:
		_worn.ride(node, _game, _game.SURVIVORS)


## The node of one status, asked for when it is first worn.
func _dress(status: int) -> Node3D:
	return GSSimZzWorn.dress(self, status)
