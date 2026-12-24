class_name AbilityCatalog
extends RefCounted


class Result:
	var programs: Dictionary[StringName, AbilityProgram]
	var errors := PackedStringArray()

	func is_valid() -> bool:
		return errors.is_empty()


## The host resolves content paths. The add-on does not search the game's filesystem.
static func load_paths(
	settings: AbilitySettings,
	resolve: Callable,
	physics: SpellPhysicsPort = null,
	supports_by_spell: Dictionary = {}
) -> Result:
	var result := Result.new()
	if settings == null or not settings.is_valid() or not resolve.is_valid():
		result.errors.append("invalid host settings or content resolver")
		return result
	var definitions: Array[SpellDef] = []
	for path in settings.catalogue_paths:
		var definition: Variant = resolve.call(path)
		if not definition is SpellDef:
			result.errors.append("%s: expected a spell definition" % path)
		else:
			definitions.append(definition)
	if not result.is_valid():
		return result
	return compile_all(definitions, settings, physics, supports_by_spell)


static func compile_all(
	definitions: Array[SpellDef],
	settings: AbilitySettings,
	physics: SpellPhysicsPort = null,
	supports_by_spell: Dictionary = {}
) -> Result:
	var result := Result.new()
	if settings == null or not settings.is_valid():
		result.errors.append("invalid host settings")
		return result
	var by_id: Dictionary[StringName, SpellDef] = {}
	for definition in definitions:
		if definition == null or definition.id.is_empty():
			result.errors.append("missing spell definition or ID")
		elif definition.id in by_id:
			result.errors.append("duplicate spell ID %s" % definition.id)
		else:
			by_id[definition.id] = definition
	for id in supports_by_spell:
		if id not in by_id:
			result.errors.append("supports configured for unknown spell ID %s" % id)
	if not result.is_valid():
		return result
	var ids := by_id.keys()
	ids.sort()
	for id in ids:
		var supports: Array[AbilitySupport] = []
		var configured: Variant = supports_by_spell.get(id, [])
		if not configured is Array:
			result.errors.append("%s: expected an array of supports" % id)
			continue
		for support in configured:
			if support is AbilitySupport:
				supports.append(support)
			else:
				result.errors.append("%s: expected an ability support" % id)
		var compiled := AbilityCompiler.compile(by_id[id], settings, by_id, physics, supports)
		if compiled.program != null:
			result.programs[id] = compiled.program
		for error in compiled.errors:
			result.errors.append("%s: %s" % [id, error])
	if not result.is_valid():
		result.programs.clear()
	result.programs.make_read_only()
	return result
