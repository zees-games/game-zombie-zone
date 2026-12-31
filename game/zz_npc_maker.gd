extends GSMapEntity

## npc_template_maker: Spawn (or its own timer once enabled) asks the game for one zombie at the maker, up to MaxNPCCount in all
## and MaxLiveChildren alive at once. The game tells it when one is gone (`child_gone`): the cap frees a place, and the last
## one gone fires OnAllLiveChildrenDead.

var _spawned := 0
var _live := 0
var _gen := 0
var _armed := false


func on_map_spawn(p_io: RefCounted) -> void:
	GSSimZzTick.start_maker(self, p_io)


## One of this maker's zombies died, was removed, or could not be placed.
func child_gone(p_io: RefCounted) -> void:
	GSSimZzTick.child_gone(self, p_io)


## How many of its zombies are alive.
func live() -> int:
	return _live
