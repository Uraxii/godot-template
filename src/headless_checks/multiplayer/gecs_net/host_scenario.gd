extends Node

enum Phase { BASELINE, NORMAL, HIDE, ISOLATION, REVEAL, CUE, LATE_JOIN, RECONCILE, FINISH }

const FIXTURE := preload("check_fixture.gd")
const RETRY_MOTION_TICKS := 10
const ISOLATION_MIN_TICKS := 8
const RECONCILE_INTERVAL_TICKS := 5

var _fixture: FIXTURE
var _server := GecsNetServer.new()
var _peers: Dictionary[String, int] = {}
var _phase: Phase = Phase.BASELINE
var _phase_ticks: int = 0
var _reveal_to_b: bool = true
var _isolated_bytes: int


func start(fixture: FIXTURE, port: int) -> void:
	_fixture = fixture
	add_child(_server)
	_server.setup(fixture.world, fixture.registry, fixture.router)
	_server.reconcile_interval_ticks = 0
	_server.audience_index.entity_relevance_predicate = _can_see
	_add_entity(FIXTURE.SHARED_ID, FIXTURE.SHARED_INITIAL)
	_add_entity(FIXTURE.HIDDEN_ID, FIXTURE.HIDDEN_INITIAL)
	var inventory := FIXTURE.Inventory.new()
	inventory.value = FIXTURE.PRIVATE_INITIAL
	fixture.world.get_entity_by_id(FIXTURE.SHARED_ID).add_component(inventory)
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip("127.0.0.1")
	if peer.create_server(port, FIXTURE.CLIENTS.size()) != OK:
		fixture.fail("Cannot start ENet host")
		return
	multiplayer.peer_connected.connect(_add_peer)
	multiplayer.peer_disconnected.connect(_server.remove_peer)
	multiplayer.multiplayer_peer = peer
	print("GECS Net host ready")


func tick() -> void:
	_server.tick()
	_phase_ticks += 1
	match _phase:
		Phase.BASELINE:
			if _both_reached("baseline"):
				_set_values(FIXTURE.SHARED_ID, FIXTURE.SHARED_UPDATED)
				_advance(Phase.NORMAL)
		Phase.NORMAL:
			_check_normal_sync()
		Phase.HIDE:
			if _fixture.reached("client_b_hidden"):
				_isolated_bytes = _bytes_to_b()
				_set_values(FIXTURE.HIDDEN_ID, FIXTURE.HIDDEN_UPDATED)
				var inventory := _fixture.get_value(FIXTURE.SHARED_ID, FIXTURE.Inventory)
				inventory.value = FIXTURE.PRIVATE_UPDATED
				_advance(Phase.ISOLATION)
		Phase.ISOLATION:
			_check_isolation()
		Phase.REVEAL:
			if _fixture.reached("client_b_revealed"):
				print("GECS Net PASS: re-appear full refresh")
				_server.send_cue(FIXTURE.SHARED_ID, FIXTURE.CUE_ID, FIXTURE.CUE_PAYLOAD)
				_advance(Phase.CUE)
		Phase.CUE:
			if _both_reached("cue"):
				print("GECS Net ready for late_client")
				_advance(Phase.LATE_JOIN)
		Phase.LATE_JOIN:
			_check_late_join()
		Phase.RECONCILE:
			if _fixture.reached("client_a_reconciled"):
				print("GECS Net PASS: periodic reconciliation")
				_server.reconcile_interval_ticks = 0
				if _fixture.checkpoint(FIXTURE.FINISH_REQUESTED):
					_advance(Phase.FINISH)
		Phase.FINISH:
			if _both_reached("finished") and _fixture.reached("late_client_finished"):
				multiplayer.multiplayer_peer.close()
				if _fixture.checkpoint(FIXTURE.HOST_CLOSED):
					_fixture.finish()


func _add_peer(peer_id: int) -> void:
	if _peers.size() >= FIXTURE.CLIENTS.size():
		_fixture.fail("Unexpected peer")
		return
	var role: String = FIXTURE.CLIENTS[_peers.size()]
	var meta := GecsNetPeerMeta.new()
	meta.peer_id = peer_id
	meta.seats = [0]
	if not _server.add_peer(peer_id, meta):
		_fixture.fail("Cannot register %s with valid metadata" % role)
		return
	_peers[role] = peer_id
	if role == FIXTURE.CLIENT_A:
		_server.set_entity_owner(FIXTURE.SHARED_ID, peer_id)
	print("GECS Net registered ", role)


func _check_normal_sync() -> void:
	if _both_reached("updated"):
		print("GECS Net PASS: normal sync")
		_reveal_to_b = false
		_server.refresh_visibility(_fixture.world.get_entity_by_id(FIXTURE.HIDDEN_ID))
		if _fixture.checkpoint(FIXTURE.HIDE_REQUESTED):
			_advance(Phase.HIDE)
	elif _phase_ticks % RETRY_MOTION_TICKS == 0:
		var entity := _fixture.world.get_entity_by_id(FIXTURE.SHARED_ID)
		_server.mark_property_dirty(entity, entity.get_component(FIXTURE.Motion), &"value")


func _check_isolation() -> void:
	var delta := _bytes_to_b() - _isolated_bytes
	if delta != 0:
		_fixture.fail("client_b received %d bytes during the unauthorized mutation window" % delta)
		return
	if _phase_ticks < ISOLATION_MIN_TICKS or not _fixture.reached("client_a_owner_updated"):
		return
	print("GECS Net PASS: isolation (0 bytes to client_b)")
	if _fixture.checkpoint(FIXTURE.REVEAL_REQUESTED):
		_reveal_to_b = true
		_server.refresh_visibility(_fixture.world.get_entity_by_id(FIXTURE.HIDDEN_ID))
		_advance(Phase.REVEAL)


func _check_late_join() -> void:
	if not _fixture.reached("late_client_joined"):
		return
	if not _fixture.reached(FIXTURE.PERTURB_REQUESTED):
		_fixture.checkpoint(FIXTURE.PERTURB_REQUESTED)
	if not _fixture.reached("client_a_perturbed"):
		return
	_server.reconcile_interval_ticks = RECONCILE_INTERVAL_TICKS
	_advance(Phase.RECONCILE)


func _advance(next: Phase) -> void:
	_phase = next
	_phase_ticks = 0


func _both_reached(stage: String) -> bool:
	return _fixture.reached("client_a_" + stage) and _fixture.reached("client_b_" + stage)


func _bytes_to_b() -> int:
	return _fixture.router.queue.bytes_sent_by_peer.get(_peers[FIXTURE.CLIENT_B], 0)


func _can_see(entity: Entity, peer_id: int) -> bool:
	if entity.id != FIXTURE.HIDDEN_ID:
		return true
	return _reveal_to_b and peer_id == _peers.get(FIXTURE.CLIENT_B, 0)


func _add_entity(id: int, values: Vector2i) -> void:
	var motion := FIXTURE.Motion.new()
	motion.value = values.x
	var health := FIXTURE.Health.new()
	health.value = values.y
	var entity := Entity.new()
	entity.id = id
	entity.add_component(motion)
	entity.add_component(health)
	_fixture.world.add_entity(entity)


func _set_values(id: int, values: Vector2i) -> void:
	_fixture.get_value(id, FIXTURE.Motion).value = values.x
	_fixture.get_value(id, FIXTURE.Health).value = values.y
