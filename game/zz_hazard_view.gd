extends Node3D

## What the hazard boxes look and sound like: the floors ([method area], under the node [ZzWorldView] makes for
## the hazard) and, on a node of its own, what clings to a survivor who is burning, electrocuted or plagued.

const ZzHazards := preload("zz_hazards.gd")
const ZzBoxSfx := preload("zz_box_sfx.gd")

const FX_META := &"box_fx"
## Flames of an area that came with no height of its own.
const FIRE_HEIGHT := 2.8
const BALL_HEIGHT := 1.5
const STRIKE_EVERY := 0.25
const FADE_SEC := 3.0
## A survivor this close to the camera is the one looking: nothing is drawn over their eyes.
const OWN_EYE := 0.8
const PLAGUE_GREEN := Color(0.45, 0.6, 0.12)

enum { BURNING, ZAPPED, PLAGUED }

var _game: Object = null
## Player id to the node drawn on them, one table a status.
var _burning: Dictionary[StringName, Node3D] = {}
var _zapped: Dictionary[StringName, Node3D] = {}
var _plagued: Dictionary[StringName, Node3D] = {}
var _frame := 0
## Instance ids of the hazard nodes that ride a survivor, to that survivor's player id.
var _riders: Dictionary[int, StringName] = {}


static func area(node: Node3D, kind: StringName, radius: float, height: float = 0.0) -> void:
	var fx: Node3D = null

	match kind:
		ZzHazards.BOX_ACID, ZzHazards.ACID:
			fx = GSFxSurface.acid(radius)
			node.add_child(fx)
			var _acid := ZzBoxSfx.loop(node, "acid_loop")
		ZzHazards.BOX_LAVA:
			fx = GSFxSurface.lava(radius)
			node.add_child(fx)
			var _lava := ZzBoxSfx.loop(node, "lava_loop")
		ZzHazards.BOX_FIRE:
			fx = GSFxFire.area(radius, height if height > 0.0 else FIRE_HEIGHT)
			(fx as GSFxFire)._material.set_shader_parameter(&"fade", 1.0)  # gs-fx tweens it on put_out and never sets it
			node.add_child(fx)
			var _fire := ZzBoxSfx.loop(node, "fire_loop", 50.0)
		ZzHazards.BOX_ELECTRIC:
			fx = GSFxArcs.ball(clampf(radius * 0.25, 0.8, 2.0))
			fx.position.y = BALL_HEIGHT
			node.add_child(fx)
			var _hum := ZzBoxSfx.loop(node, "electric_loop", 50.0)
			# The ball throws bolts at the floor all over its reach, so the reach can be seen.
			var timer := Timer.new()
			timer.wait_time = STRIKE_EVERY
			timer.autostart = true
			timer.timeout.connect(func() -> void:  # perf-lint: allow all four a second while the ball lives
				var angle := randf() * TAU
				var out := Vector3(cos(angle), 0.0, sin(angle)) * radius * sqrt(randf())
				GSFxArcs.strike(node, fx.global_position, node.global_position + out))
			node.add_child(timer)

	node.set_meta(FX_META, fx)


## Keeps [param node] on the survivor standing nearest it now, for as long as both last.
static func follow(world: Node, node: Node3D) -> void:
	var view := world.get_node_or_null(^"BoxBodies")  # perf-lint: allow all once per area

	if view != null:
		view.call(&"_ride", node)  # perf-lint: allow all once per area


## The flat disc of every other hazard.
static func pool(node: Node3D, colour: Color, radius: float) -> void:
	var disc := MeshInstance3D.new()
	disc.name = "Pool"
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 1.0
	cylinder.bottom_radius = 1.0
	cylinder.height = 0.02
	disc.mesh = cylinder
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission = Color(colour.r, colour.g, colour.b) * 0.6
	disc.material_override = material
	disc.scale = Vector3(0.2, 1.0, 0.2) * radius
	node.add_child(disc)


## Fades a box floor out and frees it later; false when [param node] is not one.
static func retire(node: Node3D) -> bool:
	if not node.has_meta(FX_META):
		return false

	var fx: Node3D = node.get_meta(FX_META)

	for child in node.get_children():
		if child is AudioStreamPlayer3D or child is Timer:
			child.queue_free()

	if fx is GSFxSurface:
		# gs-fx never sets `fade`, so its drain has nothing to tween from until somebody does.
		(fx as GSFxSurface)._material.set_shader_parameter(&"fade", 1.0)
		(fx as GSFxSurface).drain()
	elif fx is GSFxFire:
		(fx as GSFxFire).put_out()
	elif fx != null:
		fx.queue_free()

	node.get_tree().create_timer(FADE_SEC).timeout.connect(node.queue_free)  # perf-lint: allow all once per area
	return true


## Puts a view under [param world] that dresses the survivors of [param game].
static func see(world: Node, game: Object) -> void:
	var view: Node3D = new()
	view.name = "BoxBodies"
	view.set(&"_game", game)  # perf-lint: allow dynamic_call once per world
	world.add_child(view)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()  # perf-lint: allow all one view per world
	_frame += 1

	for player: Object in _game.survivors():  # perf-lint: allow all a handful of survivors
		if player.burning:
			_wear(player, _burning, BURNING, camera)
		if player.zapped:
			_wear(player, _zapped, ZAPPED, camera)
		if player.plagued:
			_wear(player, _plagued, PLAGUED, camera)

	_sweep(_burning)
	_sweep(_zapped)
	_sweep(_plagued)
	_carry()


func _ride(node: Node3D) -> void:
	var nearest := &""
	var best := INF

	for player: Object in _game.survivors():  # perf-lint: allow all once per area
		var away: float = player.feet().distance_squared_to(node.global_position)

		if away < best:
			best = away
			nearest = player.player_id

	if nearest != &"":
		_riders[node.get_instance_id()] = nearest


func _carry() -> void:
	if _riders.is_empty():
		return

	for id: int in _riders.keys():  # perf-lint: allow all one a time bomb
		var node := instance_from_id(id) as Node3D

		if node == null:
			var _gone := _riders.erase(id)
			continue

		for player: Object in _game.survivors():  # perf-lint: allow all a handful of survivors
			if player.player_id == _riders[id]:
				node.global_position = player.feet()


## Takes off what nothing wore this frame.
func _sweep(worn: Dictionary[StringName, Node3D]) -> void:
	if worn.is_empty():
		return

	for id: StringName in worn.keys():  # perf-lint: allow all only what is worn
		var node := worn[id]

		if int(node.get_meta(&"frame")) == _frame:
			continue

		var _gone := worn.erase(id)
		if node is GSFxFire:
			(node as GSFxFire).put_out()
		else:
			node.queue_free()


func _wear(player: Object, worn: Dictionary[StringName, Node3D], status: int, camera: Camera3D) -> void:
	var node: Node3D = worn.get(player.player_id)
	var feet: Vector3 = player.feet()
	var own := camera != null and camera.global_position.distance_to(player.eye_position()) < OWN_EYE

	if node == null:
		node = _dress(status)
		add_child(node)
		worn[player.player_id] = node

	node.set_meta(&"frame", _frame)
	node.global_position = feet + Vector3(0.0, 1.0, 0.0) if status == PLAGUED else feet
	node.visible = not own


func _dress(status: int) -> Node3D:
	match status:
		BURNING:
			var fire := GSFxFire.engulf()
			fire._material.set_shader_parameter(&"fade", 1.0)  # gs-fx tweens it on put_out and never sets it
			var _burn := ZzBoxSfx.loop(fire, "fire_loop", 20.0, -6.0)
			return fire
		ZAPPED:
			var arcs := GSFxArcs.shock()
			var _zap := ZzBoxSfx.loop(arcs, "zap", 30.0)
			return arcs

	return GSFxSparks.emitter(30, PLAGUE_GREEN)
