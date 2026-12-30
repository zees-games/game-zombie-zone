extends RefCounted
## Reads the rules of a box type out of its document, when the box file or a profile is loaded.

const POLARITIES: Array[String] = ["positive", "negative", "mixed"]
const IMPACTS: Array[String] = ["self", "radius", "everyone", "game"]
const MODES: Array[String] = ["instant", "seconds", "round"]


## The schema half of a box: polarity, impact, radius, stacks, max_stacks, duration, survives_round
## and params, defaulted and checked. A bad enum refuses the file, naming the box.
static func parse_schema(box: Dictionary, id: StringName) -> GSResult: # perf-lint: allow untyped_array a box document as JSON gives it
	var polarity := str(box.get("polarity", "mixed"))  # perf-lint: allow all a box event, not per tick
	var impact := str(box.get("impact", "self"))  # perf-lint: allow all a box event, not per tick

	if not POLARITIES.has(polarity):
		return GSResult.fail(GSError.CODE_INVALID, "Box %s: polarity '%s' is not one of %s." % [id, polarity, ", ".join(POLARITIES)])  # perf-lint: allow all a box event, not per tick

	if not IMPACTS.has(impact):
		return GSResult.fail(GSError.CODE_INVALID, "Box %s: impact '%s' is not one of %s." % [id, impact, ", ".join(IMPACTS)])  # perf-lint: allow all a box event, not per tick

	var raw: Variant = box.get("duration", {})  # perf-lint: allow all a box event, not per tick
	var spec: Dictionary = raw if raw is Dictionary else {}  # perf-lint: allow all a box event, not per tick
	var mode := str(spec.get("mode", "instant"))  # perf-lint: allow all a box event, not per tick

	if not MODES.has(mode):
		return GSResult.fail(GSError.CODE_INVALID, "Box %s: duration mode '%s' is not one of %s." % [id, mode, ", ".join(MODES)])  # perf-lint: allow all a box event, not per tick

	var low := maxf(float(spec.get("min", 0.0)), 0.0)
	var high := maxf(float(spec.get("max", low)), low)

	var params: Dictionary = (box.get("params", {}) as Dictionary).duplicate(true)  # perf-lint: allow all a box event, not per tick
	var reach: Variant = box.get("radius", 0.0)

	if not params.has("radius") and (reach is Array or float(reach) > 0.0):
		params["radius"] = reach

	return GSResult.success({  # perf-lint: allow all a box event, not per tick
		"polarity": polarity,
		"impact": impact,
		"radius": maxf(float((reach as Array)[0] if reach is Array else reach), 0.0),
		"stacks": bool(box.get("stacks", true)),
		"max_stacks": maxi(int(box.get("max_stacks", 99)), 0),
		"duration": {"mode": mode, "min": low, "max": high},  # perf-lint: allow all a box event, not per tick
		"survives_round": bool(box.get("survives_round", false)),
		"params": params,
	})
