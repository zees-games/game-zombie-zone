extends RefCounted

## Cuts bones' triangles out of a skinned mesh, once per mesh and list.

static var _cut_cache: Dictionary = {}


## [param mesh] without the triangles that have a corner skinned to any of [param bones], for a part of the body a
## look does without but no bone scale can take away.
static func without_bones(mesh: ArrayMesh, skin: Skin, skeleton: Skeleton3D, bones: Array) -> ArrayMesh:
	if bones.is_empty():
		return mesh
	var key := "%d %s" % [mesh.get_instance_id(), bones]
	if _cut_cache.has(key):
		return _cut_cache[key]
	var gone := {}
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		var bone_name := skeleton.get_bone_name(bone) if bone >= 0 else String(skin.get_bind_name(bind))
		if bones.has(StringName(bone_name)):
			gone[bind] = true
	var out := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var per := joints.size() / (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var kept := PackedInt32Array()
		for t in range(0, index.size(), 3):
			var off := false
			for corner in 3:
				for slot in per:
					var at := index[t + corner] * per + slot
					off = off or (weights[at] > 0.02 and gone.has(joints[at]))
			if not off:
				kept.append_array(index.slice(t, t + 3))
		arrays[Mesh.ARRAY_INDEX] = kept
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		out.surface_set_material(surface, mesh.surface_get_material(surface))
	_cut_cache[key] = out
	return out
