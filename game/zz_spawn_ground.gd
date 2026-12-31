extends RefCounted

## The horde's spawn ground by place. gs-sim's `zz_horde_tick/ground.rs` reads the index and ranks spots of it for one
## spawn (a mod's `around` or `ranked` is still asked).

const CELL := 16.0

var _points: PackedVector3Array = PackedVector3Array()
## Indices into the points by [constant CELL]-metre cell (x, z).
var _cells: Dictionary[Vector2i, PackedInt32Array] = {}


func index(points: PackedVector3Array) -> void:
	_points = points
	_cells.clear()

	for i in points.size():
		var cell := Vector2i(floori(points[i].x / CELL), floori(points[i].z / CELL))

		# Each cell its own array: packed arrays are shared by reference, so one default put every point in every cell.
		if not _cells.has(cell):
			_cells[cell] = PackedInt32Array()

		_cells[cell].append(i)
