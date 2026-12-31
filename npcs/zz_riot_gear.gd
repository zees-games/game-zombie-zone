extends RefCounted

## The riot zombie's helmet and shield, and the arm that carries the shield. One vertex-coloured mesh each, so each is
## one draw call. No class_name (a mounted pack cannot register one); callers preload it.

const LOWER := "LowerArm.L"
## Column and row edges of the panel in metres. Its hit box is ZzZombieHitboxes' shield plate.
const COLUMNS: Array[float] = [-0.325, -0.295, -0.21, -0.105, 0.0, 0.105, 0.21, 0.295, 0.325]
const ROWS: Array[float] = [-0.55, -0.52, -0.38, -0.24, -0.1, 0.03, 0.1, 0.2, 0.3, 0.4, 0.52, 0.55]
const BOW := 0.09
const NAVY := Color("263044")
const RIM := Color("596273")
const GLASS := Color("86a3b8")
const STRIPE := Color("cfcfc4")
const LINING := Color("14171d")

static var _shield_mesh: ArrayMesh = null
static var _helmet_mesh: ArrayMesh = null
static var _material: StandardMaterial3D = null


## A shield hung on [param skeleton]'s carrying arm, or null on a body without one. gs-sim's `GSSimZombieView` holds it
## up and reaches the arm to its grip (`set_shield`).
static func hang_shield(skeleton: Skeleton3D) -> BoneAttachment3D:
	return GSSimZombieView.riot_shield(preload("zz_riot_gear.gd"), skeleton)


## A helmet around its own middle: a dome with a neck guard, and a visor pushed up off the face. Sized to go over the
## kit body's own cap and hair: at 0.43/0.54/0.44 and centred on the head the cap's navy came through
## the back of the crown.
static func helmet() -> MeshInstance3D:
	return GSSimZombieView.riot_helmet(preload("zz_riot_gear.gd"))
