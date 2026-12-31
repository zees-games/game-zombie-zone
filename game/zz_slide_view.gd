extends GSSimZzSlideView


## The slide loop for colliders that name no surface: the map's footstep ground. gs-game's node
## ([code]GSGameSlideSounds[/code]) already follows every survivor, own, remote and bot, off the replicated slide state.
# hot-script: once per map load
static func ground(platform: GSGameClient, audio: GSGameAudio) -> void:
	if platform == null or platform.slide_sounds == null or audio == null or audio.steps == null:
		return
	var slide: Object = platform.slide_sounds.get(&"slide")  # perf-lint: allow dynamic_call once per map
	if slide != null:
		slide.set(&"default_surface", audio.steps.default_surface)  # perf-lint: allow dynamic_call once per map
