## A host can describe abilities, refuse unsupported work, and recover its own feedback.
extends GutTest


func _expect(ok: bool, what: String) -> void:
	assert_true(ok, what)


func test_authored_activation_and_target_survive_saving_and_reopening() -> void:
	var path := "user://ability_contract_%d.tres" % OS.get_process_id()
	var spell := SpellDef.new()
	spell.id = &"beam"
	spell.activation = SpellActivation.new()
	spell.activation.kind = SpellActivation.Kind.CHANNEL
	spell.activation.windup_ticks = 7
	spell.target_provider = SpellTargetProvider.new()
	spell.target_provider.kind = SpellTypes.TargetKind.POINT
	assert_eq(ResourceSaver.save(spell, path), OK)
	var reopened := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SpellDef
	DirAccess.remove_absolute(path)
	assert_not_null(reopened)
	if reopened == null:
		return
	assert_not_null(reopened.activation)
	assert_not_null(reopened.target_provider)
	if reopened.activation == null or reopened.target_provider == null:
		return
	assert_eq(reopened.activation.kind, SpellActivation.Kind.CHANNEL)
	assert_eq(reopened.activation.windup_ticks, 7)
	assert_eq(reopened.target_provider.kind, SpellTypes.TargetKind.POINT)


class Host:
	extends SpellPorts

	func tick() -> int:
		return 23

	func live(id: int) -> bool:
		return id == 8


class SnapshotSpheres:
	extends SpellPhysicsPort

	func capabilities() -> Array[Capability]:
		var capability := Capability.new()
		capability.operation = Operation.SWEEP
		capability.shape = Shape.SPHERE
		return [capability]

	func query_supported(_query: Query) -> QueryResult:
		var result := QueryResult.new()
		result.status = Status.OK
		return result


class ExternalAction:
	extends ActionArbitrationPort
	var applied := false

	func cancel(intent: SpellTypes.CancelIntent) -> SpellTypes.CancelOutcome:
		if intent.activation_sequence != 3 or applied:
			return SpellTypes.CancelOutcome.STALE
		applied = true
		return SpellTypes.CancelOutcome.APPLIED


func test_host_binds_with_no_optional_ports() -> void:
	var world := autofree(World.new()) as World
	var host := Host.new()
	var settings := AbilitySettings.new()
	assert_null(Spells.install(world, host, settings, 55), "no fixed rate is supplied by default")
	settings.tick_rate = 37
	var binding := Spells.install(world, host, settings, 55)
	assert_not_null(binding)
	assert_eq(binding.settings.tick_rate, 37)
	assert_eq(binding.ports.tick(), 23)
	assert_eq(binding.match_seed, 55)
	assert_null(binding.ports.physics)
	assert_null(binding.ports.arbitration)
	assert_eq(binding.ports.local_views().size(), 0)
	var plan := SpellPorts.CostPlan.new()
	assert_true(host.apply_cost(plan))
	plan.debits.append(SpellPorts.PoolDebit.new())
	assert_false(host.apply_cost(plan), "the base host must not accept an actual debit")


func test_target_is_optional_and_wrong_target_is_refused() -> void:
	var spell := SpellDef.new()
	spell.id = &"pulse"
	assert_null(spell.target_provider, "a definition can be targetless")
	var request := SpellTypes.CastRequest.new()
	request.actor_id = 8
	request.holder_id = 9
	request.slot_id = &"primary"
	request.request_id = 123
	request.tick = 23
	assert_true(request.is_valid())
	var provider := SpellTargetProvider.new()
	assert_eq(provider.resolve(request).kind, SpellTypes.TargetKind.NONE)
	provider.kind = SpellTypes.TargetKind.POINT
	spell.target_provider = provider
	assert_null(spell.target_provider.resolve(request))
	request.target.kind = SpellTypes.TargetKind.POINT
	request.target.point_or_direction = Vector3(1, 2, 3)
	assert_eq(spell.target_provider.resolve(request).point_or_direction, Vector3(1, 2, 3))
	request.tick = SpellTypes.NO_TICK
	assert_false(request.is_valid())


func test_refusal_round_trips_and_old_or_unknown_results_are_not_replayed() -> void:
	var snapshot := SpellTypes.ReadinessSnapshot.new()
	snapshot.tick = 23
	snapshot.deadlines[&"cooldown"] = 23
	snapshot.max_stock = 2
	snapshot.recharge_tick = 29
	assert_false(snapshot.ready, "no cooldown does not imply that an empty slot is ready")
	var outcome := SpellOutcome.new()
	outcome.actor_id = 7
	outcome.holder_id = 9
	outcome.slot_id = &"primary"
	outcome.request_id = 123
	outcome.verdict = SpellTypes.Verdict.REFUSED
	outcome.refusal = SpellTypes.Refusal.INSUFFICIENT_POOL
	outcome.pool_key = &"focus"
	outcome.authority_tick = 23
	outcome.serial = 4
	var payload := outcome.to_payload()
	var copy := SpellOutcome.from_payload(payload)
	assert_not_null(copy)
	assert_eq(copy.actor_id, 7)
	assert_eq(copy.to_payload(), payload)
	assert_true(copy.is_fresh_after(3, 24, 6))
	assert_false(copy.is_fresh_after(4, 24, 6), "attach seeds cursor at current serial")
	assert_false(copy.is_fresh_after(3, 29, 6), "expiry uses authority tick")
	assert_false(copy.is_fresh_after(3, 22, 6), "an unobserved future tick is not deliverable")
	payload["refusal"] = 999
	assert_null(SpellOutcome.from_payload(payload))
	assert_null(SpellOutcome.from_payload({}))


func test_outcome_payload_requires_a_positive_integer_actor_id() -> void:
	var payload := {
		"holder_id": 9,
		"slot_id": "primary",
		"request_id": 123,
		"verdict": SpellTypes.Verdict.ACCEPTED,
		"refusal": SpellTypes.Refusal.NONE,
		"pool_key": "",
		"audience": SpellTypes.Audience.OWNER_VIEW,
		"tick": 23,
		"serial": 4,
	}
	assert_null(SpellOutcome.from_payload(payload))
	for actor in [0, -1, "7"]:
		payload["actor_id"] = actor
		assert_null(SpellOutcome.from_payload(payload))
	payload["actor_id"] = 7
	assert_not_null(SpellOutcome.from_payload(payload))


func test_physics_distinguishes_misses_unsupported_queries_and_invalid_arguments() -> void:
	var physics := SnapshotSpheres.new()
	var query := SpellPhysicsPort.Query.new()
	query.operation = SpellPhysicsPort.Operation.SWEEP
	query.shape = SpellPhysicsPort.Shape.SPHERE
	query.radius = 0.25
	assert_true(physics.supports(query))
	assert_eq(physics.sweep(query).status, SpellPhysicsPort.Status.OK)
	assert_eq(physics.sweep(query).hits.size(), 0, "an empty supported result is a miss")
	assert_eq(physics.cast(query).status, SpellPhysicsPort.Status.INVALID_QUERY)
	query.motion = SpellPhysicsPort.Motion.RELATIVE
	assert_false(physics.supports(query))
	assert_eq(physics.sweep_flights([query])[0].status, SpellPhysicsPort.Status.UNSUPPORTED)
	query.radius = 0.0
	assert_eq(physics.sweep(query).status, SpellPhysicsPort.Status.INVALID_QUERY)
	assert_false(physics.provides_step_contacts())
	assert_eq(physics.step_contacts(23).size(), 0)
	assert_false(SpellPhysicsPort.Hit.new().is_swept(), "a discrete contact has no fraction")


func test_admission_reserves_live_work_before_a_birth() -> void:
	var settings := AbilitySettings.new()
	settings.max_live_bullets = 3
	settings.max_births_per_tick = 2
	settings.max_queries_per_tick = 4
	settings.max_segments_per_tick = 4
	var reserved := SpellTypes.FlightWork.new()
	reserved.live = 2
	reserved.queries = 3
	reserved.segments = 3
	var new_work := SpellTypes.FlightWork.new()
	new_work.live = 1
	new_work.births = 1
	new_work.queries = 1
	new_work.segments = 1
	assert_true(settings.can_admit(reserved, new_work))
	new_work.queries = 2
	assert_false(settings.can_admit(reserved, new_work))
	assert_eq(reserved.queries, 3, "rejection does not touch already reserved work")
	new_work.queries = -1
	assert_false(settings.can_admit(reserved, new_work))
	assert_false(settings.can_admit(null, new_work))


func test_private_audio_requires_isolation_and_owned_mix() -> void:
	var view := SpellTypes.ViewTarget.new()
	assert_false(view.allows_private_audio())
	view.owns_mix = true
	view.audio_route = SpellTypes.AudioRoute.SHARED
	assert_false(view.allows_private_audio(), "owning a shared bus does not isolate playback")
	view.audio_route = SpellTypes.AudioRoute.ISOLATED
	assert_true(view.allows_private_audio())
	view.owns_mix = false
	assert_false(view.allows_private_audio())


func test_external_action_owner_responds_only_to_current_cancel_edge() -> void:
	var port := ExternalAction.new()
	var intent := SpellTypes.CancelIntent.new()
	intent.activation_sequence = 2
	assert_eq(port.cancel(intent), SpellTypes.CancelOutcome.STALE)
	intent.activation_sequence = 3
	assert_eq(port.cancel(intent), SpellTypes.CancelOutcome.APPLIED)
	assert_eq(port.cancel(intent), SpellTypes.CancelOutcome.STALE)
	assert_eq(ActionArbitrationPort.new().cancel(intent), SpellTypes.CancelOutcome.NOT_APPLIED)


func test_optional_cues_are_fresh_only_after_attach_cursor_and_before_expiry() -> void:
	var cue := SpellTypes.OptionalCue.new()
	assert_false(cue.is_fresh_after(0, 23, 2))
	cue.serial = 5
	cue.tick = 23
	_expect(cue.is_fresh_after(3, 24, 2), "optional one-shots may skip a serial")
	assert_false(cue.is_fresh_after(5, 24, 2), "attach seeds the cursor")
	assert_false(cue.is_fresh_after(3, 25, 2), "optional feedback expires")


func test_corrections_are_absolute_samples_within_one_emitter_epoch() -> void:
	var first := SpellTypes.FlightCorrection.new()
	assert_false(first.supersedes(null), "an uninitialized correction is not a sample")
	first.emitter_id = 8
	first.authority_tick = 23
	assert_true(first.supersedes(null))
	var next := SpellTypes.FlightCorrection.new()
	next.emitter_id = 8
	next.authority_tick = 24
	_expect(next.supersedes(first), "the latest absolute sample supersedes the old sample")
	assert_false(first.supersedes(next))
	next.epoch = 1
	assert_false(next.supersedes(first), "epochs require a fresh baseline")
