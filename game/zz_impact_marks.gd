extends RefCounted
## Where a resolved shot left its marks: the surface a round stopped on, both faces of each wall it went through, each
## bounce. The server works them out (gs-sim's GSSimZzBallistics; a client never traces a shot), the wire carries them as IMPACT, [method place]
## draws them; game-fatal-contact draws the same from its predicted shot (fx.spawn_penetration_decals).

const DECAL := &"bullet_hole"


## Draws [param marks] (from GSSimZzBallistics.collect_marks, or off the wire) on [param fx]. Returns how many were placed.
static func place(fx: GSFxManager, marks: Array) -> int:
	return GSSimZzHandsWatch.marks(fx, marks)


## The effect definition [method place] spawns: a dark mark that lives until the decal ring retires it.
static func add_def(catalogue: GSFxCatalogue, scene_path: String) -> void:
	var d := GSFxDef.new()
	d.id = DECAL
	d.kind = GSFxDef.Kind.DECAL
	d.scene_path = scene_path
	d.lifetime_ms = 600000
	# Reused from gs-fx's per-scene pool (`--fx-pool-per-scene 0` frees each as before).
	d.pooled = true
	d.cost = 1
	d.priority = 20
	d.max_distance = 50.0
	d.min_quality = 1
	catalogue.add(d)
