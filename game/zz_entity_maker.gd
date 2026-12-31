extends GSMapEntity

## env_entity_maker: ForceSpawn runs the named point_template; the game places what the copies are.


func _input(p_io: RefCounted, name: String, _param: String, activator: Variant, _caller: Variant) -> bool:
	return GSSimZzTick.entity_maker(self, p_io, name, activator)
