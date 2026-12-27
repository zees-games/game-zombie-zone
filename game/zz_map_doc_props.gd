extends RefCounted

## The solid boxes of a map document (`solid_props`) and its props with physics (`phys_props`), checked and put in the canonical one.

const ZzCapsScript := preload("zz_caps.gd")


## Boxes as `[x, y, z, sx, sy, sz, yaw]` (centre, size, degrees about Y), so a server with no world pack collides exactly
## where a client does. Left out of a map that has none. Gives what is wrong, or "".
static func parse_solid(source: Dictionary, doc: Dictionary, floats: Callable) -> String:  # perf-lint: allow untyped_array a map document's JSON
	var boxes: Array = []  # perf-lint: allow untyped_array a JSON list
	for raw: Variant in source.get("solid_props", []):
		if not (raw is Array) or (raw as Array).size() != 7:  # perf-lint: allow untyped_array a JSON list
			return "solid prop %d is not [x, y, z, sx, sy, sz, yaw]" % boxes.size()
		var rec: Array = floats.call(raw, 7)  # perf-lint: allow untyped_array a JSON list
		if rec[3] <= 0.0 or rec[4] <= 0.0 or rec[5] <= 0.0:
			return "solid prop %d has no volume" % boxes.size()
		boxes.append(rec)
	var most := ZzCapsScript.doc_limit("zz_map_solid_props")
	if boxes.size() > most:
		return "%d solid props; the most is %d" % [boxes.size(), most] + ZzCapsScript.lift_hint("zz_map_solid_props")
	if not boxes.is_empty():
		doc["solid_props"] = boxes
	elif int(source.get("solid_props_total", 0)) > 0:
		doc["solid_props_total"] = int(source["solid_props_total"])
	return ""


## After [method parse_solid], whose boxes the rows drop. A row's number is its network id, so none is left out.
static func parse_phys(source: Dictionary, doc: Dictionary) -> String:  # perf-lint: allow untyped_array a map document's JSON
	var solid := (doc.get("solid_props", []) as Array).size()  # perf-lint: allow untyped_array a JSON list
	var rows: Array = []  # perf-lint: allow untyped_array a JSON list
	for raw: Variant in source.get("phys_props", []):
		var why := _parse_fault(raw, solid)
		if why != "":
			return "physics prop %d %s" % [rows.size(), why]
		rows.append(raw)
	if not rows.is_empty():
		doc["phys_props"] = rows
	return ""


static func _parse_fault(raw: Variant, solid: int) -> String:
	if not (raw is Dictionary):
		return "is no row"
	var row: Dictionary = raw  # perf-lint: allow untyped_array a map document's JSON
	if not (row.get("phys") is Dictionary):
		return "has no phys"
	if not (row.get("at") is Array) or (row["at"] as Array).size() != 3:  # perf-lint: allow untyped_array a JSON list
		return "is not at [x, y, z]"
	if not (row.get("drop", []) is Array):  # perf-lint: allow untyped_array a JSON list
		return "has a drop that is no list"
	for d: Variant in row.get("drop", []):
		if not (d is int or d is float) or int(d) < 0 or (solid > 0 and int(d) >= solid):
			return "drops a solid prop the map does not have"
	return ""
