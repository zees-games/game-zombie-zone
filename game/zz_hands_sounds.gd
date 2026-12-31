extends GSSimZzHandsSoundsNode

## Everybody's hands as this keyboard hears them. Another player's draw and reload are read off their state; their dry
## click and blow come off their rig where this machine runs it, and from the server ([method reported]) where not.

const ZzAudio := preload("zz_audio.gd")
const ZzGame := preload("zz_game.gd")
const ZzNative := preload("zz_native.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzWeaponSounds := preload("zz_weapon_sounds.gd")

## A sound of somebody's hands was asked for: what is `use`, `draw`, `reload_out`, `reload_in`, `dry` or `hit`.
signal heard(who: StringName, what: StringName)

var audio: ZzAudio
var game: ZzGame
## `func(id: StringName) -> bool`: whether that player is the one being looked through, whose own rig is heard.
var mine: Callable = Callable()

var _fx: ZeeShotFx
## Who drew or reloaded since the last look (gs-sim).
var _changes: Object = ZzNative.create(&"GSSimZzHandsWatch")


func _init(p_audio: ZzAudio = null, p_game: ZzGame = null, p_mine: Callable = Callable()) -> void:
	name = "Hands"
	audio = p_audio
	game = p_game
	mine = p_mine


func _ready() -> void:
	ZzWeaponSounds.register()
	_fx = ZeeShotFx.new()
	if AudioServer.get_bus_index(&"SFX") >= 0:
		_fx.bus = &"SFX"
	add_child(_fx)
	if game != null:
		game.hit_landed.connect(_on_hit_landed)


## Somebody else's blow, where this machine runs the hits; your own is the client's (`_on_hit`).
func _on_hit_landed(id: StringName, _victim: int, _amount: float, point: Vector3, _killed: bool, _headshot: bool) -> void:
	if mine.is_valid() and not bool(mine.call(id)):
		hit(game.players.get(id) as ZzPlayer, point)


## The weapon in [param who]'s hands: a mirrored player has no rig, only the slot it holds of what it was dealt.
static func held_of(who: ZzPlayer) -> StringName:
	return GSSimZzHandsWatch.held_of(who)


## Wires the drawn rig: its own report is muted, because [ZzAudio]'s (layered, by the gun's class) would sound under
## it, and its uses are heard at the camera.
func arm(rig: ZeeWeaponRig, camera: Camera3D, own: ZzPlayer) -> void:
	if _changes != null:
		_changes.arm(self, rig, camera, own)


## Another player's rig that this machine runs.
func listen(armed: ZzPlayer) -> void:
	if armed != null and _changes != null:
		_changes.listen(self, armed)


func dry(who: ZzPlayer) -> void:
	if who != null:
		GSSimZzHandsWatch.click(self, who)


## What the server says somebody else's hands did.
func reported(who: ZzPlayer, was_hit: bool, point: Vector3) -> void:
	if was_hit:
		hit(who, point)
	else:
		dry(who)


## A use somebody else made, known by its kind.
func used_by(who: ZzPlayer, kind: int) -> void:
	if who != null:
		GSSimZzHandsWatch.fired(self, who, kind)


## A blow of [param who]'s landing at [param point]; a gun's hit is not one.
func hit(who: ZzPlayer, point: Vector3) -> void:
	if audio == null or who == null or not ZzWeaponSounds.is_melee(held_of(who)):
		return
	var _thud := audio.at(ZzAudio.MELEE_HIT, point)
	heard.emit(who.player_id, &"hit")


## Draws and reloads of everybody else, from what changed since the last look. The first sight of somebody is silent.
func watch() -> void:
	if _changes != null:
		_changes.watch(self)


