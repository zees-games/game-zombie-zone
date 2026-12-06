extends RefCounted
## What the Zombie Zone visual QA records about the game around a clip frame, so a defect names its own cause.


## What stood in hand while the gun was not drawn, and what was near: a hidden gun is a state, not a number.
static func hidden(client: Object, local: Object, game: Object, feet: Vector3, out: Dictionary) -> void:
	var held = ((client.get("weapons") as Object).get("arsenal") as Object).call("current")
	out["held"] = "none" if held == null else String((held.get("def") as Object).get("id"))
	out["mode"] = int(local.get("controller").get("state").get("mode"))
	var horde = game.get("horde")
	var near := 0
	var npcs: Variant = null if horde == null or horde.get("spawner") == null else horde.get("spawner").call("all_npcs")
	for npc in (npcs if npcs != null else []):
		if is_instance_valid(npc) and npc is Node3D and (npc as Node3D).global_position.distance_to(feet) < 15.0:
			near += 1
	out["npcs_near"] = near
	out["life"] = int(local.get("life"))


## The third-person carry as drawn (style, blends, the closed grip), so a capture shows whether it ran at all.
static func carry(figure: Node, out: Dictionary) -> void:
	var person = figure.get("person") if figure != null else null
	if is_instance_valid(person) and person.get("carry") != null:
		out["carry"] = (person.get("carry") as Object).call("describe")
		out["hold"] = person.get("hold")
