extends RefCounted
## The mod-style opening: some survivors turn after a delay and the rest hold. Off by default (`zz_infect_after`).

const CHANNEL := "zz.infection"
## The kind a turned survivor becomes when zz_infect_kind names none the catalogue has.
const FALLBACK_KIND := &"common"

## The turned survivor takes the zombie they became: [ZzPossession] feeds their command to its brain
## ([GSNpcDrive]) until it dies, then they are dead as before. Only the plain walk and swing are
## driven; a special's own ability is not.

var game = null
var clock: float = 0.0
var done: bool = false
var _rules: Object = preload("zz_native.gd").create(&"GSSimZzWaves")
var turned: int = 0
var _rng := RandomNumberGenerator.new()


func _init(p_game: Object) -> void:
	game = p_game
	_rng.seed = int(game.config.seed_value) ^ int(game.round_number) * 977


# native-twin: GSSimZzWaves.infection_tick
func tick(delta: float) -> void:
	_rules.call(&"infection_tick", self, delta)  # perf-lint: allow dynamic_call a native class reached by name


## The one time the timer runs out.
# hot-script: hook the timer ran out
func _strike() -> void:
	_on_strike()


func _on_strike() -> void:
	var c: Object = game.config
	var living: Array = game.survivors().filter(func(p: Object) -> bool: return p.life != p.Life.DEAD)  # perf-lint: allow untyped_array survivors, a few
	# The last human is never turned: a round with nobody left is a wipe, not a mode.
	var count := mini(c.infect_count, living.size() - 1)

	for i in count:
		var pick: int = _rng.randi() % living.size()
		turn(living[pick])
		living.remove_at(pick)

	if turned > 0:
		game.notice.emit("%d of you have turned." % turned)


## Kills [param player] and stands a zombie where they fell, going for the nearest survivor left.
func turn(player: Object) -> void:
	var at: Vector3 = player.feet()
	game._die(player, &"infection", &"infected")
	var kind := StringName(game.config.infect_kind)
	var npc = game.horde.spawner.spawn(kind, at, &"infected")

	# An unknown kind (a typo in zz_infect_kind) falls back to the common, so a turned survivor is never just gone.
	if npc == null and kind != FALLBACK_KIND:
		GSLog.warn(CHANNEL, "unknown zz_infect_kind, turning into a common", {"kind": String(kind)})
		npc = game.horde.spawner.spawn(FALLBACK_KIND, at, &"infected")

	if npc == null:
		GSLog.warn(CHANNEL, "a turned survivor left no zombie", {"kind": String(kind)})
		return

	turned += 1

	# A bot (no command ever heard) keeps an AI zombie.
	if game.possession != null and player.input_move != null:
		game.possession.possess(player, npc)

	var best := &""
	var best_d := INF
	for other: Object in game.survivors():
		if other.life == other.Life.DEAD:
			continue
		var d: float = other.feet().distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = other.player_id

	if npc.brain != null and best != &"":
		npc.brain.call(&"force_target", best)
