class_name Spells
extends RefCounted

var world: World
var ports: SpellPorts
var settings: AbilitySettings
var match_seed: int
var casts: SpellCastRunner


## Bind a world. Register the authority cast group now if the world is ready.
static func install(
	gecs_world: World, host: SpellPorts, config: AbilitySettings, seed: int
) -> Spells:
	if gecs_world == null or host == null or config == null or not config.is_valid():
		return null
	var binding := Spells.new()
	binding.world = gecs_world
	binding.ports = host
	binding.settings = config
	binding.match_seed = seed
	binding.casts = SpellCastRunner.new(host, seed)
	if gecs_world.is_node_ready() and not binding.register_cast_group():
		return null
	return binding


## Call after World.ready if install bound an off-tree world.
func register_cast_group() -> bool:
	if not is_instance_valid(world) or not world.is_node_ready():
		return false
	for system: System in world.systems_by_group.get(S_SpellCasts.GROUP, []):
		if system is S_SpellCasts:
			return system.runner == casts
	var system := S_SpellCasts.new()
	system.runner = casts
	system.ports = ports
	world.add_system(system)
	return true
