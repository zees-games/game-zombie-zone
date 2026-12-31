extends RefCounted

## A survivor picking up a loose prop (a ball, pin, barrel, crate, tyre), carrying it in front of them and putting it down. Server side only:
## the held toy is a kinematic body moved each tick, so its transform replicates through the ordinary TOYS state with nothing new on the wire.

const KINDS: Array[StringName] = [&"ball", &"pin", &"barrel", &"crate", &"tyre"]
const REACH := 2.2
const HOLD_DISTANCE := 1.3
## Metres kept between a held prop and a wall, so it is never pushed into one.
const WALL_GAP := 0.15

## Most impulse (kg m/s) a throw gives a prop and the speed it may leave at (m/s): a crate goes slower than a ball.
const THROW_IMPULSE := 90.0
const THROW_SPEED_MAX := 14.0

## Heaviest prop (kg) a survivor lifts; the zz_prop_carry_mass cvar.
var max_mass: float = 30.0
## player id (StringName) -> toy index (int)
var held: Dictionary = {}
var _box_id: int = 0
var _native: RefCounted = preload("zz_native.gd").create(&"GSSimZzPropCarry")


## Whether [param player_id] has a prop in hand.
func carrying(player_id: StringName) -> bool:
	return held.has(player_id)


## Picks up the loose toy [param player_id] looks at, if it is liftable and not already held. The toy's index, or -1.
func pick_up(box: GSPropBodyBox, player_id: StringName, eye: Vector3, direction: Vector3, mask: int) -> int:
	return GSSimZzPropCarry.pick(self, box, player_id, eye, direction, mask)


## Puts the prop down where it is held, at rest. The toy's index, or -1 when nothing was held.
func put_down(box: GSPropBodyBox, player_id: StringName) -> int:
	return GSSimZzPropCarry.put(self, box, player_id)


## Throws the held prop along [param direction]: put down, then given [param scale] times [constant THROW_IMPULSE] (capped, so a light ball leaves at
## THROW_SPEED_MAX and a heavy barrel slower). The toy's index, or -1 when nothing was held.
func throw_held(box: GSPropBodyBox, player_id: StringName, direction: Vector3, scale: float = 1.0) -> int:
	return GSSimZzPropCarry.throw_prop(self, box, player_id, direction, scale)


## Moves every held prop to its carrier's hold point (`GSSimZzPropCarry`); a carrier who is gone, dead or down drops it.
func advance(box: GSPropBodyBox, game: Node, mask: int) -> void:
	if held.is_empty():
		return
	if box == null or not is_instance_valid(box) or box.get_instance_id() != _box_id:
		held.clear()
		return
	for player_id: StringName in _native.advance(held, box, game, mask):
		var _dropped := put_down(box, player_id)
