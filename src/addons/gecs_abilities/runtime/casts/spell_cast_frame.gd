class_name SpellCastFrame
extends AbilityAuthoring.Exec

var _ports: SpellPorts
var _seed: int
var _site: int
var _tick: int
var _source: SpellTypes.Attribution
var _add_aura: Callable


func setup(
	intent: SpellTypes.CastRequest,
	source: SpellTypes.Attribution,
	ports: SpellPorts,
	seed: int,
	site: int,
	tick: int,
	add_aura_callback: Callable
) -> void:
	request = intent
	_source = source
	attribution = _attribution_copy(source)
	_ports = ports
	_seed = seed
	_site = site
	_tick = tick
	_add_aura = add_aura_callback.bind(intent.holder_id, source.root_id)


func close() -> void:
	_ports = null
	_source = null
	_add_aura = Callable()


func command(effect: SpellPorts.Command) -> SpellPorts.CommandResult:
	if _ports == null or effect == null:
		return SpellPorts.CommandResult.new()
	effect.attribution = _attribution_copy(_source)
	return _ports.apply_command(effect)


func roll(scope_id: int, draw_index: int) -> float:
	if _ports == null:
		return 0.0
	var key := "%d/%d/%d/%d/%d/%d" % [_seed, _source.root_id, _site, scope_id, draw_index, _tick]
	var rng := RandomNumberGenerator.new()
	rng.seed = (int(key.hash()) << 32) | int(key.reverse().hash())
	return rng.randf()


func add_aura(display_key: StringName, duration_ticks: int) -> bool:
	if not _add_aura.is_valid():
		return false
	return _add_aura.call(display_key, duration_ticks)


static func _attribution_copy(source: SpellTypes.Attribution) -> SpellTypes.Attribution:
	var copy := SpellTypes.Attribution.new()
	copy.instigator_id = source.instigator_id
	copy.caster_id = source.caster_id
	copy.owner_id = source.owner_id
	copy.source_ability_id = source.source_ability_id
	copy.source_instance_id = source.source_instance_id
	copy.parent_id = source.parent_id
	copy.root_id = source.root_id
	return copy
