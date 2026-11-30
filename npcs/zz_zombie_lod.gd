extends GSGameCrowdLod

## The zombie crowd's LOD: gs-game's [GSGameCrowdLod] (presets from `crowd_detail`, `cl_crowd_lod 0` = full cost)
## plus the batch that hands each zombie view its code. One per world view; [method code_views] once a frame.


## [method refresh] by [param camera], then gives every view in [param zombies] (key -> {"view": Node3D}) its
## [method classify] code from one native call, or -1 when there is none (the view then judges itself by [method every]).
func code_views(camera: Camera3D, zombies: Dictionary) -> void:
	refresh(camera)
	var codes := PackedInt32Array()
	if batched():
		var ats := PackedVector3Array()
		ats.resize(zombies.size())
		var i := 0
		for key: int in zombies.keys():
			var v: Node3D = (zombies[key] as Dictionary).get("view")
			ats[i] = v.global_position if v != null and is_instance_valid(v) and v.is_inside_tree() else Vector3.INF
			i += 1
		codes = classify(ats)
	var slot := 0
	for key: int in zombies.keys():
		var v: Node3D = (zombies[key] as Dictionary).get("view")
		if v != null and is_instance_valid(v):
			v.set(&"lod_code", codes[slot] if slot < codes.size() else -1)
		slot += 1
