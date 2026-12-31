extends GSSimZzPicturesNode

## A picture of each weapon drawn from its own model (side-on, muzzle right, clear background), for any menu that lists weapons (the trader, the HUD's loadout, the inventory): `const ZzWeaponPictures := preload("zz_weapon_pictures.gd")`, then `ZzWeaponPictures.texture(id)`. Every pack's weapons get one with no art to ship. The texture returned is blank at first and fills in by itself; one weapon is drawn at a time over a few frames, its model loaded on a thread, so no menu waits. Kept for the life of the program.

const SIZE := Vector2i(640, 360)
const _SELF := preload("zz_weapon_pictures.gd")

static var _textures: Dictionary[StringName, ImageTexture] = {}
static var _done: Dictionary[StringName, bool] = {}
static var _queue: Array[StringName] = []
static var _worker: Node = null
static var _environment: Environment = null

var _pending: Array[StringName] = _queue
var _id: StringName = &""
var _loading: String = ""
var _held: Resource = null
var _view: SubViewport = null
var _wait: int = 0


# hot-script: menu art, drawn once per weapon
## The picture of weapon [param id], or null where nothing can be drawn (a headless run, a weapon with no model, a pack not here yet).
static func texture(id: StringName) -> Texture2D:
	return GSSimZzPicturesNode.picture(_SELF, id)


func _ready() -> void:
	name = "ZzWeaponPictures"
	process_mode = Node.PROCESS_MODE_ALWAYS
