extends RefCounted

## Where the held view arms take a medieval weapon, read from the pack's own rows: Zee draws each with its knife's `melee`
## pose. Looked up by global name, since the pack is optional.

const SHARED_ARMS := &"ZzMedievalSharedArms"
const ART_TABLE := &"ZzMedievalArtTable"
## Where the free hand rests beside a shield (the pack's `shield` kind wants it at the grip point), low and out of view.
const FREE_HAND := Vector3(0.28, -0.55, -0.3)
## Metres, the furthest up a haft the second hand goes: at the spear's own 0.55 that arm lay over its head.
const HAFT_SPREAD := 0.22
## Metres, in the anchor's frame, a bow's draw hand sits below the stave's grip. Straight below: a left arm short of the stave
## slides toward this hand, so anywhere else drags the fist off the bow.
const DRAW_HAND_BELOW := Vector3(0.0, -0.5, 0.0)
## Metres, in the anchor's frame, a crossbow's hands sit below the stock's line: seen from behind, hands on it hid the whole stock.
const CROSSBOW_DROP := Vector3(0.0, -0.07, 0.0)

var _kind: StringName = &""
var _weapon: Node3D = null
var _grip_point := Vector3.ZERO
var _support_point := Vector3.INF
var _to_upright := Transform3D.IDENTITY
var _made: GSViewGrip = null


## Takes the weapon now in hand; anything but a medieval one leaves [method grip] answering null.
# hot-script: runs on model_ready (a weapon put in hand), never per frame; reads the pack's GDScript tables
func hold(id: StringName, weapon: Node3D) -> void:
	GSSimZzFrame.hold_grip(self, id, weapon)


## The grip for this frame in [param anchor]'s space, or null when the weapon held is not a medieval one.
# hot-script: one local weapon: a few engine Transform3D products written into gs-player-char's GDScript GSViewGrip, no loop
func grip(anchor: Node3D) -> GSViewGrip:
	return GSSimZzFrame.medieval_grip(self, anchor)


# hot-script: called only by hold, on a weapon switch; reads ProjectSettings and loads a script
