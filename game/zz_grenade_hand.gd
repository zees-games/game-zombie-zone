extends RefCounted

## What shows that somebody holds an armed grenade: the pin coming out, a lighter and a burning rag for a molotov, a
## lit fuse for a pipe bomb, the last two until it leaves the hand. Presentation only, built when the server says so and freed when it says otherwise.

const ZzThrowables := preload("zz_throwables.gd")
const ZzPaths := preload("zz_paths.gd")

const LIGHTER := "res://sounds/throw/lighter_strike.ogg"
const FUSE := "res://sounds/throw/fuse_burn.ogg"

const FLAME := "ZzGrenadeFlame"
## Where the hand is, on a body and in the first-person view.
const BODY := Vector3(0.3, 1.3, -0.25)
const VIEW := Vector3(0.24, -0.16, -0.5)


## Puts the armed (or not) grenade [param weapon_id] on [param holder], a body or the camera, at [param at].
# hot-script: once per grenade armed or let go of
static func show_on(holder: Node3D, weapon_id: StringName, armed: bool, at: Vector3) -> void:
	GSSimZzFrame.show_grenade(holder, weapon_id, armed, at)
