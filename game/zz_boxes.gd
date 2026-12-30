extends RefCounted

const ZzBoxEffect := preload("zz_box_effect.gd")
const ZzBoxProfiles := preload("zz_box_profiles.gd")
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

const POLARITIES: Array[String] = ["positive", "negative", "mixed"]
const IMPACTS: Array[String] = ["self", "radius", "everyone", "game"]
const MODES: Array[String] = ["instant", "seconds", "round"]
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
var effects: Array[Dictionary] = []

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

	var schema := _read_schema(box, id)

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


## The schema half of a box: polarity, impact, radius, stacks, max_stacks, duration, survives_round
## and params, defaulted and checked. A bad enum refuses the file, naming the box.
func _read_schema(box: Dictionary, id: StringName) -> GSResult:
	var polarity := str(box.get("polarity", "mixed"))  # perf-lint: allow all a box event, not per tick
	var impact := str(box.get("impact", "self"))  # perf-lint: allow all a box event, not per tick

	if not POLARITIES.has(polarity):
		return GSResult.fail(GSError.CODE_INVALID, "Box %s: polarity '%s' is not one of %s." % [id, polarity, ", ".join(POLARITIES)])  # perf-lint: allow all a box event, not per tick

	if not IMPACTS.has(impact):
		return GSResult.fail(GSError.CODE_INVALID, "Box %s: impact '%s' is not one of %s." % [id, impact, ", ".join(IMPACTS)])  # perf-lint: allow all a box event, not per tick

	var raw: Variant = box.get("duration", {})  # perf-lint: allow all a box event, not per tick
	var spec: Dictionary = raw if raw is Dictionary else {}  # perf-lint: allow all a box event, not per tick
	var mode := str(spec.get("mode", "instant"))  # perf-lint: allow all a box event, not per tick

	if not MODES.has(mode):
		return GSResult.fail(GSError.CODE_INVALID, "Box %s: duration mode '%s' is not one of %s." % [id, mode, ", ".join(MODES)])  # perf-lint: allow all a box event, not per tick

	var low := maxf(float(spec.get("min", 0.0)), 0.0)
	var high := maxf(float(spec.get("max", low)), low)

	var params: Dictionary = (box.get("params", {}) as Dictionary).duplicate(true)  # perf-lint: allow all a box event, not per tick
	var reach: Variant = box.get("radius", 0.0)

	if not params.has("radius") and (reach is Array or float(reach) > 0.0):
		params["radius"] = reach

	return GSResult.success({  # perf-lint: allow all a box event, not per tick
		"polarity": polarity,
		"impact": impact,
		"radius": maxf(float((reach as Array)[0] if reach is Array else reach), 0.0),
		"stacks": bool(box.get("stacks", true)),
		"max_stacks": maxi(int(box.get("max_stacks", 99)), 0),
		"duration": {"mode": mode, "min": low, "max": high},  # perf-lint: allow all a box event, not per tick
		"survives_round": bool(box.get("survives_round", false)),
		"params": params,
	})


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
	var raw: Variant = ((types.get(id, {}) as Dictionary).get("params", {}) as Dictionary).get(key)  # perf-lint: allow all a box event, not per tick

	if raw is Array and not (raw as Array).is_empty():
		low = float(raw[0])
		high = float(raw[raw.size() - 1])
	elif raw is float or raw is int:
		low = float(raw)
		high = low

	# The box file is read without a game too (the export tool, the suite's draw check).
	var over: Dictionary[String, float] = NO_OVERRIDES

	if game != null:
		over = game.config.box_params

	var set_low := float(over.get("%s.%s.min" % [id, key], -1.0))  # perf-lint: allow all a box event, not per tick
	var set_high := float(over.get("%s.%s.max" % [id, key], -1.0))  # perf-lint: allow all a box event, not per tick
	low = set_low if set_low >= 0.0 else low
	high = set_high if set_high >= 0.0 else high
	return Vector2(low, maxf(low, high))


## One draw of that number.
func number(id: StringName, key: String, low := 0.0, high := -1.0) -> float:
	return _draw(span(id, key, low, high))


## One draw of that number as a whole count.
func count(id: StringName, key: String, low := 0, high := -1) -> int:
	var range_of := span(id, key, float(low), float(high))
	var top := roundi(range_of.y)
	return top if _extreme else _rng.randi_range(roundi(range_of.x), top)


func _draw(range_of: Vector2) -> float:
	if _extreme or range_of.x >= range_of.y:
		return range_of.y

	return _rng.randf_range(range_of.x, range_of.y)


## A config pair: [param low] when [param high] is negative (or no higher), else a draw between.
func _pair(low: float, high: float) -> float:
	return _rng.randf_range(low, high) if high > low else low


# Dropping

## A zombie of [param kind] died at [param at]: maybe a box, and from a special or a brute maybe
## several (a brute usually many, sometimes none).
func maybe_drop(kind: StringName, at: Vector3) -> void:
	if types.is_empty():
		return

	var config = game.config  # perf-lint: allow all a box event, not per tick
	var source := &"common"
	var chance := _pair(config.box_drop_common, config.box_drop_common_max)

	if kind == ZzNpcs.BRUTE:
		source = &"brute"
		chance = _pair(config.box_drop_brute, config.box_drop_brute_max)
	elif ZzNpcs.is_special(kind):
		source = &"special"
		chance = _pair(config.box_drop_special, config.box_drop_special_max)

	chance *= float(data_of(&"careful-what-you-wish-for").get(String(source), 1.0))

	if _rng.randf() >= chance:
		return

	var many := 1

	if source == &"brute":
		# The best of `box_brute_bias` draws: more of them, more often many.
		many = 0
		for _i in maxi(config.box_brute_bias, 1):
			many = maxi(many, _rng.randi_range(config.box_brute_count_min, maxi(config.box_brute_count_min, config.box_brute_count_max)))
	elif source == &"special" and _rng.randf() < _pair(config.box_special_multi, config.box_special_multi_max):
		many = _rng.randi_range(config.box_special_count_min, maxi(config.box_special_count_min, config.box_special_count_max))

	for i in many:
		var where := at

		if i > 0:
			var angle := float(i) * 2.4 + _rng.randf()
			var to := at + Vector3(cos(angle), 0.0, sin(angle)) * _pair(config.box_scatter_min, config.box_scatter_max)

			# Not through a wall.
			if game.ray_hit(at + Vector3.UP, to + Vector3.UP) == Vector3.INF:
				where = to

		var type := random_type(source, _rng)

		if type != &"":
			drop(type, where)


## Puts a box of [param type_id] on the ground at [param at].
func drop(type_id: StringName, at: Vector3) -> int:
	if not types.has(type_id) or not game.config.boxes_enabled:
		return -1

	var loot = game.loot

	while game.config.max_boxes > 0 and loot.count_of(ZzLoot.BOX) >= game.config.max_boxes:
		loot.remove(loot.oldest(ZzLoot.BOX))

	var ground: Vector3 = game.ray_hit(at + Vector3(0.0, 1.0, 0.0), at + Vector3(0.0, -4.0, 0.0))
	var lifetime := float((types[type_id] as Dictionary).get("lifetime", 0.0))
	var where: Vector3 = ground if ground != Vector3.INF else at
	# The sound of the type a client may know: a hidden box sounds like every other.
	var _h := sounds.fire(shown_item(type_id), &"spawn", where)
	return loot.add(ZzLoot.BOX, type_id, loot.rest(ZzLoot.BOX, where), lifetime if lifetime > 0.0 else game.config.box_lifetime)


## A type drawn by its drop weight for [param source] (`common`, `special`, `brute`, `map`), times its
## `weight` number. Empty when nothing can drop.
func random_type(source: StringName, rng: RandomNumberGenerator) -> StringName:
	var weights: Array[float] = []  # perf-lint: allow all a box event, not per tick
	var total := 0.0

	for id in order:
		var weight := _drop_weight(id, source)

		if weight > 0.0:
			var times := span(id, "weight", 1.0)
			weight *= rng.randf_range(times.x, times.y) if times.y > times.x else times.x

		weights.append(weight)
		total += weight

	var roll := rng.randf() * total

	for i in order.size():
		roll -= weights[i]

		if weights[i] > 0.0 and roll <= 0.0:
			return order[i]

	return &""


## How likely [param id] is to drop from [param source]: 0 when every outcome it has is a named
## effect that is not built, or says it would do nothing here (a crawl box where nobody can crawl).
func _drop_weight(id: StringName, source: StringName) -> float:
	var box: Dictionary = types[id]

	if not bool(box.get("enabled", true)) or not _has_use(box):
		return 0.0

	return float((box["drop"] as Dictionary).get(String(source), 1.0))


## Whether [param id] is a box with something behind it here: a known type whose effects have handlers.
func built(id: StringName) -> bool:
	return types.has(id) and _has_use(types[id])


func _has_use(box: Dictionary) -> bool:
	for outcome: Dictionary in box["outcomes"]:
		var useful := true

		for a: Dictionary in outcome["actions"]:
			if str(a.get("do", "")) != "effect":
				continue

			var handler := _handler(StringName(str(a.get("name", ""))))

			if handler == null or not handler.available(self, box.get("params", {})):
				useful = false

		if useful:
			return true

	return false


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
	if not types.has(type_id):
		return

	var config = game.config  # perf-lint: allow all a box event, not per tick

	if not bonus and _rng.randf() < _pair(config.box_chaos_wild, config.box_chaos_wild_max):
		var other := _chaos_pick()
		if other != &"" and not _places(type_id):
			type_id = other

	var box: Dictionary = types[type_id]  # perf-lint: allow all a box event, not per tick
	var outcome := _pick(box["outcomes"])
	var ctx := {"opener": player, "at": at, "box": type_id, "bonus": bonus}  # perf-lint: allow all a box event, not per tick
	ctx["extreme"] = not bonus and _rng.randf() < _pair(config.box_chaos_extreme, config.box_chaos_extreme_max)
	var _h := sounds.fire(type_id, &"open", at)
	_open_box = type_id
	_open_at = at
	_extreme = ctx["extreme"]
	run(outcome["actions"], ctx)
	_extreme = false
	_open_box = &""

	if ctx.get("refused", false):
		var _d := sounds.fire(type_id, &"deny", at)
		return

	var _r := sounds.fire(type_id, &"reward", at)

	var message := "%s opened %s" % [player.display_name, title_of(type_id)]  # perf-lint: allow all a box event, not per tick
	opened.emit(player.player_id, type_id, str(outcome["title"]), message)  # perf-lint: allow all a box event, not per tick

	if game.progress != null:
		game.progress.on_box(player.player_id)

	GSLog.info(CHANNEL, "a box was opened", {  # perf-lint: allow all a box event, not per tick
		"by": String(player.player_id), "box": String(type_id), "outcome": str(outcome["id"]),  # perf-lint: allow all a box event, not per tick
	})

	if not bonus and _rng.randf() < _pair(config.box_chaos_double, config.box_chaos_double_max):
		var second := _chaos_pick()
		if second != &"":
			open(second, player, at, true)


## Whether the box has to be placed, and so can be refused and handed back: the chaos leaves those be.
func _places(type_id: StringName) -> bool:
	for outcome: Dictionary in types[type_id]["outcomes"]:
		for a: Dictionary in outcome["actions"]:
			if str(a.get("do", "")) == "turret":  # perf-lint: allow all a box event, not per tick
				return true

	return false


## A built box at random for the chaos, or empty.
func _chaos_pick() -> StringName:
	var found: Array[StringName] = []  # perf-lint: allow all a box event, not per tick

	for id in order:
		if _drop_weight(id, &"map") > 0.0 and not _places(id):
			found.append(id)

	return found[_rng.randi_range(0, found.size() - 1)] if not found.is_empty() else &""


func _pick(outcomes: Array) -> Dictionary:
	var total := 0.0

	for o: Dictionary in outcomes:
		total += float(o["weight"])

	var roll := _rng.randf() * total

	for o: Dictionary in outcomes:
		roll -= float(o["weight"])

		if roll <= 0.0:
			return o

	return outcomes.back()


## Runs a list of actions. Public so an admin command can run one by hand.
func run(actions: Array, ctx: Dictionary) -> void:
	for a: Dictionary in actions:
		var verb := str(a.get("do", ""))

		if not ACTIONS.has(verb):
			continue

		call("_do_" + verb, a, ctx)


# Whom

func _who(a: Dictionary, ctx: Dictionary) -> Array:
	var opener = ctx["opener"]
	var everyone: Array = []

	for p in game.survivors():
		if p.is_alive() and not p.watching:
			everyone.append(p)

	match str(a.get("who", "opener")):
		"team":
			return everyone
		"others":
			return everyone.filter(func(p) -> bool: return p != opener)
		"near":
			var radius := float(a.get("radius", 8.0))
			return everyone.filter(func(p) -> bool: return p.feet().distance_to(ctx["at"]) <= radius)
		"random":
			return [everyone[_rng.randi_range(0, everyone.size() - 1)]] if not everyone.is_empty() else []
		"nearest":
			var sorted := everyone.duplicate()
			sorted.sort_custom(func(x, y) -> bool:
				return x.feet().distance_to(ctx["at"]) < y.feet().distance_to(ctx["at"]))
			return sorted.slice(0, int(a.get("count", 2)))
		"downed":
			return everyone.filter(func(p) -> bool: return p.is_down())
		"dead":
			return game.survivors().filter(func(p) -> bool: return not p.is_alive())
		_:
			return [opener] if opener != null and opener.is_alive() else []


# The verbs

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


## A named effect (see zz_box_effect.gd) under the box's own schema: `name` is a key of
## [constant HANDLERS]. Whom it lands on follows the box's `impact`.
func _do_effect(a: Dictionary, ctx: Dictionary) -> void:
	var _fx := activate(StringName(str(a.get("name", ""))), StringName(str(ctx.get("box", ""))), ctx)


## `count` more boxes (a number or [min, max]) round this one, of `type` (or random).
func _do_drop_boxes(a: Dictionary, ctx: Dictionary) -> void:
	var raw: Variant = a.get("count", 2)
	var many := _rng.randi_range(int(raw[0]), int(raw[raw.size() - 1])) if raw is Array else int(raw)

	for i in many:
		var type := StringName(str(a.get("type", "")))
		if not types.has(type):
			type = random_type(&"map", _rng)
		var angle := _rng.randf() * TAU
		var _d := drop(type, ctx["at"] + Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf_range(1.0, 2.5))


## [param text] with `{name}` filled in. A solo player is named "You", so the verb after it agrees.
func _named(text: String, who: String) -> String:
	if who == "You":
		text = text.replace("{name} is ", "You are ").replace("{name} has ", "You have ")
	return text.replace("{name}", who)


func _do_message(a: Dictionary, ctx: Dictionary) -> void:
	game.notice.emit(_named(str(a.get("text", "")), ctx["opener"].display_name if ctx["opener"] != null else "Somebody"))


## `pick` of `choices` (each a list of actions), at random.
func _do_random(a: Dictionary, ctx: Dictionary) -> void:
	var choices: Array = (a.get("choices", []) as Array).duplicate()

	for i in mini(int(a.get("pick", 1)), choices.size()):
		var at := _rng.randi_range(0, choices.size() - 1)
		run(choices[at], ctx)
		choices.remove_at(at)


# Effects

## Adds a handler for [param effect_name] (a script extending zz_box_effect.gd), so a game or a
## test can have a named box without editing [constant HANDLERS].
func register_handler(effect_name: StringName, script: Script) -> void:
	_handlers[String(effect_name)] = script.new()


func _handler(effect_name: StringName) -> Object:
	var key := String(effect_name)

	if not _handlers.has(key) and _scripts.has(key):
		_handlers[key] = (_scripts[key] as Script).new()

	return _handlers.get(key)


## The seconds a box lasts, drawn uniformly from its range now: 0 for instant, -1 for the round.
## A handler may adjust the range first (Instakill's cvars).
func roll_duration(box_id: StringName, effect_name: StringName = &"") -> float:
	var box: Dictionary = types.get(box_id, {})  # perf-lint: allow all a box event, not per tick
	var spec: Dictionary = box.get("duration", {"mode": "instant", "min": 0.0, "max": 0.0})  # perf-lint: allow all a box event, not per tick
	var handler := _handler(effect_name)

	if handler != null:
		spec = handler.duration(game.config, spec)

	var range_of := Vector2(float(spec["min"]), maxf(float(spec["max"]), float(spec["min"])))
	var over: Dictionary[String, float] = game.config.box_params

	if float(over.get("%s.duration.min" % box_id, -1.0)) >= 0.0:  # perf-lint: allow all a box event, not per tick
		range_of.x = float(over["%s.duration.min" % box_id])  # perf-lint: allow all a box event, not per tick

	if float(over.get("%s.duration.max" % box_id, -1.0)) >= 0.0:  # perf-lint: allow all a box event, not per tick
		range_of.y = float(over["%s.duration.max" % box_id])  # perf-lint: allow all a box event, not per tick

	range_of.y = maxf(range_of.x, range_of.y)

	match str(spec["mode"]):  # perf-lint: allow all a box event, not per tick
		"round":
			return -1.0
		"seconds":
			return _draw(range_of)

	return 0.0


## Starts the named effect [param effect_name] for the box [param box_id] opened as [param ctx]
## (`opener`, `at`). Returns the first entry it started or refreshed, or an empty dictionary. Who it
## lands on is the box's `impact`; a repeat of a non-stacking effect on the same holder only
## lengthens it, and a stacking one adds a stack up to `max_stacks`, then also only lengthens.
func activate(effect_name: StringName, box_id: StringName, ctx: Dictionary) -> Dictionary:
	var handler := _handler(effect_name)

	if handler == null:
		return {}  # perf-lint: allow all a box event, not per tick

	var box: Dictionary = types.get(box_id, {})  # perf-lint: allow all a box event, not per tick
	var seconds := roll_duration(box_id, effect_name)
	var reach := number(box_id, "radius", float(box.get("radius", 0.0)))
	var holders: Array[StringName] = []  # perf-lint: allow all a box event, not per tick

	# `params.impacts` draws who it lands on for this opening.
	var impact := str(box.get("impact", "game"))  # perf-lint: allow all a box event, not per tick
	var impacts: Array = (box.get("params", {}) as Dictionary).get("impacts", [])  # perf-lint: allow all a box event, not per tick

	if not impacts.is_empty():
		impact = str(impacts[_rng.randi_range(0, impacts.size() - 1)])  # perf-lint: allow all a box event, not per tick

	_open_at = ctx.get("at", _open_at)

	match impact:
		"self":
			if ctx.get("opener") != null:
				holders.append((ctx["opener"] as Object).get("player_id"))  # perf-lint: allow all a box event, not per tick
		"everyone":
			for p in _who({"who": "team"}, ctx):  # perf-lint: allow all a box event, not per tick
				holders.append(p.player_id)
		"radius":
			for p in _who({"who": "near", "radius": reach if reach > 0.0 else 8.0}, ctx):  # perf-lint: allow all a box event, not per tick
				holders.append(p.player_id)
		_:
			holders.append(&"")

	var first := {}  # perf-lint: allow all a box event, not per tick

	for who in holders:
		var fx := _start_one(handler, effect_name, box, box_id, seconds, who, ctx, impact, reach)

		if first.is_empty():
			first = fx

	if not holders.is_empty():
		_apply()
		effects_changed.emit()

	return first


func _start_one(handler: Object, effect_name: StringName, box: Dictionary, box_id: StringName, seconds: float, who: StringName, ctx: Dictionary, impact: String, reach: float) -> Dictionary:
	var now: float = game.now()
	var until := -1.0 if seconds < 0.0 else now + seconds
	# `params.area`: every opening is its own thing at its own spot (a pool, a fire), never merged.
	var found := {} if bool((box.get("params", {}) as Dictionary).get("area", false)) else _find(String(effect_name), who)  # perf-lint: allow all a box event, not per tick
	var cap := int(box.get("max_stacks", 1))

	if (box.get("params", {}) as Dictionary).has("max_stacks"):  # perf-lint: allow all a box event, not per tick
		cap = count(box_id, "max_stacks", cap)

	if not found.is_empty():
		# A longer one replaces the clock; a shorter one never cuts the first short.
		found["until"] = -1.0 if (until < 0.0 or float(found["until"]) < 0.0) else maxf(float(found["until"]), until)

		if bool(box.get("stacks", false)) and (cap <= 0 or int(found["stacks"]) < cap):
			found["stacks"] = int(found["stacks"]) + 1
			handler.on_stack(self, found)

		return found

	var fx := {  # perf-lint: allow all a box event, not per tick
		"id": _next_effect, "what": String(effect_name), "scale": 1.0, "until": until, "title": str(box.get("title", String(effect_name))),  # perf-lint: allow all a box event, not per tick
		"who": String(who), "box": String(box_id), "stacks": 1, "max_stacks": cap,
		"impact": impact, "polarity": str(box.get("polarity", "mixed")),  # perf-lint: allow all a box event, not per tick
		"radius": reach, "survives_round": bool(box.get("survives_round", false)),
		"params": box.get("params", {}), "data": {}, "handler": handler, "started": now, "at": _open_at,  # perf-lint: allow all a box event, not per tick
	}
	_next_effect += 1

	if seconds == 0.0:
		handler.on_start(self, fx, ctx)
		handler.on_end(self, fx)
		return fx

	effects.append(fx)
	handler.on_start(self, fx, ctx)
	return fx


func _find(what: String, who: StringName) -> Dictionary:
	for e in effects:
		if e["what"] == what and str(e["who"]) == String(who) and e.has("handler"):
			return e

	return {}  # perf-lint: allow all a box event, not per tick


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
	_end(effects.filter(func(e: Dictionary) -> bool:
		return float(e["until"]) < 0.0 or (str(e.get("impact", "game")) == "game" and not bool(e.get("survives_round", false)))))


## Finds the effects whose time is up.
var _timers: RefCounted = preload("zz_native.gd").create(&"GSSimDeadlines")


func tick(delta: float) -> void:
	var now: float = game.now()
	var due: PackedInt32Array = _timers.call(&"rows_due", effects, "until", "", now)  # perf-lint: allow dynamic_call a native class reached by name
	if not due.is_empty():
		_on_due(due)
	for e in effects:
		if e.has("handler"):
			(e["handler"] as Object).on_tick(self, e, delta)


## The effects at the rows [param due] ran out.
func _on_due(due: PackedInt32Array) -> void:
	var gone: Array = []  # perf-lint: allow untyped_array effects are plain dictionaries
	for at in due:
		gone.append(effects[at])
	_end(gone)


## Takes [param gone] out of the list, tells each one's handler, undoes the old invulnerability.
func _end(gone: Array) -> void:
	if gone.is_empty():
		return

	effects = effects.filter(func(e: Dictionary) -> bool: return not gone.has(e))

	for e in gone:
		if e.has("handler"):
			(e["handler"] as Object).on_end(self, e)

		var from := StringName(str(e.get("box", e.get("box_id", ""))))

		if from != &"" and types.has(from):
			var _ended := sounds.effect_end(from, e.get("id", e.get("what", "")), e.get("at", Vector3.ZERO))

		if e["what"] == "invulnerable":
			var p = game.player_by_id(StringName(str(e["who"])))
			if p != null and p.health != null and not _has(p.player_id, "invulnerable"):
				p.health.invulnerable = false

	_apply()
	effects_changed.emit()


## What the shot of the survivor [param by] does to a zombie of [param kind] once the game-wide
## effects, and the ones they hold themselves, have had their say.
func zombie_damage(kind: StringName, max_health: float, amount: float, by: StringName = &"") -> float:
	for e in effects:
		if e.has("handler") and (e["who"] == "" or e["who"] == by):
			amount = (e["handler"] as Object).modify_zombie_damage(self, e, kind, max_health, amount)

	return amount


## Whether the named effect is on (for [param who], or the whole game by default).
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
	var out := 1.0

	for e in effects:
		if e["what"] == "damage" and str(e["who"]) == String(player_id):
			out *= float(e["scale"])

	return out


func is_blind(player_id: StringName) -> bool:
	return _has(player_id, "blind")


## What the HUD lists: one line per kind of effect, with its stack count and the longest time
## left. `[{title, stacks, seconds, who}]`.
func effects_summary() -> Array:
	var grouped := {}
	var now: float = game.now()

	for e in effects:
		var key := "%s|%s" % [e["what"], e["who"]]

		if not grouped.has(key):
			grouped[key] = {"id": String(e["what"]), "title": e["title"], "stacks": 0, "seconds": 0.0, "who": _who_name(StringName(str(e["who"]))), "scale": 1.0}

		var g: Dictionary = grouped[key]
		g["stacks"] = int(g["stacks"]) + int(e.get("stacks", 1))
		# -1: until the round ends. It wins over any clock.
		if float(e["until"]) < 0.0 or float(g["seconds"]) < 0.0:
			g["seconds"] = -1.0
		else:
			g["seconds"] = maxf(float(g["seconds"]), float(e["until"]) - now)
		g["scale"] = float(g["scale"]) * float(e["scale"])

	return grouped.values()


## Who an effect is on, as the HUD prints it: a name, not a player key a person never sees.
func _who_name(who: StringName) -> String:
	if who == &"":
		return "everybody"

	var player = game.player_by_id(who)
	return player.display_name if player != null else String(who)


func describe() -> Dictionary:
	return {"types": types.size(), "effects": effects.size()}
