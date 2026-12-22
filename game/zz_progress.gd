extends Node

const ZzPlayer := preload("zz_player.gd")

## What a player keeps from a map: the numbers this game produces, and what they earn.
##
## [b]The numbers are the ones only this game has.[/b] What a co-operative survival game is
## judged by is not kills alone: it is the friends you picked up, the ones you shoved a leaper off,
## the medkits you spent on somebody else, the maps you finished, the holds you survived. Each is
## declared once, in [method schema], counted as it happens and reported by gs-stats as a DELTA —
## "add one", never "now has forty" — so two servers reporting one player add up rather than
## overwrite.
##
## [b]Achievements are rules over those numbers and nothing else.[/b] gs-achievements never
## hears about a revive; it hears that a number moved, through [GSAchievementStatsLink].
##
## [b]Stand-ins are never counted.[/b] An achievement a bot can earn is noise in every log an
## operator reads, and a stand-in's numbers are no player's numbers.
##
## [b]Server side, and on an offline client — wherever the world is authoritative.[/b]
##
## [b]A player's numbers are filed under a stable per-server key[/b]: [member durable_key_fn]
## supplies it (gs-game's GSGameStatsFeed.key_for); without one the key is the world's id.

const CHANNEL := "zz.progress"

# The numbers

const MAPS_PLAYED := &"zz.maps_played"
## A campaign map finished alive, and a survival hold survived.
const MAPS_WON := &"zz.maps_won"
const HOLDS_SURVIVED := &"zz.holds_survived"
const COMMONS_KILLED := &"zz.commons_killed"
const SPECIALS_KILLED := &"zz.specials_killed"
const BRUTES_KILLED := &"zz.brutes_killed"
const SLEEPERS_KILLED := &"zz.sleepers_killed"
const HEADSHOTS := &"zz.headshots"
## The most commons killed in one map.
const BEST_MAP_KILLS := &"zz.best_map_kills"
## A teammate picked up, freed from a special, and healed with your own medkit.
const REVIVES := &"zz.revives"
const SAVES := &"zz.saves"
const TEAM_HEALS := &"zz.team_heals"
const BOXES_OPENED := &"zz.boxes_opened"
const DOWNS := &"zz.downs"
const DEATHS := &"zz.deaths"
## The published skill figure the site orders by (gs-stats' GSStatsRank).
const RANK_SCORE := &"rank_score"
## Lifetime points, scored by gs-stats' GSStatsPoints from the events the game reports.
const POINTS := &"zz.points"

## Seconds a person has been in the game, lifetime. Not a schema stat (nothing shows it): it is
## kept on the achievements' progress with [method GSAchievementTracker.set_value], which files
## any id, so team damage can tell a new player from a veteran ([method playtime_of]).
const SECONDS_PLAYED := &"zz.seconds_played"

signal earned(player_id: StringName, title: String, points: int)

var stats: GSStatsTracker = null
var achievements: GSAchievementTracker = null
var link: GSAchievementStatsLink = null
## Files hits by zone and penetration; its ids are entity ids.
var feed: GSStatsEventFeed = null
var rank: GSStatsRank = null
## The one points score; amounts live in its source table, the game only reports events.
var points: GSStatsPoints = null
## `func(entity_id) -> StringName`: the survivor an entity is, or empty for a zombie or the world. Set by the game.
var player_of_entity: Callable = Callable()

## The world's own dictionary of players, shared. See [ZzSpectate] for why not a reference to it.
var players: Dictionary = {}

## Players present when this map began. Only they have played it.
var _in_round: Dictionary = {}

## player id -> commons killed this map, for [constant BEST_MAP_KILLS].
var _map_kills: Dictionary = {}

## `func(player_id: StringName) -> String`: the durable key to file this player under, or
## "" for none. Set by the module from gs-platform; see the class note.
var durable_key_fn: Callable = Callable()

## A user:// JSON file the lifetime totals persist in; empty keeps none. Set before [method setup].
var stats_file: String = ""

## World id -> the key their numbers are filed under, and back. Fixed at [method record]'s
## first reading for them.
const PLAYTIME_FLUSH := 30.0
var _playtime_pending: Dictionary = {}
var _keys: Dictionary = {}
## Keys that are only a world id, kept after [method leave] forgets [member _keys].
var _unkept: Dictionary[StringName, bool] = {}
var _ids: Dictionary = {}


# The documents

## Shown on the Tab board by default.
const BOARD_COLUMNS: Array[StringName] = [COMMONS_KILLED, HEADSHOTS, REVIVES, DOWNS]


static func ids() -> Array[StringName]:
	return [
		MAPS_PLAYED, MAPS_WON, HOLDS_SURVIVED, COMMONS_KILLED, SPECIALS_KILLED, BRUTES_KILLED,
		SLEEPERS_KILLED, HEADSHOTS, BEST_MAP_KILLS, REVIVES, SAVES, TEAM_HEALS, BOXES_OPENED,
		DOWNS, DEATHS,
	]


## Every number, once. [b]`publish` on the ones a player page would show[/b].
static func schema() -> GSStatsSchema:
	var out := GSStatsSchema.new()
	_add(out, MAPS_PLAYED, GSStatsDef.Kind.COUNTER, "Maps played", "maps", false)
	_add(out, MAPS_WON, GSStatsDef.Kind.COUNTER, "Maps finished", "maps", true)
	_add(out, HOLDS_SURVIVED, GSStatsDef.Kind.COUNTER, "Holds survived", "maps", true)
	_add(out, COMMONS_KILLED, GSStatsDef.Kind.COUNTER, "Infected killed", "kills", true)
	_add(out, SPECIALS_KILLED, GSStatsDef.Kind.COUNTER, "Specials killed", "kills", true)
	_add(out, BRUTES_KILLED, GSStatsDef.Kind.COUNTER, "Brutes killed", "kills", true)
	_add(out, SLEEPERS_KILLED, GSStatsDef.Kind.COUNTER, "Sleepers killed", "kills", true)
	_add(out, HEADSHOTS, GSStatsDef.Kind.COUNTER, "Headshot kills", "kills", true)
	_add(out, BEST_MAP_KILLS, GSStatsDef.Kind.BEST, "Most infected killed in a map", "kills", true)
	_add(out, REVIVES, GSStatsDef.Kind.COUNTER, "Teammates picked up", "revives", true)
	_add(out, SAVES, GSStatsDef.Kind.COUNTER, "Teammates freed", "saves", true)
	_add(out, TEAM_HEALS, GSStatsDef.Kind.COUNTER, "Teammates healed", "heals", true)
	_add(out, BOXES_OPENED, GSStatsDef.Kind.COUNTER, "Boxes opened", "boxes", true)
	_add(out, DOWNS, GSStatsDef.Kind.COUNTER, "Times down", "downs", true)
	_add(out, DEATHS, GSStatsDef.Kind.COUNTER, "Deaths", "deaths", false)
	var _rank := GSStatsRank.declare(out, RANK_SCORE, "Rank score")
	var _points := GSStatsPoints.declare(out, POINTS, "Points")
	var _pen := GSStatsPenetration.declare(out)
	var _zones := GSStatsHitzones.declare(out)
	GSStatsPenetration.declare_walls(out)
	var _shots := GSStatsShots.declare(out)
	return out


static func _add(
	out: GSStatsSchema, id: StringName, kind: GSStatsDef.Kind, display: String,
	unit: String, publish: bool
) -> void:
	var def := GSStatsDef.make(id, kind, display)
	def.unit = unit
	def.publish = publish
	if id in BOARD_COLUMNS:
		def.column = "default"
	out.stats.append(def)


## The site boards over these numbers. Each holds a person's best visit; bots and people with no durable key are on none.
const BOARD_ROWS := [
	{"key": "zz.commons_killed", "stat": COMMONS_KILLED, "name": "Horde breaker", "description": "Infected killed in one visit.", "unit": "kills"},
	{"key": "zz.specials_killed", "stat": SPECIALS_KILLED, "name": "Specialist", "description": "Special infected killed in one visit.", "unit": "kills"},
	{"key": "zz.brutes_killed", "stat": BRUTES_KILLED, "name": "Brute slayer", "description": "Brutes killed in one visit.", "unit": "kills"},
	{"key": "zz.maps_won", "stat": MAPS_WON, "name": "Survivor", "description": "Maps finished in one visit.", "unit": "maps"},
	{"key": "zz.saves", "stat": SAVES, "name": "Guardian", "description": "Teammates freed in one visit.", "unit": "saves"},
]
# By path: a gs-stats from before boards has no such file.
const BOARDS_SCRIPT := "res://addons/gs_stats/runtime/gs_stats_boards.gd"


## For gs-leaderboard's export_site_defs; null without the addons.
static func boards() -> Variant:
	return load(BOARDS_SCRIPT).definitions(BOARD_ROWS) if ResourceLoader.exists(BOARDS_SCRIPT) else null


## What a player can earn, as rules over [method schema]'s numbers.
##
## [b]Every stat read here is one [method schema] declares and this file records[/b] — an
## achievement over a stat nothing reports never unlocks and nothing errors.
static func catalogue() -> GSAchievementCatalogue:
	var made: Array[GSAchievement] = []

	made.append(_sum(&"zz.first_blood", "Still Breathing", COMMONS_KILLED, 1.0, 5,
		"Kill an infected.", &"zz.killer", 1))
	made.append(_sum(&"zz.exterminator", "Exterminator", COMMONS_KILLED, 1000.0, 30,
		"Kill a thousand infected.", &"zz.killer", 2))
	made.append(_sum(&"zz.special_ops", "Special Ops", SPECIALS_KILLED, 50.0, 20,
		"Kill fifty special infected."))
	made.append(_sum(&"zz.giant_slayer", "Giant Slayer", BRUTES_KILLED, 1.0, 25,
		"Be there when a brute goes down."))
	made.append(_sum(&"zz.marksman", "Dead Eye", HEADSHOTS, 250.0, 20,
		"Kill 250 infected with a headshot."))
	made.append(_sum(&"zz.medic", "Field Medic", TEAM_HEALS, 10.0, 15,
		"Heal ten teammates with your own medkit."))
	made.append(_sum(&"zz.lifeline", "Lifeline", REVIVES, 25.0, 20,
		"Pick up twenty-five downed teammates."))
	made.append(_sum(&"zz.bodyguard", "Bodyguard", SAVES, 25.0, 20,
		"Free twenty-five teammates from specials."))
	made.append(_sum(&"zz.gambler", "Gambler", BOXES_OPENED, 50.0, 15,
		"Open fifty boxes."))
	made.append(_sum(&"zz.survivor", "Survivor", MAPS_WON, 10.0, 25,
		"Finish ten maps."))
	made.append(_sum(&"zz.holdout", "Holdout", HOLDS_SURVIVED, 1.0, 20,
		"Survive a hold to the end."))

	# A BEST: a hundred in one map, not a hundred over a career.
	var rampage := GSAchievement.make(&"zz.rampage", "Rampage", [
		GSAchievementRule.make(
			BEST_MAP_KILLS, 100.0, GSAchievementRule.Op.AT_LEAST,
			GSAchievementRule.Merge.HIGHEST
		),
	])
	rampage.description = "Kill a hundred infected in one map."
	rampage.points = 25
	made.append(rampage)

	# Secret: for leaving her alone, and failing to.
	var crying := _sum(&"zz.should_have_left_her", "Should Have Left Her Alone", SLEEPERS_KILLED, 1.0, 10,
		"Kill a sleeper.")
	crying.secret = true
	made.append(crying)

	var out := GSAchievementCatalogue.new()
	out.achievements = made
	return out


static func _sum(
	id: StringName, title: String, stat: StringName, target: float, points: int,
	description: String, series: StringName = &"", tier: int = 0
) -> GSAchievement:
	var out := GSAchievement.make(id, title, [
		GSAchievementRule.make(
			stat, target, GSAchievementRule.Op.AT_LEAST, GSAchievementRule.Merge.SUM
		),
	])
	out.description = description
	out.points = points
	out.series = series
	out.tier = tier
	return out


# Building

## [param directory] empty keeps achievement progress in memory; see
## [member ZzConfig.progress_directory]. [param report] is [member ZzConfig.report_progress].
## Seconds between stats flushes to the backbone once reporting is on.
const REPORT_INTERVAL := 60.0

var _report_timer: Timer


## Turns the backbone report on or off at run time (cvar zz_report_progress); the cvar is registered after this tracker is built, so setup() alone cannot see it.
func set_reporting(on: bool) -> GSResult:
	if stats == null:
		return GSResult.fail(GSError.CODE_STATE, "There is no stats tracker.")

	if achievements != null:
		achievements.report_to_backbone = on

	if not on:
		stats.report_to_backbone = false
		return GSResult.success(false)

	stats.report_to_backbone = true
	stats.define_on_start = true

	if not stats.reporter.is_available():
		stats.report_to_backbone = false
		GSLog.warn("zz.progress", "stats reporting needs a backbone client with STATS_WRITE; staying off")
		return GSResult.fail(GSError.CODE_STATE, "No backbone client to report stats through.")

	if _report_timer == null:
		_report_timer = Timer.new()
		_report_timer.name = "StatsReportTimer"
		_report_timer.wait_time = REPORT_INTERVAL
		_report_timer.autostart = true
		_report_timer.timeout.connect(func() -> void: stats.flush())
		add_child(_report_timer)

	return GSResult.success(true)


func setup(directory: String, report: bool) -> GSResult:
	stats = GSStatsTracker.new()
	stats.name = "Stats"
	stats.schema = schema()
	stats.report_to_backbone = report
	stats.define_on_start = report
	# Before add_child, so the tracker's flush timer also writes the store.
	if stats_file != "":
		stats.store = GSStatsStoreFile.new(stats_file)
	add_child(stats)

	if ResourceLoader.exists(BOARDS_SCRIPT):
		var site_boards: GDScript = load(BOARDS_SCRIPT)
		site_boards.attach(stats, BOARD_ROWS, func(k: StringName) -> bool: return not _unkept.has(k))

	var counted := stats.start()

	if not counted.ok:
		return counted.wrap("zombiezone stats")

	_build_feed()

	achievements = GSAchievementTracker.new()
	achievements.name = "Achievements"
	achievements.catalogue = catalogue()
	achievements.report_to_backbone = report
	# Not published: a server and a client in one process — every suite here — would fight
	# over one registry name, and the link below is handed the tracker directly.
	achievements.register_as = &""

	if directory != "":
		var file_store := GSAchievementStoreFile.new()
		file_store.directory = directory
		achievements.store = file_store
	else:
		achievements.store = GSAchievementStoreMemory.new()

	add_child(achievements)

	var awarded := achievements.start()

	if not awarded.ok:
		return awarded.wrap("zombiezone achievements")

	achievements.unlocked.connect(_on_unlocked)

	link = GSAchievementStatsLink.new()
	link.name = "StatsLink"
	link.tracker = achievements
	link.stats = stats
	add_child(link)

	return link.start().wrap("zombiezone's stats-to-achievements link")


func _build_feed() -> void:
	feed = GSStatsEventFeed.new(stats)
	feed.key_of = func(id: Variant) -> StringName:
		var who: StringName = player_of_entity.call(id) if player_of_entity.is_valid() else StringName(str(id))
		if who == &"":
			return StringName("npc:%s" % str(id))
		var body: ZzPlayer = players.get(who)
		return _begin_for(who, body) if body != null and not body.is_bot else &""
	points = GSStatsPoints.new()
	points.stat_id = POINTS
	# A kill pays 10 times its weight (common 1, special 5, brute 25, as the survivor's in-game points); a rescue is an objective.
	points.sources = {GSStatsPoints.SOURCE_KILL: 10, GSStatsPoints.SOURCE_HEADSHOT: 5, GSStatsPoints.SOURCE_OBJECTIVE: 50}
	points.record_fn = func(who: Variant, stat: StringName, value: float) -> void: record(StringName(who), stat, value)
	rank = GSStatsRank.new()
	rank.stat_id = RANK_SCORE
	rank.terms = [
		{"stat": String(COMMONS_KILLED), "weight": 0.1},
		{"stat": String(SPECIALS_KILLED), "weight": 1.0},
		{"stat": String(HEADSHOTS), "weight": 0.25},
		{"stat": String(REVIVES), "weight": 1.0},
		{"stat": String(SAVES), "weight": 1.0},
		{"stat": String(DEATHS), "weight": -0.5},
	]
	rank.record_fn = func(who: Variant, stat: StringName, value: float) -> void: record(who, stat, value)
	rank.key_fn = func(who: Variant) -> StringName: return _key(StringName(who))


## Every wall a resolved shot crossed, for the site's Penetration cost panel (the shape is gs-stats').
func report_shot(shot: GSShot) -> void:
	if feed != null and stats != null:
		var _walls := GSStatsDamage.report_shot(feed, shot)


## Files a survivor's landed hit by body zone and penetration (shots by anybody else are refused by the feed).
func on_damage(damage: GSDamage) -> void:
	if feed != null and damage.health_lost > 0.0:
		var _n := GSStatsDamage.report(feed, damage)


## Republishes [param player_id]'s rank score from this session's numbers.
func publish_rank(player_id: StringName) -> void:
	var body: ZzPlayer = players.get(player_id)
	if rank == null or stats == null or body == null or body.is_bot:
		return
	var _s := rank.publish_lifetime(player_id, stats.session_values(_begin_for(player_id, body)), stats.schema)


# Counting

## Files one reading for one person, and starts counting for them the first time.
##
## [b]Begun lazily, on the first number, and that is what keeps stand-ins out.[/b] A player
## is added to the world before a bridge or a client marks them a stand-in, so a check at
## join time would see every bot as a person; by the time anything is worth counting, the
## flag is set. The memory and file stores load synchronously, so the achievement tracker
## has them before the reading that follows.
func record(player_id: StringName, stat: StringName, value: float = 1.0) -> void:
	if stats == null:
		return

	var body: ZzPlayer = players.get(player_id)

	if body == null or body.is_bot:
		return

	var key := _begin_for(player_id, body)

	var filed := stats.record(key, stat, value)

	if not filed.ok:
		# WARN: a number a player earned that nobody will ever see. It is a schema or a key
		# that is wrong, and it only ever happens for a reason worth looking at.
		GSLog.warn(CHANNEL, "a reading was refused", {
			"player": String(player_id), "stat": String(stat), "why": filed.error.message,
		})


## Starts counting for a person the first time something is filed for them; returns their key.
func _begin_for(player_id: StringName, body: ZzPlayer) -> StringName:
	var key := _key(player_id)

	if not stats.has_player(key):
		stats.begin(key, body.display_name)
		_begin(key)
		# Before the session's first flush, or the flushed figures would count twice. The file store answers without suspending.
		if stats.store != null and rank != null:
			rank.load_baseline(stats.store, player_id)

	return key


## Adds [param seconds] to a person's lifetime playtime. Held in memory and written to the
## progress every [constant PLAYTIME_FLUSH] s, because the tracker marks a save each time.
func add_playtime(player_id: StringName, seconds: float) -> void:
	var body: ZzPlayer = players.get(player_id)

	if stats == null or achievements == null or body == null or body.is_bot:
		return

	var pending: float = float(_playtime_pending.get(player_id, 0.0)) + seconds
	_playtime_pending[player_id] = pending

	if pending < PLAYTIME_FLUSH:
		return

	var key := _begin_for(player_id, body)
	var held := achievements.progress_of(String(key))

	if held == null:
		return

	_playtime_pending[player_id] = 0.0
	var _set := achievements.set_value(String(key), SECONDS_PLAYED, held.value_of(SECONDS_PLAYED) + pending)


## Lifetime seconds played, as of the last flush plus what is waiting to be written; 0 for a
## person not loaded yet (a new player until proven otherwise, which is the safe way round).
func playtime_of(player_id: StringName) -> float:
	if achievements == null:
		return 0.0

	var held := achievements.progress_of(String(_keys.get(player_id, player_id)))
	return (held.value_of(SECONDS_PLAYED) if held != null else 0.0) + float(_playtime_pending.get(player_id, 0.0))


## [member stats] key for a player id, for the shared stats board.
func key_of(player_id: StringName) -> StringName:
	return _key(player_id)


## The key a player's numbers are filed under. Asked of [member durable_key_fn] once, then
## remembered; see the class note.
func _key(player_id: StringName) -> StringName:
	if _keys.has(player_id):
		return _keys[player_id]

	var key := player_id

	if durable_key_fn.is_valid():
		var durable := str(durable_key_fn.call(player_id))

		if durable != "":
			key = StringName(durable)

	_keys[player_id] = key
	_ids[key] = player_id

	if key == player_id:
		_unkept[key] = true

	return key


## Loads somebody's lifetime progress. A statement call, never assigned: the tracker's
## `begin` is a coroutine, and this is the family's pattern for starting one from code that
## is not — `await` inside, a bare call outside.
func _begin(player_id: StringName) -> void:
	var began: GSResult = await achievements.begin(String(player_id))

	if not began.ok:
		# WARN: this player will earn nothing this session, and they will not be told why.
		GSLog.warn(CHANNEL, "achievement progress could not be loaded", {
			"player": String(player_id), "why": began.error.message,
		})


## Saves somebody's progress as they go. See [method _begin].
func _end(player_id: StringName) -> void:
	var ended: GSResult = await achievements.end(String(player_id))

	if not ended.ok:
		GSLog.warn(CHANNEL, "achievement progress could not be saved", {
			"player": String(player_id), "why": ended.error.message,
		})


func _flush_playtime(player_id: StringName) -> void:
	var pending := float(_playtime_pending.get(player_id, 0.0))

	if pending <= 0.0 or achievements == null:
		return

	var held := achievements.progress_of(String(_keys.get(player_id, player_id)))

	if held != null:
		var _set := achievements.set_value(String(_keys.get(player_id, player_id)), SECONDS_PLAYED, held.value_of(SECONDS_PLAYED) + pending)


## Stops counting for somebody who left, and saves what they earned.
func leave(player_id: StringName) -> void:
	_flush_playtime(player_id)
	_playtime_pending.erase(player_id)
	_in_round.erase(player_id)
	_map_kills.erase(player_id)

	if points != null:
		points.forget(player_id)

	var key: StringName = _keys.get(player_id, player_id)
	_keys.erase(player_id)
	_ids.erase(key)

	if stats == null or not stats.has_player(key):
		return

	var _values := stats.end(key)
	link.forget(String(key))
	_end(key)


func session_values(player_id: StringName) -> GSStatsValues:
	return stats.session_values(_keys.get(player_id, player_id)) \
		if stats != null else GSStatsValues.new()


## The key [param player_id]'s numbers are filed under. For a console command and a suite.
func filed_under(player_id: StringName) -> StringName:
	return _keys.get(player_id, player_id)


# What the world reports

func on_round_began() -> void:
	_in_round.clear()
	_map_kills.clear()

	for id: StringName in players:
		_in_round[id] = true


## A map ended, won or lost.
func on_round_over(_won: bool) -> void:
	for id: StringName in _in_round.keys():
		if not players.has(id):
			continue

		record(id, MAPS_PLAYED)

		var kills := int(_map_kills.get(id, 0))

		if kills > 0:
			record(id, BEST_MAP_KILLS, float(kills))

	_in_round.clear()
	_map_kills.clear()


## Somebody alive at the end of a won map.
func on_survived(player_id: StringName, hold: bool) -> void:
	record(player_id, HOLDS_SURVIVED if hold else MAPS_WON)


func on_zombie_killed(player_id: StringName, kind: StringName, headshot: bool) -> void:
	if points != null:
		var weight := 1.0 if kind == &"common" or kind == &"sleeper" else (25.0 if kind == &"brute" else 5.0)
		var _got := points.award(player_id, GSStatsPoints.SOURCE_KILL, weight)

		if headshot:
			var _bonus := points.award(player_id, GSStatsPoints.SOURCE_HEADSHOT)

	match kind:
		&"common":
			record(player_id, COMMONS_KILLED)
			_map_kills[player_id] = int(_map_kills.get(player_id, 0)) + 1
		&"brute":
			record(player_id, BRUTES_KILLED)
			record(player_id, SPECIALS_KILLED)
		&"sleeper":
			record(player_id, SLEEPERS_KILLED)
		_:
			record(player_id, SPECIALS_KILLED)

	if headshot:
		record(player_id, HEADSHOTS)

	publish_rank(player_id)


func on_revived(by: StringName) -> void:
	_award_rescue(by)
	record(by, REVIVES)


func _award_rescue(by: StringName) -> void:
	if points != null:
		var _got := points.award(by, GSStatsPoints.SOURCE_OBJECTIVE)


func on_saved(by: StringName) -> void:
	_award_rescue(by)
	record(by, SAVES)


func on_healed(healer: StringName, who: StringName) -> void:
	if healer != who:
		record(healer, TEAM_HEALS)


func on_box(player_id: StringName) -> void:
	record(player_id, BOXES_OPENED)


func on_downed(player_id: StringName) -> void:
	record(player_id, DOWNS)


func on_died(player_id: StringName) -> void:
	record(player_id, DEATHS)
	publish_rank(player_id)


func _on_unlocked(player: String, achievement: GSAchievement) -> void:
	# INFO: what an admin keeps. "I did the thing and was not told" is answered here.
	GSLog.info(CHANNEL, "an achievement was unlocked", {
		"player": player, "achievement": String(achievement.id), "points": achievement.points,
	})
	# Back to the world's id: the world tells the player, and the world knows them by that.
	earned.emit(_ids.get(StringName(player), StringName(player)),
		achievement.display_name, achievement.points)


func describe() -> Dictionary:
	return {
		"tracking": stats.players().size() if stats != null else 0,
		"in_round": _in_round.size(),
		"achievements": achievements.catalogue.size() if achievements != null else 0,
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()

	if stats != null:
		out.append_array(stats.describe_lines())

	if achievements != null:
		out.append_array(achievements.describe_lines())

	return out
