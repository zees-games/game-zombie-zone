extends Node

## The players choose the next map.
##
## [GSVoteDirector] over a [GSVoteListSource] of this server's maps, and the only thing this
## file decides is WHEN: a ballot opens [member open_after_sec] into the LAST round on a map
## ([member due_fn]) and is applied when that round ends, so the next round starts on whatever
## was chosen. Rocking the vote opens one in any round and changes the map at that round's
## end. Everything about the ballot itself (how many options, the counting method, the
## tie-break, nominations, cooldowns) is gs-vote's settings and none of it is restated here;
## [method _rules] only says which of them a few-rounds-per-map game wants by default.
##
## [b]`trigger` is MANUAL, not ROUND_END.[/b] gs-vote's ROUND_END opens a ballot at a round's
## end and applies it at the NEXT round's end, which is a round late. Opening it during the
## last round and applying it at the end (`apply: END_OF_ROUND`) puts the choice on the very
## next round.
##
## [b]Server side only.[/b] A client draws the ballot from the notice [member ballot_fn] sends
## (the client shell's [GSBallotPanel]), and never holds a director: a client that applied a
## result would be deciding what it plays.

const ZzWorkshop := preload("zz_workshop.gd")

const CHANNEL := "zombiezone.vote"

## The key in the running game's descriptor metadata an operator's overrides are read from —
## [code]metadata: map_vote:[/code] in a delivered game's [code]game.yml[/code].
const METADATA_KEY := "map_vote"

## The gs-vote API level at which the director opens a rocked vote itself under MANUAL.
const RTV_OPENS_IN_DIRECTOR_LEVEL := 2

## What the vote command is called: `!vote 2` in chat, `vote 2` in a console.
const COMMAND_NAMES := {"vote": "vote"}

## Seconds into the last round on a map before its ballot opens. Late enough that nobody votes
## while hiding, early enough that a short round still sees it close.
@export var open_after_sec: float = 20.0

## The file a server owner configures the vote in, keyed exactly as [GSVoteRules]. Layered:
## [code]_rules() < game.yml metadata map_vote: < this file < GS_VOTE_* < --vote-*[/code].
## Empty skips the file. [code]{"enabled": false}[/code] turns the vote off and the rotation
## ([code]zz_shuffle_maps[/code]) decides alone.
@export var config_path: String = "user://cfg/zombiezone_vote.json"

## [code]func() -> Array[/code] of [code][id, name][/code] pairs: every map a ballot may
## offer. The host's, because which maps a server plays is the world's to say.
var maps_fn: Callable = Callable()

## [code]func() -> bool[/code]: whether this round is the map's last, and owes a ballot. Unset
## is every round.
var due_fn: Callable = Callable()

## [code]func(id: StringName) -> GSResult[/code]: play this map next.
var apply_fn: Callable = Callable()

## [code]func() -> Array[/code] of voter ids (StringName): the people who may vote. Stand-ins
## are not voters — a ballot they could swing is not the players' choice.
var voters_fn: Callable = Callable()

## Says a line to everybody.
var announce_fn: Callable = Callable()

## Whether a voter is an admin, for gs-vote's admin bypasses.
var is_admin_fn: Callable = Callable()

## [code]func(state: Dictionary)[/code]: the ballot as a client draws it, sent when it changes.
var ballot_fn: Callable = Callable()

## [code]func(voter: StringName) -> Dictionary[/code]: a voter's name and avatar, for the ballot.
var people_fn: Callable = Callable()

## [code]func() -> bool[/code]: whether a round is being played right now — not warmup, not
## between rounds. Handed to gs-vote so [code]time_up: finish_round[/code] holds a change
## only for a round in progress. The host's, because only the match knows.
var round_in_progress_fn: Callable = Callable()

## The content index subscribed maps are read from. Null is gs-core's shared one; a test hands
## its own so it never touches the process's.
var content_index: GSContentIndex = null

var director: GSVoteDirector = null
var source: GSVoteListSource = null
var commands: GSVoteCommands = null

## `() -> Dictionary`: maps.yml's `commands:` block. Unset renames nothing.
var commands_spec_fn: Callable = Callable()

## `(id) -> bool`: maps.yml's active rotation, handed to the source so the pack maps gs-vote merges
## are filtered like the game's own (gs-vote API level 12). Unset, every merged map is offered.
var in_rotation_fn: Callable = Callable()
var feed: GSVoteBallotFeed = null

var _native_rules: Object = preload("zz_native.gd").create(&"GSSimZzRules")

## Seconds since the map in play was built.
var _on_map_sec: float = 0.0

## Whether this map has had its ballot (or been refused one), so it opens once.
var _opened_this_map: bool = false


## Whether a round is being played, as the host's [member round_in_progress_fn] says; true without one. gs-sim reads that
## field itself and asks this only of a class that overrides it.
# hot-script: hook a game may override it: vote_tick.rs reads the field itself when it is stock. Per-tick work here: WRITE IT IN RUST.
func _round_playing() -> bool:
	return not round_in_progress_fn.is_valid() or bool(round_in_progress_fn.call())  # perf-lint: allow dynamic_call the host's own callable, asked of an override only


## Builds the director. Fails when the rules do not validate, never because there are too few
## maps: a server whose catalogue grows on [code]zz_reload[/code] gets a ballot from then on.
func setup() -> GSResult:
	source = GSVoteListSource.new()
	source.label = "maps"
	source.apply_fn = func(id: StringName) -> GSResult:
		return apply_fn.call(id) if apply_fn.is_valid() else GSResult.success(id)
	# A subscribed pack's maps join the ballot in solo only: the index answers for its own session
	# and a server's is online, so a ballot there lists none of them. The game's own ids win.
	source.entries_fn = _own_choices
	source.follow_content(content_index if content_index != null else GSContentIndex.shared(),
		ZzWorkshop.accepted_map_kinds())
	# By name, only where it exists: a delivered pack may run on an older shell gs-vote.
	if "in_rotation_fn" in source:
		source.set(&"in_rotation_fn", in_rotation_fn)
	refresh_maps()

	director = GSVoteDirector.new()
	director.name = "VoteDirector"
	director.rules = configured_rules()
	director.source = source
	director.auto_apply = true
	# The host calls begin() whenever a map is built, which a vote's change is one cause of
	# and an operator's zz_reload or a rotation another; both firing would put one play in the
	# history twice. See GSVoteDirector.begin_on_apply.
	director.begin_on_apply = false
	# The server's tick drives it, not the frame clock.
	director.self_advance = false
	director.round_based = true
	# [b]Set by name, and only where it exists.[/b] A delivered pack runs on the shell's
	# gs-vote, and one older than API 3 has no `round_in_progress_fn`: naming it would fail
	# the pack's parse. There, a finish_round limit in warmup waits out finish_round_max_sec,
	# which is what it did before. Read through this node's own field, so the order the host
	# sets it in does not matter.
	if "round_in_progress_fn" in director:
		director.set(&"round_in_progress_fn", _round_playing)

	# Asked every tick a ballot is open. By instance id: a callable on this object would keep it alive for ever.
	director.player_count_fn = GSSimStatic.of(&"GSSimZzRules", &"voter_count_of").bind(get_instance_id())
	director.voters_fn = GSSimStatic.of(&"GSSimZzRules", &"voters_of").bind(get_instance_id())
	director.is_admin_fn = func(voter: StringName) -> bool:  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		return is_admin_fn.is_valid() and bool(is_admin_fn.call(voter))
	director.announce_fn = func(line: String) -> void:
		if announce_fn.is_valid():
			announce_fn.call(line)

	add_child(director)

	# [b]Rock the vote opens its own ballot from gs-vote API level 2 on[/b]: the director's
	# _on_vote_due opens a rocked vote under MANUAL as under any trigger, and a second
	# start_vote here would only be refused. Below level 2 (an older shell gs-vote under a
	# delivered pack) MANUAL dropped it: the clock expired with reason rtv, the director did
	# nothing, and `!rtv` answered "Rocked. 1 of 1." and nothing happened. Only there does
	# this game open it, connected after the director's own handler. Any round, not only the
	# last on a map (due_fn): rocking is the players asking now.
	if GSAddonApi.build_level("gs_vote") < RTV_OPENS_IN_DIRECTOR_LEVEL:
		director.clock.expired.connect(func(reason: StringName) -> void:
			if reason != GSVoteClock.REASON_RTV or director.is_voting():
				return

			_opened_this_map = true
			var opened := director.start_vote(GSVoteClock.REASON_RTV)

			if not opened.ok:
				GSLog.debug(CHANNEL, "the rocked vote could not open", {"why": opened.error.message})
		)

	director.vote_closed.connect(func(result: GSVoteResult) -> void:
		GSLog.info(CHANNEL, "the map vote closed", {"winner": String(result.winner_id), "votes": result.votes_cast})
	)

	feed = GSVoteBallotFeed.of(director, func(state: Dictionary) -> void:
		if ballot_fn.is_valid():
			ballot_fn.call(state)
	)
	feed.title = "Vote for the next map"
	feed.command = COMMAND_NAMES["vote"]
	feed.people_fn = func(voter: StringName) -> Dictionary:  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
		return people_fn.call(voter) if people_fn.is_valid() else {}

	return GSResult.success(self)


## [method _rules] under the server owner's layers. A layer that does not validate is refused
## whole, with the reason logged, and the defaults stand.
func configured_rules() -> GSVoteRules:
	var rules := _rules()
	var loaded := rules.layer_over_defaults(
		config_path, GSVoteGameSource.running_game_metadata(METADATA_KEY)
	)
	GSLog.result(CHANNEL, "the map vote's rules", loaded)
	return rules


## What a one-map-per-round game wants from gs-vote by default. Every line is a default an
## operator overrides in [member config_path].
func _rules() -> GSVoteRules:
	var rules := GSVoteRules.new()
	# See the class note: opened here, applied at the round's end.
	rules.trigger = GSVoteRules.Trigger.MANUAL
	rules.apply = GSVoteRules.Apply.END_OF_ROUND
	# A rocked vote changes the map at the round's end too. Immediately would take the
	# furniture out from under every prop in the middle of a round.
	rules.rtv_apply = GSVoteRules.Apply.END_OF_ROUND
	# No time limit: a map lasts a few rounds (`zz_rounds_per_map`), and gs-vote's 45-minute
	# default would expire and change it under a round in progress.
	rules.duration_sec = 0.0
	# There is no clock to extend, and "this map again" is a fair thing to want when a
	# server has two.
	rules.include_extend = false
	# Rock the vote from the first round. gs-vote's two minutes keep a long map from being
	# rocked the moment it loads; here they are longer than a round, a rocked vote waits for
	# the round's end anyway (rtv_apply), and the delay made `!rtv` a command that never worked
	# in the round people wanted to leave.
	rules.rtv_delay_sec = 0.0
	# One player is not a vote: alone they change the map from the menu (which does so
	# directly) and an automatic ballot would only crown their own pick.
	rules.min_players_to_vote = 2
	rules.rtv_min_players = 2
	rules.include_current = true
	# Plays, not minutes: two maps with a cooldown of five would offer nothing at all.
	rules.cooldown = 0
	rules.max_options = 5
	rules.vote_duration_sec = 25.0
	rules.method = GSVoteRules.Method.PLURALITY
	rules.tie_break = GSVoteRules.TieBreak.RANDOM
	return rules


## Reads the map list again: on boot, after the delivered maps arrive, and after
## [code]zz_reload[/code]. The module calls it after [code]_add_delivered_maps[/code]: built
## before them, the list held only the built-in practice map, and a list of one never opens
## a ballot.
func refresh_maps() -> void:
	if source == null:
		return

	var _read := source.refresh()


## The game's own maps as choices: what [member GSVoteListSource.entries_fn] reads before every
## ballot, so a map the operator removed leaves it. Subscribed maps are merged on top, never in
## here.
func _own_choices() -> Array:
	var out: Array = []

	if not maps_fn.is_valid():
		return out

	for pair: Variant in maps_fn.call():
		var row: Array = pair
		out.append(GSVoteChoice.of(StringName(str(row[0])), str(row[1])))

	return out


## A map was built: the director starts over on it and the ballot timer restarts.
func note_map(id: StringName) -> void:
	if director == null:
		return

	source.current = id
	director.begin(id)
	_on_map_sec = 0.0
	_opened_this_map = false


## The server woke from hibernation: the map ballot is owed again, from the top.
##
## The director restarts itself ([member GSVoteRules.wake_restart]); this is the half that is
## this game's — the seconds into the map at which the ballot opens.
func note_woke() -> void:
	_on_map_sec = 0.0
	_opened_this_map = false


## A round began: the ballot timer starts again, for the round that might be the map's last.
func note_round_start() -> void:
	_on_map_sec = 0.0
	_opened_this_map = false


## A round ended: a decided map is applied now, so the next round starts on it.
func note_round_end() -> void:
	if director != null:
		var _over := director.note_round_end()


## One tick.
# native-twin: GSSimZzRules.vote_advance
func advance(delta: float) -> void:
	_native_rules.call(&"vote_advance", self, delta)


## The map's one vote.
# hot-script: hook the vote is due
func _open_vote() -> void:
	var opened := director.start_vote(GSVoteClock.REASON_MANUAL)

	if not opened.ok:
		GSLog.debug(CHANNEL, "no map vote this round", {"why": opened.error.message})  # perf-lint: allow alloc a log line, once a vote


func forget_voter(voter: StringName) -> void:
	if director != null:
		director.forget_voter(voter)


func is_voting() -> bool:
	return director != null and director.is_voting()


## gs-vote's commands on [param host]: `vote`, `rtv`, `nominate` and the operator's. Voters
## are the bare session id, the same spelling [member voters_fn] lists — gs-vote's default is
## `u<userid>`, and two spellings of one voter is a player who rocks the vote twice.
func install_commands(host: Object) -> GSResult:
	if director == null:
		return GSResult.fail(GSError.CODE_STATE, "There is no vote to command.")

	commands = GSVoteCommands.new()
	commands.director = director
	commands.names = COMMAND_NAMES.duplicate()
	# maps.yml's `commands:` block, so an operator renames vote and rtv without this game naming
	# any of them. Read on every bind.
	commands.spec_fn = commands_spec_fn
	commands.voter_fn = func(ctx: Object) -> StringName:
		var session: Variant = ctx.get("session")

		if session is Object and (session as Object).get("userid") != null:
			return StringName(str((session as Object).get("userid")))

		return &"console"

	var bound := commands.bind(host)

	if feed != null:
		feed.command = commands.command_name("vote")

	return bound


func describe() -> Dictionary:
	return {
		"maps": source.entries.size() if source != null else 0,
		"open_after_sec": open_after_sec,
		"on_map_sec": snappedf(_on_map_sec, 0.1),
		"director": director.describe() if director != null else {},
	}


func describe_lines() -> PackedStringArray:
	return director.describe_lines() if director != null else PackedStringArray()
