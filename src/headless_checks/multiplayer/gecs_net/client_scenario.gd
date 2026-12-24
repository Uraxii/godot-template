extends Node

const FIXTURE := preload("check_fixture.gd")
const MSG := GecsNetTypes.MsgType
const PIPE := GecsNetTypes.Pipe


class ObservedQueue:
	extends GecsNetMessageQueue

	signal message_draining(pipe: int, message: PackedByteArray)

	func drain_inbound() -> Array[Dictionary]:
		var messages := super.drain_inbound()
		for message in messages:
			message_draining.emit(message[&"pipe"], message[&"data"])
		return messages


var _fixture: FIXTURE
var _client := GecsNetClient.new()
var _cue_count: int = 0
var _motion_pipe_seen: bool = false
var _health_pipe_seen: bool = false
var _baseline_seen: bool = false
var _updates_seen: bool = false
var _hidden_seen: bool = false
var _revealed_seen: bool = false
var _owner_updated: bool = false
var _perturbed: bool = false
var _reconciled: bool = false
var _verified: bool = false
var _finished: bool = false


func start(fixture: FIXTURE, port: int) -> void:
	_fixture = fixture
	var observed := ObservedQueue.new()
	observed.message_draining.connect(_observe_message)
	fixture.router.queue = observed
	add_child(_client)
	_client.setup(fixture.world, fixture.registry, fixture.router)
	_client.cue_received.connect(_on_cue)
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client("127.0.0.1", port) != OK:
		fixture.fail("Cannot connect to ENet host")
		return
	multiplayer.multiplayer_peer = peer


func tick() -> void:
	if _finished:
		return
	if _verified:
		if _fixture.reached(FIXTURE.HOST_CLOSED):
			_finished = true
			multiplayer.multiplayer_peer.close()
			_fixture.finish()
		return
	_client.tick()
	if _finished:
		return
	if _fixture.role == FIXTURE.LATE_CLIENT:
		_check_late_join()
	else:
		_check_normal_sync()
		if _fixture.role == FIXTURE.CLIENT_A:
			_check_owner_and_reconcile()
		else:
			_check_hide_and_reveal()
	if _fixture.reached(FIXTURE.FINISH_REQUESTED):
		_finish()


func _observe_message(pipe: int, message: PackedByteArray) -> void:
	var fields := GecsNetWireCodec.decode_message(message)
	var entity_id: int = fields.get(&"entity_id", 0)
	var comp_id: int = fields.get(&"comp_id", 0)
	var comp_ids: Array[int] = []
	if fields.has(&"comp_ids"):
		comp_ids = fields[&"comp_ids"]
	if (
		_fixture.role != FIXTURE.CLIENT_A
		and (comp_id == FIXTURE.INVENTORY_ID or FIXTURE.INVENTORY_ID in comp_ids)
	):
		_finished = true
		_fixture.fail("Received OWNER_ONLY inventory on the wire")
	elif entity_id == FIXTURE.HIDDEN_ID and not _allows_hidden_entity():
		_finished = true
		_fixture.fail("Received the hidden entity on the wire")
	elif entity_id == FIXTURE.SHARED_ID and fields.get(&"msg_type") == MSG.COMP_UPDATE:
		if comp_id == FIXTURE.MOTION_ID and pipe == PIPE.UNRELIABLE_ORDERED:
			_motion_pipe_seen = fields[&"value"] == FIXTURE.SHARED_UPDATED.x
		elif comp_id == FIXTURE.HEALTH_ID and pipe == PIPE.RELIABLE:
			_health_pipe_seen = fields[&"value"] == FIXTURE.SHARED_UPDATED.y


func _allows_hidden_entity() -> bool:
	return (
		_fixture.role == FIXTURE.CLIENT_B
		and (not _hidden_seen or _fixture.reached(FIXTURE.REVEAL_REQUESTED))
	)


func _check_normal_sync() -> void:
	if not _baseline_seen and _fixture.has_values(FIXTURE.SHARED_ID, FIXTURE.SHARED_INITIAL):
		var ready := _fixture.has_value(
			FIXTURE.SHARED_ID, FIXTURE.Inventory, FIXTURE.PRIVATE_INITIAL
		)
		if _fixture.role == FIXTURE.CLIENT_B:
			ready = _fixture.has_values(FIXTURE.HIDDEN_ID, FIXTURE.HIDDEN_INITIAL)
		if ready:
			_baseline_seen = _record("baseline")
	if (
		not _updates_seen
		and _motion_pipe_seen
		and _health_pipe_seen
		and _fixture.has_values(FIXTURE.SHARED_ID, FIXTURE.SHARED_UPDATED)
	):
		_updates_seen = _record("updated")


func _check_hide_and_reveal() -> void:
	if not _hidden_seen and _fixture.reached(FIXTURE.HIDE_REQUESTED):
		if not _fixture.world.get_entity_by_id(FIXTURE.HIDDEN_ID):
			_hidden_seen = _record("hidden")
	if _hidden_seen and not _revealed_seen and _fixture.reached(FIXTURE.REVEAL_REQUESTED):
		if _fixture.has_values(FIXTURE.HIDDEN_ID, FIXTURE.HIDDEN_UPDATED):
			_revealed_seen = _record("revealed")


func _check_owner_and_reconcile() -> void:
	if (
		not _owner_updated
		and _fixture.has_value(FIXTURE.SHARED_ID, FIXTURE.Inventory, FIXTURE.PRIVATE_UPDATED)
	):
		_owner_updated = _record("owner_updated")
	if not _perturbed and _fixture.reached(FIXTURE.PERTURB_REQUESTED):
		var health := _fixture.get_value(FIXTURE.SHARED_ID, FIXTURE.Health)
		health.value = FIXTURE.POISONED_HEALTH
		if health.value != FIXTURE.POISONED_HEALTH:
			_fixture.fail("Cannot perturb the replicated health")
			return
		_perturbed = _record("perturbed")
	elif _perturbed and not _reconciled:
		if _fixture.has_values(FIXTURE.SHARED_ID, FIXTURE.SHARED_UPDATED):
			_reconciled = _record("reconciled")


func _check_late_join() -> void:
	if not _baseline_seen and _fixture.has_values(FIXTURE.SHARED_ID, FIXTURE.SHARED_UPDATED):
		_baseline_seen = _record("joined")


func _on_cue(entity_id: int, cue_id: int, payload: Variant) -> void:
	_cue_count += 1
	if _fixture.role == FIXTURE.LATE_CLIENT:
		_fixture.fail("Replayed a cue to the late client")
	elif (
		_cue_count != 1
		or entity_id != FIXTURE.SHARED_ID
		or cue_id != FIXTURE.CUE_ID
		or payload != FIXTURE.CUE_PAYLOAD
	):
		_fixture.fail("Unexpected cue")
	else:
		_record("cue")


func _finish() -> void:
	if not _fixture.has_values(FIXTURE.SHARED_ID, FIXTURE.SHARED_UPDATED):
		_fixture.fail("Shared entity did not converge")
		return
	if _fixture.role == FIXTURE.LATE_CLIENT:
		if not _baseline_seen or _cue_count != 0:
			_fixture.fail("Late-join state or cue count is incorrect")
			return
		print("GECS Net PASS: late join (no hidden state or replayed cues)")
	elif not _updates_seen or _cue_count != 1:
		_fixture.fail("Initial client did not receive the update and cue")
		return
	elif _fixture.role == FIXTURE.CLIENT_A and not _reconciled:
		_fixture.fail("Authoritative health was not restored")
		return
	elif _fixture.role == FIXTURE.CLIENT_B and not _revealed_seen:
		_fixture.fail("Hidden entity did not re-appear with full state")
		return
	_verified = _record("finished")


func _record(stage: String) -> bool:
	return _fixture.checkpoint(_fixture.role + "_" + stage)
