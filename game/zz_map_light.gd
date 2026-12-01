extends RefCounted

const ZzMapDoc := preload("zz_map_doc.gd")

## The light a map's `environment` describes, as gs-lighting documents and profiles (ZzMap applies it).

## The gs-lighting document a map's `environment` describes: the map's sun at the map's strength (380 times `sun_energy`
## squared), the fill the map's ambient hue taken halfway to neutral and brought up pale, and the fog the map's own
## darkness from 14 m. Source units (metres / 0.01905), as the rig reads them (why each: docs/comment-notes.md).
static func light_document(env_doc: Dictionary) -> Dictionary:
	var sun := ZzMapDoc.colour(env_doc["sun_colour"])
	var horizon := ZzMapDoc.colour(env_doc["sky_horizon"])
	var ambient := ZzMapDoc.colour(env_doc["ambient"])
	var peak := maxf(maxf(ambient.r, ambient.g), maxf(ambient.b, 0.01))
	var fill := Color(ambient.r / peak, ambient.g / peak, ambient.b / peak).lerp(Color(1.0, 1.0, 1.0), 0.5) * 0.9
	var energy := float(env_doc["sun_energy"])
	var fog := maxf(float(env_doc["fog"]), 0.01)
	var start := 14.0
	var end := start + 2.0 / fog
	var thickest := clampf(fog * 20.0, 0.35, 0.85)
	if env_doc.has("fog_start"):
		# Clear air from a converted day map (ZzMapDoc.environment_from_world): a thin haze far off.
		start = float(env_doc["fog_start"])
		end = maxf(float(env_doc.get("fog_end", start * 10.0)), start + 1.0)
		thickest = 0.25
	return {
		"sun": {
			"colour": [sun.r, sun.g, sun.b],
			"brightness": 380.0 * energy * energy,
			"spread_degrees": 1.0,
			"ambient_colour": [fill.r, fill.g, fill.b],
		},
		"fog": {
			"enabled": true,
			"colour": [horizon.r, horizon.g, horizon.b],
			"start": start / 0.01905,
			"end": end / 0.01905,
			"max_density": thickest,
		},
	}

## What this machine draws of a map's light: gs-lighting's `painted()` (API level 3) with the map's ambient and fill.
## Shadows stay on in the browser, unlike `web()`. The ambient is the map's `ambient_energy` times [constant AMBIENT] of
## `painted()`'s and the fill times [constant FILL], chosen from rendered frames (why: docs/comment-notes.md).
const AMBIENT := 3.4

const FILL := 2.4

static func light_profile(ambient_energy: float = 0.5) -> GSLightProfile:
	var p := GSLightProfile.painted()
	p.sun_shadows = true
	# Past 60 m the sun draws no shadow: a world chunk is one caster the size of a street.
	p.sun_shadow_distance = 60.0
	# Softer edges than Godot's 1.0 (gs-lighting API 11; the rig applies it to the sun).
	p.sun_shadow_blur = 1.5
	p.ambient_energy *= ambient_energy * AMBIENT
	p.fill_energy *= ambient_energy * FILL
	# Less contrast than painted()'s 1.12: the grade pivots at mid grey, and dark props and
	# zombies in shade went to black at 1.12.
	p.contrast = 1.04
	# Glow only from what is brighter than white (the lamps, the fires), not from every
	# pale wall.
	p.glow_threshold = 1.0
	return p
