extends Node

## Everybody's hands as this keyboard hears them. Another player's draw and reload are read off their state; their dry
## click and blow come off their rig where this machine runs it, and from the server ([method reported]) where not.

const ZzAudio := preload("zz_audio.gd")
const ZzGame := preload("zz_game.gd")
const ZzNative := preload("zz_native.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzWeaponSounds := preload("zz_weapon_sounds.gd")
const ZzWeapons := preload("zz_weapons.gd")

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
	var id := who.held_id()
	if id != &"" or not who.mirrored:
		return id
	return ZzPlayer.held_by_slot(who.dealt, who.mirror_slot)


## Wires the drawn rig: its own report is muted, because [ZzAudio]'s (layered, by the gun's class) would sound under
## it, and its uses are heard at the camera.
func arm(rig: ZeeWeaponRig, camera: Camera3D, own: ZzPlayer) -> void:
	var fx := rig.shot_fx()
	if fx != null:
		fx.shot_sound = _muted
	rig.used.connect(_on_own_used.bind(camera, own))  # perf-lint: allow dynamic_call once per rig armed


func _muted(_id: StringName, _kind: StringName, _at: Vector3, _indoors: bool) -> bool:
	return audio != null


func _on_own_used(outcome: GSWeaponOutcome, camera: Camera3D, own: ZzPlayer) -> void:
	if audio != null and is_instance_valid(camera) and is_instance_valid(own):
		var _heard := audio.on_weapon(camera.global_position, ZeeWeaponNet.kind_number(outcome.kind), own.held_id())


## Another player's rig that this machine runs.
func listen(armed: ZzPlayer) -> void:
	if armed == null or armed.weapons == null or armed.weapons.used.is_connected(_on_rig_used.bind(armed)):  # perf-lint: allow dynamic_call once per rig armed
		return
	armed.weapons.used.connect(_on_rig_used.bind(armed))  # perf-lint: allow dynamic_call once per rig armed
	if armed.weapons.arsenal != null:
		armed.weapons.arsenal.dry_used.connect(_on_rig_dry.bind(armed))  # perf-lint: allow dynamic_call once per rig armed


func _on_rig_used(outcome: GSWeaponOutcome, armed: ZzPlayer) -> void:
	if is_instance_valid(armed):
		used_by(armed, ZeeWeaponNet.kind_number(outcome.kind))


func _on_rig_dry(_slot: int, armed: ZzPlayer) -> void:
	if is_instance_valid(armed):
		dry(armed)


func dry(who: ZzPlayer) -> void:
	if _fx == null or who == null:
		return
	_fx.play_dry(who.global_position, held_of(who))
	heard.emit(who.player_id, &"dry")


## What the server says somebody else's hands did.
func reported(who: ZzPlayer, was_hit: bool, point: Vector3) -> void:
	if was_hit:
		hit(who, point)
	else:
		dry(who)


## A use somebody else made, known by its kind.
func used_by(who: ZzPlayer, kind: int) -> void:
	if audio == null or who == null:
		return
	var _voice := audio.on_weapon(who.global_position, kind, held_of(who))
	heard.emit(who.player_id, &"use")


## A blow of [param who]'s landing at [param point]; a gun's hit is not one.
func hit(who: ZzPlayer, point: Vector3) -> void:
	if audio == null or who == null or not ZzWeaponSounds.is_melee(held_of(who)):
		return
	var _thud := audio.at(ZzAudio.MELEE_HIT, point)
	heard.emit(who.player_id, &"hit")


func _process(_delta: float) -> void:
	watch()


## Draws and reloads of everybody else, from what changed since the last look. The first sight of somebody is silent.
func watch() -> void:
	if game == null or _fx == null or _changes == null:
		return
	# Three entries a change: the id, what is now held, and 0 drew, 1 a reload began, 2 it ended.
	var changed: Array = _changes.changed(game.players)  # perf-lint: allow all an answer of gs-sim, once a look
	for i in range(0, changed.size(), 3):
		_on_change(changed[i], changed[i + 1], changed[i + 2])


## [param id] drew [param held] ([param what] 0), or began (1) or ended (2) its reload.
func _on_change(id: StringName, held: StringName, what: int) -> void:
	if mine.is_valid() and bool(mine.call(id)):
		return
	if what == 0:
		_draw(id, game.players[id] as ZzPlayer, held)
	else:
		_reload(id, game.players[id] as ZzPlayer, held, what == 1)


func _draw(id: StringName, who: ZzPlayer, held: StringName) -> void:
	if held == &"":
		return
	var def := ZzWeapons.def_of(held)
	_fx.play_equip(who.global_position, def != null and ZeeWeaponIds.TAG_THROWN in def.tags, held)
	heard.emit(id, &"draw")


## A tube magazine has no magazine to drop: its one sound is a shell, as the reload ends.
func _reload(id: StringName, who: ZzPlayer, held: StringName, started: bool) -> void:
	var def := ZzWeapons.def_of(held)
	if def != null and def.reload_per_round:
		if started:
			return
		_fx.play_reload_shell(who.global_position)
	else:
		_fx.play_reload(ZeeWeaponSound.RELOAD_OUT if started else ZeeWeaponSound.RELOAD_IN, who.global_position, held)
	heard.emit(id, &"reload_out" if started else &"reload_in")
