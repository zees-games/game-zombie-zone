extends RefCounted

const ZzConfig := preload("../game/zz_config.gd")
const ZzGame := preload("../game/zz_game.gd")
const ZzNpcs := preload("../game/zz_npcs.gd")

## Test-only helpers: the box set-up and arithmetic of [code]headless_run.gd[/code], and physics props
## (toys) for the practice street, which places none in play. Set
## `ZzCatalogue.practice_toys` before a game starts.
const PRACTICE := [
	{"toy": "football", "at": [2.0, 0.0, -2.0]},
	{"toy": "barrel", "at": [-4.0, 0.0, 12.0]},
	{"toy": "barrel", "at": [-4.8, 0.0, 12.6], "yaw": 40.0},
	{"toy": "tyre", "at": [4.5, 0.0, 33.0], "yaw": 30.0},
]


## Where `kills` of one kind should leave the box count: x the expected number, y its variance.
static func loot_odds(config: ZzConfig, kind: StringName, chance: float, kills: int) -> Vector2:
	var want := chance * kills

	if kind != ZzNpcs.BRUTE:
		return Vector2(want, want)

	# A brute lays the best of `box_brute_bias` draws from the count range, not one box.
	var low := config.box_brute_count_min
	var high := config.box_brute_count_max
	var mean := 0.0
	var square := 0.0

	for j in range(1, high - low + 1):
		var at_least := 1.0 - pow(float(j) / float(high - low + 1), config.box_brute_bias)
		mean += at_least
		square += (2 * j - 1) * at_least

	return Vector2(want * (low + mean), kills * maxf(square - mean * mean, 1.0))


## The Instakill box draws who it lands on: pin the whole team's. Returns `ctx` unchanged.
static func team_instakill(game: ZzGame, ctx: Dictionary) -> Dictionary:
	game.boxes.types[&"instant-kill"]["params"]["impacts"] = ["game"]
	return ctx
