extends GSGameWorkbenchSuite

## game-zombie-zone: the workbench over the config binder, one edit per profile set, the export and its cfg round trip.
## Run: godot --headless --path . res://examples/headless_workbench.tscn

const ZzConfig := preload("../game/zz_config.gd")


func _make_config() -> GSConfig:
	return ZzConfig.new()


func _make_binder(config: GSConfig) -> GSGameConfigBinder:
	return ZzConfig.make_binder(config)


## One map with two start points, so the F9 section moves one.
func _make_spawn_model() -> GSGameMapEditSpawns:
	var doc := {"spawns": {"survivors": [{"at": [0.0, 0.0, 0.0], "yaw": 0.0}, {"at": [4.0, 0.0, 2.0], "yaw": 90.0}]}}
	return GSGameMapEditSpawns.make("zombie-zone", func() -> String: return "box", func(_map_id: String) -> Array: return GSGameMapEditSpawns.doc_points(doc, PackedStringArray(["survivors"])))
