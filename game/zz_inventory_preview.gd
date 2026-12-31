extends GSSimZzInventoryPreviewNode

## The inventory's live view: your avatar holding the chosen weapon, and that weapon close up with its attachments. Both draw in their own worlds and only while [method set_live] is on (the menu is open); a model is loaded on a thread the first time, so choosing a weapon never stalls a frame.

const ZzFigure := preload("zz_figure.gd")
const Dress := preload("res://addons/zee_weapons/view/zee_attachment_dress.gd")

const AVATAR_SIZE := Vector2i(170, 250)
const GUN_SIZE := Vector2i(300, 250)
const BODY_HEIGHT := 1.8

var _avatar_view: SubViewport = null
var _gun_view: SubViewport = null
var _figure: ZzFigure = null
var _gun: Node3D = null
var _camera: Camera3D = null

var _id: StringName = &""
var _fitting: GSWeaponFitting = null
var _atlas: String = ""
var _colour: Color = Color.WHITE
var _seed: int = 0
var _key: String = ""
var _loading: String = ""
var _turn: float = 0.35
var _live: bool = false


func _init() -> void:
	add_theme_constant_override("separation", 6)
	_avatar_view = _view(AVATAR_SIZE, true)
	_gun_view = _view(GUN_SIZE, false)

	var eye := Camera3D.new()
	eye.fov = 35.0
	_avatar_view.add_child(eye)
	eye.look_at_from_position(Vector3(0.0, 1.05, -3.2), Vector3(0.0, 0.92, 0.0), Vector3.UP)
	eye.current = true

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.near = 0.01
	_gun_view.add_child(_camera)
	set_process(false)


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _view(at: Vector2i, turnable: bool) -> SubViewport:
	var view := SubViewport.new()
	view.size = at
	view.transparent_bg = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(view)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.8, 0.9)
	environment.ambient_light_energy = 0.8
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	view.add_child(world)

	for angle: Vector3 in [Vector3(-35.0, 150.0, 0.0), Vector3(-15.0, 60.0, 0.0), Vector3(-30.0, -110.0, 0.0)] as Array[Vector3]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = angle
		view.add_child(light)

	var shown := TextureRect.new()
	shown.texture = view.get_texture()
	shown.custom_minimum_size = Vector2(at)
	shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if turnable:
		shown.tooltip_text = "Drag to turn"
		shown.gui_input.connect(_on_turn)
	add_child(shown)
	return view


# hot-script: inventory UI, runs on open, change or a click, never per tick
func set_live(on: bool) -> void:
	_live = on
	for view: SubViewport in [_avatar_view, _gun_view] as Array[SubViewport]:
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		view.process_mode = Node.PROCESS_MODE_ALWAYS if on else Node.PROCESS_MODE_DISABLED
	set_process(on)


## Shows [param id] (empty for empty hands) wearing [param fitting], on an avatar of [param atlas] in [param colour]. Nothing is redone when nothing changed.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func show_weapon(id: StringName, fitting: GSWeaponFitting, atlas: String, colour: Color, look_seed: int) -> void:
	var key := "%s|%s|%s|%s|%d" % [String(id), fitting.key() if fitting != null else "", atlas, colour.to_html(), look_seed]  # perf-lint: allow all inventory UI, only while the menu is open
	if key == _key:
		return
	_key = key
	_id = id
	_fitting = fitting
	_atlas = atlas
	_colour = colour
	_seed = look_seed
	_loading = ""

	var art: ZeeWeaponArt = ZeeWeaponArtTable.get_art(id) if id != &"" else null
	if art != null and art.has_model():
		var path: String = ZeeModelCache.resolve(art.model_path)
		if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
			_loading = path
	if _loading == "":
		_dress()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _dress() -> void:
	dress_preview()


func _on_turn(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion == null or motion.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
		return
	_turn += motion.relative.x * 0.012
