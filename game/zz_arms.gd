extends RefCounted

## One server tick of every survivor's weapon in one native call (GSSimZzArms): whose turn it is, the idle ones in one
## batch, and for the rest their hands, shots and throws. [method ZzGame._throw] still runs in script for each throw.

const ZzWeapons := preload("zz_weapons.gd")

## Idle ticks taken off the full weapon tick since start, and how many of them gs-sim stepped (the parity suite).
var taken: int:
	get: return _walk.taken() if _walk != null else 0
var joined: int:
	get: return _walk.joined() if _walk != null else 0

var _walk: Object = preload("zz_native.gd").create(&"GSSimZzArms")


func _init() -> void:
	if _walk != null and GSWeaponArsenal._lanes_ready():
		_walk.configure(ZzWeapons.turn(), GSWeaponArsenal._lanes_native, GSWeaponPlayerBridge.posture_for,
			GSNpcAiSounds.Sound, GSWeaponCommand.BUTTON_AIM)


## Everybody's weapon in [param game]; [param ui_held] are the players whose hands a map panel has.
# native-twin: GSSimZzArms.step
func step(game: Node, ui_held: Array, tick: int) -> void:  # perf-lint: allow untyped_array handed to gs-sim, which takes any row
	if _walk == null:
		return
	var resolving: int = _walk.step(game, ui_held, tick, GSWeaponBehaviour.idle_gate != 0)
	if resolving > 0:
		GSFrameCost.add_usec(&"zz.weapons.resolve", resolving)


## Steps [param player]'s weapon when [param command] leaves it idle; false means nothing was done.
# native-twin: GSSimZzArms.idle
func idle(player: Object, command: GSWeaponCommand, tick: int) -> bool:
	return _walk != null and _walk.idle(player, command, tick, GSWeaponBehaviour.idle_gate != 0)
