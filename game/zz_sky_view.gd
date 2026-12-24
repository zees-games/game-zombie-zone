extends Node3D

## Draws what [ZzSkyField] sends: planes, missiles, bombs and meteors on their paths.

const ZzSkyField := preload("zz_sky_field.gd")
const ZzBoxSfx := preload("zz_box_sfx.gd")
const ZzBoxModels := preload("zz_box_models.gd")
const ZzPaths := preload("zz_paths.gd")

const PLANES: Array[String] = ["plane_f15", "plane_f4", "plane_a6"]
const ROCKS: Array[String] = [
	"res://assets/props/nature/rock_largeA.glb", "res://assets/props/nature/rock_smallA.glb",
	"res://assets/props/nature/rock_tallA.glb", "res://assets/props/nature/stone_largeA.glb",
	"res://assets/props/nature/stone_smallA.glb",
]
## Drawn at once, oldest dropped first.
const MAX_LIVE := 160
## Where the thud is in meteor.ogg: it starts this long before the rock lands.
const METEOR_LEAD := 1.65
## A plane's engine fades over the end of its run rather than stopping dead.
const FADE_SEC := 1.2
const SPARK := Color(1.0, 0.55, 0.15)

var _live: Array[Dictionary] = []
var _rocks: Array[Dictionary] = []
var _stone: StandardMaterial3D = null
var _meteor_sound: AudioStream = null
var _jet_sound: AudioStreamOggVorbis = null
var _launch_sound: AudioStream = null
var _missile_sound: AudioStreamOggVorbis = null
var _whistle_sound: AudioStream = null
var _missile_impact: AudioStream = null
var _bomb_impact: AudioStream = null


## Puts a view under [param world] that draws whatever [param source] (a [code]shot[/code] signal) sends.
static func see(world: Node, source: Signal) -> void:
	var view: Node3D = new()
	view.name = "Sky"
	world.add_child(view)
	var draw := Callable(view, &"shot")  # perf-lint: allow all drawn only while a sky box is live
	if not source.is_connected(draw):
		source.connect(draw)


func _ready() -> void:
	_meteor_sound = load(ZzBoxSfx.path("meteor")) as AudioStream
	_launch_sound = load(ZzBoxSfx.path("missile_launch")) as AudioStream
	_whistle_sound = load(ZzBoxSfx.path("bomb_whistle")) as AudioStream
	_missile_impact = load(ZzBoxSfx.path("missile_impact")) as AudioStream
	_bomb_impact = load(ZzBoxSfx.path("bomb_impact")) as AudioStream
	_jet_sound = _looped("jet_loop")
	_missile_sound = _looped("missile_loop")


static func _looped(sound: String) -> AudioStreamOggVorbis:
	var stream := (load(ZzBoxSfx.path(sound)) as AudioStream).duplicate() as AudioStreamOggVorbis  # perf-lint: allow all once per view
	stream.loop = true
	return stream


func shot(kind: int, from: Vector3, to: Vector3, seconds: float, size: float) -> void:
	var node := Node3D.new()
	add_child(node)
	node.position = from

	var engine: AudioStreamPlayer3D = null

	match kind:
		ZzSkyField.PLANE:
			_build_plane(node)
			engine = _sound(node, _jet_sound, 420.0, 34.0)
			engine.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		ZzSkyField.METEOR:
			_build_rock(node, size)
		ZzSkyField.MISSILE:
			_build_ordnance(node, size, true)
			# The launch stays where it was fired; the burn travels with the missile.
			_once(from, _launch_sound, 260.0, 20.0)
			var burn := _sound(node, _missile_sound, 220.0, 14.0)
			burn.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		_:
			_build_ordnance(node, size, false)
			# The whistle ends as the bomb lands, so a short fall starts part way through it.
			var whistle := _sound(node, _whistle_sound, 200.0, 16.0)
			whistle.play(maxf(_whistle_sound.get_length() - seconds, 0.0))

	if _live.size() >= MAX_LIVE:
		_live[0]["node"].queue_free()
		_live.remove_at(0)

	_live.append({"node": node, "kind": kind, "from": from, "to": to, "age": 0.0, "seconds": maxf(seconds, 0.01),  # perf-lint: allow all drawn only while a sky box is live
		"size": size, "engine": engine, "spin": Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0))})


func _process(delta: float) -> void:
	for i in range(_live.size() - 1, -1, -1):
		var item: Dictionary = _live[i]  # perf-lint: allow all drawn only while a sky box is live
		var node: Node3D = item["node"]
		var from: Vector3 = item["from"]
		var to: Vector3 = item["to"]
		var kind: int = item["kind"]
		item["age"] = float(item["age"]) + delta
		var t := float(item["age"]) / float(item["seconds"])

		if kind == ZzSkyField.PLANE:
			var left := float(item["seconds"]) - float(item["age"])
			(item["engine"] as AudioStreamPlayer3D).volume_db = linear_to_db(clampf(left / FADE_SEC, 0.01, 1.0))
		elif kind == ZzSkyField.METEOR and not item.has("heard") and float(item["seconds"]) - float(item["age"]) <= METEOR_LEAD:
			item["heard"] = true
			_meteor_roar(to, float(item["size"]), METEOR_LEAD - (float(item["seconds"]) - float(item["age"])))

		if t >= 1.0:
			if kind == ZzSkyField.METEOR:
				_land(to, float(item["size"]))
			elif kind == ZzSkyField.MISSILE:
				_once(to, _missile_impact, 380.0, 30.0)
			elif kind == ZzSkyField.BOMB:
				_once(to, _bomb_impact, 450.0, 40.0)

			node.queue_free()
			_live.remove_at(i)
			continue

		var at := from.lerp(to, t)

		# A bomb leaves level with its plane and falls away.
		if kind == ZzSkyField.BOMB:
			at.y = lerpf(from.y, to.y, t * t)

		var ahead := at - node.position
		node.position = at

		if kind == ZzSkyField.METEOR:
			node.rotation += (item["spin"] as Vector3) * delta
		elif ahead.length_squared() > 0.0001 and absf(ahead.normalized().y) < 0.99:
			node.look_at(node.global_position + ahead, Vector3.UP)


func _land(at: Vector3, size: float) -> void:
	GSFxSparks.burst(self, to_local(at) + Vector3.UP * 0.2, SPARK, clampi(roundi(size * 30.0), 8, 60))


## The meteor's roar and thud, started early enough that the thud is the landing.
func _meteor_roar(at: Vector3, size: float, skip: float) -> void:
	var player := _once(at, _meteor_sound, 60.0 + size * 40.0, 6.0 + size * 8.0)
	player.pitch_scale = clampf(1.4 - size * 0.4, 0.6, 1.3)
	player.play(maxf(skip, 0.0))


## A sound at [param parent], playing; it goes when its parent does.
func _sound(parent: Node3D, stream: AudioStream, reach: float, unit: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()  # perf-lint: allow all once per sky shot
	player.stream = stream
	player.bus = &"SFX"
	player.max_distance = reach
	player.unit_size = unit
	player.autoplay = true
	parent.add_child(player)
	return player


## A one-shot left at [param at], freed when it ends.
func _once(at: Vector3, stream: AudioStream, reach: float, unit: float) -> AudioStreamPlayer3D:
	var player := _sound(self, stream, reach, unit)
	player.position = to_local(at)
	if not player.finished.is_connected(player.queue_free):
		player.finished.connect(player.queue_free)
	return player


func _build_rock(node: Node3D, size: float) -> void:
	if _rocks.is_empty():
		_load_rocks()

	if not _rocks.is_empty():
		var body := MeshInstance3D.new()
		var rock: Dictionary = _rocks[randi() % _rocks.size()]  # perf-lint: allow all once per rock thrown
		var mesh := rock["mesh"] as Mesh
		var fit: Vector3 = rock["fit"]
		var squash := Vector3(randf_range(0.8, 1.2), randf_range(0.7, 1.1), randf_range(0.8, 1.2))
		var box := mesh.get_aabb()
		body.mesh = mesh
		body.material_override = _stone
		body.scale = squash * size * fit
		# The kit's rocks stand on their origin; a meteor spins about its middle.
		body.position = -box.get_center() * body.scale
		node.add_child(body)

	node.add_child(GSFxFire.trail(size * 0.6))


## The kit's rocks (assets/props/nature), each scaled to 1 m on every axis (its slabs and spires
## read as red sticks against the sky), all in one hot dark stone.
func _load_rocks() -> void:
	_stone = StandardMaterial3D.new()
	_stone.albedo_color = Color(0.16, 0.11, 0.09)
	_stone.emission_enabled = true
	_stone.emission = Color(0.9, 0.25, 0.05)
	_stone.emission_energy_multiplier = 0.35
	_stone.roughness = 1.0

	for path: String in ROCKS:
		var scene := load(ZzPaths.rebase(path)) as PackedScene  # perf-lint: allow all once, on the first meteor

		if scene == null:
			continue

		var root := scene.instantiate()

		for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):  # perf-lint: allow all once, on the first meteor
			var span := part.mesh.get_aabb().size
			_rocks.append({"mesh": part.mesh, "fit": Vector3.ONE / span.max(Vector3.ONE * 0.01)})  # perf-lint: allow all once, on the first meteor
			break

		root.free()


func _build_plane(node: Node3D) -> void:
	var plane := ZzBoxModels.instantiate(PLANES[randi() % PLANES.size()])

	if plane == null:
		return

	for part: MeshInstance3D in plane.find_children("*", "MeshInstance3D", true, false):  # perf-lint: allow all once per plane flown
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	node.add_child(plane)


func _build_ordnance(node: Node3D, size: float, missile: bool) -> void:
	var body := ZzBoxModels.instantiate("missile" if missile else "bomb_aerial")

	if body != null:
		body.scale = Vector3.ONE * size
		node.add_child(body)

	if missile:
		var flame := GSFxFire.trail(0.18)
		# Behind the nozzle: the model is 2.4 m long before its size.
		flame.position.z = 1.25 * size
		node.add_child(flame)
