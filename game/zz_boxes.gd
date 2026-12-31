extends RefCounted

const ZzBoxEffect := preload("zz_box_effect.gd")
const ZzBoxProfiles := preload("zz_box_profiles.gd")
const ZzBoxSchema := preload("zz_box_schema.gd")
const ZzBoxInstakill := preload("zz_box_instakill.gd")
const ZzBoxSpeed := preload("zz_box_speed.gd")
const ZzBoxHazardFamily := preload("zz_box_family_hazard.gd")
const ZzBoxBlastFamily := preload("zz_box_family_blast.gd")
const ZzBoxHordeFamily := preload("zz_box_family_horde.gd")
const ZzBoxSupportFamily := preload("zz_box_family_support.gd")
const ZzLoot := preload("zz_loot.gd")
const ZzNpcs := preload("zz_npcs.gd")
const ZzPaths := preload("zz_paths.gd")
const ZzBoxTurret := preload("zz_box_turret.gd")

## The boxes: something a zombie drops, a survivor opens, and nobody knows what is inside.
##
## [b]Data, all of it.[/b] What box types there are, what each can do, how likely each outcome is
## and which zombies drop which are `boxes/boxes.json`, which a server owner edits. An outcome is
## a list of ACTIONS, and an action is a verb this file knows with its own parameters:
##
## [codeblock]
## {"id": "acid", "title": "Acid Box", "colour": "#e2482b", "impact": "game",
##  "drop": {"common": 1, "special": 2, "brute": 2, "map": 1}, "radius": [6, 6],
##  "duration": {"mode": "seconds", "min": 10, "max": 20}, "params": {"area": true, "dps": [8, 16]},
##  "outcomes": [{"id": "acid", "title": "Acid!", "weight": 1, "message": "{name} ...",
##                "actions": [{"do": "effect", "name": "acid"}]}]}
## [/codeblock]
##
## [b]Built or not.[/b] A box's effect name is its own id until its handler is listed in a family file
## (`zz_box_family_*.gd`); a box with no handler is never dropped.
##
## [b]Numbers.[/b] Every number a box uses is a min/max pair in `params` (the profile's too) and a
## server cvar `zz_box_<id>_<key>_min`/`_max` (-1: the file's). Handlers read them through [method number]
## and [method count]; min == max is exactly that value.
##
## [b]Stacks.[/b] Anything that changes the game for a while — the horde coming twice as often,
## the specials taking half again as much — is an EFFECT with a scale and an end, and effects of
## the same kind multiply. Open two horde boxes that each double the mob rate and it is four times.
## [method effects_summary] is what the HUD shows ("Horde frenzy x4, 1:12").
##
## [b]A box is carried, then deployed.[/b] E on a box lying about puts it in the carried slot
## ([member ZzConfig.box_carry] of them); holding primary fire for `box_deploy_seconds` opens it.
## With `box_labels` off the type of a box on the ground and in the slot is not sent
## ([method shown_item]).
##
## [b]A box that lasts is a NAMED effect.[/b] A type carries `polarity`, `impact` (self, radius,
## everyone, game), `radius`, `stacks`, `max_stacks`, `duration` ({mode: instant|seconds|round,
## min, max}, drawn uniformly when it is opened) and `survives_round`; an outcome's
## `{"do": "effect", "name": "instakill"}` starts the handler named in [constant HANDLERS] under
## that spec. The registry here owns the clock, the stack count and the end of the round
## ([method end_round]); the handler (see `zz_box_effect.gd`) owns only what the box does.

const CHANNEL := "zz.boxes"

## What every box is called on the wire when `box_labels` is off.
const UNKNOWN := &"unknown"

const FORMAT := 1

## Every verb an outcome may use. A box that does something of its own is an `effect`.
const ACTIONS: Array[String] = ["effect", "turret", "drop_boxes", "message", "random"]

## The built-in handlers: effect name -> script (see zz_box_effect.gd). A new box's handler goes in
## its family file, not here.
const HANDLERS := {"instakill": ZzBoxInstakill, "move_speed": ZzBoxSpeed, "crawl_speed": ZzBoxSpeed}

## The family files, each with its own `HANDLERS` of the same shape.
const FAMILIES := [ZzBoxHazardFamily, ZzBoxBlastFamily, ZzBoxHordeFamily, ZzBoxSupportFamily]

const NO_OVERRIDES: Dictionary[String, float] = {}

signal opened(player_id: StringName, type_id: StringName, outcome: String, message: String)
signal effects_changed()

## The game (`zz_game.gd`), untyped: it preloads this file.
var game = null

## type id -> {id, title, colour, drop: {source: weight}, outcomes: [...]}
var types: Dictionary = {}
var order: Array[StringName] = []

## effect name -> script: [constant HANDLERS] and every family's.
var _scripts: Dictionary[String, Script] = {}

## Set while an opening rolls every number at the top of its range (the "extreme" chaos).
var _extreme := false

## Active effects: {what, scale, until, title, who}. `who` is empty for the whole game.
var effects: Array = []  # perf-lint: allow untyped_array GSSimDeadlines (gs-sim v0.2.78) takes a plain Array

## Handler instances by effect name, made on first use. A game may add its own with
## [method register_handler].
var _handlers: Dictionary = {}
var _next_effect: int = 1

var _rng := RandomNumberGenerator.new()

## Per-event sounds from each type's `sounds` profile key (spawn, approach, open, reward, deny, effect_end); signals fire on any end, sound only with an audio manager.
var sounds := GSBoxSounds.new()
var _open_box: StringName = &""
var _open_at := Vector3.ZERO


func _init(p_game: Object) -> void:
	game = p_game
	_rng.seed = 1771

	_scripts.merge(HANDLERS)

	for family: Script in FAMILIES:
		_scripts.merge(family.get_script_constant_map().get("HANDLERS", {}), true)


# Reading

func load_file(path: String) -> int:
	var full := ZzPaths.rebase("res://" + path.trim_prefix("res://"))
	var text := FileAccess.get_file_as_string(full)

	if text == "":
		GSLog.warn(CHANNEL, "no box file; boxes are off", {"path": full})
		return 0

	var loaded := load_text(text)

	if not loaded.ok:
		GSLog.error(CHANNEL, "the box file is refused", {"why": loaded.error.message, "detail": loaded.error.detail})
		return 0

	GSLog.info(CHANNEL, "boxes loaded", {"types": types.size()})
	return types.size()


## Reads and checks a box document. Refuses the whole file on the first bad entry, naming it.
func load_text(text: String) -> GSResult:
	var parsed: Variant = JSON.parse_string(text)

	if not (parsed is Dictionary):
		return GSResult.fail(GSError.CODE_PARSE, "The box file is not a JSON object.")

	var doc := parsed as Dictionary

	if int(doc.get("format", 0)) != FORMAT:
		return GSResult.fail(GSError.CODE_INVALID, "The box file's format is not %d." % FORMAT)

	var out := {}
	var ids: Array[StringName] = []

	for raw: Variant in doc.get("boxes", []):
		var read := read_box(raw, out)

		if not read.ok:
			return read

		var entry: Dictionary = read.value
		out[entry["id"]] = entry
		ids.append(entry["id"])

	if out.is_empty():
		return GSResult.fail(GSError.CODE_INVALID, "The box file has no boxes.")

	types = out
	order = ids
	return GSResult.success(types.size())


## Reads and checks one box document ([param taken] holds the boxes read so far, for a repeated id). The value is the type.
func read_box(raw: Variant, taken: Dictionary = {}) -> GSResult:
	if not (raw is Dictionary):
		return GSResult.fail(GSError.CODE_INVALID, "A box is not an object.")

	var box := raw as Dictionary
	var id := StringName(str(box.get("id", "")))

	if id == &"" or taken.has(id):
		return GSResult.fail(GSError.CODE_INVALID, "A box has no id, or a second one with the same id.", String(id))

	var outcomes: Array = []

	for o: Variant in box.get("outcomes", []):
		if not (o is Dictionary):
			return GSResult.fail(GSError.CODE_INVALID, "An outcome of %s is not an object." % id)

		var checked := _check_actions((o as Dictionary).get("actions", []), "%s/%s" % [id, str((o as Dictionary).get("id", "?"))])

		if not checked.ok:
			return checked

		outcomes.append({
			"id": str((o as Dictionary).get("id", "outcome")),
			"title": str((o as Dictionary).get("title", "")),
			"weight": maxf(float((o as Dictionary).get("weight", 1.0)), 0.0),
			"message": str((o as Dictionary).get("message", "")),
			"actions": (o as Dictionary).get("actions", []),
		})

	if outcomes.is_empty():
		return GSResult.fail(GSError.CODE_INVALID, "Box %s has no outcomes." % id)

	var schema := ZzBoxSchema.parse_schema(box, id)

	if not schema.ok:
		return schema

	var entry := {
		"id": id,
		"title": str(box.get("title", String(id).capitalize())),
		"colour": str(box.get("colour", "#d0a040")),
		"drop": box.get("drop", {}),
		"outcomes": outcomes,
		"enabled": bool(box.get("enabled", true)),
		"open_seconds": maxf(float(box.get("open_seconds", 0.0)), 0.0),
		"lifetime": maxf(float(box.get("lifetime", 0.0)), 0.0),
		"sounds": box.get("sounds", {}),
	}
	entry.merge(schema.value)
	return GSResult.success(entry)


## Plays through [param manager] (a client's); installs the stock sounds and every type's slots. Returns the synth recipes for the bank.
func use_audio(manager: GSAudioManager) -> Dictionary:
	sounds.manager = manager
	var recipes := sounds.install(manager.catalogue)

	for id in order:
		recipes.merge(_sounds_for(id))

	return recipes


func _sounds_for(id: StringName) -> Dictionary:
	var raw: Variant = (types.get(id, {}) as Dictionary).get("sounds", {})
	return sounds.set_slots(id, preload("zz_box_sfx.gd").slots_for(id, raw))


## Lays the `box` profiles (cfg/game/<game>/box, the server's layer, live edits) over the types read from the file: a profile of a known
## id replaces that type, one of a new id adds a type. A profile that does not read is logged and the file's type stays.
func overlay_profiles(set: GSProfileSet) -> int:
	var applied := 0

	for pid in set.list_ids():
		var res := GSBoxProfiles.load_box(set, pid)

		if not res.ok:
			GSLog.error(CHANNEL, "box profile skipped", {"id": pid, "why": res.error.message, "detail": res.error.detail})
			continue

		var doc: Dictionary = ZzBoxProfiles.doc_of(res.value)
		doc["id"] = pid
		var read := read_box(doc)

		if not read.ok:
			GSLog.error(CHANNEL, "box profile skipped", {"id": pid, "why": read.error.message})
			continue

		var id := StringName(pid)

		if not types.has(id):
			order.append(id)

		types[id] = read.value
		applied += 1
		_sounds_for(id)

	return applied


func _check_actions(actions: Variant, where: String) -> GSResult:
	if not (actions is Array):
		return GSResult.fail(GSError.CODE_INVALID, "%s: 'actions' is not a list." % where)

	for a: Variant in actions:
		if not (a is Dictionary) or not ACTIONS.has(str((a as Dictionary).get("do", ""))):
			return GSResult.fail(GSError.CODE_INVALID,
				"%s: '%s' is not something a box can do." % [where, str((a as Dictionary).get("do", "?")) if a is Dictionary else str(a)],
				", ".join(ACTIONS))

		var effect := str((a as Dictionary).get("name", ""))

		# The box's own id is a box not built yet: it reads, and never drops.
		if str((a as Dictionary)["do"]) == "effect" and effect != where.get_slice("/", 0) \
				and not _scripts.has(effect) and not _handlers.has(effect):
			return GSResult.fail(GSError.CODE_INVALID, "%s: no box effect is named '%s'." % [where, effect],
				", ".join(_scripts.keys()))

		if str((a as Dictionary)["do"]) == "random":
			for choice: Variant in (a as Dictionary).get("choices", []):
				var inner := _check_actions(choice, where + "/random")
				if not inner.ok:
					return inner

	return GSResult.success(null)


func title_of(type_id: StringName) -> String:
	return str((types.get(type_id, {}) as Dictionary).get("title", String(type_id)))


func colour_of(type_id: StringName) -> Color:
	var text := str((types.get(type_id, {}) as Dictionary).get("colour", "#d0a040"))
	return Color.html(text) if Color.html_is_valid(text) else Color(0.8, 0.6, 0.25)


# Numbers

## The range of the number [param key] of the box [param id] as (min, max): its `params` entry (a
## number or [min, max]), else the fallbacks, under the cvars `zz_box_<id>_<key>_min`/`_max`.
# hot-script: a box event, two dictionary reads
func span(id: StringName, key: String, low := 0.0, high := -1.0) -> Vector2:
	return GSSimZzTick.box_span(self, id, key, low, high)


## One draw of that number.
func number(id: StringName, key: String, low := 0.0, high := -1.0) -> float:
	return GSSimZzTick.box_number(self, id, key, low, high)


## One draw of that number as a whole count.
func count(id: StringName, key: String, low := 0, high := -1) -> int:
	return GSSimZzTick.box_count(self, id, key, low, high)


## A config pair: [param low] when [param high] is negative (or no higher), else a draw between.
func _pair(low: float, high: float) -> float:
	return _rng.randf_range(low, high) if high > low else low


# Dropping

## A zombie of [param kind] died at [param at]: maybe a box, and from a special or a brute maybe
## several (a brute usually many, sometimes none).
func maybe_drop(kind: StringName, at: Vector3) -> void:
	GSSimZzTick.maybe_drop(self, kind, at)


## Puts a box of [param type_id] on the ground at [param at].
func drop(type_id: StringName, at: Vector3) -> int:
	return GSSimZzTick.drop_box(self, type_id, at)


## Draws a visible type for this source.
func random_type(source: StringName, rng: RandomNumberGenerator) -> StringName:
	return GSSimZzTick.random_box(self, source, rng)


## Whether [param id] is a box with something behind it here: a known type whose effects have handlers.
func built(id: StringName) -> bool:
	return types.has(id) and _has_use(types[id])


func _drop_weight(id: StringName, source: StringName) -> float:
	return GSSimZzTick.box_weight(self, id, source)


func _has_use(box: Dictionary) -> bool:
	return GSSimZzTick.box_use(self, box)


# Carrying

## What a client is told about a box of [param type_id] on the ground or in a slot: the type when
## `box_labels` is on, else one word for every box, so the type of an unopened box never leaves the server.
func shown_item(type_id: StringName) -> StringName:
	return type_id if game.config.box_labels else UNKNOWN


## Whether [param player] has a free slot. With `box_carry` 0 nobody carries.
func can_carry(player) -> bool:
	return game.config.box_carry > 0 and player.carried.size() < game.config.box_carry


## Puts a box of [param type_id] in [param player]'s hands.
func carry(player, type_id: StringName) -> bool:
	if not types.has(type_id) or not can_carry(player):
		return false

	player.carried.append(type_id)
	return true


## [param player] let go of the first box they carry, opened where they stand.
func deploy(player) -> void:
	if player.carried.is_empty():
		return

	var type_id: StringName = player.carried.pop_front()
	open(type_id, player, player.feet())


## Everything [param player] carries falls at their feet (a down, a death).
func drop_carried(player) -> void:
	var n := 0

	for type_id in player.carried:
		var angle := float(n) * 2.4
		var _id := drop(type_id, player.feet() + Vector3(cos(angle), 0.0, sin(angle)) * 0.7)
		n += 1

	player.carried.clear()


# Opening

## [param player] opened a box of [param type_id] at [param at]. The chaos (all chances 0: off): it may
## turn out to be another box ("wild"), roll every number at its top ("extreme"), or set a second off
## with it ("double"). [param bonus] is that second one, which rolls none of them again.
func open(type_id: StringName, player, at: Vector3, bonus := false) -> void:
	GSSimZzTick.open_box(self, type_id, player, at, bonus)


## Runs a list of actions. Public so an admin command can run one by hand.
func run(actions: Array, ctx: Dictionary) -> void:
	GSSimZzTick.box_actions(self, actions, ctx)


## Stands a sentry turret where the opener is looking (gs-combat's GSSentry; the rules are
## `zz_turrets.gd`). `seconds`, `ammo`, `damage`, `reach` and `interval` come from the outcome. When
## there is nowhere to stand it, the opener is told and the box goes back in their hands.
func _do_turret(a: Dictionary, ctx: Dictionary) -> void:
	var opener = ctx["opener"]

	if game.turrets == null or opener == null:
		return

	var res: GSResult = game.turrets.deploy(opener, ZzBoxTurret.make_action(self, a, ctx))

	if not res.ok and not ctx.get("bonus", false):
		# Not spent: the box goes back in the hands it came from, and the player is told why.
		opener.carried.push_front(ctx["box"])
		ctx["refused"] = true
		game.refused.emit(opener.player_id, str(res.error.message))
		GSLog.debug(CHANNEL, "a turret was refused", {"why": res.error.detail})


# Effects

## Adds a handler for [param effect_name] (a script extending zz_box_effect.gd), so a game or a
## test can have a named box without editing [constant HANDLERS].
func register_handler(effect_name: StringName, script: Script) -> void:
	_handlers[String(effect_name)] = script.new()


## The seconds a box lasts, drawn uniformly from its range now: 0 for instant, -1 for the round.
## A handler may adjust the range first (Instakill's cvars).
func roll_duration(box_id: StringName, effect_name: StringName = &"") -> float:
	return GSSimZzTick.effect_duration(self, box_id, effect_name)


## Starts the named effect [param effect_name] for the box [param box_id] opened as [param ctx]
## (`opener`, `at`). Returns the first entry it started or refreshed, or an empty dictionary. Who it
## lands on is the box's `impact`; a repeat of a non-stacking effect on the same holder only
## lengthens it, and a stacking one adds a stack up to `max_stacks`, then also only lengthens.
func activate(effect_name: StringName, box_id: StringName, ctx: Dictionary) -> Dictionary:
	return GSSimZzTick.activate_box(self, effect_name, box_id, ctx)


## A timed modifier with no handler (`blind`, `invulnerable`, `damage`, `freeze`, `mob_rate`,
## `mob_size`, `special_rate`, `special_health`, `zombie_speed`), on [param who] or the whole game.
func add_timed(what: String, scale: float, seconds: float, title: String, who: StringName) -> void:
	effects.append({"what": what, "scale": scale, "until": game.now() + seconds, "title": title, "who": String(who),  # perf-lint: allow all a box event, not per tick
		"impact": "game" if who == &"" else "self", "stacks": 1, "survives_round": false, "box_id": String(_open_box), "at": _open_at, "id": _next_effect})
	_next_effect += 1
	_apply()
	effects_changed.emit()


## Clears every effect, for a new map; the carried boxes go with it.
func reset() -> void:
	for p in game.survivors():
		if p.health != null:
			p.health.invulnerable = false

		p.carried.clear()

	_end(effects.duplicate())
	sounds.reset()


## The round (a survival wave, or a whole map) is over: every effect that changes the game ends,
## unless its box says `survives_round`, and so does anything that was to last the round. One
## that touched only a survivor and had its own clock runs on.
func end_round() -> void:
	GSSimZzBoxRules.end_round(self)


var _ticks: RefCounted = preload("zz_native.gd").create(&"GSSimZzSmallTicks")


## Ends the effects whose time is up and ticks the handlers of the others.
# native-twin: GSSimZzSmallTicks.boxes
func tick(delta: float) -> void:
	_ticks.call(&"boxes", self, delta)  # perf-lint: allow dynamic_call a native class reached by name


## Takes [param gone] out of the list, tells each one's handler, undoes the old invulnerability.
func _end(gone: Array) -> void:
	GSSimZzBoxRules.end_effects(self, gone)


## What the shot of the survivor [param by] does to a zombie of [param kind] once the game-wide
## effects, and the ones they hold themselves, have had their say.
func zombie_damage(kind: StringName, max_health: float, amount: float, by: StringName = &"") -> float:
	return GSSimZzBoxRules.zombie_damage(self, kind, max_health, amount, by)


## Whether the named effect is on (for [param who], or the whole game by default).
func _find(what: String, who: StringName) -> Dictionary:
	return GSSimZzTick.find_effect(self, StringName(what), who)


func is_active(effect_name: StringName, who: StringName = &"") -> bool:
	return not _find(String(effect_name), who).is_empty()


## Stack count of the game-wide effect [param effect_name], 0 when it is off.
func stacks_of(effect_name: StringName) -> int:
	return int(_find(String(effect_name), &"").get("stacks", 0))


## The game-wide effect [param effect_name]'s own `data`, empty when it is off.
func data_of(effect_name: StringName) -> Dictionary:  # perf-lint: allow all a zombie death or a price read, not per tick
	return _find(String(effect_name), &"").get("data", {})  # perf-lint: allow all a zombie death or a price read, not per tick


## Pushes the game-wide effects into the horde.
func _apply() -> void:
	var horde = game.horde

	if horde == null:
		return

	horde.mob_rate_scale = _product("mob_rate")
	horde.mob_size_scale = _product("mob_size")
	horde.special_rate_scale = _product("special_rate")
	horde.special_health_scale = _product("special_health")
	horde.zombie_speed_scale = _product("zombie_speed") * (0.0 if _has(&"", "freeze") else 1.0)


func _product(what: String) -> float:
	var out := 1.0

	for e in effects:
		if str(e["who"]) != "":
			continue

		if e["what"] == what:
			out *= float(e["scale"])

		# A named box's handler lists what it multiplies in `data.scales`.
		if e.has("data"):
			out *= float((e["data"] as Dictionary).get("scales", {}).get(what, 1.0))  # perf-lint: allow all a box event, not per tick

	return out


func _has(who: StringName, what: String) -> bool:
	for e in effects:
		if e["what"] == what and str(e["who"]) == String(who):
			return true

	return false


## What [param player_id]'s shots do, as a multiple.
func damage_scale_for(player_id: StringName) -> float:
	return GSSimZzBoxRules.damage_scale(self, player_id)


func is_blind(player_id: StringName) -> bool:
	return _has(player_id, "blind")


## What the HUD lists: one line per kind of effect, with its stack count and the longest time
## left. `[{title, stacks, seconds, who}]`.
func effects_summary() -> Array:
	return GSSimZzBoxRules.effects_summary(self)


## Who an effect is on, as the HUD prints it: a name, not a player key a person never sees.
func _who_name(who: StringName) -> String:
	if who == &"":
		return "everybody"

	var player = game.player_by_id(who)
	return player.display_name if player != null else String(who)


func describe() -> Dictionary:
	return {"types": types.size(), "effects": effects.size()}
