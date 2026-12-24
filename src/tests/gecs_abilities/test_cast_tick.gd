## Spells spend atomically, progress on the host tick, and replay the same effects.
extends GutTest

const GROUP := "spells_pre_motion"
const REFUSAL := SpellTypes.Refusal


class Host:
	extends SpellPorts

	var now := 0
	var pools := {&"first": 10.0, &"second": 10.0}
	var log: Array = []
	var fail_commit := false
	var commits := 0
	var health_now := 5.0
	var living := {1: true, 2: true}
	var hidden := {}

	func tick() -> int:
		return now

	func live(id: int) -> bool:
		return living.has(id)

	func target_valid(request: SpellTypes.CastRequest) -> bool:
		return not hidden.has(request.target.entity_id)

	func available_pool(_payer: int, key: StringName) -> float:
		return pools.get(key, 0.0)

	func apply_cost(plan: CostPlan) -> bool:
		commits += 1
		var next := pools.duplicate()
		for debit in plan.debits:
			next[debit.key] -= debit.amount
		if fail_commit:
			return false
		pools = next
		return true

	func apply_command(effect: Command) -> CommandResult:
		log.append([now, effect.key, effect.amount, effect.attribution.root_id])
		if effect.key == &"heal":
			health_now = minf(10.0, health_now + effect.amount)
		if effect.key == &"kill":
			living.erase(effect.target_id)
		return CommandResult.new()


class Debit:
	extends SpellCost

	@export var key: StringName

	func add_to_plan(request: SpellTypes.CastRequest, plan: SpellPorts.CostPlan) -> void:
		var debit := SpellPorts.PoolDebit.new()
		debit.key = key
		debit.payer_id = request.payer_id
		debit.amount = 2.0
		plan.debits.append(debit)


class Effect:
	extends SpellNode

	@export var key: StringName
	@export var aura_ticks := -1
	@export var extra_draw := false

	func run(exec: AbilityAuthoring.Exec) -> void:
		if extra_draw:
			exec.roll(2, 99)
		var command := SpellPorts.Command.new()
		command.key = key
		command.target_id = exec.request.target.entity_id
		command.amount = exec.roll(2, 0)
		if key == &"heal":
			command.amount = 4.0
		exec.command(command)
		if aura_ticks >= 0:
			exec.add_aura(key, aura_ticks)


class HealthAbove:
	extends SpellTargetCheck

	func passes(_request: SpellTypes.CastRequest, ports: SpellPorts) -> bool:
		return (ports as Host).health_now > 0.0


func test_two_charge_heal_recharges_at_the_fixed_deadline() -> void:
	var host := Host.new()
	var binding := _install(host)
	var heal := _spell(&"heal")
	heal.max_stock = 2
	heal.recharge_ticks = 4
	heal.on_cast = _effect(&"heal")
	_grant(binding, heal)
	_submit(binding, &"heal", 1, 1)
	_tick(binding, host, 1)
	_submit(binding, &"heal", 2, 2)
	_tick(binding, host, 2)
	_submit(binding, &"heal", 3, 3)
	_tick(binding, host, 3)
	assert_eq(host.log.size(), 2, "only two targetless Heals run before recharge")
	assert_eq(host.health_now, 10.0, "two Heals restore health without going over the host cap")
	assert_eq(binding.casts.outcomes()[0].refusal, REFUSAL.NO_STOCK)
	var ready := binding.casts.readiness(1, &"heal")
	assert_false(ready.ready)
	assert_eq(ready.stock, 0)
	assert_eq(ready.recharge_tick, 5)
	_tick(binding, host, 4)
	_tick(binding, host, 5)
	assert_eq(binding.casts.readiness(1, &"heal").stock, 1)
	assert_true(binding.casts.readiness(1, &"heal").ready)
	assert_eq(binding.casts.readiness(1, &"heal").recharge_tick, 9)


func test_invalid_target_and_failed_transaction_spend_nothing() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"point")
	spell.max_stock = 1
	spell.target_provider = SpellTargetProvider.new()
	spell.target_provider.kind = SpellTypes.TargetKind.POINT
	spell.costs = [_cost(&"first"), _cost(&"second")]
	spell.on_cast = _effect(&"point")
	_grant(binding, spell)
	_submit(binding, &"point", 1, 1)
	_tick(binding, host, 1)
	assert_eq(binding.casts.outcomes()[0].refusal, REFUSAL.INVALID_TARGET)
	assert_eq(host.commits, 0, "missing point does not reach the cost port")
	host.fail_commit = true
	_submit(binding, &"point", 2, 2, SpellTypes.TargetKind.POINT)
	_tick(binding, host, 2)
	assert_eq(binding.casts.outcomes()[0].refusal, REFUSAL.INSUFFICIENT_POOL)
	assert_eq(host.commits, 1, "both debits reach the host as one transaction")
	assert_eq(host.pools, {&"first": 10.0, &"second": 10.0})
	assert_eq(binding.casts.readiness(1, &"point").stock, 1)
	assert_eq(host.log.size(), 0)
	host.fail_commit = false
	host.pools[&"second"] = 1.0
	_submit(binding, &"point", 3, 3, SpellTypes.TargetKind.POINT)
	_tick(binding, host, 3)
	assert_eq(binding.casts.outcomes()[0].pool_key, &"second")
	assert_eq(host.commits, 1, "a short pool prevents any attempt to debit")
	assert_eq(host.pools[&"first"], 10.0)


func test_cancelled_windup_does_not_release_and_recovery_is_separate() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"windup", SpellActivation.Kind.CAST_TIME)
	spell.activation.windup_ticks = 2
	spell.activation.recovery_ticks = 2
	spell.on_cast = _effect(&"cast")
	spell.on_cancel = _effect(&"cancel")
	spell.on_release = _effect(&"release")
	_grant(binding, spell)
	_submit(binding, &"windup", 1, 1)
	_tick(binding, host, 1)
	var phase := binding.casts.phase(1, &"windup")
	assert_eq(phase.key, &"windup")
	assert_eq(phase.expiry_tick, 3)
	assert_true(binding.casts.stop(1, &"windup", phase.instance_id, true))
	_tick(binding, host, 2)
	assert_eq(_keys(host), [&"cancel"])
	assert_eq(binding.casts.readiness(1, &"windup").deadlines, {&"recovery": 4})
	_submit(binding, &"windup", 2, 3)
	_tick(binding, host, 3)
	assert_eq(binding.casts.outcomes()[0].refusal, REFUSAL.COOLDOWN)
	_submit(binding, &"windup", 3, 4)
	_tick(binding, host, 4)
	assert_false(binding.casts.stop(1, &"windup", phase.instance_id, true))
	_tick(binding, host, 5)
	_tick(binding, host, 6)
	assert_eq(_keys(host), [&"cancel", &"cast", &"release"])
	assert_eq(host.log[-2][0], 6, "the replacement cast runs after its two-tick windup")


func test_revoke_cancels_casts_and_drops_the_holder_slots() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"windup", SpellActivation.Kind.CAST_TIME)
	spell.activation.windup_ticks = 3
	spell.on_cast = _effect(&"cast")
	spell.on_cancel = _effect(&"cancel")
	_grant(binding, spell)
	_submit(binding, &"windup", 1, 1)
	_tick(binding, host, 1)
	_submit(binding, &"windup", 2, 2)
	binding.casts.revoke(1)
	assert_eq(_keys(host), [&"cancel"])
	assert_null(binding.casts.readiness(1, &"windup"))
	for tick in range(2, 6):
		_tick(binding, host, tick)
		assert_true(binding.casts.outcomes().is_empty(), "the pending request is dropped")
	assert_eq(_keys(host), [&"cancel"])
	_grant(binding, spell)
	assert_true(binding.casts.readiness(1, &"windup").ready)


func test_channel_pays_before_each_pulse_and_stops_on_depletion_or_release() -> void:
	var host := Host.new()
	host.pools[&"first"] = 4.0
	var binding := _install(host)
	var spell := _spell(&"channel", SpellActivation.Kind.CHANNEL)
	spell.activation.pulse_ticks = 2
	spell.costs = [_cost(&"first")]
	spell.on_pulse = _effect(&"pulse")
	spell.on_release = _effect(&"release")
	spell.on_cancel = _effect(&"cancel")
	_grant(binding, spell)
	_submit(binding, &"channel", 1, 1)
	for tick in range(1, 6):
		_tick(binding, host, tick)
	assert_eq(_keys(host), [&"pulse", &"cancel"])
	assert_eq(host.log[0][0], 3)
	assert_eq(host.log[1][0], 5)
	assert_eq(host.pools[&"first"], 0.0)
	assert_null(binding.casts.phase(1, &"channel"))
	host.pools[&"first"] = 6.0
	_submit(binding, &"channel", 2, 6)
	_tick(binding, host, 6)
	_tick(binding, host, 7)
	var phase := binding.casts.phase(1, &"channel")
	assert_true(binding.casts.stop(1, &"channel", phase.instance_id))
	_tick(binding, host, 8)
	assert_eq(_keys(host), [&"pulse", &"cancel", &"release"])
	assert_eq(host.pools[&"first"], 4.0, "release on the due tick prevents the pulse debit")


func test_channel_cancels_without_paying_if_its_entity_target_dies() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"channel", SpellActivation.Kind.CHANNEL)
	spell.activation.pulse_ticks = 2
	spell.target_provider = SpellTargetProvider.new()
	spell.target_provider.kind = SpellTypes.TargetKind.ENTITY
	spell.costs = [_cost(&"first")]
	spell.on_pulse = _effect(&"pulse")
	spell.on_cancel = _effect(&"cancel")
	_grant(binding, spell)
	_submit(binding, &"channel", 1, 1, SpellTypes.TargetKind.ENTITY)
	_tick(binding, host, 1)
	_tick(binding, host, 2)
	_tick(binding, host, 3)
	assert_eq(_keys(host), [&"pulse"], "a live target receives the first paid pulse")
	host.living.erase(2)
	_tick(binding, host, 4)
	_tick(binding, host, 5)
	assert_eq(host.pools[&"first"], 6.0, "the dead target does not cost another debit")
	assert_eq(_keys(host), [&"pulse", &"cancel"])
	assert_null(binding.casts.phase(1, &"channel"))
	var outcomes := binding.casts.outcomes()
	assert_eq(outcomes.size(), 1, "the owner receives one new result")
	if outcomes.size() == 1:
		assert_eq(outcomes[0].refusal, REFUSAL.INVALID_TARGET)
		assert_eq(outcomes[0].request_id, 1)
		assert_eq(outcomes[0].authority_tick, 5)
	_tick(binding, host, 6)
	assert_true(binding.casts.outcomes().is_empty(), "the cancellation is not reissued")


func test_windup_does_not_hit_a_target_that_fails_a_check_before_completion() -> void:
	for failure in ["dead", "hidden by the host", "refused by the spell"]:
		var host := Host.new()
		var binding := _install(host)
		var spell := _spell(&"smite", SpellActivation.Kind.CAST_TIME)
		spell.activation.windup_ticks = 2
		spell.target_provider = SpellTargetProvider.new()
		spell.target_provider.kind = SpellTypes.TargetKind.ENTITY
		spell.target_checks = [HealthAbove.new()]
		spell.on_cast = _effect(&"hit")
		spell.on_cancel = _effect(&"cancel")
		_grant(binding, spell)
		_submit(binding, &"smite", 1, 1, SpellTypes.TargetKind.ENTITY)
		_tick(binding, host, 1)
		assert_eq(binding.casts.outcomes()[0].verdict, SpellTypes.Verdict.ACCEPTED, failure)
		_tick(binding, host, 2)
		match failure:
			"dead":
				host.living.erase(2)
			"hidden by the host":
				host.hidden[2] = true
			"refused by the spell":
				host.health_now = 0.0
		_tick(binding, host, 3)
		assert_eq(_keys(host), [&"cancel"], failure)
		assert_eq(binding.casts.outcomes()[0].refusal, REFUSAL.INVALID_TARGET, failure)
		assert_null(binding.casts.phase(1, &"smite"), failure)


func test_extra_target_checks_refuse_a_cast_before_it_spends() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"smite")
	spell.target_provider = SpellTargetProvider.new()
	spell.target_provider.kind = SpellTypes.TargetKind.ENTITY
	spell.target_checks = [HealthAbove.new()]
	spell.costs = [_cost(&"first")]
	spell.on_cast = _effect(&"hit")
	_grant(binding, spell)
	host.health_now = 0.0
	_submit(binding, &"smite", 1, 1, SpellTypes.TargetKind.ENTITY)
	_tick(binding, host, 1)
	assert_eq(binding.casts.outcomes()[0].refusal, REFUSAL.INVALID_TARGET)
	assert_eq(host.commits, 0)
	assert_eq(host.log.size(), 0)


func test_due_windup_and_pulse_do_not_run_after_same_tick_caster_death() -> void:
	var host := Host.new()
	var binding := _install(host)
	var windup := _spell(&"windup", SpellActivation.Kind.CAST_TIME)
	windup.activation.windup_ticks = 2
	windup.on_cast = _effect(&"windup")
	windup.on_cancel = _effect(&"windup_cancel")
	var channel := _spell(&"channel", SpellActivation.Kind.CHANNEL)
	channel.activation.pulse_ticks = 2
	channel.costs = [_cost(&"first")]
	channel.on_pulse = _effect(&"pulse")
	channel.on_cancel = _effect(&"channel_cancel")
	var kill := _spell(&"kill")
	kill.target_provider = SpellTargetProvider.new()
	kill.target_provider.kind = SpellTypes.TargetKind.ENTITY
	kill.on_cast = _effect(&"kill")
	for spell in [windup, channel, kill]:
		_grant(binding, spell)
	_submit(binding, &"windup", 1, 1, SpellTypes.TargetKind.NONE, 2)
	_submit(binding, &"channel", 1, 1, SpellTypes.TargetKind.NONE, 2)
	_tick(binding, host, 1)
	_tick(binding, host, 2)
	_submit(binding, &"kill", 1, 3, SpellTypes.TargetKind.ENTITY)
	_tick(binding, host, 3)
	assert_eq(_keys(host), [&"kill", &"channel_cancel", &"windup_cancel"])
	assert_eq(host.pools[&"first"], 8.0, "caster death prevents the due pulse debit")


func test_active_channel_has_cadence_but_no_known_expiry() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"channel", SpellActivation.Kind.CHANNEL)
	spell.activation.pulse_ticks = 2
	spell.on_pulse = _effect(&"pulse")
	_grant(binding, spell)
	_submit(binding, &"channel", 1, 1)
	_tick(binding, host, 1)
	var phase := binding.casts.phase(1, &"channel")
	assert_eq(phase.key, &"active")
	assert_eq(phase.expiry_tick, SpellTypes.NO_TICK, "a channel does not end at its next pulse")
	assert_eq(binding.casts.readiness(1, &"channel").deadlines.get(&"pulse", -1), 3)
	_tick(binding, host, 2)
	_tick(binding, host, 3)
	assert_eq(binding.casts.readiness(1, &"channel").deadlines.get(&"pulse", -1), 5)
	assert_eq(binding.casts.phase(1, &"channel").expiry_tick, SpellTypes.NO_TICK)


func test_periodic_toggle_pays_before_a_pulse_and_close_stops_the_next() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"toggle", SpellActivation.Kind.TOGGLE)
	spell.activation.pulse_ticks = 2
	spell.costs = [_cost(&"first")]
	spell.on_pulse = _effect(&"pulse")
	spell.on_release = _effect(&"release")
	_grant(binding, spell)
	_submit(binding, &"toggle", 1, 1)
	for tick in range(1, 4):
		_tick(binding, host, tick)
	assert_eq(_keys(host), [&"pulse"])
	assert_eq(host.pools[&"first"], 6.0, "the toggle pays once at open and once at its pulse")
	_tick(binding, host, 4)
	_submit(binding, &"toggle", 2, 5)
	_tick(binding, host, 5)
	assert_eq(_keys(host), [&"pulse", &"release"])
	assert_eq(host.pools[&"first"], 6.0, "closing on the due tick skips the next debit")


func test_toggle_closes_only_its_own_aura() -> void:
	var host := Host.new()
	var binding := _install(host)
	var toggle := _spell(&"toggle", SpellActivation.Kind.TOGGLE)
	toggle.costs = [_cost(&"first")]
	toggle.on_cast = _effect(&"glow", 0)
	toggle.on_release = _effect(&"release")
	var timed := _spell(&"timed")
	timed.on_cast = _effect(&"glow", 3)
	_grant(binding, toggle)
	_grant(binding, timed)
	_submit(binding, &"toggle", 1, 1)
	_submit(binding, &"timed", 1, 1)
	_tick(binding, host, 1)
	var effects := binding.casts.readiness(1, &"toggle").active_effects
	assert_eq(effects.size(), 2, "both glows are present under different instance IDs")
	assert_ne(effects[0].instance_id, effects[1].instance_id)
	effects[0].display_key = &"changed"
	_submit(binding, &"toggle", 2, 2)
	_tick(binding, host, 2)
	effects = binding.casts.readiness(1, &"toggle").active_effects
	assert_eq(effects.size(), 1, "closing the toggle leaves the timed glow alone")
	assert_eq(effects[0].display_key, &"glow")
	assert_eq(host.pools[&"first"], 8.0, "only opening the toggle debits")
	_tick(binding, host, 3)
	_tick(binding, host, 4)
	assert_eq(binding.casts.readiness(1, &"toggle").active_effects.size(), 0)
	assert_eq(_keys(host), [&"glow", &"glow", &"release"])


func test_replays_match_and_unrelated_draws_do_not_shift_the_trace() -> void:
	var first := _replay(11, false)
	assert_eq(first, _replay(11, false))
	assert_eq(first, _replay(11, true))
	assert_ne(first, _replay(12, false))
	assert_eq(first[0], [&"a", &"z"], "cast requests sort by slot text, not submission order")


func test_actors_sharing_a_slot_do_not_drop_each_others_casts() -> void:
	for ids in [[1, 2], [2, 1], [1, 1]]:
		var host := Host.new()
		var binding := _install(host)
		var spell := _spell(&"shared")
		spell.on_cast = _effect(&"hit")
		_grant(binding, spell)
		_submit(binding, &"shared", ids[0], 1, SpellTypes.TargetKind.NONE, 2)
		_submit(binding, &"shared", ids[1], 1, SpellTypes.TargetKind.NONE, 1)
		_tick(binding, host, 1)
		assert_eq(host.log.size(), 2, str(ids))
		assert_eq(binding.casts.outcomes().size(), 2, str(ids))
		_submit(binding, &"shared", ids[0], 2, SpellTypes.TargetKind.NONE, 2)
		_tick(binding, host, 2)
		assert_eq(host.log.size(), 2, "a replay from the same actor is still dropped")


func test_outcomes_distinguish_actors_reusing_a_request_id_on_a_shared_slot() -> void:
	var host := Host.new()
	var binding := _install(host)
	var spell := _spell(&"shared")
	spell.target_provider = SpellTargetProvider.new()
	spell.target_provider.kind = SpellTypes.TargetKind.ENTITY
	_grant(binding, spell)
	_submit(binding, &"shared", 1, 1, SpellTypes.TargetKind.NONE, 2)
	_submit(binding, &"shared", 1, 1, SpellTypes.TargetKind.ENTITY, 1)
	_tick(binding, host, 1)
	var results := {}
	for outcome in binding.casts.outcomes():
		var payload := outcome.to_payload()
		results[[payload.get("actor_id"), payload["request_id"]]] = outcome.verdict
	assert_eq(results, {[1, 1]: SpellTypes.Verdict.ACCEPTED, [2, 1]: SpellTypes.Verdict.REFUSED})


func test_empty_tick_and_unsupported_program_do_not_execute() -> void:
	var host := Host.new()
	var binding := _install(host)
	var trigger := _spell(&"reserved", SpellActivation.Kind.TRIGGERED_ONLY)
	assert_false(binding.casts.grant(1, &"reserved", _compile(trigger)))
	assert_null(binding.casts.readiness(1, &"reserved"))
	assert_null(binding.casts.phase(1, &"reserved"))
	_tick(binding, host, 0)
	assert_eq(binding.casts.outcomes().size(), 0)
	assert_eq(host.log.size(), 0)


func _replay(seed: int, extra_draw: bool) -> Array:
	var host := Host.new()
	var binding := _install(host, seed)
	for id in [&"z", &"a"]:
		var spell := _spell(id)
		var effect := _effect(id)
		effect.extra_draw = extra_draw
		spell.on_cast = effect
		_grant(binding, spell)
		_submit(binding, id, 1, 1)
	_submit(binding, &"a", 1, 1)
	_tick(binding, host, 1)
	_tick(binding, host, 1)
	var outcomes := binding.casts.outcomes().map(
		func(outcome: SpellOutcome): return outcome.to_payload()
	)
	return [_keys(host), host.log, outcomes]


func _install(host: Host, seed := 11) -> Spells:
	var world := add_child_autofree(World.new()) as World
	var binding := Spells.install(world, host, _settings(), seed)
	assert_not_null(binding)
	assert_true(binding.register_cast_group(), "registering the same binding is idempotent")
	return binding


func _settings() -> AbilitySettings:
	var settings := AbilitySettings.new()
	settings.tick_rate = 37
	return settings


func _spell(id: StringName, kind := SpellActivation.Kind.INSTANT) -> SpellDef:
	var spell := SpellDef.new()
	spell.id = id
	spell.activation = SpellActivation.new()
	spell.activation.kind = kind
	return spell


func _effect(key: StringName, aura_ticks := -1) -> Effect:
	var effect := Effect.new()
	effect.key = key
	effect.aura_ticks = aura_ticks
	return effect


func _cost(key: StringName) -> Debit:
	var debit := Debit.new()
	debit.key = key
	return debit


func _compile(spell: SpellDef) -> AbilityProgram:
	var result := AbilityCompiler.compile(spell, _settings(), {})
	assert_eq(result.errors, PackedStringArray())
	return result.program


func _grant(binding: Spells, spell: SpellDef) -> void:
	assert_true(binding.casts.grant(1, spell.id, _compile(spell)))


func _submit(
	binding: Spells,
	id: StringName,
	request_id: int,
	tick: int,
	target := SpellTypes.TargetKind.NONE,
	actor := 1
) -> void:
	var request := SpellTypes.CastRequest.new()
	request.actor_id = actor
	request.holder_id = 1
	request.controller_id = 1
	request.payer_id = 1
	request.origin_id = 1
	request.request_id = request_id
	request.slot_id = id
	request.tick = tick
	request.target.kind = target
	if target == SpellTypes.TargetKind.ENTITY:
		request.target.entity_id = 2
	assert_true(binding.casts.submit(request))


func _tick(binding: Spells, host: Host, tick: int) -> void:
	host.now = tick
	binding.world.process(1.0 / binding.settings.tick_rate, GROUP)


func _keys(host: Host) -> Array:
	return host.log.map(func(row: Array): return row[1])
