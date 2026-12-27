extends RefCounted

## Weather, snow cover and wind (sv_weather*, sv_wind*, cl_weather_particles, cl_snow_cover, cl_wind_volume):
## settings and wiring. The weather itself is gs-sim's GSSimMatchWeather, kept by the game as [code]weather[/code].
## There is no script version: without the library's class the weather is off.

const ZzMap := preload("zz_map.gd")
const NATIVE := &"GSSimMatchWeather"
const ADDON := "res://addons/gs_weather/"
const CLIMATE_SCRIPT := ADDON + "core/gs_weather_climate.gd"
const START_OPTIONS := "res://addons/gs_game/runtime/gs_game_start_options.gd"
## Meta on the weather: sv_weather as asked, and the seed [code]map[/code] last picked with.
const ASKED := &"asked"
const MAP_SEED := &"map_seed"
## A weather's fog colour on a night map: pale snow or grey rain fog would turn the night to day.
const NIGHT_FOG := 0.16
## The shared names of Fatal Contact's ballistics and weather.
const DEFAULTS: Dictionary[String, String] = {
	"sv_weather": "random",
	"sv_weather_intensity": "1",
	"sv_weather_change_sec": "0",
	"sv_weather_seed": "0",
	"sv_wind_speed": "-1",
	"sv_wind_dir": "-1",
	"sv_wind_gust": "-1",
	"sv_wind_random": "1",
}
const HELP: Dictionary[String, String] = {
	"sv_weather": "off, random, map (what suits the map), clear, rain, storm, snow, blizzard or fog.",
	"sv_weather_intensity": "1 the weather as designed, above 1 heavier.",
	"sv_weather_change_sec": "0 = one roll per round, else a new roll this often (seconds).",
	"sv_weather_seed": "0 = a random seed each roll.",
	"sv_wind_speed": "Wind in metres a second; -1 = from the weather roll.",
	"sv_wind_dir": "Degrees clockwise from north the air goes; -1 = from the weather roll.",
	"sv_wind_gust": "Gusts 0..1; -1 = from the weather roll.",
	"sv_wind_random": "1 each round rolls the wind, 0 it stays as first rolled.",
}

static var particles: bool = true
static var snow_cover: bool = true
static var wind_volume: float = 1.0
## The weather that is drawn, which a changed cl_ setting reaches.
static var _live: Variant = null


## Puts the weather under [param host] (a ZzGame) and keeps it as its [code]weather[/code].
static func attach(host: Node3D) -> void:
	if not ResourceLoader.exists(ADDON + "core/gs_weather_random.gd"):
		return
	if not ClassDB.class_exists(NATIVE):
		push_error("Weather is off: the gs-sim library is missing or too old (no GSSimMatchWeather, gs-sim API 147).")
		return
	var game: Variant = host
	var weather: Variant = ClassDB.instantiate(NATIVE)
	weather.name = "Weather"
	weather.configure(host, load(ADDON + "core/gs_weather_random.gd"), load(ADDON + "core/gs_weather_doc.gd"))
	var options: GDScript = load(START_OPTIONS) if ResourceLoader.exists(START_OPTIONS) else null
	for cvar_name: String in DEFAULTS:
		var fallback: String = DEFAULTS[cvar_name]
		var value: String = str(options.call(&"value", cvar_name, fallback)) if options != null else fallback
		weather.declare(cvar_name, fallback, value)
		if cvar_name == "sv_weather":
			weather.set_meta(ASKED, value.to_lower())
	game.weather = weather
	host.add_child(weather)
	if game.authoritative:
		game.round_began.connect(func(_number: int, _map_id: StringName) -> void: _roll(weather, true))
		_roll(weather, true)
	if DisplayServer.get_name() == "headless":
		return
	weather.add_view(load(ADDON + "runtime/gs_weather.gd"), load(ADDON + "runtime/gs_snow_cover.gd"),
		load(ADDON + "runtime/gs_wind_sound.gd"))
	_live = weather
	_on_look_changed()
	game.world_rebuilt.connect(func() -> void: _on_world_rebuilt(weather, game))
	_on_world_rebuilt(weather, game)


## The shared cvars on a server's console, over what the start menu already set.
static func bind_cvars(weather: Variant, add_cvar: Callable) -> void:
	if weather == null:
		return
	for cvar_name: String in DEFAULTS:
		var set_to: String = weather.get_meta(ASKED, DEFAULTS[cvar_name]) if cvar_name == "sv_weather" else weather.setting(cvar_name)
		var cvar: GSConVar = add_cvar.call(cvar_name, set_to, HELP[cvar_name], GSConVar.FLAG_ARCHIVE | GSConVar.FLAG_NOTIFY)
		cvar.changed.connect(func(_old: String, value: String) -> void: _changed(weather, cvar_name, value))
		weather.store(cvar_name, cvar.get_string())
		if cvar_name == "sv_weather":
			weather.set_meta(ASKED, cvar.get_string().to_lower())
	_roll(weather, false)


# hot-script: rules a weather roll is at attach, a new round or a changed cvar, not per tick
static func _changed(weather: Variant, cvar_name: String, value: String) -> void:
	if cvar_name == "sv_weather":
		weather.set_meta(ASKED, value.to_lower())
	if weather.get_meta(ASKED, "") == "map" and (cvar_name == "sv_weather" or cvar_name == "sv_weather_seed"):
		weather.store(cvar_name, value)
		_roll(weather, false)
	else:
		weather.put(cvar_name, value)


# hot-script: rules a weather roll is at attach, a new round or a changed cvar, not per tick
## [code]sv_weather map[/code] is settled here, at a roll: the library knows only kinds, so the authority hands it the one
## the map's climate picks ([code]GSWeatherClimate[/code]). A timed reroll (sv_weather_change_sec) keeps that kind.
static func _roll(weather: Variant, fresh: bool) -> void:
	var game: Variant = weather.get_parent()
	if weather.get_meta(ASKED, "") != "map" or not game.authoritative \
			or not ResourceLoader.exists(CLIMATE_SCRIPT):
		weather.roll(fresh)
		return
	var user_seed: String = weather.setting("sv_weather_seed")
	var weather_seed := user_seed.to_int()
	if weather_seed == 0:
		weather_seed = int(weather.get_meta(MAP_SEED, 0))
		if fresh or weather_seed == 0:
			weather_seed = randi_range(1, 0x7fffffff)
	weather.set_meta(MAP_SEED, weather_seed)
	var climates: GDScript = load(CLIMATE_SCRIPT)
	var id := str(game.map_doc.get("id", ""))  # perf-lint: allow all once a roll
	var climate: StringName = climates.call(&"detect", game.map_doc, id)  # perf-lint: allow dynamic_call once a roll
	var picked: StringName = climates.call(&"resolve", weather_seed, climate)  # perf-lint: allow dynamic_call once a roll
	weather.store("sv_weather", str(picked))  # perf-lint: allow string_build once a roll
	weather.store("sv_weather_seed", str(weather_seed))  # perf-lint: allow string_build once a roll
	weather.roll(fresh)
	weather.store("sv_weather_seed", user_seed)


## The player's cvars at the console's local source.
static func bind_client_cvars(console_source: GSConsoleLocal) -> void:
	if not ResourceLoader.exists(ADDON + "core/gs_weather_random.gd"):
		return
	console_source.add_var(&"cl_weather_particles", "1 draws rain and snow (default 1)",
		func() -> String: return "1" if particles else "0",
		func(v: String) -> void:
			particles = v.to_int() != 0
			_on_look_changed())
	console_source.add_var(&"cl_snow_cover", "1 lets snow settle on the map (default 1)",
		func() -> String: return "1" if snow_cover else "0",
		func(v: String) -> void:
			snow_cover = v.to_int() != 0
			_on_look_changed())
	console_source.add_var(&"cl_wind_volume", "How loud the wind is, 0 off (default 1)",
		func() -> String: return str(wind_volume),
		func(v: String) -> void:
			wind_volume = maxf(v.to_float(), 0.0)
			_on_look_changed())


static func _on_look_changed() -> void:
	if is_instance_valid(_live):
		_live.look(particles, snow_cover, wind_volume)


static func _on_world_rebuilt(weather: Variant, game: Variant) -> void:
	var fog := 1.0
	if game.map_doc.has("environment"):
		var env: Variant = game.map_doc["environment"]
		if env is Dictionary and env.has("sky_top") and env.has("sun_energy") and ZzMap.is_night(env):
			fog = NIGHT_FOG
	weather.set_world(game.map, fog)
