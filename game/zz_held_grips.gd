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
	_kind = &""
	_made = null
	_weapon = weapon
	var arms := _global_script(SHARED_ARMS)
	var table := _global_script(ART_TABLE)
	if weapon == null or arms == null or table == null:
		return
	var consts := arms.get_script_constant_map()
	var kinds: Dictionary = consts.get("KINDS", {})  # perf-lint: allow all once a weapon switch
	if not kinds.has(id):
		return
	_kind = kinds[id]
	var row: Dictionary = table.call(&"row", id)  # perf-lint: allow all once a weapon switch, the optional pack table
	_to_upright = (table.call(&"model_transform", id) as Transform3D).affine_inverse()  # perf-lint: allow all once a weapon switch, the optional pack table
	_grip_point = Vector3.ZERO
	_support_point = Vector3.INF
	if _kind == GSViewHandPoses.BOW:
		# The left fist holds the stave; the right is the draw hand, kept out of frame.
		_support_point = Vector3.ZERO
	elif _kind == GSViewHandPoses.SHIELD:
		_support_point = Vector3.ZERO
	elif not id in (consts.get("ONE_HAND", []) as Array):  # perf-lint: allow all once a weapon switch
		_support_point = row.get("offhand", Vector3.INF)  # perf-lint: allow all once a weapon switch
		if _kind == GSViewHandPoses.HAFT and _support_point.is_finite():
			_support_point = _support_point.limit_length(HAFT_SPREAD)


## The grip for this frame in [param anchor]'s space, or null when the weapon held is not a medieval one.
# hot-script: one local weapon: a few engine Transform3D products written into gs-player-char's GDScript GSViewGrip, no loop
func grip(anchor: Node3D) -> GSViewGrip:
	if _kind == &"" or not is_instance_valid(_weapon):
		return null
	# The anchor's local space is the view model's animated node's: weapon, holder, aim.
	var holder := _weapon.get_parent() as Node3D
	var into := (holder.get_parent() as Node3D).transform * holder.transform * _weapon.transform * _to_upright
	var two := _support_point.is_finite()
	if _made == null or _made.anchor != anchor:
		_made = GSViewGrip.two_hand(anchor, Vector3.ZERO, Vector3.ZERO) if two else GSViewGrip.one_hand(anchor, Vector3.ZERO)
		_made.kind = _kind
	var drop := CROSSBOW_DROP if _kind == GSViewHandPoses.CROSSBOW else Vector3.ZERO
	_made.grip = FREE_HAND if _kind == GSViewHandPoses.SHIELD else into * _grip_point + drop
	if two:
		_made.support = into * _support_point + drop
	if _kind == GSViewHandPoses.BOW:
		_made.grip = _made.support + DRAW_HAND_BELOW
	_made.forward = (into.basis * Vector3.UP).normalized()
	_made.up = (into.basis * Vector3.BACK).normalized()
	return _made


# hot-script: called only by hold, on a weapon switch; reads ProjectSettings and loads a script
static func _global_script(name: StringName) -> Script:
	for entry: Dictionary in ProjectSettings.get_global_class_list():  # perf-lint: allow all once a weapon switch
		if StringName(entry.get("class", "")) == name:  # perf-lint: allow all once a weapon switch
			return load(str(entry["path"])) as Script  # perf-lint: allow all once a weapon switch
	return null
