extends Node

## A picture of each weapon drawn from its own model (side-on, muzzle right, clear background), for any menu that lists weapons (the trader, the HUD's loadout, the inventory): `const ZzWeaponPictures := preload("zz_weapon_pictures.gd")`, then `ZzWeaponPictures.texture(id)`. Every pack's weapons get one with no art to ship. The texture returned is blank at first and fills in by itself; one weapon is drawn at a time over a few frames, its model loaded on a thread, so no menu waits. Kept for the life of the program.

const SIZE := Vector2i(640, 360)

static var _textures: Dictionary[StringName, ImageTexture] = {}
static var _done: Dictionary[StringName, bool] = {}
static var _queue: Array[StringName] = []
static var _worker: Node = null
static var _environment: Environment = null

var _id: StringName = &""
var _loading: String = ""
var _held: Resource = null
var _view: SubViewport = null
var _wait: int = 0


# hot-script: menu art, drawn once per weapon
## The picture of weapon [param id], or null where nothing can be drawn (a headless run, a weapon with no model, a pack not here yet).
static func texture(id: StringName) -> Texture2D:
	if id == &"" or DisplayServer.get_name() == "headless":
		return null
	var made: ImageTexture = _textures.get(id, null)
	if made == null:
		var art: ZeeWeaponArt = ZeeWeaponArtTable.get_art(id)
		if art == null or not art.has_model():
			return null
		made = ImageTexture.create_from_image(Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8))
		_textures[id] = made
	if not _done.has(id) and not _queue.has(id):
		_queue.append(id)
		_wake()
	return made


# hot-script: menu art, drawn once per weapon
static func _wake() -> void:
	if not is_instance_valid(_worker):
		_worker = new()
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_worker)  # perf-lint: allow all once a process
	_worker.set_process(true)


func _ready() -> void:
	name = "ZzWeaponPictures"
	process_mode = Node.PROCESS_MODE_ALWAYS


# hot-script: menu art, drawn once per weapon
func _process(_delta: float) -> void:
	if _view != null:
		_wait -= 1
		if _wait <= 0:
			_take()
		return
	if _id == &"":
		if _queue.is_empty():
			set_process(false)
			return
		_id = _queue.pop_front()
		_request()
	if _loading != "":
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(_loading)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_held = ResourceLoader.load_threaded_get(_loading)
		_loading = ""
	_build_view()


# hot-script: menu art, drawn once per weapon
## Starts the model loading off the main thread; a model read from a file (a mounted pack's glb) loads in [method _build_view].
func _request() -> void:
	var art: ZeeWeaponArt = ZeeWeaponArtTable.get_art(_id)
	if art == null:
		return
	var path: String = ZeeModelCache.resolve(art.model_path)
	if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
		_loading = path


func _build_view() -> void:
	var art: ZeeWeaponArt = ZeeWeaponArtTable.get_art(_id)
	var model: Node3D = ZeeModelCache.instantiate(art.model_path) if art != null else null
	if model == null:
		_finish(not GSCloudAddonSet.late_pending())
		return

	var turn: Basis = art.orientation()
	var box: AABB = Transform3D(turn, Vector3.ZERO) * ZeeModelCache.bounds(art.model_path)
	model.transform = Transform3D(turn, -box.get_center())

	_view = SubViewport.new()
	_view.size = SIZE
	_view.transparent_bg = true
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_view.add_child(model)
	add_child(_view)

	# From +X, a weapon pointing along -Z has its muzzle on the right of the picture.
	var camera: Camera3D = Camera3D.new()
	camera.environment = _studio()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(maxf(box.size.y, box.size.z * float(SIZE.y) / float(SIZE.x)) * 1.1, 0.05)
	camera.near = 0.01
	camera.far = maxf(box.size.length() * 4.0, 10.0)
	_view.add_child(camera)
	camera.position = Vector3(maxf(box.size.length() * 2.0, 2.0), 0.0, 0.0)
	camera.rotation = Vector3(0.0, PI * 0.5, 0.0)

	_add_light(Vector3(-35.0, 55.0, 0.0), 1.4)
	_add_light(Vector3(-10.0, 120.0, 0.0), 0.5)
	_add_light(Vector3(-40.0, -110.0, 0.0), 1.1)
	_wait = 2


# hot-script: menu art, drawn once per weapon
func _add_light(degrees: Vector3, energy: float) -> void:
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.light_energy = energy
	light.rotation_degrees = degrees
	_view.add_child(light)


# hot-script: menu art, drawn once per weapon
## One environment for every picture: soft ambient, and a sky for the metal to reflect.
static func _studio() -> Environment:
	if _environment == null:
		_environment = Environment.new()
		_environment.background_mode = Environment.BG_CLEAR_COLOR
		_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_environment.ambient_light_color = Color(0.75, 0.8, 0.9)
		_environment.ambient_light_energy = 0.7
		var sky: Sky = Sky.new()
		sky.sky_material = ProceduralSkyMaterial.new()
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		_environment.sky = sky
		_environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	return _environment


func _take() -> void:
	var picture: Image = _view.get_texture().get_image()
	if picture != null and not picture.is_empty():
		picture.generate_mipmaps()
		_textures[_id].set_image(picture)
	_view.queue_free()
	_view = null
	_finish(true)


# hot-script: menu art, drawn once per weapon
## [param settled] false leaves the weapon to be drawn again the next time it is asked for.
func _finish(settled: bool) -> void:
	if settled:
		_done[_id] = true
	_held = null
	_id = &""
