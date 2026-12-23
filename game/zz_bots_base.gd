extends RefCounted

const ZzBotLadders := preload("zz_bot_ladders.gd")

const ZzLoot := preload("zz_loot.gd")

const ZzMapDoc := preload("zz_map_doc.gd")

const ZzNetCommand := preload("net/zz_net_command.gd")

const ZzNpcs := preload("zz_npcs.gd")

const ZzPlayer := preload("zz_player.gd")

const ZzUnstick := preload("zz_unstick.gd")

const ZzWeapons := preload("zz_weapons.gd")

## The stand-in survivors: what a server fills a team with, and what a suite plays with. [b]A team-mate, not a turret.[/b] What makes a co-operative stand-in worth having is the same list a person is judged by, in this order: [codeblock] 1. a friend pinned shoot what is on them; shove it off if it is close 2. a friend down go to them and pick them up, unless something is on top of you 3. a threat the most dangerous zombie it can see: a special, then whatever is nearest; a crowd in its face gets shoved 4. itself pills at half health, a medkit when low and nothing is near 5. the team keep
## within a few metres of whoever leads, or walk the route to the end area when nobody human is leading; work the objective [/codeblock] [b]On a survival map the team is a set of posts[/b] (the map's `posts`): each stand-in holds its own, spread over them by seat, fights from it, mends the barricade nearest it when nothing is in sight, and in a breather walks to a cache when it is short of ammunition, a medkit or a proper gun. A dozen stand-ins following one leader round a school was a dozen stand-ins in one corridor and forty windows nobody was at. It walks the zombies' own navigation
## graph (`ZzHorde.nav`), so it goes round a car rather than into it. [b]It aims and shoots like the family's bots[/b]: gs-bot's [GSBotAim], one per stand-in, on the game's [GSBotSettings] (`bot_difficulty` and every `bot_*` setting, the same names as every game's). So its view turns at `bot_turn_rate` rather than snapping, its first shots at a new zombie miss by `bot_aim_error` and settle, and it fires only `bot_reaction` after it first saw that zombie -- a stand-in that turns and fires on the tick a leaper lands is a stand-in a player can tell is a machine.

const CHANNEL := "zz.bots"
## What a stand-in with no memory yet reads: one shared empty one, not a new one a stand-in a tick.
const _NO_MEMORY: Dictionary = {}

## Metres from the eye within which any friend makes a stand-in hold fire, whichever way it aims.
const FRIEND_NEAR := 0.5

## The survivors stand-ins are named after, solo and on a server; past the end of the list
## gs-bot's [GSBotNames] numbers them.
## Twenty-four, because a survival map is built for a dozen or more.
const BOT_NAMES := ["Rook", "Marlow", "Juno", "Hask", "Petra", "Odell", "Sable", "Wren",
	"Cass", "Dmitri", "Ines", "Booker", "Tamsin", "Okafor", "Lupe", "Gideon",
	"Mireille", "Shaw", "Noor", "Vance", "Ottilie", "Rafferty", "Keiko", "Bram"]

## The game (`zz_game.gd`), untyped: it preloads this file.
var game = null

const Lane := preload("zz_survivors_lane.gd")

## The survivors, and which are pinned or down, read once per [method drive]: every stand-in asks, so
## at a hundred of them the list was rebuilt and walked ten thousand times a tick. Null outside a drive.
var _roster: Array[ZzPlayer] = []

var _roster_live := false

## Which survivors are pinned or down, read once per [method drive] beside [member _roster].
var _pinned: Array[ZzPlayer] = []

var _downed: Array[ZzPlayer] = []

## Feet of the humans at the keyboard (up, not watching), read once per drive: they do not move while the stand-ins decide.
var _human_feet := PackedVector3Array()

## [member _roster]'s feet and "up, not watching", index for index, read once per drive: nobody moves while the
## stand-ins decide (a command only lands on the controller), so the team loops read these instead of asking each survivor.
var _roster_feet := PackedVector3Array()

var _roster_standing := PackedByteArray()

## Whether the searches over the team, the pickups and the puddles go to the game's `survivors_lane` in this drive.
var _native_team := false

## player id -> {path, path_at, goal, aim (GSBotAim), now, target_at, stuck_at, stuck_tick}
var _state: Dictionary = {}

var _rng := RandomNumberGenerator.new()

## Whether this tick's command has been aimed at something: walking then must not turn the view
## toward where it is going, or a stand-in fleeing a crowd shoots the way it runs.
var _aiming: bool = false

## Seconds since this stand-in last thought, for its aim's turn.
var _dt: float = 0.0

func _init(p_game: Object) -> void:
	game = p_game
	_rng.seed = 4401

func forget(id: StringName) -> void:
	_state.erase(id)

	if game != null and game.has_method(&"personas"):
		game.personas().release(id)

## A stand-in's aim draws from its own stream, seeded from its id, never from the object.
static func _seed_of(player) -> int:
	return hash(String(player.player_id))

func _memory(player) -> Dictionary:
	if not _state.has(player.player_id):
		_state[player.player_id] = {
			"path": PackedVector3Array(), "path_at": -100.0, "goal": Vector3.INF, "partial": false,
			"aim": GSBotAim.new(_seed_of(player), GSBotSettings.of(game)), "now": NAN,
			"target_at": Vector3.INF, "stuck_at": Vector3.INF, "stuck_time": 0.0, "use_until": -1.0,
		}
		_apply_persona(player.player_id, _state[player.player_id])

	return _state[player.player_id]

## Draws this stand-in's character from the server's pool, and gives it that character's aim when the persona states one.
func _apply_persona(id: StringName, memory: Dictionary) -> void:
	var persona: GSBotPersona = _class_persona(id)
	if persona == null:
		persona = game.personas().assign(id, _rng)
	memory["persona"] = persona
	memory.erase("behave")
	var own := persona.profile_over(GSBotSettings.of(game).profile)
	var settings := GSBotSettings.of(game)

	if own != null:
		settings = GSBotSettings.new()
		settings.profile = own

	memory["aim"] = GSBotAim.new(hash(String(id)), settings)

## The persona this stand-in's class names (`persona:` in its class profile), or null to draw from the pool.
func _class_persona(id: StringName) -> GSBotPersona:
	var player = game.players.get(id) if "players" in game else null
	if player == null or player.class_def == null:
		return null
	var want := str(player.class_def.attributes.get("persona", ""))
	if want == "":
		return null
	for persona: GSBotPersona in game.personas().personas:
		if String(persona.id) == want:
			return persona
	return null

## A persona was added, edited or deleted: every stand-in draws again.
func redraw_personas() -> void:
	for id: StringName in _state:
		_apply_persona(id, _state[id])

## Whether a friend's hitboxes hold the eye with room to spare, not by a hair: the decision to fire is made a tick before
## the shot and both stand-ins keep walking, so an eye near the edge counts as not held and the line test below runs
## (the friendly-fire failure this fixed: docs/comment-notes.md).
func _holds_muzzle(set_node: GSHitboxSet, eye: Vector3) -> bool:
	if not set_node.contains_point(eye):
		return false

	for offset in [Vector3(game.config.bot_muzzle_margin, 0.0, 0.0), Vector3(-game.config.bot_muzzle_margin, 0.0, 0.0),
			Vector3(0.0, 0.0, game.config.bot_muzzle_margin), Vector3(0.0, 0.0, -game.config.bot_muzzle_margin)]:
		if not set_node.contains_point(eye + offset):
			return false

	return true

func _team() -> Array[ZzPlayer]:
	return _roster if _roster_live else game.survivors()

## [param team]'s feet, index for index: the drive's copy, or read now outside a drive.
func _team_feet(team: Array[ZzPlayer]) -> PackedVector3Array:
	if _roster_live:
		return _roster_feet

	var out := PackedVector3Array()
	out.resize(team.size())

	for i in team.size():
		out[i] = team[i].feet()

	return out

## 1 where [param team]'s survivor is up and not watching, index for index: the drive's copy, or read now outside a drive.
func _team_standing(team: Array[ZzPlayer]) -> PackedByteArray:
	if _roster_live:
		return _roster_standing

	var out := PackedByteArray()
	out.resize(team.size())

	for i in team.size():
		out[i] = 1 if team[i].is_up() and not team[i].watching else 0

	return out

## Whether [param player] is one of the stand-ins that go to [param friend], pinned or down. On a survival map only the
## `bot_helpers` nearest standing survivors and anybody within `bot_helper_radius` do (everyone walking over left the
## posts empty and downed the team at one door). Elsewhere the team stays together and all answer.
func _answers(player: ZzPlayer, friend: ZzPlayer) -> bool:
	if not game.is_survival() or game.config.bot_helpers <= 0:
		return true

	var at: Vector3 = friend.feet()
	var mine: float = player.feet().distance_to(at)

	if mine <= game.config.bot_helper_radius:
		return true

	if _native_team:
		return game.survivors_lane.closer(at, mine, player, friend) < game.config.bot_helpers

	var closer := 0

	var team := _team()
	var feet_of := _team_feet(team)

	# Not down, not pinned and alive is up and not pinned (Life is UP, DOWN or DEAD).
	for i in team.size():
		var other := team[i]

		if other == friend or other == player or not other.is_up() or other.is_pinned():
			continue
		if feet_of[i].distance_to(at) < mine:
			closer += 1

	return closer < game.config.bot_helpers

func _pinned_now() -> Array[ZzPlayer]:
	return _pinned if _roster_live else _team()

func _downed_now() -> Array[ZzPlayer]:
	return _downed if _roster_live else _team()

func _pinned_friend(player: ZzPlayer) -> ZzPlayer:
	var best: ZzPlayer = null
	var feet: Vector3 = player.feet()
	var best_gap := INF

	for other in _pinned_now():
		if other != player and other.is_pinned() and other.is_alive():
			var gap: float = other.feet().distance_to(feet)
			if best == null or gap < best_gap:
				best = other
				best_gap = gap

	return best

func _downed_friend(player: ZzPlayer) -> ZzPlayer:
	var best: ZzPlayer = null
	var feet: Vector3 = player.feet()
	var best_gap := INF

	for other in _downed_now():
		if other != player and other.is_down() and not other.is_pinned():
			var gap: float = other.feet().distance_to(feet)
			if gap > 40.0:
				continue
			if best == null or gap < best_gap:
				best = other
				best_gap = gap

	return best
