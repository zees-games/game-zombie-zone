extends RefCounted

## The supply crate as a drawn thing: a base, a hinged lid and a glow inside. The first-person
## hands ([ZzBoxHands]) and the third-person figure hold the same one, and both pose it from the
## deploy fraction the server replicates, so a team-mate sees the lift, set-down and opening the
## carrier sees.

const ZzBoxModels := preload("zz_box_models.gd")

const SIZE := Vector3(0.40, 0.22, 0.28)
## The model's own width, to scale it down to [constant SIZE].
const CHEST_WIDTH := 0.592
const OPEN_DEGREES := 112.0

## Fraction of the deploy spent setting the crate down before the lid starts to open.
const SET_DOWN_END := 0.4
const OPEN_START := 0.55

static var _accents: Dictionary[Color, StandardMaterial3D] = {}


## The gold chest at full size (0.59 x 0.45 x 0.54, the body a lying box has), standing on its
## origin and facing -Z, with [param colour] in its gem. Returns `{"root", "lid", "glow"}`.
static func build_chest(colour: Color, layer_mask: int = 1) -> Dictionary[String, Node3D]:
	var root := ZzBoxModels.instantiate("gold_box")
	if root == null:
		root = Node3D.new()

	for found: Node in root.find_children("*", "MeshInstance3D", true, false):
		var part := found as MeshInstance3D
		part.layers = layer_mask
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface: int in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(surface)
			if material != null and material.resource_name == "accent":
				part.set_surface_override_material(surface, _build_accent(colour))

	var lid := _build_part(root, "Lid")
	var glow := _build_part(root, "Glow")
	glow.visible = false
	return {"root": root, "lid": lid, "glow": glow}


## The same chest at the size one is carried, centred where the hands hold it, under a new root.
static func build(colour: Color, layer_mask: int = 1) -> Dictionary:
	var crate := build_chest(colour, layer_mask)
	var model: Node3D = crate["root"]
	model.scale = Vector3.ONE * (SIZE.x / CHEST_WIDTH)
	model.position.y = -SIZE.y * 0.5
	var root := Node3D.new()
	root.name = "Crate"
	root.add_child(model)
	crate["root"] = root
	return crate


## Opens the lid by [param open] (0..1) and lights the inside once it is ajar.
static func set_open(crate: Dictionary, open: float) -> void:
	var lid: Node3D = crate["lid"]
	lid.rotation.x = deg_to_rad(OPEN_DEGREES) * open
	(crate["glow"] as Node3D).visible = open > 0.05


## How far down the set-down is at [param fraction] of the deploy, 0..1.
static func lowered(fraction: float) -> float:
	return smoothstep(0.0, SET_DOWN_END, fraction)


## How far open the lid is at [param fraction] of the deploy, 0..1.
static func opened(fraction: float) -> float:
	return smoothstep(OPEN_START, 1.0, fraction)


## A lying box on [param node]: the chest turned about the body's centre (what a tipped box turns
## about), with a light in [param colour].
static func build_loot(node: Node3D, colour: Color) -> void:
	var pivot := Node3D.new()
	pivot.name = "Crate"
	pivot.position.y = 0.225
	var chest: Node3D = build_chest(colour)["root"]
	chest.position.y = -0.225
	pivot.add_child(chest)
	node.add_child(pivot)
	var glow := OmniLight3D.new()
	glow.light_color = colour
	glow.omni_range = 3.0
	glow.light_energy = 0.8
	glow.position.y = 0.6
	node.add_child(glow)
	node.set_meta(&"turn", pivot)


static func _build_part(root: Node3D, part: String) -> Node3D:
	var found := root.find_child(part, true, false) as Node3D
	if found == null:
		found = Node3D.new()
		root.add_child(found)
	return found


static func _build_accent(colour: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = _accents.get(colour)
	if material == null:
		material = StandardMaterial3D.new()
		material.albedo_color = colour
		material.roughness = 0.25
		material.emission_enabled = true
		material.emission = colour * 0.6
		_accents[colour] = material
	return material
