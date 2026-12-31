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
	GSSimZzWaves.strike(self)


func turn(player: Object) -> void:
	GSSimZzWaves.turn(self, player)
