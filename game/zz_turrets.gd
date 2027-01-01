extends RefCounted

## Sentry turrets a box deploys: the server's, announced once and fired from there.
##
## [b]The state is gs-combat's [GSSentry], its tick is gs-sim's [code]GSSimZzTurrets[/code]; this file is the rules.[/b] Where a turret may
## stand ([method deploy] asks [method GSSentry.find_spot]), how many a survivor may have out,
## what it shoots (the horde, never a survivor: it has no friendly fire to be wrong about), and
## how a shot becomes damage (the same gs-combat path as a survivor's, credited to its owner, so
## the score, the drop and the body falling are not a second implementation).
##
## A client is told three things and draws from them: [signal placed] (where, which way, for how
## long), [signal fired] (at what point, for the muzzle flash and the barrel's yaw) and
## [signal ended]. Nothing is sent per tick.

const CHANNEL := "zz.turrets"

const _CONFIG := preload("zz_config.gd")
const _SENTRY := preload("res://addons/gs_combat/core/gs_sentry.gd")


## What a turret does when the box's action leaves a number out: [ZzConfig]'s `turret_*` fields (`zz_turret_*` cvars).
func defaults() -> Dictionary:
	var c = _cfg()
	return {"seconds": c.turret_seconds, "ammo": c.turret_ammo, "damage": c.turret_damage,
		"reach": c.turret_reach, "interval": c.turret_interval}


## The config in force (the game's, else the defaults).
func _cfg():
	var c = game.config if game != null else null
	return c if c != null else _CONFIG.new()


signal placed(id: int, at: Vector3, yaw: float, seconds: float)
signal fired(id: int, target: Vector3)
signal ended(id: int)

## The game (`zz_game.gd`), untyped: it preloads this file.
var game = null

## id -> {sentry: GSSentry, owner: int (entity), owner_key: StringName, damage: float}
var turrets: Dictionary = {}

var _next_id: int = 1
var _native: Object = preload("zz_native.gd").create(&"GSSimZzTurrets")


func _init(p_game: Object) -> void:
	game = p_game


## Puts a turret where [param player] is looking, or at their feet when that spot is no good.
## Returns the id, or 0 with [param why] saying what was wrong (a [GSResult] failure's detail).
func deploy(player, params: Dictionary) -> GSResult:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var result: Dictionary = GSSimZzTurrets.place(self, player, params)
	if result.has("id"):
		return GSResult.success(result["id"])
	return GSResult.fail(GSError.CODE_INVALID, result["message"])


## Every turret's turn, aim and shot (gs-sim): calls [method remove] and [method shoot].
# native-twin: GSSimZzTurrets.tick
func tick(delta: float) -> void:
	if not turrets.is_empty():
		_native.tick(self, delta)  # perf-lint: allow dynamic_call a native class reached by name


## A turret fired at entity [param victim], at [param point].
# hot-script: rules runs when a turret fires, not every tick
func shoot(id: int, victim: int, point: Vector3) -> void:
	_hit(turrets[id], victim, point)
	fired.emit(id, point)


func remove(id: int) -> void:
	if turrets.erase(id):
		ended.emit(id)


func clear() -> void:
	for id: int in turrets.keys():
		ended.emit(id)

	turrets.clear()


func count_for(owner: int) -> int:
	var n := 0

	for id: int in turrets:
		if int(turrets[id]["owner"]) == owner:
			n += 1

	return n


func _hit(t: Dictionary, victim: int, point: Vector3) -> void:
	var hit := GSDamage.make(int(t["owner"]), victim, float(t["damage"]), game.combat.damage_type(&"strike"))
	hit.point = point
	hit.direction = (point - (t["sentry"] as GSSentry).muzzle()).normalized()
	hit.tick = int(float(game.now()) * float(game.tick_rate))
	hit.weapon_id = &"turret"
	var _applied: Variant = game.combat.apply_damage(hit)


func describe() -> Dictionary:
	var rows: Array = []

	for id: int in turrets:
		rows.append({"id": id, "owner": String(turrets[id]["owner_key"]), "sentry": (turrets[id]["sentry"] as GSSentry).describe()})

	return {"turrets": rows}
