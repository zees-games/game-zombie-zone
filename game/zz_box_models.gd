extends RefCounted

## The boxes' models in [code]assets/boxes[/code] (built by [code]art-src/boxes_models.py[/code]; the chest by
## [code]art-src/gold_box.py[/code]).
## Each faces -Z, sits centred on its origin (the bomb ball on its base) and is in metres.

const ZzPaths := preload("zz_paths.gd")

const DIR := "res://assets/boxes/%s.glb"


## A fresh copy, or null when the model is not there. Copies share their meshes.
static func instantiate(id: String) -> Node3D:
	var scene := load(ZzPaths.rebase(DIR % id)) as PackedScene  # perf-lint: allow all once per model drawn
	return scene.instantiate() as Node3D if scene != null else null
