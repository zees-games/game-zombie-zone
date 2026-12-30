extends RefCounted

## What gs-sim's `GSSimZzMechanics` may answer itself for the map mechanics: whether a survivor or a zombie is near a
## door, and which bodies a volume can touch. A mod's or a suite's own callable is asked instead.

const DOOR_HOOKS: PackedStringArray = ["_occupied"]

## The mechanics' callables the native tick stands for; any other one is called.
var occupants_for: Callable = Callable()
var points_for: Callable = Callable()
var bodies_for: Callable = Callable()
## The match whose survivors and zombies it reads.
var game: Object = null
## The mechanics script says itself whether a door is occupied, so it is asked for every door.
var script_doors := false


## Notes which tests [param mechanics]' own script answers, once its map is built.
# hot-script: hook once per map
func note_hooks(mechanics: Node3D) -> void:
	script_doors = GSNativeHooks.overridden(mechanics, preload("zz_mechanics.gd"), DOOR_HOOKS, "map doors")
