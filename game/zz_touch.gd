extends RefCounted

## The phone's controls: gs-mobile's stick, drag-look and buttons over the HUD, driving the client's own
## [GSFpsTouchSampler]. Fire is read through [method is_held], so a thumb and auto-fire take the Fire key's path.
## The server's `sv_mobile_*`, `sv_aim_assist*` and `sv_autofire*` cvars ([member ZzGameState.mobile_rules]) govern it.

const SelfScript := preload("zz_touch.gd")

## Offsets are from the bottom-right corner (see [GSTouchButtons]). Every radius is at least 24 so a
## button is 48 px across, thumb size, and the cluster still sits above the ammunition plate.
const LAYOUT: Array[Dictionary] = [
	{"id": &"fire", "label": "FIRE", "offset": Vector2(86, 150), "radius": 52.0},
	{"id": &"jump", "label": "JUMP", "offset": Vector2(200, 130), "radius": 42.0, "hold": GSFpsCommand.BUTTON_JUMP},
	{"id": &"crouch", "label": "DUCK", "offset": Vector2(60, 272), "radius": 36.0, "hold": GSFpsCommand.BUTTON_CROUCH},
	{"id": &"reload", "label": "R", "offset": Vector2(170, 244), "radius": 36.0},
	{"id": &"next", "label": "NEXT", "offset": Vector2(268, 200), "radius": 36.0},
	{"id": &"use", "label": "USE", "offset": Vector2(290, 90), "radius": 36.0},
	{"id": &"heal", "label": "HEAL", "offset": Vector2(280, 300), "radius": 30.0},
]

## A portrait phone: the same buttons in a tighter arc above the weight readout and the ammunition plate, so none
## sits on the health panel or the readout.
const LAYOUT_PORTRAIT: Array[Dictionary] = [
	{"id": &"fire", "label": "FIRE", "offset": Vector2(70, 340), "radius": 44.0},
	{"id": &"jump", "label": "JUMP", "offset": Vector2(175, 310), "radius": 36.0, "hold": GSFpsCommand.BUTTON_JUMP},
	{"id": &"crouch", "label": "DUCK", "offset": Vector2(50, 450), "radius": 30.0, "hold": GSFpsCommand.BUTTON_CROUCH},
	{"id": &"reload", "label": "R", "offset": Vector2(135, 435), "radius": 30.0},
	{"id": &"next", "label": "NEXT", "offset": Vector2(225, 385), "radius": 30.0},
	{"id": &"use", "label": "USE", "offset": Vector2(225, 490), "radius": 30.0},
	{"id": &"heal", "label": "HEAL", "offset": Vector2(60, 550), "radius": 26.0},
]

## How far left of the right edge the HUD's weight readout moves, in HUD units, to clear the cluster.
const WEIGHT_SHIFT := 410.0

## How far the health plate lifts, in HUD units, to clear the thumbstick (none in portrait, where the stick sits lower).
const PLATE_LIFT := 100.0

## The button layout for a screen of [param size]: portrait gets the compact arc.
static func layout_for(size: Vector2) -> Array[Dictionary]:
	return LAYOUT_PORTRAIT if size.y > size.x else LAYOUT


## How far the weight readout moves left on a screen of [param size]; none in portrait, where the cluster sits above it.
static func weight_shift_for(size: Vector2) -> float:
	return 0.0 if size.y > size.x else WEIGHT_SHIFT


## How far the health plate lifts on a screen of [param size].
static func plate_lift_for(size: Vector2) -> float:
	return 0.0 if size.y > size.x else PLATE_LIFT


## The health plate's lift for the host's current screen.
func plate_lift() -> float:
	return plate_lift_for(_host.get_viewport_rect().size) if _host != null and _host.is_inside_tree() else PLATE_LIFT


## Aim assist's candidates: within this many degrees of the crosshair and metres, each checked for a wall.
const ASSIST_CONE_DEG := 10.0
const ASSIST_RANGE := 80.0
## The crosshair test looks no further than this, and takes a survivor to stand this tall and this wide.
const SIGHT_RANGE := 120.0
const PLAYER_HEIGHT := 1.8
const PLAYER_RADIUS := 0.4

var controls: GSMobileControls = null
## gs-ui's buttons inside the overlay, for the shell's DPI fit.
var buttons: GSTouchButtons:
	get:
		return controls.buttons if controls != null else null

var _client: Node = null
var _host: Control = null


## The layout for the host's current screen.
func layout() -> Array[Dictionary]:
	return layout_for(_host.get_viewport_rect().size) if _host != null and _host.is_inside_tree() else LAYOUT


## The weight readout's shift for the host's current screen.
func weight_shift() -> float:
	return weight_shift_for(_host.get_viewport_rect().size) if _host != null and _host.is_inside_tree() else WEIGHT_SHIFT


## Builds the overlay under [param host] (the HUD), following [param rules] (the server's). Never null.
static func build(client: Node, host: Control, sampler: GSFpsSampler, rules: GSMobileRules, menu_button: Control = null) -> RefCounted:
	var made: RefCounted = (SelfScript as GDScript).new()
	made.call(&"_setup", client, host, sampler, rules, menu_button)
	return made


func _setup(client: Node, host: Control, sampler: GSFpsSampler, rules: GSMobileRules, menu_button: Control) -> void:
	_client = client
	_host = host
	controls = GSMobileControls.new()
	controls.name = "TouchControls"
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if rules != null:
		controls.rules = rules
	if menu_button != null:
		controls.ignore_fn = func(at: Vector2) -> bool:
			return menu_button.visible and menu_button.get_global_rect().has_point(at)
	controls.setup(sampler, layout())
	controls.crosshair_fn = GSSimZzTouch.crosshair.bind(self)
	controls.targets_fn = GSSimZzTouch.targets.bind(self)
	controls.eye_fn = GSSimZzTouch.eye.bind(self)
	host.add_child(controls)


## Hands the overlay the sampler now in use (offline, the player's own; online, the client's), sized to [param width].
func attach(sampler: GSFpsSampler, _width: float = 0.0) -> void:
	if controls != null and sampler != null:
		controls.setup(sampler, layout())


## A declared button held by a thumb, or Fire held by auto-fire.
func is_held(id: StringName) -> bool:
	return GSSimZzTouch.held(self, id)


## True when the overlay is up and forwards [param event] itself, or [param event] is the mouse Godot emulates
## from a touch, which would turn the view a second time.
func takes(event: InputEvent) -> bool:
	return GSSimZzTouch.takes(self, event)


func active() -> bool:
	return controls != null and controls.touch


func describe() -> Dictionary:
	return controls.describe() if controls != null else {"built": false}


## What the crosshair is on: the nearest body the camera's ray passes through. ENEMY for a living zombie, FRIEND for
## another survivor or a dead one (never shot), NONE when nothing is or a wall is in front. A zombie a client sees is a
## mirror with no collision, so the test is analytic (a vertical capsule), plus at most one physics ray for walls.
static func crosshair_kind(eye: Vector3, forward: Vector3, me: Object, others: Array, zombies: Array,
		space: PhysicsDirectSpaceState3D, mask: int) -> int:
	return GSSimZzTouch.crosshair_kind(eye, forward, me, others, zombies, space, mask)


## The chests of living zombies near the crosshair with no wall between, for aim assist.
static func assist_targets(eye: Vector3, forward: Vector3, zombies: Array, space: PhysicsDirectSpaceState3D,
		mask: int) -> PackedVector3Array:
	return GSSimZzTouch.assist_targets(eye, forward, zombies, space, mask)
