extends RefCounted

## Where a map starts people: the start points it lists, which of them are on, and the ring round one when there are more
## people than points. Called by the map's `spawn` and `spawn_enabled`.

## Where seat [param seat] of [param side] (`"survivors"`) starts:
## `[position, yaw]`. More people than spawns stand in rings round them, a metre and a bit
## apart, so nobody starts inside anybody else.
static func start(map: Node3D, side: String, seat: int) -> Array:
	return GSSimZzTick.map_start(map, side, seat)


## Whether a start point is on: the map's `info_player_*` entity says so live, else the document's `disabled`. Matched by name (the document keeps 64 characters of it); where several share a name, the one nearest the entry, else by standing within 0.75 m of it.
## [param points] is [method ZzMechanics.spawn_entities] when the caller already has it.
static func enabled(map: Node3D, entry: Dictionary, points: Variant = null) -> bool:
	return GSSimZzTick.spawn_enabled(map, entry, points)

