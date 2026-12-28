extends RefCounted

## Weather, time of day, snow cover and wind (sv_weather*, sv_time*, sv_light_level, sv_wind*, cl_weather_particles, cl_snow_cover, cl_wind_volume):
## settings and wiring. The weather itself is gs-sim's GSSimMatchWeather, kept by the game as [code]weather[/code].
## There is no script version: without the library's class the weather is off.

const ZzMap := preload("zz_map.gd")
const NATIVE := &"GSSimMatchWeather"
const ADDON := "res://addons/gs_weather/"
const CLIMATE_SCRIPT := ADDON + "core/gs_weather_climate.gd"
const START_OPTIONS := "res://addons/gs_game/runtime/gs_game_start_options.gd"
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
	"sv_time_of_day": "map",
	"sv_time_cycle_sec": "0",
	"sv_light_level": "1",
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
	"sv_time_of_day": "map (its own light), dawn, day, dusk, night, or an hour 0 to 24.",
	"sv_time_cycle_sec": "Real seconds for a full day and night; 0 = the time stands still.",
	"sv_light_level": "Brightness of the whole level: 1 the map's own, 0.1 very dark, 2 bright.",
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
	if not ClassDB.class_exists(NATIVE) or ClassDB.class_get_integer_constant(NATIVE, &"API") < 2:
		push_error("Weather is off: the gs-sim library is missing or too old (GSSimMatchWeather needs gs-sim API 222).")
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
	game.weather = weather
	host.add_child(weather)
	if game.authoritative:
		game.round_began.connect(func(_number: int, _map_id: StringName) -> void: _on_round(weather, game))
		_on_round(weather, game)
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
		var cvar: GSConVar = add_cvar.call(cvar_name, weather.setting(cvar_name), HELP[cvar_name], GSConVar.FLAG_ARCHIVE | GSConVar.FLAG_NOTIFY)
		cvar.changed.connect(func(_old: String, value: String) -> void: weather.put(cvar_name, value))
		weather.store(cvar_name, cvar.get_string())
	weather.roll(false)


## The climate the map's own data tells, which [code]sv_weather map[/code] picks by at every roll, timed ones too.
static func _on_round(weather: Variant, game: Variant) -> void:
	_tell_climate(weather, game)
	weather.roll(true)


# hot-script: rules once a round, before the roll
static func _tell_climate(weather: Variant, game: Variant) -> void:
	if ResourceLoader.exists(CLIMATE_SCRIPT):
		var doc: Dictionary = game.map_doc  # perf-lint: allow untyped_array a map document is mixed
		var id: String = doc.get("id", "")
		weather.set_climate(load(CLIMATE_SCRIPT).detect(doc, id))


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
