extends RefCounted

## Optional content packs: weapons and monsters that an installed addon adds to the game.
##
const ZzClasses := preload("zz_classes.gd")
const ZzPackBrains := preload("zz_pack_brains.gd")
const ZzPackViews := preload("zz_pack_views.gd")
const ZzZombieViewBase := preload("../npcs/zz_zombie_view_base.gd")
## [b]The game ships without them and nothing here is needed to run.[/b] At start every
## directory under `res://addons` is looked at for one file, `spawn_provider.gd` (the contract
## game-playlot's spawn menu reads too). An addon without it is never loaded. One with it is
## loaded by path and called by name, never named in this game's code, because a script that
## said `ZzModernWeapons...` would not parse in a checkout without the pack.
##
## A provider defines `static func spawn_entries() -> Array[Dictionary]`, rows of
## `{category, id, name, icon, kind: "weapon"|"npc", spawn, cfg_hint}`. This file adds two
## optional functions, because a row is data and a rig needs the real definition:
##
## [codeblock]
## static func weapon_defs(types: Dictionary = {}) -> Array[GSWeaponDef]   # joins every rig's catalogue (zee add_source)
## static func weapon_art() -> Dictionary              # optional: id -> ZeeWeaponArt (zee passes the damage table as `types`)
## [/codeblock]
##
## A `weapon` row whose id no `weapon_defs()` returned is listed and logged, and never handed out.
## An `npc` row's `spawn` is `{npc?, health?, speed?, damage?, reach?, body?, brain?, boss?}`:
## `body` names one of this game's zombie bodies (default `common`; the client draws it, so a
## monster is a re-skinned body, not a scene of its own), `brain` a script path (default: the
## common's chase and bite; a brain written for the pack's own body is seated on ours by [ZzPackBrains],
## which also takes `meta`, merged into the definition's, and knows zz-historical-monsters' layout). Both ends scan, so both end up with the same catalogue.
##
## [b]Tuning is `cfg/addon/zombie_zone/*.yml`[/b], every file read by gs-core's
## `GSAddonConfig` (see its docs/addon-config.md); the defaults are [constant DEFAULTS].

const CHANNEL := "zz.packs"
const PROVIDER_FILE := "spawn_provider.gd"
const ADDON := "zombie_zone"
const SOURCE_PREFIX := "zzpack:"
## The id a pack's `cfg/game/<game>/weapon` tier is read under.
const GAME_ID := "game-zombie-zone"
const MAX_ENTRIES_PER_PROVIDER := 256

## The game's own kinds: a pack monster of the same name would shadow one, so it is refused.
const RESERVED: Array[StringName] = [&"common", &"leaper", &"strangler", &"bloater", &"ram", &"spitter",
	&"rider", &"brute", &"sleeper", &"screamer", &"crawler", &"riot", &"mutant", &"oil_monster"]

const TIERS_ALL: Array[StringName] = [&"sidearm", &"primary", &"heavy", &"melee", &"thrown"]

const DEFAULTS := {
	# Addon directories with a spawn_provider.gd that are not loaded as packs: another game's weapon addon
	# (Fatal Contact's, on a server that hosts both games) is never part of this game. Each skip is logged.
	"skip": ["fc_weapons", "fc_weapons"],
	"weapons": {
		# Off: installed weapons stay out of boxes, loot and bot kits.
		"enabled": true,
		# On brings zee-gs-weapons' own blasters and tools, and every other pack's weapons back into every pool, the shop and the stand-ins' kits.
		"legacy": false,
		# Weapon ids kept out of the pool.
		"exclude": [],
		# id -> draw weight in boxes, loot and caches (default 1, 0 never drawn; still given by name).
		"weights": {},
		# id -> first survival wave that lays the weapon out (boxes, caches, spawners, crates, wall-buys); the trader is priced instead.
		"min_wave": {},
		# id -> a stand-in's rating (damage a second, worked out from the weapon when absent); the better gun is taken and drawn.
		"rating": {},
		# id -> tier (sidearm, primary, heavy, melee, thrown), over what the pack tags.
		"tiers": {},
		# channel (box, loot, cache, spawner, wall, crate, trader) -> ids kept out of that channel only.
		"not_in": {},
	},
	"monsters": {
		"enabled": true,
		# A pack monster's weight as a special, against 1.0 for each built-in kind the
		# director may send. 0 keeps every pack monster out.
		"weight": 1.0,
		# id -> weight, over the default. 0 drops one monster.
		"weights": {},
		# Ids that are bosses (sent in place of the brute) rather than specials.
		"boss": [],
		# id -> first survival wave that may send it (default 1).
		"min_wave": {},
		# Chance that a brute's turn goes to an installed boss, when there is one.
		"boss_chance": 0.4,
	},
}

## One monster the director may send.
class Monster:
	extends RefCounted
	var pack: String = ""
	var id: StringName = &""
	var title: String = ""
	var weight: float = 1.0
	var boss: bool = false
	## The row's `icon` (a texture path in the pack, or ""); see ZzBestiary.texture.
	var icon: String = ""
	var spawn: Dictionary = {}

## Where packs are looked for; a test points it at a fixture.
static var root: String = "res://addons"
## When not empty, only these pack directories are scanned (a test runs one pack alone).
static var only: PackedStringArray = PackedStringArray()
static var config: Dictionary = DEFAULTS.duplicate(true)
static var providers: Dictionary = {}
static var weapon_rows: Array[Dictionary] = []
## Weapon id -> the pack directory that defined it.
static var pack_of: Dictionary = {}
static var monsters: Array[Monster] = []
## The game's own special infected, when a pack carries them (`core` rows, see [method _add_core]): each
## `{pack, id, name, icon, role, data, brain}`. Empty without the pack, and the game then runs on commons alone.
static var cores: Array[Dictionary] = []
## Pack monster id -> `{path, dir}` of its own view script (see [method view_for]).
static var views: Dictionary = {}
static var _sources: Array[StringName] = []
## The attachment art lookups registered with [ZeeAttachmentArt], one per pack that draws its own.
static var _art_sources: Array[StringName] = []
static var _attachments: GSWeaponAttachments = null
static var _notes: PackedStringArray = PackedStringArray()


## Finds the packs under [param root], reads their tuning and registers what they offer.
## Safe to call again: it starts from nothing. Returns how many providers were loaded.
static func scan(from: String = "") -> int:
	clear()
	_load_config()
	var base := from if from != "" else root

	var found := 0

	for dir_name in ZeePackScan.provider_dirs(base, PROVIDER_FILE):
		if not only.is_empty() and not only.has(dir_name):
			continue

		if (config.get("skip", []) as Array).has(dir_name):
			GSLog.info(CHANNEL, "pack skipped: listed in packs skip (not this game's)", {"dir": dir_name})
			continue

		var path := "%s/%s/%s" % [base, dir_name, PROVIDER_FILE]
		var script := ZeePackScan.load_provider(CHANNEL, dir_name, path)

		if script == null:
			continue

		_set_pack_game("%s/%s/" % [base, dir_name])
		var provider: Object = script.new()

		if provider.has_method(&"set_pack_root"):
			# A mounted pack's models are found under its mount, not under res://addons (a linked pack passes "").
			provider.call(&"set_pack_root", _mount_of("%s/%s" % [base, dir_name]))
		providers[dir_name] = provider
		found += 1
		_take(dir_name, provider, "%s/%s" % [base, dir_name])

	_collect_class_roots()

	GSLog.info(CHANNEL, "packs scanned", {
		"providers": found, "weapons": weapon_rows.size(), "monsters": monsters.size(),
	})
	return found


## A provider may define `class_cfg_root() -> String`: a cfg tree whose `game/<game>/class/*.yml` are
## player and stand-in class profiles (the weakest config root; the game's cfg and a server's win).
static func _collect_class_roots() -> void:
	var roots := PackedStringArray()

	for dir_name in providers:
		var provider: Object = providers[dir_name]

		if provider.has_method(&"class_cfg_root"):
			var root := str(provider.call(&"class_cfg_root"))

			if root != "" and DirAccess.dir_exists_absolute(root):
				roots.append(root)

	ZzClasses.set_pack_roots(roots)


static func clear() -> void:
	for provider: Object in providers.values():
		if provider.has_method(&"set_pack_root"):
			provider.call(&"set_pack_root", "")

	ZzClasses.set_pack_roots(PackedStringArray())
	for source in _sources:
		ZeePackSource.unregister(source)

	_sources.clear()
	for source in _art_sources:
		ZeeAttachmentArt.remove_source(source)

	_art_sources.clear()
	_attachments = null
	providers.clear()
	weapon_rows.clear()
	pack_of.clear()
	monsters.clear()
	cores.clear()
	ZzZombieViewBase.clear_kit()
	ZzZombieViewBase.aliases.clear()
	views.clear()
	ZzPackViews.clear()
	_notes = PackedStringArray()


static func _load_config() -> void:
	var res := GSAddonConfig.load_dir(ADDON, DEFAULTS)

	if not res.ok:
		GSLog.warn(CHANNEL, "the pack settings do not load, defaults used", {"why": res.error.message})
		config = DEFAULTS.duplicate(true)
		return

	config = res.value


## Gives every config class of a pack (a global `*Config` class under [param dir] with a static `game`) this game's id.
## Reached by path because a pack's class cannot be named here; it must run before weapon_defs().
static func _set_pack_game(dir: String) -> void:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if not str(entry.get("path", "")).begins_with(dir) or not str(entry.get("class", "")).ends_with("Config"):
			continue

		var script := load(str(entry["path"])) as GDScript

		if script != null and script.get(&"game") is String:
			script.set(&"game", GAME_ID)

		if script != null and script.get(&"pack_cfg_root") is String:
			script.set(&"pack_cfg_root", _mounted_cfg_root(dir))


## A pack delivered by gs-cloud sits under `<mount prefix>/addons/<pack>/`, and its profiles under `<prefix>/cfg`
## (`GSCloudMounter.cfg_root_of`); a pack linked into `res://addons` has no root of its own, so this is empty.
static func _mounted_cfg_root(dir: String) -> String:
	var prefix := _mount_of(dir)

	if prefix == "":
		return ""

	var root := prefix.path_join("cfg")
	return root if DirAccess.dir_exists_absolute(root) else ""


## The mount directory a pack delivered by gs-cloud sits under ("" for one linked into `res://addons`).
static func _mount_of(dir: String) -> String:
	var at := dir.find("/addons/")
	var prefix := dir.substr(0, at) if at >= 0 else ""
	return "" if prefix in ["", "res:/", "res:", "res://"] else prefix


# hot-script: rules runs once at load or setup: pack table read once. Per-tick work here: WRITE IT IN RUST.
static func cfg(path: String, fallback: Variant) -> Variant:
	return GSAddonConfig.get_value(config, path, fallback)


static func _take(pack: String, provider: Object, dir: String = "") -> void:
	if not provider.has_method(&"spawn_entries"):
		GSLog.warn(CHANNEL, "a provider has no spawn_entries", {"pack": pack})
		return

	var rows: Array = provider.call(&"spawn_entries")

	# A pack that carries the game's own kinds also carries their bodies; they are laid over the game's before any row is read.
	if provider.has_method(&"zombie_kit"):
		ZzZombieViewBase.register_kit(provider.call(&"zombie_kit", dir))

	var weapon_ids := PackedStringArray()
	var defs: Array = []

	if provider.has_method(&"weapon_defs") and bool(cfg("weapons.enabled", true)):
		defs = provider.call(&"weapon_defs", ZeeWeaponDamage.table())

	var source := StringName(SOURCE_PREFIX + pack)
	var kept := ZeePackScan.kept(defs, cfg("weapons.exclude", []))

	for def in kept:
		weapon_ids.append(String(def.id))
		pack_of[String(def.id)] = pack

	if not kept.is_empty():
		var tiers: Dictionary = cfg("weapons.tiers", {})
		ZeePackSource.register(source, provider.get_script(), Callable(ZeePackRoles, &"tiered").bind(provider.get_script(), TIERS_ALL, tiers))
		_sources.append(source)
		_take_attachments(pack, source, provider)

	var seen := 0

	for row_var: Variant in rows:
		seen += 1

		if seen > MAX_ENTRIES_PER_PROVIDER:
			GSLog.warn(CHANNEL, "a provider offers too many entries, the rest ignored", {"pack": pack})
			break

		if not row_var is Dictionary:
			continue

		var row: Dictionary = row_var
		var kind := str(row.get("kind", ""))
		var id := str(row.get("id", ""))

		if id == "":
			continue

		if kind == "weapon":
			var spawn: Dictionary = row.get("spawn", {})
			var wid := str(spawn.get("weapon", spawn.get("weapon_id", id)))

			if weapon_ids.has(wid) or weapon_ids.has(id):
				weapon_rows.append(row)
			else:
				GSLog.warn(CHANNEL, "a weapon row has no definition here (provider lacks weapon_defs or the weapon is excluded)",
					{"pack": pack, "id": id})
		elif kind == "npc" and bool(row.get("core", false)):
			_add_core(pack, row, dir)
		elif kind == "npc" and bool(cfg("monsters.enabled", true)):
			_add_monster(pack, row, dir)


## Every attachment a weapon here can take: each pack's `attachments()`. zee's own fit only the guns
## [method ZzWeapons.use_packs] leaves out, and ZZ has none of their models. Server and client validate
## and apply a fitting against these arsenal `attachments`.
static func attachment_catalogue() -> GSWeaponAttachments:  # hot-script: rules built once, then cached. Per-tick work here: WRITE IT IN RUST.
	if _attachments == null:
		_attachments = GSWeaponAttachments.new()

	return _attachments


## A pack's attachments into [method attachment_catalogue], and how it draws them
## (`attachment_art(id)`) into [ZeeAttachmentArt]. Only for a pack whose weapons are kept:
## an attachment fits a weapon by its mounts, and a pack's attachments are for its guns.
static func _take_attachments(pack: String, source: StringName, provider: Object) -> void:
	if provider.has_method(&"attachments"):
		var theirs := provider.call(&"attachments") as GSWeaponAttachments
		var into := attachment_catalogue()

		for id in theirs.ids() if theirs != null else ([] as Array[StringName]):
			var added := into.add(theirs.get_attachment(id))

			if not added.ok:
				GSLog.warn(CHANNEL, "a pack's attachment was not added", {"pack": pack, "why": added.error.message})

	if provider.has_method(&"attachment_art"):
		ZeeAttachmentArt.add_source(source, Callable(provider.get_script(), &"attachment_art"))
		_art_sources.append(source)


static func _add_core(pack: String, row: Dictionary, dir: String) -> void:
	var data: Dictionary = row.get("spawn", {})
	var id := StringName(str(row["id"]))
	var brain := ZzPackViews.brain_path("%s/%s" % [dir, str(data.get("brain", ""))], dir)

	if brain == "":
		GSLog.warn(CHANNEL, "a core kind has no usable brain, left out", {"pack": pack, "id": String(id)})
		return

	cores.append({"pack": pack, "id": id, "name": str(row.get("name", id)), "icon": str(row.get("icon", "")),
		"role": str(row.get("role", "special")), "data": data, "brain": brain})
	var view := str(data.get("view", ""))

	if view != "":
		views[id] = {"path": "%s/%s" % [dir, view], "dir": dir}


static func _add_monster(pack: String, row: Dictionary, dir: String = "") -> void:
	var spawn: Dictionary = row.get("spawn", {})
	var m := Monster.new()
	m.pack = pack
	m.id = StringName(str(spawn.get("npc", row["id"])))
	m.title = str(row.get("name", m.id))
	m.icon = str(row.get("icon", ""))
	m.spawn = spawn
	# The pack's own brain, on this game's body, where the pack has one we know how to seat (see ZzPackBrains).
	var own: Dictionary = ZzPackBrains.adapt(dir, m.id, spawn) if dir != "" else {}

	if not own.is_empty():
		m.spawn = spawn.duplicate()
		m.spawn["brain"] = own["brain"]
		m.spawn["meta"] = own["meta"]

	m.boss = bool(spawn.get("boss", false)) or (cfg("monsters.boss", []) as Array).has(String(m.id))
	var weights: Dictionary = cfg("monsters.weights", {})
	m.weight = maxf(float(weights.get(String(m.id), cfg("monsters.weight", 1.0))), 0.0)

	if RESERVED.has(m.id):
		GSLog.warn(CHANNEL, "a pack monster shares a built-in kind's name, ignored", {"pack": pack, "id": String(m.id)})
		return

	if m.weight <= 0.0:
		_notes.append("%s switched off by weight 0" % m.id)
		return

	# A pack's own picture, `spawn.view` (a script path under the pack, see ZzPackViews); absent or unloadable, the body below.
	var view := str(spawn.get("view", ""))
	if view != "" and dir != "":
		views[m.id] = {"path": "%s/%s" % [dir, view], "dir": dir}

	# Both ends draw it as the zombie body it names (the client has no scene of the pack's).
	var body := StringName(str(spawn.get("body", "common")))
	# Not checked against the looks yet: the pack that has the body (zz-mutants) may be scanned after this one, and
	# a body nobody provides draws as the common zombie (look_for falls back).
	ZzZombieViewBase.aliases[m.id] = body

	monsters.append(m)


## The view a pack monster draws with, or null (the game's body for it): [ZzPackViews] seats the pack's script.
static func view_for(kind: StringName) -> Node3D:
	var v: Variant = views.get(kind)

	if v == null:
		return null

	var script := ZzPackViews.script_for(str(v["path"]), str(v["dir"]))
	return script.new() as Node3D if script != null else null


## The monsters sent as specials in [param wave] (0 = any); `monsters.min_wave` holds each back.
static func specials(wave: int = 0) -> Array[Monster]:
	var out: Array[Monster] = []

	for m in monsters:
		if not m.boss and _from_wave(m, wave):
			out.append(m)

	return out


static func bosses(wave: int = 0) -> Array[Monster]:
	var out: Array[Monster] = []

	for m in monsters:
		if m.boss and _from_wave(m, wave):
			out.append(m)

	return out


static func _from_wave(m: Monster, wave: int) -> bool:
	return wave <= 0 or wave >= int((cfg("monsters.min_wave", {}) as Dictionary).get(String(m.id), 0))


## The credit line every installed pack asks to be shown (`credits_line()` on its provider), one per pack.
static func credit_lines() -> PackedStringArray:
	var out := PackedStringArray()

	for dir_name: String in providers:
		var provider: Object = providers[dir_name]

		if provider != null and provider.has_method(&"credits_line"):
			var line := str(provider.call(&"credits_line"))

			if line != "":
				out.append(line)

	return out


static func is_pack_kind(kind: StringName) -> bool:
	for m in monsters:
		if m.id == kind:
			return true

	return false


## A weighted pick among [param pool], with [param roll] in [0, total). Null when empty.
static func pick(pool: Array[Monster], roll: float) -> Monster:
	var at := roll

	for m in pool:
		if at < m.weight:
			return m

		at -= m.weight

	return pool[pool.size() - 1] if not pool.is_empty() else null


static func total_weight(pool: Array[Monster]) -> float:
	var sum := 0.0

	for m in pool:
		sum += m.weight

	return sum


static func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("packs: %d providers (%s), %d weapon rows, %d monsters (%d boss)" % [
		providers.size(), ", ".join(PackedStringArray(providers.keys())), weapon_rows.size(),
		monsters.size(), bosses().size()])

	for m in monsters:
		out.append("  %s/%s weight %.2f%s" % [m.pack, m.id, m.weight, " boss" if m.boss else ""])

	out.append_array(_notes)
	return out

