extends SceneTree

## Frame strips of a zombie walking, through the real view, a row per speed and a column per 0.27 s: `-- --speeds=1.1,6.3 --out=res://screenshots/gait.png`.
## `--view=player` sees them from a player's eye (`--yaw=` degrees off straight at him), else side-on; `--rows=brute:2,rider:7` sets kind and speed.
## `--turn=` turns the walk (degrees a second). `--variant=N`, `--kind=`, `--anim=ATTACK|...` (with `--speeds=0`), `--hit=head|chest`, `--rise`.

const ZzPacks := preload("../game/zz_packs.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
const ZzWorldView := preload("../game/zz_world_view.gd")
const GaitMeasure := preload("gait_measure.gd")

const STEP := 1.0 / 30.0
const COLS := 7
var _every := 8
var _first := 30

var _speeds: PackedFloat64Array = [1.1, 2.2, 6.3]
var _out := "res://screenshots/gait.png"
var _kind := &"common"
## The kind of each row when --rows gives them.
var _row_kinds: Array[StringName] = []
var _variant := 1
var _views: Array[ZzZombieView] = []
var _walked: Array[Vector3] = []
var _frames := 0
var _anim := ZzZombieBody.Anim.WALK
var _hit := ""
var _rise := false
## How far the walk is turned from straight at the camera: 90 is side-on.
var _yaw := 90.0
var _turn := 0.0
var _player_view := false
var _page: SubViewport = null


func _initialize() -> void:
	_read_args()
	# The specials' bodies come from the zz-mutants pack; without it they are drawn as the fallback.
	ZzPacks.scan()
	var root := Node3D.new()
	# Its own viewport: the window is cut to the virtual screen's size, and rows were lost off its edges.
	_page = SubViewport.new()
	_page.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_page.msaa_3d = Viewport.MSAA_4X
	get_root().add_child(_page)
	_page.add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.32, 0.36)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.85, 0.85, 0.9)
	env.environment.ambient_light_energy = 0.55
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 155, 0)
	root.add_child(sun)
	if _row_kinds.is_empty():
		_row_kinds.resize(_speeds.size())
		_row_kinds.fill(_kind)

	var tall_kind := 0.0
	for kind in _row_kinds:
		tall_kind = maxf(tall_kind, float(ZzZombieView.look_for(kind, _variant).get("height", 1.75)))
	var cell := Vector2(maxf(1.8, tall_kind * 1.0), maxf(2.4, tall_kind * 1.35))

	for r in _speeds.size():
		for c in COLS:
			var view := ZzWorldView.view_for(_row_kinds[r]) as ZzZombieView
			root.add_child(view)
			view.position = Vector3(float(c) * cell.x, -float(r) * cell.y, 0.0)
			# The camera is on +Z and a body's forward is -Z: side-on walks along +X.
			view.rotation.y = deg_to_rad(180.0 + _yaw)
			view.build(_row_kinds[r], _variant)
			_views.append(view)
			_walked.append(Vector3.ZERO)

	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	var tall := cell.y * float(_speeds.size())
	camera.size = cell.x * float(COLS)
	var middle := Vector3(cell.x * float(COLS - 1) * 0.5, -float(_speeds.size() - 1) * cell.y * 0.5 + tall_kind * 0.5, 0.0)
	# A player looks slightly down on a common and up at a brute; far off, so every cell has the same angle.
	var eye_drop := (1.65 - tall_kind * 0.5) / 4.0 if _player_view else 0.0
	camera.look_at_from_position(middle + Vector3(0.0, 30.0 * eye_drop, 30.0), middle)
	_page.size = Vector2i(1500, int(1500.0 * tall / (cell.x * float(COLS))))


func _read_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--speeds="):
			_speeds = PackedFloat64Array(Array(arg.trim_prefix("--speeds=").split(",")).map(func(v: String) -> float: return float(v)))
		elif arg.begins_with("--rows="):
			_speeds.clear()
			for row in arg.trim_prefix("--rows=").split(","):
				_row_kinds.append(StringName(row.get_slice(":", 0)))
				_speeds.append(float(row.get_slice(":", 1)))
		elif arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--kind="):
			_kind = StringName(arg.trim_prefix("--kind="))
		elif arg.begins_with("--variant="):
			_variant = int(arg.trim_prefix("--variant="))
		elif arg.begins_with("--anim="):
			_anim = ZzZombieBody.Anim[arg.trim_prefix("--anim=")]
		elif arg.begins_with("--every="):
			_every = int(arg.trim_prefix("--every="))
		elif arg.begins_with("--first="):
			_first = int(arg.trim_prefix("--first="))
		elif arg.begins_with("--hit="):
			_hit = arg.trim_prefix("--hit=")
		elif arg == "--view=player":
			_player_view = true
			_yaw = 25.0 if _yaw == 90.0 else _yaw
		elif arg.begins_with("--yaw="):
			_yaw = float(arg.trim_prefix("--yaw="))
		elif arg.begins_with("--turn="):
			_turn = float(arg.trim_prefix("--turn="))
		elif arg == "--rise":
			_rise = true
		elif arg == "--run-state":
			_anim = ZzZombieBody.Anim.RUN


func _process(_delta: float) -> bool:
	_frames += 1

	# Every column is the same walker some frames later. present() reads the movement from the
	# view's position, so each frame it is put one step on, drawn, and put back in its cell.
	for r in _speeds.size():
		for c in COLS:
			if _frames > _first + c * _every:
				continue

			var view := _views[r * COLS + c]
			var home := view.global_position

			# --hit=head|chest: one flinch at the start; --rise: sitting for a second, then the anim.
			if _frames == 1 and _hit != "":
				view.flinch(1.0, _hit == "head")
			var anim := _anim
			if _rise and _frames < 20:
				anim = ZzZombieBody.Anim.SIT
			# present() reads one step of travel from where the walker was; walked[] keeps where that is.
			var walker := r * COLS + c
			view.rotation.y += deg_to_rad(_turn) * STEP
			_walked[walker] += -view.global_basis.z * _speeds[r] * STEP
			view.global_position = home + _walked[walker]
			view.present(STEP, anim, 0)
			GaitMeasure.advance_own(view)
			view.global_position = home

	if _frames == _first + (COLS - 1) * _every + 2:
		var image := _page.get_texture().get_image()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out.get_base_dir()))
		image.save_png(_out)
		var probe := _views[0]
		print("clip ", probe.clip(), " length ", probe._anim.current_animation_length if probe._anim != null else -1.0)
		print("wrote ", _out)
		quit()
		return true

	return false
