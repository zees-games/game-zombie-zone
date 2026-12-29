extends RefCounted

## Shrinks the head bone (and the hair skinned to it) after the clip has posed it, so the kit's big-headed
## survivors read as people rather than chibi figures. The modifier itself is gs-sim's.

const ZzNative := preload("zz_native.gd")


## Puts one on [param root]'s skeleton, once.
static func attach(root: Node, factor: float) -> void:
	for node in root.find_children("*", "Skeleton3D", true, false):
		if node.get_node_or_null(^"HeadScale") != null:
			continue
		var modifier := ZzNative.create(&"GSSimZzHeadScale") as SkeletonModifier3D
		if modifier == null:
			return
		modifier.name = "HeadScale"
		modifier.set(&"factor", factor)
		node.add_child(modifier)
