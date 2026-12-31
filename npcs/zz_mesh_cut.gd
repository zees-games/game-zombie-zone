extends RefCounted

## Cuts bones' triangles out of a skinned mesh, once per mesh and list.

static var _cut_cache: Dictionary = {}


## [param mesh] without the triangles that have a corner skinned to any of [param bones], for a part of the body a
## look does without but no bone scale can take away.
static func without_bones(mesh: ArrayMesh, skin: Skin, skeleton: Skeleton3D, bones: Array) -> ArrayMesh:
	return GSSimZombieView.without_bones(preload("zz_mesh_cut.gd"), mesh, skin, skeleton, bones)
