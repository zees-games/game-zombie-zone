extends RefCounted

## The gs-sim classes this game's per-tick code runs on. There is no script version: an addon too old to hold one
## is an error that says so.


static func create(name: StringName) -> Object:
	if ClassDB.class_exists(name):
		return ClassDB.instantiate(name)
	push_error("zombie-zone needs gs-sim API 157 or newer; update addons/gs_sim. Missing class: ", name)
	return null
