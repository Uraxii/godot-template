class_name SpellCastRunner
extends RefCounted

const PHASE := SpellTypes.ActionPhase
const REFUSAL := SpellTypes.Refusal
const KIND := SpellActivation.Kind


class Slot:
	var program: AbilityProgram
	var stock: int
	var recharge := SpellTypes.NO_TICK
	var last_requests: Dictionary[int, int]
	var phase := PHASE.IDLE
	var since := SpellTypes.NO_TICK
	var due := SpellTypes.NO_TICK
	var request: SpellTypes.CastRequest
	var attribution: SpellTypes.Attribution


class Aura:
	var effect := SpellTypes.ActiveEffect.new()
	var source_cast: int


var _ports: SpellPorts
var _seed: int
var _tick := SpellTypes.NO_TICK
var _next_instance := 0
var _next_aura := 0
var _holders: Dictionary[int, Dictionary]
var _serials: Dictionary[int, int]
var _requests: Array[SpellTypes.CastRequest]
var _stops: Dictionary[int, Dictionary]
var _outcomes: Array[SpellOutcome]
var _auras: Dictionary[int, Dictionary]


func _init(ports: SpellPorts, seed: int) -> void:
	_ports = ports
	_seed = seed


func grant(holder_id: int, slot_id: StringName, program: AbilityProgram) -> bool:
	if holder_id <= 0 or slot_id.is_empty() or program == null or _slot(holder_id, slot_id):
		return false
	if (
		program.activation != null
		and program.activation.kind in [KIND.EMPOWER, KIND.TRIGGERED_ONLY]
	):
		return false
	if (
		program.activation != null
		and program.activation.kind == KIND.CHANNEL
		and program.activation.pulse_ticks <= 0
	):
		return false
	for node in program.nodes:
		if node.has("kind") and node.kind != AbilityGraphNode.Kind.SEQUENCE:
			return false
	var slot := Slot.new()
	slot.program = program
	slot.stock = program.max_stock
	if not _holders.has(holder_id):
		_holders[holder_id] = {}
	_holders[holder_id][slot_id] = slot
	return true


## Cancels the holder's casts and drops its slots. Call it between steps.
func revoke(holder_id: int) -> void:
	if not _holders.has(holder_id):
		return
	for name in _slot_names(holder_id):
		var slot := _slot(holder_id, name)
		if slot.phase in [PHASE.WINDUP, PHASE.ACTIVE]:
			_finish(slot, true)
	_holders.erase(holder_id)
	_stops.erase(holder_id)
	_auras.erase(holder_id)
	_requests = _requests.filter(
		func(request: SpellTypes.CastRequest) -> bool: return request.holder_id != holder_id
	)


## The authority host authenticates and maps intent before it submits a request.
func submit(request: SpellTypes.CastRequest) -> bool:
	if request == null or not request.is_valid() or request.tick <= _tick:
		return false
	var pending := _copy_request(request)
	_requests.append(pending)
	return true


## Use the instance from phase() so a stale release cannot stop a newer cast.
func stop(holder_id: int, slot_id: StringName, instance_id: int, cancel := false) -> bool:
	var slot := _slot(holder_id, slot_id)
	if (
		slot == null
		or slot.phase not in [PHASE.WINDUP, PHASE.ACTIVE]
		or slot.attribution.root_id != instance_id
	):
		return false
	if not _stops.has(holder_id):
		_stops[holder_id] = {}
	var stops := _stops[holder_id]
	stops[slot_id] = [instance_id, cancel or stops.get(slot_id, [0, false])[1]]
	return true


func outcomes() -> Array[SpellOutcome]:
	var copies: Array[SpellOutcome] = []
	for outcome in _outcomes:
		copies.append(SpellOutcome.from_payload(outcome.to_payload()))
	return copies


func phase(holder_id: int, slot_id: StringName) -> SpellTypes.RequiredPhase:
	var slot := _slot(holder_id, slot_id)
	if slot == null or slot.phase == PHASE.IDLE:
		return null
	var state := SpellTypes.RequiredPhase.new()
	state.holder_id = holder_id
	state.instance_id = slot.attribution.root_id
	state.key = StringName(PHASE.find_key(slot.phase).to_lower())
	state.tick = slot.since
	state.expiry_tick = SpellTypes.NO_TICK if slot.phase == PHASE.ACTIVE else slot.due
	return state


func readiness(holder_id: int, slot_id: StringName) -> SpellTypes.ReadinessSnapshot:
	var slot := _slot(holder_id, slot_id)
	if slot == null:
		return null
	var state := SpellTypes.ReadinessSnapshot.new()
	state.holder_id = holder_id
	state.slot_id = slot_id
	state.ability_id = slot.program.id
	state.tick = _tick
	state.ready = slot.phase == PHASE.IDLE and (slot.program.max_stock == 0 or slot.stock > 0)
	state.stock = slot.stock
	state.max_stock = slot.program.max_stock
	state.recharge_tick = slot.recharge
	state.progress_start_tick = slot.since
	if slot.phase == PHASE.RECOVERY:
		state.deadlines[&"recovery"] = slot.due
	elif slot.phase == PHASE.ACTIVE and slot.due != SpellTypes.NO_TICK:
		state.deadlines[&"pulse"] = slot.due
	var effects: Dictionary = _auras.get(holder_id, {})
	for id in effects:
		var aura: Aura = effects[id]
		var effect := SpellTypes.ActiveEffect.new()
		effect.instance_id = id
		effect.display_key = aura.effect.display_key
		effect.expiry_tick = aura.effect.expiry_tick
		state.active_effects.append(effect)
	return state


func step(tick: int) -> void:
	if tick < 0 or tick <= _tick:
		return
	_tick = tick
	_outcomes.clear()
	_expire_auras()
	var holders := _holders.keys()
	holders.sort()
	for holder in holders:
		for name in _slot_names(holder):
			_prepare(_slot(holder, name), _stops.get(holder, {}).get(name, []))
	_stops.clear()
	var pending := _requests
	_requests = []
	pending.sort_custom(_before)
	for request in pending:
		if request.tick == tick:
			_gate(request)
		elif request.tick > tick:
			_requests.append(request)
	for holder in holders:
		for name in _slot_names(holder):
			_advance(_slot(holder, name))


func _slot(holder: int, name: StringName) -> Slot:
	return _holders.get(holder, {}).get(name)


func _slot_names(holder: int) -> Array:
	var names := _holders[holder].keys()
	names.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return names


static func _before(a: SpellTypes.CastRequest, b: SpellTypes.CastRequest) -> bool:
	if a.actor_id != b.actor_id:
		return a.actor_id < b.actor_id
	if a.holder_id != b.holder_id:
		return a.holder_id < b.holder_id
	if a.slot_id != b.slot_id:
		return String(a.slot_id) < String(b.slot_id)
	return a.request_id < b.request_id


func _prepare(slot: Slot, stop_intent: Array) -> void:
	if slot.recharge != SpellTypes.NO_TICK and _tick >= slot.recharge:
		slot.stock += 1
		slot.recharge = (
			_deadline(slot.program.recharge_ticks)
			if slot.stock < slot.program.max_stock
			else SpellTypes.NO_TICK
		)
	if slot.phase == PHASE.RECOVERY:
		if _tick >= slot.due:
			_idle(slot)
	elif slot.attribution != null:
		if not _ports.live(slot.request.actor_id):
			_finish(slot, true)
		elif not stop_intent.is_empty() and slot.attribution.root_id == stop_intent[0]:
			_finish(slot, stop_intent[1] or slot.phase == PHASE.WINDUP)


func _gate(request: SpellTypes.CastRequest) -> void:
	var slot := _slot(request.holder_id, request.slot_id)
	if slot == null:
		_outcome(request, REFUSAL.UNSUPPORTED)
		return
	if request.request_id <= slot.last_requests.get(request.actor_id, 0):
		return
	slot.last_requests[request.actor_id] = request.request_id
	if (
		slot.phase == PHASE.ACTIVE
		and _kind(slot) == KIND.TOGGLE
		and slot.request.actor_id == request.actor_id
	):
		_finish(slot, false)
		_outcome(request)
		return
	var unready := _unready_reason(slot)
	if unready != REFUSAL.NONE:
		_outcome(request, unready)
		return
	if not _resolve_target(slot.program, request):
		_outcome(request, REFUSAL.INVALID_TARGET)
		return
	if not _pay(slot, request, true):
		return
	if slot.program.max_stock > 0:
		slot.stock -= 1
		if slot.recharge == SpellTypes.NO_TICK and slot.program.recharge_ticks > 0:
			slot.recharge = _deadline(slot.program.recharge_ticks)
	slot.request = request
	_next_instance += 1
	slot.attribution = SpellTypes.Attribution.new()
	slot.attribution.root_id = _next_instance
	slot.attribution.source_instance_id = _next_instance
	slot.attribution.instigator_id = request.actor_id
	slot.attribution.caster_id = request.actor_id
	slot.attribution.owner_id = request.controller_id
	slot.attribution.source_ability_id = slot.program.id
	_outcome(request)
	var activation := slot.program.activation
	if _kind(slot) != KIND.INSTANT and activation.windup_ticks > 0:
		_set_phase(slot, PHASE.WINDUP, _deadline(activation.windup_ticks))
	else:
		_enter(slot)


static func _unready_reason(slot: Slot) -> SpellTypes.Refusal:
	if slot.phase == PHASE.RECOVERY:
		return REFUSAL.COOLDOWN
	if slot.phase != PHASE.IDLE:
		return REFUSAL.BUSY
	if slot.program.max_stock > 0 and slot.stock == 0:
		return REFUSAL.NO_STOCK
	return REFUSAL.NONE


func _pay(slot: Slot, request: SpellTypes.CastRequest, report_refusal: bool) -> bool:
	var plan := SpellPorts.CostPlan.new()
	for cost in slot.program.costs:
		cost.add_to_plan(_copy_request(request), plan)
	var totals := {}
	for debit in plan.debits:
		if (
			debit == null
			or debit.payer_id <= 0
			or debit.key.is_empty()
			or not is_finite(debit.amount)
			or debit.amount < 0.0
		):
			if report_refusal:
				_outcome(request, REFUSAL.UNSUPPORTED)
			return false
		var key := [debit.payer_id, debit.key]
		totals[key] = totals.get(key, 0.0) + debit.amount
		var available := _ports.available_pool(debit.payer_id, debit.key)
		if not is_finite(totals[key]) or not is_finite(available) or totals[key] > available:
			if report_refusal:
				_outcome(request, REFUSAL.INSUFFICIENT_POOL, debit.key)
			return false
	if plan.debits.is_empty() or _ports.apply_cost(plan):
		return true
	if report_refusal:
		_outcome(request, REFUSAL.INSUFFICIENT_POOL)
	return false


func _enter(slot: Slot) -> void:
	var pulse := 0
	if _kind(slot) in [KIND.CHANNEL, KIND.TOGGLE]:
		pulse = slot.program.activation.pulse_ticks
	_set_phase(slot, PHASE.ACTIVE, _deadline(pulse) if pulse > 0 else SpellTypes.NO_TICK)
	_run(slot, &"cast")
	if _kind(slot) in [KIND.INSTANT, KIND.CAST_TIME]:
		_finish(slot, false)


func _advance(slot: Slot) -> void:
	if slot.due == SpellTypes.NO_TICK or _tick < slot.due:
		return
	if slot.phase in [PHASE.WINDUP, PHASE.ACTIVE] and not _ports.live(slot.request.actor_id):
		_finish(slot, true)
	elif not _target_valid(slot.program, slot.request):
		_outcome(slot.request, REFUSAL.INVALID_TARGET)
		_finish(slot, true)
	elif slot.phase == PHASE.WINDUP:
		_enter(slot)
	elif slot.phase == PHASE.ACTIVE:
		if _pay(slot, slot.request, false):
			_run(slot, &"pulse")
			slot.due = _deadline(slot.program.activation.pulse_ticks)
		else:
			_finish(slot, true)


func _resolve_target(program: AbilityProgram, request: SpellTypes.CastRequest) -> bool:
	var provider := program.target_provider
	var resolved := provider.resolve(request) if provider != null else SpellTypes.Target.new()
	if not _ports.live(request.actor_id) or resolved == null or not resolved.is_valid():
		return false
	request.target = _copy_target(resolved)
	return _target_valid(program, request)


func _target_valid(program: AbilityProgram, request: SpellTypes.CastRequest) -> bool:
	var target := request.target
	if target.kind == SpellTypes.TargetKind.ENTITY and not _ports.live(target.entity_id):
		return false
	if not _ports.target_valid(_copy_request(request)):
		return false
	for check in program.target_checks:
		if not check.passes(_copy_request(request), _ports):
			return false
	return true


func _finish(slot: Slot, cancelled: bool) -> void:
	_run(slot, &"cancel" if cancelled else &"release")
	var holder := slot.request.holder_id
	var effects: Dictionary = _auras.get(holder, {})
	for id in effects.keys():
		if effects[id].source_cast == slot.attribution.root_id:
			effects.erase(id)
	if effects.is_empty():
		_auras.erase(holder)
	var activation := slot.program.activation
	if activation != null and activation.recovery_ticks > 0:
		_set_phase(slot, PHASE.RECOVERY, _deadline(activation.recovery_ticks))
	else:
		_idle(slot)


func _idle(slot: Slot) -> void:
	slot.request = null
	slot.attribution = null
	_set_phase(slot, PHASE.IDLE)
	slot.since = SpellTypes.NO_TICK


func _set_phase(slot: Slot, value: SpellTypes.ActionPhase, due := SpellTypes.NO_TICK) -> void:
	slot.phase = value
	slot.since = _tick
	slot.due = due


func _deadline(duration: int) -> int:
	return _tick + mini(duration, 9223372036854775807 - _tick)


static func _kind(slot: Slot) -> SpellActivation.Kind:
	return slot.program.activation.kind if slot.program.activation != null else KIND.INSTANT


func _run(slot: Slot, hook: StringName) -> void:
	var root: int = slot.program.phase_roots.get(hook, 0)
	if root == 0:
		return
	var pending := PackedInt32Array([root])
	while not pending.is_empty():
		var index := pending[-1]
		pending.resize(pending.size() - 1)
		var node := slot.program.nodes[index - 1]
		if node.has("effect"):
			var frame := SpellCastFrame.new()
			frame.setup(
				_copy_request(slot.request),
				slot.attribution,
				_ports,
				_seed,
				index,
				_tick,
				_add_aura
			)
			node.effect.run(frame)
			frame.close()
		else:
			for child in range(node.children.size() - 1, -1, -1):
				pending.append(node.children[child])


func _add_aura(key: StringName, duration: int, holder: int, root: int) -> bool:
	if key.is_empty() or duration < 0:
		return false
	if not _auras.has(holder):
		_auras[holder] = {}
	_next_aura += 1
	var aura := Aura.new()
	aura.effect.display_key = key
	if duration > 0:
		aura.effect.expiry_tick = _deadline(duration)
	else:
		aura.source_cast = root
	_auras[holder][_next_aura] = aura
	return true


func _expire_auras() -> void:
	for holder in _auras.keys():
		var effects := _auras[holder]
		for id in effects.keys():
			var expiry: int = effects[id].effect.expiry_tick
			if expiry != SpellTypes.NO_TICK and expiry <= _tick:
				effects.erase(id)
		if effects.is_empty():
			_auras.erase(holder)


func _outcome(
	request: SpellTypes.CastRequest, reason := REFUSAL.NONE, key: StringName = &""
) -> void:
	var outcome := SpellOutcome.new()
	outcome.actor_id = request.actor_id
	outcome.holder_id = request.holder_id
	outcome.slot_id = request.slot_id
	outcome.request_id = request.request_id
	outcome.authority_tick = _tick
	outcome.refusal = reason
	outcome.pool_key = key
	outcome.verdict = (
		SpellTypes.Verdict.ACCEPTED if reason == REFUSAL.NONE else SpellTypes.Verdict.REFUSED
	)
	outcome.serial = _serials.get(request.holder_id, 0) + 1
	_serials[request.holder_id] = outcome.serial
	_outcomes.append(outcome)


static func _copy_request(source: SpellTypes.CastRequest) -> SpellTypes.CastRequest:
	var copy := SpellTypes.CastRequest.new()
	copy.actor_id = source.actor_id
	copy.holder_id = source.holder_id
	copy.controller_id = source.controller_id
	copy.payer_id = source.payer_id
	copy.origin_id = source.origin_id
	copy.slot_id = source.slot_id
	copy.request_id = source.request_id
	copy.tick = source.tick
	copy.target = _copy_target(source.target)
	return copy


static func _copy_target(source: SpellTypes.Target) -> SpellTypes.Target:
	var copy := SpellTypes.Target.new()
	copy.kind = source.kind
	copy.point_or_direction = source.point_or_direction
	copy.entity_id = source.entity_id
	return copy
