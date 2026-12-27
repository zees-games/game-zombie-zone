extends RefCounted
## The body of [method ZzNavGraph.mark_narrow_slice]: one capsule query a point, resumed where the last slice stopped.


## Marks [param graph]'s narrow points for up to [param budget_usec] (0 for all), true when the pass is whole.
# hot-script: once per map load, a physics-space query per point under a per-tick budget; gs-sim has no method for it yet (board zz-gmfork-freeze-1)
# perf-lint: allow alloc one shape and query per slice, not per point
static func slice(graph: Variant, space: PhysicsDirectSpaceState3D, mask: int, radius: float, height: float, budget_usec: int) -> bool:
	var shape := CapsuleShape3D.new()  # perf-lint: allow alloc one per slice
	shape.radius = radius
	shape.height = maxf(height, radius * 2.0 + 0.05)
	var query := PhysicsShapeQueryParameters3D.new()  # perf-lint: allow alloc one per slice
	query.shape = shape
	query.collision_mask = mask
	var data: Variant = graph.data

	if data.flags.size() != data.points.size():
		data.flags.resize(data.points.size())

	if graph._narrow_at == 0:
		graph.narrow_count = 0
		graph._narrow_changed = false

	var until := Time.get_ticks_usec() + budget_usec

	while graph._narrow_at < data.points.size():
		var i: int = graph._narrow_at
		query.transform = Transform3D(Basis.IDENTITY, data.points[i] + Vector3(0.0, 0.12 + shape.height * 0.5, 0.0))
		var narrow := not space.intersect_shape(query, 1).is_empty()
		var flags: int = data.flags[i]
		var now: int = (flags | graph.NARROW) if narrow else (flags & ~graph.NARROW)
		graph._narrow_changed = graph._narrow_changed or now != flags
		data.flags[i] = now
		graph.narrow_count += 1 if narrow else 0
		graph._narrow_at += 1

		if budget_usec > 0 and (graph._narrow_at & 63) == 0 and Time.get_ticks_usec() >= until:
			return false

	graph._narrow_at = 0
	graph.narrow_marked = true

	# The flags only change filtered searches: the zombies' plain one stays (its rebuild was seconds on gm_balkans).
	if graph._narrow_changed:
		graph._clear_native(true, true)
	return true
