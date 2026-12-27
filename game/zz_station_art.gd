extends RefCounted

## An ammo station: an olive cabinet with a yellow band. [param box] makes one coloured box node.


# hot-script: builds one node when a station appears
static func draw(node: Node3D, box: Callable) -> void:  # perf-lint: allow all built once when the station is laid
	var cabinet: Node3D = box.call(Vector3(0.8, 0.9, 0.45), Color(0.24, 0.3, 0.2))  # perf-lint: allow all built once
	cabinet.position.y = 0.45
	node.add_child(cabinet)
	var band: Node3D = box.call(Vector3(0.82, 0.12, 0.47), Color(0.85, 0.66, 0.12))  # perf-lint: allow all built once
	band.position.y = 0.68
	node.add_child(band)
