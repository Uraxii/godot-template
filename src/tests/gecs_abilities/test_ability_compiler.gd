## Authors get stable spell programs or diagnostics before the game starts.
extends GutTest


class SnapshotHost:
	extends SpellPhysicsPort

	func capabilities() -> Array[Capability]:
		var capability := Capability.new()
		capability.operation = Operation.SWEEP
		capability.shape = Shape.SPHERE
		return [capability]


func _expect(ok: bool, what: String) -> void:
	assert_true(ok, what)


func _settings(cap := 100) -> AbilitySettings:
	var settings := AbilitySettings.new()
	settings.tick_rate = 37
	settings.max_live_bullets = cap
	settings.max_births_per_tick = cap
	settings.max_segments_per_tick = cap
	settings.max_queries_per_tick = cap
	return settings


func _spell(id: StringName, root: SpellNode = null) -> SpellDef:
	var spell := SpellDef.new()
	spell.id = id
	spell.on_cast = root
	return spell


func _projectile() -> AbilityGraphNode:
	var node := AbilityGraphNode.new()
	node.kind = AbilityGraphNode.Kind.SPAWN_PROJECTILE
	node.tags = [&"missile"]
	node.flight = AbilityFlightSpec.new()
	return node


func test_targetless_graph_has_stable_ids_in_authored_child_order() -> void:
	var sequence := AbilityGraphNode.new()
	var effect := SpellNode.new()
	sequence.children = [effect, effect]
	var spell := _spell(&"pulse", sequence)
	var first := AbilityCatalog.compile_all([spell], _settings())
	var second := AbilityCatalog.compile_all([spell], _settings())
	_expect(first.is_valid() and second.is_valid(), "compiled both targetless definitions")
	var program := first.programs[&"pulse"]
	assert_eq(program.phase_roots, {&"cast": 1})
	assert_eq(program.nodes[0]["children"], [2, 3])
	assert_eq(program.nodes[1]["id"], second.programs[&"pulse"].nodes[1]["id"])
	assert_eq(program.nodes[2]["id"], second.programs[&"pulse"].nodes[2]["id"])
	assert_true(program.nodes[0].is_read_only())
	assert_ne(program.nodes[1]["effect"], effect)


func test_empty_catalog_and_duplicate_spell_ids() -> void:
	assert_true(AbilityCatalog.compile_all([], _settings()).is_valid())
	var catalogue := AbilityCatalog.compile_all([_spell(&"zap"), _spell(&"zap")], _settings())
	assert_eq(catalogue.errors, PackedStringArray(["duplicate spell ID zap"]))
	assert_eq(catalogue.programs.size(), 0)


func test_invalid_inline_loop_and_negative_duration() -> void:
	var repeat := AbilityGraphNode.new()
	repeat.kind = AbilityGraphNode.Kind.REPEAT
	repeat.count = 0
	repeat.children = [repeat]
	var spell := _spell(&"loop", repeat)
	spell.recharge_ticks = -1
	var invalid_duration := AbilityCatalog.compile_all([spell], _settings())
	assert_string_contains(" ".join(invalid_duration.errors), "invalid stock or recharge")
	spell.recharge_ticks = 0
	var result := AbilityCatalog.compile_all([spell], _settings())
	repeat.children.clear()
	assert_string_contains(" ".join(result.errors), "cyclic inline graph")
	assert_string_contains(" ".join(result.errors), "positive bound")


func test_pulse_roots_are_refused_on_spells_that_never_pulse() -> void:
	var spell := _spell(&"heal")
	spell.on_pulse = SpellNode.new()
	spell.activation = SpellActivation.new()
	spell.activation.pulse_ticks = 2
	for kind in [SpellActivation.Kind.INSTANT, SpellActivation.Kind.CAST_TIME]:
		spell.activation.kind = kind
		var refused := AbilityCompiler.compile(spell, _settings(), {})
		assert_eq(
			refused.errors,
			PackedStringArray(["instant and cast-time spells finish before a pulse root can run"])
		)
		assert_null(refused.program)
	for kind in [SpellActivation.Kind.CHANNEL, SpellActivation.Kind.TOGGLE]:
		spell.activation.kind = kind
		assert_not_null(AbilityCompiler.compile(spell, _settings(), {}).program)


func test_linked_recursion_needs_caps_and_compiles_only_for_next_tick() -> void:
	var trigger := AbilityGraphNode.new()
	trigger.kind = AbilityGraphNode.Kind.CAST_SPELL
	trigger.spell_id = &"other"
	var spell := _spell(&"root", trigger)
	var settings := _settings()
	var unknown := AbilityCatalog.compile_all([spell], settings)
	assert_string_contains(" ".join(unknown.errors), "unknown spell ID other")
	trigger.spell_id = spell.id
	var compiled := AbilityCatalog.compile_all([spell], settings)
	assert_true(compiled.is_valid())
	var program := compiled.programs[spell.id]
	assert_true(program.nodes[0]["next_tick"])
	_expect(program.admits_trigger(4, 7, 31), "depth 4, event child 8, root child 32 pass")
	assert_false(program.admits_trigger(5, 0, 0))
	assert_false(program.admits_trigger(1, 8, 0))
	assert_false(program.admits_trigger(1, 0, 32))
	settings.children_per_root = 0
	var uncapped := AbilityCatalog.compile_all([spell], settings)
	assert_string_contains(" ".join(uncapped.errors), "positive depth, per-event and per-root caps")


func test_ordered_supports_transform_copy_before_work_is_validated() -> void:
	var flight := _projectile()
	var spell := _spell(&"bolt", flight)
	var early := AbilitySupport.new()
	early.id = &"a"
	early.count = 2
	var late := AbilitySupport.new()
	late.id = &"z"
	late.count = 3
	var fork := AbilitySupport.new()
	fork.id = &"fork"
	fork.operation = AbilitySupport.Operation.ADD_FORK
	fork.match_tag = &"missile"
	fork.count = 2
	var compiled := AbilityCatalog.compile_all(
		[spell], _settings(9), null, {spell.id: [late, fork, early]}
	)
	assert_true(compiled.is_valid())
	var program := compiled.programs[spell.id]
	assert_eq(program.nodes[0]["count"], 3)
	assert_eq(program.work.live, 9)
	assert_eq(program.work.births, 9)
	assert_eq(flight.count, 1)
	assert_eq(flight.flight.fork_children, 0)
	var over := AbilityCatalog.compile_all(
		[spell], _settings(8), null, {spell.id: [early, late, fork]}
	)
	assert_string_contains(" ".join(over.errors), "exceeds the host")
	fork.match_tag = &"absent"
	var no_match := AbilityCatalog.compile_all([spell], _settings(), null, {spell.id: [fork]})
	assert_string_contains(" ".join(no_match.errors), "required support fork matched zero sites")


func test_equal_priority_supports_use_text_order_regardless_of_insertion() -> void:
	var spell := _spell(&"equal_priority", _projectile())
	var later := AbilitySupport.new()
	later.id = &"zulu"
	later.count = 3
	var earlier := AbilitySupport.new()
	earlier.id = &"alpha"
	earlier.count = 2
	for order in [[later, earlier], [earlier, later]]:
		var supports: Array[AbilitySupport] = []
		supports.assign(order)
		var result := AbilityCompiler.compile(spell, _settings(), {}, null, supports)
		assert_not_null(result.program, "equal-priority supports compile")
		if result.program != null:
			assert_eq(result.program.nodes[0]["count"], 3, "the last text ID wins")
	for index in 16:
		later.id = StringName("zulu_%d" % index)
		earlier.id = StringName("alpha_%d" % index)
		for order in [[later, earlier], [earlier, later]]:
			var supports: Array[AbilitySupport] = []
			supports.assign(order)
			var result := AbilityCompiler.compile(spell, _settings(), {}, null, supports)
			assert_eq(
				result.program.nodes[0]["count"], 3, "the last text ID wins for pair %d" % index
			)


func test_storage_and_exact_physics_features_are_checked() -> void:
	var flight := _projectile()
	var query := AbilityQuerySpec.new()
	query.work_units = 2
	flight.flight.queries_per_segment = [query]
	flight.flight.segments_per_tick = 3
	var spell := _spell(&"bolt", flight)
	var missing := AbilityCatalog.compile_all([spell], _settings())
	assert_string_contains(" ".join(missing.errors), "unsupported physics")
	var port := SnapshotHost.new()
	var packed := AbilityCatalog.compile_all([spell], _settings(), port)
	assert_true(packed.is_valid())
	assert_eq(packed.programs[spell.id].nodes[0]["storage"], AbilityProgram.Storage.PACKED)
	assert_eq(packed.programs[spell.id].work.queries, 6)
	flight.flight.entity_needs = AbilityFlightSpec.EntityNeed.GECS_RELATIONSHIP
	var full := AbilityCatalog.compile_all([spell], _settings(), port)
	assert_eq(full.programs[spell.id].nodes[0]["storage"], AbilityProgram.Storage.FULL_ENTITY)
	assert_eq(full.programs[spell.id].nodes[0]["storage_reasons"], [&"gecs_relationship"])
	flight.flight.require_packed = true
	query.motion = SpellPhysicsPort.Motion.RELATIVE
	var refused := AbilityCatalog.compile_all([spell], _settings(), port)
	assert_string_contains(" ".join(refused.errors), "packed-only")
	assert_string_contains(" ".join(refused.errors), "unsupported physics")


func test_emitter_worst_case_reserves_all_waves_and_motion_segments() -> void:
	var node := _projectile()
	node.kind = AbilityGraphNode.Kind.SPAWN_EMITTER
	node.emitter = SpellEmitterDef.new()
	node.emitter.pattern = SpellPattern.new()
	node.emitter.motion = SpellMotionProgram.new()
	node.emitter.pattern.shots_per_wave = 2
	node.emitter.wave_count = 3
	node.emitter.wave_interval_ticks = 2
	node.emitter.motion.max_segments_per_tick = 4
	var spell := _spell(&"waves", node)
	var compiled := AbilityCatalog.compile_all([spell], _settings(24))
	assert_true(compiled.is_valid())
	assert_eq(compiled.programs[spell.id].work.segments, 24)
	var refused := AbilityCatalog.compile_all([spell], _settings(23))
	assert_string_contains(" ".join(refused.errors), "exceeds the host")
	node.emitter.wave_interval_ticks = 0
	var invalid := AbilityCatalog.compile_all([spell], _settings())
	assert_string_contains(" ".join(invalid.errors), "invalid emitter")


func test_flight_hooks_compile_in_order_and_charge_bounded_contact_work() -> void:
	var flight := _projectile()
	var contact := _projectile()
	flight.flight.on_contact = contact
	var trigger := AbilityGraphNode.new()
	trigger.kind = AbilityGraphNode.Kind.CAST_SPELL
	trigger.spell_id = &"ground"
	flight.flight.on_expire = trigger
	var spell := _spell(&"fireball", flight)
	var definitions: Array[SpellDef] = [spell, _spell(&"ground")]
	var unbounded := AbilityCatalog.compile_all(definitions, _settings())
	assert_string_contains(" ".join(unbounded.errors), "contact bounds")
	flight.flight.max_contacts_per_flight = 2
	var compiled := AbilityCatalog.compile_all(definitions, _settings(3))
	assert_true(compiled.is_valid())
	var program := compiled.programs[spell.id]
	assert_eq(program.nodes[0]["contact_root"], 2)
	assert_eq(program.nodes[0]["expire_root"], 3)
	assert_eq(program.work.live, 3)
	assert_true(program.nodes[2]["next_tick"])


func test_shared_hooks_stop_expanding_at_the_host_flight_limit() -> void:
	var root := _projectile()
	for _depth in 12:
		var parent := _projectile()
		parent.flight.max_contacts_per_flight = 1
		parent.flight.on_contact = root
		parent.flight.on_expire = root
		root = parent
	var result := AbilityCompiler.compile(_spell(&"nested_hooks", root), _settings(6), {})
	assert_eq(result.errors, PackedStringArray(["graph expansion exceeds the host flight cap (6)"]))
	assert_null(result.program)


func test_shared_sequences_stop_expanding_at_the_host_site_limit() -> void:
	var root := AbilityGraphNode.new()
	for _depth in 8:
		var parent := AbilityGraphNode.new()
		for _branch in 8:
			parent.children.append(root)
		root = parent
	var result := AbilityCompiler.compile(_spell(&"fan", root), _settings(), {})
	assert_eq(
		result.errors, PackedStringArray(["graph expansion exceeds the host site cap (1024)"])
	)
	assert_null(result.program)


func test_site_limit_admits_a_graph_of_exactly_that_size() -> void:
	var sequence := AbilityGraphNode.new()
	var effect := SpellNode.new()
	sequence.children = [effect, effect]
	var spell := _spell(&"pair", sequence)
	var settings := _settings(0)
	settings.max_graph_sites = 3
	assert_not_null(AbilityCompiler.compile(spell, settings, {}).program)
	settings.max_graph_sites = 2
	assert_null(AbilityCompiler.compile(spell, settings, {}).program)
	settings.max_graph_sites = 0
	assert_false(settings.is_valid())


func test_overflow_in_worst_case_work_is_rejected() -> void:
	var flight := _projectile()
	flight.flight.fork_children = 2
	flight.flight.fork_generations = 63
	var result := AbilityCatalog.compile_all([_spell(&"overflow", flight)], _settings())
	assert_string_contains(" ".join(result.errors), "authored work exceeds the representable bound")
	assert_eq(result.programs.size(), 0)


func test_catalogue_loader_rejects_non_spell_resource() -> void:
	var path := "user://gecs_catalogue_fixture_%d.tres" % OS.get_process_id()
	var settings := AbilitySettings.new()
	settings.tick_rate = 37
	settings.catalogue_paths = [path]
	var spell := SpellDef.new()
	spell.id = &"fixture"
	assert_eq(ResourceSaver.save(spell, path), OK)
	var valid := _validate(settings)
	assert_true(valid.is_valid())
	assert_true(&"fixture" in valid.programs)
	assert_eq(ResourceSaver.save(Resource.new(), path), OK)
	var invalid := _validate(settings)
	assert_eq(invalid.errors, PackedStringArray(["%s: expected a spell definition" % path]))
	DirAccess.remove_absolute(path)


func _validate(settings: AbilitySettings) -> AbilityCatalog.Result:
	return AbilityCatalog.load_paths(settings, _resolve)


func _resolve(path: String) -> Resource:
	return (
		ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if ResourceLoader.exists(path)
		else null
	)
