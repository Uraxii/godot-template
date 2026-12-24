class_name AbilityCompiler
extends RefCounted

const MAX_INT := 9223372036854775807
const GRAPH_EXPANSION_ERROR := "graph expansion exceeds the host flight cap (%d)"
const GRAPH_SITE_ERROR := "graph expansion exceeds the host site cap (%d)"
const FLIGHT_NODES := [
	AbilityGraphNode.Kind.SPAWN_PROJECTILE,
	AbilityGraphNode.Kind.SPAWN_EMITTER,
]
const FLOW_NODES := [
	AbilityGraphNode.Kind.SEQUENCE,
	AbilityGraphNode.Kind.REPEAT,
	AbilityGraphNode.Kind.DELAY,
]
const ENTITY_NEEDS := {
	AbilityFlightSpec.EntityNeed.GAME_COMPONENT: &"game_component",
	AbilityFlightSpec.EntityNeed.GECS_RELATIONSHIP: &"gecs_relationship",
	AbilityFlightSpec.EntityNeed.CUSTOM_BODY: &"custom_body",
	AbilityFlightSpec.EntityNeed.NODE_IDENTITY: &"node_identity",
}


class Result:
	var program: AbilityProgram
	var errors := PackedStringArray()


class Site:
	var node: SpellNode
	var children: Array[int]
	var contact_root: int
	var expire_root: int
	var count: int
	var fork_children: int
	var fork_generations: int
	var work := SpellTypes.FlightWork.new()


class FlightExpansion:
	var remaining: int
	var limit: int
	var sites_remaining: int
	var site_limit: int
	var exceeded := false

	func _init(cap: int, site_cap: int) -> void:
		limit = cap
		remaining = cap
		site_limit = site_cap
		sites_remaining = site_cap


static func compile(
	definition: SpellDef,
	settings: AbilitySettings,
	known_ids: Dictionary,
	physics: SpellPhysicsPort = null,
	supports: Array[AbilitySupport] = []
) -> Result:
	var result := Result.new()
	if definition == null or definition.id.is_empty():
		result.errors.append("missing spell ID")
		return result
	if settings == null or not settings.is_valid():
		result.errors.append("invalid host settings")
		return result
	_validate_definition(definition, result)
	if not result.errors.is_empty():
		return result
	var program := AbilityProgram.new()
	_copy_definition(definition, program)
	program.trigger_depth = settings.trigger_depth
	program.children_per_event = settings.children_per_event
	program.children_per_root = settings.children_per_root
	var sites: Array[Site] = []
	var active := {}
	var expansion := FlightExpansion.new(
		mini(
			settings.max_live_bullets,
			mini(settings.max_births_per_tick, settings.max_segments_per_tick)
		),
		settings.max_graph_sites
	)
	var roots: Dictionary[StringName, SpellNode] = {
		&"cast": definition.on_cast,
		&"pulse": definition.on_pulse,
		&"release": definition.on_release,
		&"cancel": definition.on_cancel,
	}
	for phase in roots:
		if roots[phase] != null:
			var index := _collect(roots[phase], sites, active, expansion, result)
			if expansion.exceeded:
				return result
			if index >= 0:
				program.phase_roots[phase] = index + 1
	_apply_supports(sites, supports, result)
	_compile_sites(sites, program, known_ids, physics, result)
	for index in program.phase_roots.values():
		_accumulate(program.work, sites[index - 1].work, 1, result)
	if not settings.can_admit(SpellTypes.FlightWork.new(), program.work):
		result.errors.append(
			"authored flight work exceeds the host live, birth, query or segment cap"
		)
	if result.errors.is_empty():
		program.phase_roots.make_read_only()
		program.nodes.make_read_only()
		result.program = program
	return result


static func _copy_definition(definition: SpellDef, program: AbilityProgram) -> void:
	program.id = definition.id
	program.tags.assign(definition.tags)
	program.tags.make_read_only()
	if definition.activation != null:
		program.activation = (
			definition.activation.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as SpellActivation
		)
	if definition.target_provider != null:
		program.target_provider = (
			definition.target_provider.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
			as SpellTargetProvider
		)
	for check in definition.target_checks:
		program.target_checks.append(
			check.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as SpellTargetCheck
		)
	program.target_checks.make_read_only()
	for cost in definition.costs:
		program.costs.append(cost.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as SpellCost)
	program.costs.make_read_only()
	program.max_stock = definition.max_stock
	program.recharge_ticks = definition.recharge_ticks


static func _validate_definition(definition: SpellDef, result: Result) -> void:
	for cost in definition.costs:
		if cost == null:
			result.errors.append("null cost")
	for check in definition.target_checks:
		if check == null:
			result.errors.append("null target check")
	if (
		definition.max_stock < 0
		or definition.recharge_ticks < 0
		or (definition.max_stock == 0 and definition.recharge_ticks != 0)
	):
		result.errors.append("invalid stock or recharge duration")
	var activation := definition.activation
	if activation == null:
		if definition.on_pulse != null:
			result.errors.append("a pulse root needs an activation with a positive pulse interval")
		return
	if (
		activation.kind not in SpellActivation.Kind.values()
		or activation.windup_ticks < 0
		or activation.pulse_ticks < 0
		or activation.recovery_ticks < 0
		or (definition.on_pulse != null and activation.pulse_ticks == 0)
	):
		result.errors.append("invalid activation kind or duration")
	if (
		definition.on_pulse != null
		and activation.kind in [SpellActivation.Kind.INSTANT, SpellActivation.Kind.CAST_TIME]
	):
		result.errors.append("instant and cast-time spells finish before a pulse root can run")


static func _collect(
	node: SpellNode,
	sites: Array[Site],
	active: Dictionary,
	expansion: FlightExpansion,
	result: Result
) -> int:
	if node == null:
		result.errors.append("null graph child")
		return -1
	if node in active:
		result.errors.append("cyclic inline graph; use a bounded CastSpell edge")
		return -1
	var graph := node as AbilityGraphNode
	if graph != null and graph.kind in FLIGHT_NODES:
		# Each expanded flight needs at least one live row, birth, and segment after supports.
		if expansion.remaining == 0:
			expansion.exceeded = true
			result.errors.append(GRAPH_EXPANSION_ERROR % expansion.limit)
			return -1
		expansion.remaining -= 1
	if expansion.sites_remaining == 0:
		expansion.exceeded = true
		result.errors.append(GRAPH_SITE_ERROR % expansion.site_limit)
		return -1
	expansion.sites_remaining -= 1
	var site := Site.new()
	site.node = node
	var index := sites.size()
	sites.append(site)
	if graph != null:
		_collect_edges(graph, site, sites, active, expansion, result)
		if expansion.exceeded:
			return -1
	return index


static func _collect_edges(
	graph: AbilityGraphNode,
	site: Site,
	sites: Array[Site],
	active: Dictionary,
	expansion: FlightExpansion,
	result: Result
) -> void:
	site.count = graph.count
	if graph.flight != null:
		site.fork_children = graph.flight.fork_children
		site.fork_generations = graph.flight.fork_generations
	active[graph] = true
	for child in graph.children:
		var child_index := _collect(child, sites, active, expansion, result)
		if expansion.exceeded:
			return
		if child_index >= 0:
			site.children.append(child_index + 1)
	if graph.flight != null:
		if graph.flight.on_contact != null:
			var contact := _collect(graph.flight.on_contact, sites, active, expansion, result)
			if expansion.exceeded:
				return
			site.contact_root = contact + 1
		if graph.flight.on_expire != null:
			var expire := _collect(graph.flight.on_expire, sites, active, expansion, result)
			if expansion.exceeded:
				return
			site.expire_root = expire + 1
	active.erase(graph)


static func _apply_supports(
	sites: Array[Site], supports: Array[AbilitySupport], result: Result
) -> void:
	var ordered: Array[AbilitySupport] = []
	var used := {}
	for support in supports:
		if (
			support == null
			or support.id.is_empty()
			or support.id in used
			or support.match_kind not in AbilityGraphNode.Kind.values()
			or support.operation not in AbilitySupport.Operation.values()
			or support.count <= 0
			or (support.operation == AbilitySupport.Operation.ADD_FORK and support.generations <= 0)
		):
			result.errors.append("invalid support or duplicate support ID")
			continue
		used[support.id] = true
		ordered.append(support)
	ordered.sort_custom(_support_before)
	for support in ordered:
		var matches := 0
		for site in sites:
			var graph := site.node as AbilityGraphNode
			if graph == null or graph.kind != support.match_kind:
				continue
			if not support.match_tag.is_empty() and support.match_tag not in graph.tags:
				continue
			if graph.kind not in FLIGHT_NODES:
				continue
			matches += 1
			match support.operation:
				AbilitySupport.Operation.SET_COUNT:
					site.count = support.count
				AbilitySupport.Operation.ADD_FORK:
					site.fork_children = _sum(site.fork_children, support.count, result)
					site.fork_generations = maxi(site.fork_generations, support.generations)
		if matches == 0 and support.required:
			result.errors.append("required support %s matched zero sites" % support.id)


static func _support_before(a: AbilitySupport, b: AbilitySupport) -> bool:
	return a.priority < b.priority if a.priority != b.priority else String(a.id) < String(b.id)


static func _compile_sites(
	sites: Array[Site],
	program: AbilityProgram,
	known: Dictionary,
	physics: SpellPhysicsPort,
	result: Result
) -> void:
	program.nodes.resize(sites.size())
	for index in range(sites.size() - 1, -1, -1):
		var first_error := result.errors.size()
		var site := sites[index]
		var record := {"id": index + 1, "children": site.children}
		site.children.make_read_only()
		var graph := site.node as AbilityGraphNode
		if graph == null:
			var effect := site.node.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
			if effect == null:
				result.errors.append("could not copy custom effect at node %s" % (index + 1))
			record["effect"] = effect
		else:
			record["kind"] = graph.kind
			_compile_graph(graph, site, record, program, known, physics, result)
			var repeats := site.count if graph.kind == AbilityGraphNode.Kind.REPEAT else 1
			for child in site.children:
				_accumulate(site.work, sites[child - 1].work, maxi(0, repeats), result)
			_add_hook_work(graph, site, sites, record, result)
		record.make_read_only()
		program.nodes[index] = record
		for error_index in range(first_error, result.errors.size()):
			result.errors[error_index] = "node %d: %s" % [index + 1, result.errors[error_index]]


static func _compile_graph(
	graph: AbilityGraphNode,
	site: Site,
	record: Dictionary,
	program: AbilityProgram,
	known: Dictionary,
	physics: SpellPhysicsPort,
	result: Result
) -> void:
	if graph.kind not in FLOW_NODES and not graph.children.is_empty():
		result.errors.append("only flow nodes accept inline children")
	if graph.flight != null and graph.kind not in FLIGHT_NODES:
		result.errors.append("only projectile and emitter nodes accept flight specs")
	if graph.delay_ticks < 0:
		result.errors.append("negative delay")
	match graph.kind:
		AbilityGraphNode.Kind.SEQUENCE:
			pass
		AbilityGraphNode.Kind.REPEAT, AbilityGraphNode.Kind.DELAY:
			if graph.children.size() != 1 or site.count <= 0:
				result.errors.append("repeat and delay need one child and a positive bound")
			if graph.kind == AbilityGraphNode.Kind.DELAY and graph.delay_ticks == 0:
				result.errors.append("delay must advance at least one tick")
			record["count"] = site.count
			record["delay_ticks"] = graph.delay_ticks
		AbilityGraphNode.Kind.CAST_SPELL:
			if graph.spell_id.is_empty() or graph.spell_id not in known:
				result.errors.append("unknown spell ID %s" % graph.spell_id)
			if not program.admits_trigger(1, 0, 0):
				result.errors.append("CastSpell needs positive depth, per-event and per-root caps")
			record["spell_id"] = graph.spell_id
			record["next_tick"] = true
		AbilityGraphNode.Kind.SPAWN_PROJECTILE, AbilityGraphNode.Kind.SPAWN_EMITTER:
			_compile_flight(graph, site, record, physics, result)
		_:
			result.errors.append("unknown graph node kind")


static func _compile_flight(
	graph: AbilityGraphNode,
	site: Site,
	record: Dictionary,
	physics: SpellPhysicsPort,
	result: Result
) -> void:
	var flight := graph.flight
	if (
		flight == null
		or site.count <= 0
		or flight.segments_per_tick <= 0
		or site.fork_children < 0
		or site.fork_generations < 0
		or (site.fork_children == 0) != (site.fork_generations == 0)
		or flight.entity_needs < 0
		or flight.entity_needs >= 16
		or flight.max_contacts_per_flight < 0
		or (flight.on_contact != null and flight.max_contacts_per_flight == 0)
	):
		result.errors.append(
			"invalid flight count, segments, entity requirements, fork or contact bounds"
		)
		return
	_select_storage(flight, record, result)
	record["count"] = site.count
	record["fork_children"] = site.fork_children
	record["fork_generations"] = site.fork_generations
	var slots := site.count
	var segments := flight.segments_per_tick
	if graph.kind == AbilityGraphNode.Kind.SPAWN_EMITTER:
		var emitter := graph.emitter
		if not _valid_emitter(emitter):
			result.errors.append("invalid emitter or unbounded wave or motion program")
			return
		slots = _product(
			_product(slots, emitter.wave_count, result), emitter.pattern.shots_per_wave, result
		)
		segments = maxi(segments, emitter.motion.max_segments_per_tick)
		record["emitter"] = emitter.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	record["segments_per_tick"] = segments
	var query_units := _compile_queries(flight, physics, record, result)
	var rows := _product(slots, _descendant_bound(site, result), result)
	site.work.live = rows
	site.work.births = rows
	site.work.segments = _product(rows, segments, result)
	site.work.queries = _product(site.work.segments, query_units, result)


static func _select_storage(flight: AbilityFlightSpec, record: Dictionary, result: Result) -> void:
	var reasons: Array[StringName] = []
	for flag in ENTITY_NEEDS:
		if flight.entity_needs & flag:
			reasons.append(ENTITY_NEEDS[flag])
	if flight.require_packed and not reasons.is_empty():
		result.errors.append("packed-only flight needs full entity: %s" % str(reasons))
	reasons.make_read_only()
	record["storage"] = (
		AbilityProgram.Storage.PACKED if reasons.is_empty() else AbilityProgram.Storage.FULL_ENTITY
	)
	record["storage_reasons"] = reasons


static func _valid_emitter(emitter: SpellEmitterDef) -> bool:
	return (
		emitter != null
		and emitter.pattern != null
		and emitter.motion != null
		and emitter.wave_count > 0
		and emitter.wave_interval_ticks >= 0
		and (emitter.wave_count == 1 or emitter.wave_interval_ticks > 0)
		and emitter.pattern.shots_per_wave > 0
		and is_finite(emitter.pattern.arc_radians)
		and emitter.motion.max_segments_per_tick > 0
	)


static func _compile_queries(
	flight: AbilityFlightSpec, physics: SpellPhysicsPort, record: Dictionary, result: Result
) -> int:
	var query_units := 0
	var query_specs: Array[AbilityQuerySpec] = []
	for query in flight.queries_per_segment:
		if query == null or not query.is_valid():
			result.errors.append("invalid physics query declaration")
			continue
		if not query.is_supported(physics):
			result.errors.append("unsupported physics query declaration")
		query_units = _sum(query_units, query.work_units, result)
		query_specs.append(query.duplicate(true) as AbilityQuerySpec)
	query_specs.make_read_only()
	record["queries_per_segment"] = query_specs
	return query_units


static func _add_hook_work(
	graph: AbilityGraphNode, site: Site, sites: Array[Site], record: Dictionary, result: Result
) -> void:
	if graph.flight == null:
		return
	var rows := site.work.live
	if site.contact_root > 0:
		var cap := graph.flight.max_contacts_per_flight
		record["contact_root"] = site.contact_root
		record["max_contacts_per_flight"] = cap
		var activations := _product(rows, maxi(cap, 0), result)
		_accumulate(site.work, sites[site.contact_root - 1].work, activations, result)
	if site.expire_root > 0:
		record["expire_root"] = site.expire_root
		_accumulate(site.work, sites[site.expire_root - 1].work, rows, result)


static func _descendant_bound(site: Site, result: Result) -> int:
	if site.fork_children == 0:
		return 1
	if site.fork_children == 1:
		return _sum(1, site.fork_generations, result)
	var tree := 1
	var generation := 1
	var first_error := result.errors.size()
	for _step in range(site.fork_generations):
		generation = _product(generation, site.fork_children, result)
		tree = _sum(tree, generation, result)
		if result.errors.size() > first_error:
			break
	return tree


static func _accumulate(
	total: SpellTypes.FlightWork, additional: SpellTypes.FlightWork, count: int, result: Result
) -> void:
	total.live = _sum(total.live, _product(additional.live, count, result), result)
	total.births = _sum(total.births, _product(additional.births, count, result), result)
	total.queries = _sum(total.queries, _product(additional.queries, count, result), result)
	total.segments = _sum(total.segments, _product(additional.segments, count, result), result)


static func _sum(a: int, b: int, result: Result) -> int:
	if a < 0 or b < 0 or b > MAX_INT - a:
		result.errors.append("authored work exceeds the representable bound")
		return MAX_INT
	return a + b


static func _product(a: int, b: int, result: Result) -> int:
	@warning_ignore("integer_division")
	if a < 0 or b < 0 or (a != 0 and b > MAX_INT / a):
		result.errors.append("authored work exceeds the representable bound")
		return MAX_INT
	return a * b
