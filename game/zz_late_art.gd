extends RefCounted

## The modern pack's guns are 280 MB and a run starts with two of them, so a joining web client fetches those and the rest here, once
## the game has started. What asks for a missing model meanwhile tries again when it has come: zee's views do it themselves, loot here.

const ZzPaths := preload("zz_paths.gd")
const CHANNEL := "zz.late_art"
const ZEE_DIR := "zee_weapons"
const DIR := "zz_modern_weapons"
## The weapons a client has to have to play its first minute: the starting pair and the frag. The same as web_early_groups.json.
const EARLY: Array[String] = ["zz_pistol", "zz_knife", "zz_frag"]
## By path, so the game still loads on a zee-gs-weapons older than API 20: its views would not draw a gun that came late.
const ZEE_GROUPS := "res://addons/zee_weapons/zee_weapon_groups.gd"
const CHECK_SECONDS := 0.5
## Metres a laid weapon's lowest point sits above the floor it lies on.
const LAID_GAP := 0.004


## The download groups the module tells joining web clients about: zee's sights and suppressor (its guns are never handed out,
## [method ZzWeapons.use_packs]) and the early weapons. None with a zee that has no groups: then every pack comes whole.
static func join_groups() -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}  # perf-lint: allow alloc once, as a server starts
	if ResourceLoader.exists(ZEE_GROUPS):
		out[ZEE_DIR] = [(load(ZEE_GROUPS) as Script).get_script_constant_map()["ATTACHMENTS"]]  # perf-lint: allow all once, as a server starts
		out[DIR] = EARLY
	return out


## Whether an overlay built from [param plan] left out some of the modern pack's guns.
static func needed(plan: Dictionary) -> bool:  # perf-lint: allow untyped_array the overlay's saved JSON plan
	var held: Variant = plan.get("groups")
	var addons: Variant = plan.get("addons")
	return addons is Dictionary and (addons as Dictionary).has(DIR) \
			and held is Array and not (held as Array).is_empty() and not (held as Array).has(GSCloudFile.ALL_GROUPS)


## Where zee's models are read from, and the guns still to come.
static func begin(gate: GSLoadGate) -> void:
	ZeeModelCache.set_asset_root(ZzPaths.art_root())
	top_up(gate)


## Fetches and mounts the rest once [param gate] is open. Nothing to do on a whole overlay, or when the shell is already at it.
static func top_up(gate: GSLoadGate) -> void:
	var plan := GSCloudAddonSet.read_plan()
	if not needed(plan) or not GSCloudAddonSet.mounted_this_boot(plan) or GSCloudAddonSet.late_pending():
		return
	var cloud := GSRegistry.get_service(GSCloudClient.SERVICE) as GSCloudClient
	if cloud == null:
		return
	# Said before the first gun is drawn: a view that finds its model missing then tries again when this clears.
	GSCloudAddonSet.mark_late_pending(true)
	if gate != null and not gate.is_open():
		await gate.opened
	var addons := GSCloudAddonSet.new(cloud)
	addons.groups = PackedStringArray(plan["groups"] as Array)
	var got: GSResult = await addons.late_pack({DIR: (plan["addons"] as Dictionary)[DIR]})  # perf-lint: allow alloc once a join
	GSCloudAddonSet.mark_late_pending(false)
	if got.ok:
		GSLog.info(CHANNEL, "the rest of the guns are here", {"bytes": int((got.value as Dictionary).get("bytes", 0))})  # perf-lint: allow all once a join, a log line
	else:
		GSLog.warn(CHANNEL, "the other guns stay undrawn", {"why": str(got.error)})  # perf-lint: allow all once a join, a log line


## Lays weapon [param item] flat on [param node], or [param stand_in] where its model is not there; the model takes the stand-in's
## place if it is still being fetched.
static func lay_down(node: Node3D, item: StringName, stand_in: Node3D) -> void:
	if _lay_model(node, item):
		stand_in.free()
		return
	node.add_child(stand_in)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or not GSCloudAddonSet.late_pending():
		return
	var id := stand_in.get_instance_id()
	while GSCloudAddonSet.late_pending():
		await tree.create_timer(CHECK_SECONDS).timeout
	var still := instance_from_id(id) as Node3D
	if still != null and not still.is_queued_for_deletion() and _lay_model(still.get_parent() as Node3D, item):
		still.queue_free()


static func _lay_model(node: Node3D, item: StringName) -> bool:
	var art := ZeeWeaponArtTable.table().get(item) as ZeeWeaponArt
	var model: Node3D = ZeeModelCache.instantiate(art.model_path) if art != null and art.model_path != "" else null
	if model == null:
		return false
	node.add_child(model)
	model.basis = Basis(Vector3.FORWARD, PI * 0.5) * art.orientation()
	model.scale = Vector3.ONE * art.world_scale
	# A model's origin is its grip, so how far it reaches below that is its own: a fixed height left pistols and blades hovering.
	model.position.y = LAID_GAP - (Transform3D(model.basis, Vector3.ZERO) * ZeeModelCache.bounds(art.model_path)).position.y
	return true
