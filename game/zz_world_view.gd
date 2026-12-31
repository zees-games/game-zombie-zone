extends "zz_world_view_things.gd"

const ZzLateArt := preload("zz_late_art.gd")
const ZzPackViews := preload("zz_pack_views.gd")
const ZzPackRagdoll := preload("../npcs/zz_pack_ragdoll.gd")
const ZzHazards := preload("zz_hazards.gd")
const ZzHazardView := preload("zz_hazard_view.gd")
const ZzBoxTickTock := preload("zz_box_tick_tock.gd")
const ZzBoxModels := preload("zz_box_models.gd")
const ZzBoxCrate := preload("zz_box_crate.gd")
const ZzBoxOpenFx := preload("zz_box_open_fx.gd")

var audio: ZzAudio = null

## The client's effects layer: where the smoke and fire clouds spawn.
var effects: GSFxManager = null

## The config the fade cvars live in, and the Hard Box stacks last heard of; a change of either redraws.
var fade_config: Object = null

var hard_stacks := 0

var _fade_seen: Array = []

## key -> {body, view, kind, voice}
var _zombies: Dictionary = {}

## The same zombies and the fallen in gs-sim, which poses and moves the whole crowd in one call a frame.
var _views: RefCounted = ClassDB.instantiate(&"GSSimZombieViews")

## id -> node
var _loot: Dictionary = {}

var _hazards: Dictionary = {}

## Pieces a tongue is drawn in, along its sag.
const TONGUE_SEGMENTS := 10

## The special holding the person whose eyes these are, drawn in front of them (see [method pin]).
var _lens_holder: Node3D = null

var _lens_victim: Node3D = null

var _lens_view: Node3D = null

var _rng := RandomNumberGenerator.new()

## Where killed zombies fall as skeletal ragdolls: gs-player-char's yard, the same bodies and
## reactions every player in the family falls with (a skinned body falls by its bones). Its
## cap is the machine's (four in a browser tab) and the server's `max_count`; a death past the
## cap, or with `sv_ragdoll 0`, is the view's animated fall instead (`ZzZombieView.die`), so a
## horde dying at once is a few ragdolls and the rest falling by the clip.
var ragdolls: GSPlayerRagdolls = null

## What a ragdoll lands on: the level's world and prop layers (`ZzGame.world_mask`).
var ragdoll_mask: int = 1

## The server's `sv_ragdoll*` rules (`ZzGame.ragdoll_rules`, followed through the link), set
## before this enters the tree. Null: the stock rules with [constant CORPSE_SECONDS].
var ragdoll_rules: GSPlayerRagdollRules = null

## How far each zombie is animated, shadowed and drawn; the client points it at `crowd_detail`.
var lod := ZzZombieLod.new()

func _ready() -> void:
	_rng.seed = Time.get_ticks_usec()
	ragdolls = GSPlayerRagdolls.new()
	ragdolls.name = "Ragdolls"
	if ragdoll_rules != null:
		ragdolls.rules = ragdoll_rules
	else:
		ragdolls.rules.lifetime = CORPSE_SECONDS
	ragdolls.sound_fn = _ragdoll_sound
	add_child(ragdolls)

## A dead body's landing (gs-player-char's stock death sounds), where it landed.
func _ragdoll_sound(id: StringName, at: Vector3, volume: float) -> void:
	if audio != null:
		var _played := audio.at(id, at, clampf(volume, 0.3, 1.0))

## Drops a survivor's [param figure] the way [param death] says: the same yard and rules as the
## zombies, so the cap counts both and the oldest body (a zombie, as a rule) makes room.
func drop_survivor(figure: Node3D, death: GSPlayerDeath, velocity: Vector3) -> GSPlayerRagdoll:
	if ragdolls == null or figure == null or not figure.is_inside_tree():
		return null
	ragdolls.rules.collision_mask = ragdoll_mask
	# The gun in the hand leaves the body first and falls as a short-lived prop (sv_ragdoll_weapon_drop); the hand's copy hides so the ragdoll is not copied with it raised.
	var gun: Variant = figure.get(&"held")
	if gun is Node3D and is_instance_valid(gun) and (gun as Node3D).is_inside_tree() and (gun as Node3D).visible:
		if ragdolls.drop_prop(gun as Node3D, velocity) != null:
			(gun as Node3D).visible = false
	return ragdolls.spawn(figure, death if death != null else GSPlayerDeath.new(), velocity)


# Zombies

## The view class a kind draws with: a pack's own (the mutant, the oil monster), or the common one.
static func view_for(kind: StringName) -> ZzZombieView:
	var theirs := ZzPacks.view_for(kind) as ZzZombieView
	return theirs if theirs != null else ZzZombieView.new()


func add_zombie(key: int, kind: StringName, variant: int, body: Node3D) -> void:
	GSSimZzFrame.zombie_enter(self, key, kind, variant, body)


## What the killcam records: [key, kind, variant, position, yaw, anim, flags] for each zombie
## within [param radius] of [param centre].
# native-twin: GSSimZombieViews.around
func snapshot(centre: Vector3, radius: float) -> Array:
	return _views.call(&"around", centre, radius)  # perf-lint: allow dynamic_call a native class reached by name

## Hides the live zombies and their corpses while a replay draws its own, and shows them again.
func set_replaying(on: bool) -> void:
	for key: int in _zombies:
		var body: Node3D = _zombies[key]["body"]
		if body != null and is_instance_valid(body):
			body.visible = not on
	_views.call(&"show_corpses", not on)  # perf-lint: allow dynamic_call a native class reached by name
	# The dead lie where they fell, in the replay's frame too: a still, sprawled body at the camera.
	if ragdolls != null:
		ragdolls.visible = not on

## The kind of the zombie drawn under [param key], or empty.
func kind_of(key: int) -> StringName:
	var entry: Variant = _zombies.get(key)
	return (entry as Dictionary)["kind"] if entry != null else &""

## A zombie gone: a body to drop for a moment if it was killed.
func remove_zombie(key: int, killed: bool, body: Node3D = null) -> void:
	GSSimZzFrame.zombie_leave(self, key, killed, body)


## Drops [param view] as a ragdoll the way [param death] says, or false when this machine is
## at its cap, the server turned ragdolls off or the view has no limbs (the caller draws the animated fall).
func _ragdoll(view: ZzZombieView, death: GSPlayerDeath) -> bool:
	if ragdolls == null or not ragdolls.rules.enabled or ragdolls.standing_count() >= ragdolls.cap():
		return false
	if not ZzPackRagdoll.dies_as_ragdoll(view):
		return false
	if not view.is_inside_tree() or not view.visible:
		return false
	ragdolls.rules.collision_mask = ragdoll_mask
	return ZzPackRagdoll.drop_ragdoll(ragdolls, view, death)

## The bodies of the living zombies drawn now, for the phone's crosshair test (a dead one is dropped at once).
func live_bodies() -> Array:
	var out: Array = []
	for key: int in _zombies:
		out.append((_zombies[key] as Dictionary)["body"])
	return out


func zombie_count() -> int:
	return _zombies.size()


# Loot

# hot-script: builds one node when an item appears
func add_loot(id: int, kind: StringName, item: StringName, at: Vector3, box_colour: Color = Color(0.8, 0.6, 0.25)) -> void:
	GSSimZzFrame.floor_item(self, id, kind, item, at, box_colour)


func set_loot_price(id: int, price: int) -> void:
	GSSimZzFrame.floor_price(id, price, self)


func move_loot_many(rows: Array) -> void:
	GSSimZzFrame.floor_moved(rows, self)


# hot-script: one-off pickup event
func loot_node(id: int) -> Node3D:
	return _loot.get(id)


func remove_loot(id: int) -> void:
	GSSimZzFrame.remove_floor_item(self, id)


# Hazards

func add_hazard(id: int, kind: StringName, at: Vector3, radius: float, seconds: float, height: float = 0.0) -> void:
	GSSimZzFrame.area_added(id, kind, at, radius, seconds, height, self)


func remove_hazard(id: int) -> void:
	GSSimZzFrame.area_removed(id, self)


# Thrown things

func throw(id: int, kind: StringName, from: Vector3, velocity: Vector3) -> void:
	GSSimZzFrame.hazard_throw(id, kind, from, velocity, self)


func bounce(id: int, at: Vector3, velocity: Vector3) -> void:
	GSSimZzFrame.hazard_bounce(id, at, velocity, self)


func land(id: int, kind: StringName, at: Vector3) -> void:
	GSSimZzFrame.hazard_land(id, kind, at, self)


func blast(at: Vector3, radius: float, kind: StringName) -> void:
	GSSimZzFrame.hazard_blast(at, radius, kind, self)


# Tongues

## [param victim] is held by [param holder]: a choke draws a tongue between them, and a holder
## on the person whose eyes these are ([param at_lens]) is drawn in front of them.
##
## [b]A leaper or a rider on you is drawn where you can see it.[/b] The server puts it on top of
## you, which is right for everybody else and puts its body round your camera: the first play
## test saw "two black polygons" (the inside of its mesh) and never knew what had it. So for the
## victim alone its picture stands just in front of the lens, facing them, clawing.
func pin(victim: Node3D, holder: Node3D, kind: StringName, at_lens: bool = false) -> void:
	GSSimZzFrame.view_pin(self, victim, holder, kind, at_lens)


func unpin(victim: Node3D) -> void:
	GSSimZzFrame.view_unpin(self, victim)


# The frame

## The effects the HUD lists; the Hard Box's stacks are what fade the zombies.
func set_effects(rows: Array) -> void:
	var stacks := 0

	for row: Variant in rows:
		if row is Dictionary and str((row as Dictionary).get("id", "")) in ["hard", "angry"]:
			stacks += int((row as Dictionary).get("stacks", 0))

	hard_stacks = stacks

func _alpha_of(kind: StringName) -> float:
	return ZzNpcs.fade_alpha(fade_config, kind, hard_stacks) if fade_config != null else 1.0

func present(delta: float, listener: Vector3) -> void:
	GSSimZombieViews.present_world(self, delta, listener)

## A shot landed at [param point]: the nearest zombie within reach gets a wound mark there (client only).
# native-twin: GSSimZombieViews.nearest
func wound_near(point: Vector3) -> void:
	GSSimZzHandsWatch.wound_near(self, point)


# Making things


func clear() -> void:
	if ragdolls != null:
		ragdolls.clear()
	for id: int in _loot.keys():
		remove_loot(id)
	for id: int in _hazards.keys():
		remove_hazard(id)
	if _lens_victim != null:
		unpin(_lens_victim)
	_scene.call(&"clear")  # perf-lint: allow dynamic_call a native class reached by name

func describe() -> Dictionary:
	var counts: Vector3i = _scene.call(&"counts")  # perf-lint: allow dynamic_call a native class reached by name
	return {
		"zombies": _zombies.size(), "corpses": int(_views.call(&"corpse_count")), "loot": _loot.size(),
		"hazards": _hazards.size(), "turrets": counts.x, "flying": counts.y, "tongues": counts.z,
	}
