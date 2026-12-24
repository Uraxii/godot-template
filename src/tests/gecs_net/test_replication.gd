extends GutTest

const MSG := GecsNetTypes.MsgType
const AUDIENCE := GecsNetTypes.Audience
const PIPE := GecsNetTypes.Pipe
const OWNER := 2
const VIEWER := 3
const LATE_JOINER := 4
const COMP_ID := 7
const PROP_ID := 5
const CUE_ID := 3
const INTENT_ID := 8


class Counter:
	extends Component

	var count: int = 0:
		set(value):
			var old := count
			count = value
			property_changed.emit(self, "count", old, value)


var _server: GecsNetServer
var _router: GecsNetMessageRouter
var _registry: GecsNetRegistry
var _config: GecsNetRegistry.SyncConfig
var _entity: Entity
var _counter: Counter
var _client_routers: Dictionary[int, GecsNetMessageRouter]
var _drop_unreliable: bool
var _hidden: Dictionary[int, bool]


func before_each() -> void:
	_client_routers = {}
	_hidden = {}
	_drop_unreliable = false
	_registry = GecsNetRegistry.new()
	_config = GecsNetRegistry.SyncConfig.new()
	_registry.register_component(Counter, COMP_ID, _config)
	_registry.register_property(COMP_ID, &"count", PROP_ID)
	_registry.register_cue(&"counted", CUE_ID)
	_registry.register_intent(&"count", INTENT_ID)
	_router = GecsNetMessageRouter.new()
	add_child_autofree(_router)
	_router.transport_send = _deliver
	_server = GecsNetServer.new()
	add_child_autofree(_server)
	_server.setup(_new_world(), _registry, _router)
	_server.reconcile_interval_ticks = 0
	_entity = Entity.new()
	_counter = Counter.new()
	_entity.add_component(_counter)
	_server.world.add_entity(_entity)


func test_peer_gate_and_owner_only_deltas_send_zero_bytes_to_other_peers() -> void:
	_config.audience = AUDIENCE.OWNER_ONLY
	var owner := _new_client(OWNER)
	var viewer := _new_client(VIEWER)
	assert_false(_server.add_peer(VIEWER, GecsNetPeerMeta.new()))
	assert_false(_server.add_peer(VIEWER, null))
	assert_true(_server.add_peer(OWNER, _meta(OWNER, [0, 1])))
	_server.set_entity_owner(_entity.id, OWNER, 1)
	_server.tick()
	owner.tick()
	viewer.tick()
	assert_not_null(_client_counter(owner))
	assert_null(viewer.world.get_entity_by_id(_entity.id))
	assert_eq(_bytes(VIEWER), 0)
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	_server.tick()
	viewer.tick()
	assert_not_null(viewer.world.get_entity_by_id(_entity.id))
	assert_null(_client_counter(viewer))
	var baseline := _bytes(VIEWER)
	_counter.count = 71
	_server.tick()
	owner.tick()
	viewer.tick()
	assert_eq(_client_counter(owner).count, 71)
	assert_eq(_bytes(VIEWER), baseline)


func test_relevance_hide_reappear_and_late_join_do_not_leak_state_or_cues() -> void:
	var viewer := _new_client(VIEWER)
	var cues: Array = []
	viewer.cue_received.connect(
		func(_id: int, _cue: int, payload: Variant) -> void: cues.append(payload)
	)
	_server.audience_index.entity_relevance_predicate = _can_see
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	_server.tick()
	viewer.tick()
	_server.send_cue(_entity.id, &"counted", "before join")
	_hidden[LATE_JOINER] = true
	var late := _new_client(LATE_JOINER)
	late.cue_received.connect(
		func(_id: int, _cue: int, payload: Variant) -> void: cues.append(payload)
	)
	assert_true(_server.add_peer(LATE_JOINER, _meta(LATE_JOINER)))
	_server.tick()
	viewer.tick()
	late.tick()
	assert_eq(cues, ["before join"])
	assert_null(late.world.get_entity_by_id(_entity.id))
	assert_eq(_bytes(LATE_JOINER), 0)
	_hidden[VIEWER] = true
	_server.refresh_visibility(_entity)
	_server.tick()
	viewer.tick()
	assert_null(viewer.world.get_entity_by_id(_entity.id))
	var baseline := _bytes(VIEWER)
	_counter.count = 94
	_server.send_cue(_entity.id, CUE_ID, "hidden")
	_server.tick()
	assert_eq(_bytes(VIEWER), baseline)
	_hidden.erase(VIEWER)
	_server.refresh_visibility(_entity)
	_server.tick()
	viewer.tick()
	assert_eq(_client_counter(viewer).count, 94)
	assert_eq(cues, ["before join"])


func test_unreliable_loss_settles_and_stale_sequences_do_not_overwrite() -> void:
	_config.priority = GecsNetTypes.Priority.HIGH
	var viewer := _new_client(VIEWER)
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	_server.tick()
	viewer.tick()
	_drop_unreliable = true
	_counter.count = 41
	_server.tick()
	_server.tick()
	viewer.tick()
	assert_eq(_client_counter(viewer).count, 0)
	_server.tick()
	viewer.tick()
	assert_eq(_client_counter(viewer).count, 41)
	var update := GecsNetWireCodec.encode_property(
		MSG.COMP_UPDATE, _entity.id, COMP_ID, PROP_ID, 0, 9
	)
	_receive(viewer.router, 1, PIPE.UNRELIABLE_ORDERED, update)
	_receive(viewer.router, VIEWER, PIPE.RELIABLE, update)
	viewer.tick()
	assert_eq(_client_counter(viewer).count, 41)
	assert_eq(viewer.last_seq[_entity.id][COMP_ID][PROP_ID], 1)


func test_team_changes_and_reconcile_restore_only_authorized_components() -> void:
	_config.audience = AUDIENCE.TEAM
	_config.team_id = 6
	var viewer := _new_client(VIEWER)
	var meta := _meta(VIEWER)
	meta.team_id = 6
	_counter.count = 22
	assert_true(_server.add_peer(VIEWER, meta))
	_server.tick()
	viewer.tick()
	var replica := _client_counter(viewer)
	assert_eq(replica.count, 22)
	replica.count = -1
	_server.reconcile_interval_ticks = 1
	_server.tick()
	viewer.tick()
	assert_eq(replica.count, 22)
	meta.team_id = 9
	_server.update_peer_meta(VIEWER, meta)
	_server.tick()
	viewer.tick()
	assert_null(_client_counter(viewer))
	meta.team_id = 6
	_server.update_peer_meta(VIEWER, meta)
	_counter.count = 23
	_server.tick()
	viewer.tick()
	assert_eq(_client_counter(viewer).count, 23)


func test_keep_shell_removes_components_until_reappear_and_despawns_on_removal() -> void:
	_server.hidden_policy = GecsNetTypes.HiddenPolicy.KEEP_SHELL
	_server.audience_index.entity_relevance_predicate = _can_see
	var viewer := _new_client(VIEWER)
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	_server.tick()
	viewer.tick()
	var shell := viewer.world.get_entity_by_id(_entity.id)
	_hidden[VIEWER] = true
	_server.refresh_visibility(_entity)
	_server.reconcile_interval_ticks = 1
	_server.tick()
	viewer.tick()
	assert_same(viewer.world.get_entity_by_id(_entity.id), shell)
	assert_null(_client_counter(viewer))
	_hidden.erase(VIEWER)
	_server.refresh_visibility(_entity)
	_server.tick()
	viewer.tick()
	assert_same(viewer.world.get_entity_by_id(_entity.id), shell)
	assert_not_null(_client_counter(viewer))
	_server.world.remove_entity(_entity)
	_server.tick()
	viewer.tick()
	assert_null(viewer.world.get_entity_by_id(_entity.id))
	assert_false(viewer.last_seq.has(_entity.id))


func test_custom_predicate_narrows_team_scope_for_late_join_and_live_updates() -> void:
	_config.audience = AUDIENCE.TEAM
	_config.group = &"squad"
	_config.can_sync = func(_target: Entity, _component: Component, peer_id: int) -> bool:
		return peer_id != VIEWER
	var owner := _new_client(OWNER)
	var viewer := _new_client(VIEWER)
	for peer_id: int in [OWNER, VIEWER]:
		var meta := _meta(peer_id)
		meta.groups = [&"squad"]
		assert_true(_server.add_peer(peer_id, meta))
	_server.tick()
	owner.tick()
	viewer.tick()
	assert_null(_client_counter(viewer))
	var baseline := _bytes(VIEWER)
	_counter.count = 8
	_server.tick()
	owner.tick()
	viewer.tick()
	assert_eq(_client_counter(owner).count, 8)
	assert_eq(_bytes(VIEWER), baseline)


func test_spawn_updates_and_despawn_do_not_touch_a_client_only_entity() -> void:
	var viewer := _new_client(VIEWER)
	var local := Entity.new()
	var local_counter := Counter.new()
	local_counter.count = 63
	local.add_component(local_counter)
	var server_id := _entity.id
	local.id = server_id
	viewer.world.add_entity(local)
	_counter.count = 17
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	_server.tick()
	viewer.tick()
	var replica := viewer.get_replicated_entity(server_id)
	assert_not_null(replica)
	assert_ne(replica.id, local.id)
	assert_same(viewer.world.get_entity_by_id(local.id), local)
	assert_eq((replica.get_component(Counter) as Counter).count, 17)
	_counter.count = 23
	_server.tick()
	viewer.tick()
	assert_eq((replica.get_component(Counter) as Counter).count, 23)
	assert_eq(local_counter.count, 63)
	_server.world.remove_entity(_entity)
	_server.tick()
	viewer.tick()
	assert_null(viewer.get_replicated_entity(server_id))
	assert_null(viewer.world.get_entity_by_id(replica.id))
	assert_same(viewer.world.get_entity_by_id(local.id), local)
	assert_eq(local_counter.count, 63)


func test_reconcile_removes_an_orphan_but_preserves_local_entities() -> void:
	var viewer := _new_client(VIEWER)
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	var local := Entity.new()
	local.id = 120
	viewer.world.add_entity(local)
	var orphan := GecsNetWireCodec.encode_entity(MSG.SPAWN, 99)
	_receive(viewer.router, 1, PIPE.RELIABLE, orphan)
	viewer.tick()
	assert_not_null(viewer.world.get_entity_by_id(99))
	_server.reconcile_interval_ticks = 1
	_server.tick()
	viewer.tick()
	assert_null(viewer.world.get_entity_by_id(99))
	assert_same(viewer.world.get_entity_by_id(local.id), local)


func test_server_messages_cannot_change_entities_in_the_client_local_range() -> void:
	var viewer := _new_client(VIEWER)
	var local := Entity.new()
	var local_counter := Counter.new()
	local_counter.count = 63
	local.add_component(local_counter)
	viewer.world.add_entity(local)
	var local_id := local.id
	assert_eq(local_id, GecsNetTypes.CLIENT_LOCAL_ID_MIN)
	assert_eq(_entity.id, GecsNetTypes.SERVER_ID_MIN)
	var messages: Array[PackedByteArray] = [
		GecsNetWireCodec.encode_entity(MSG.SPAWN, local_id),
		GecsNetWireCodec.encode_manifest(MSG.SNAPSHOT, local_id, [COMP_ID]),
		GecsNetWireCodec.encode_property(MSG.SNAPSHOT, local_id, COMP_ID, PROP_ID, 1, 10),
		GecsNetWireCodec.encode_property(MSG.COMP_UPDATE, local_id, COMP_ID, PROP_ID, 2, 11),
		GecsNetWireCodec.encode_manifest(MSG.RECONCILE, local_id, [COMP_ID]),
		GecsNetWireCodec.encode_property(MSG.RECONCILE, local_id, COMP_ID, PROP_ID, 3, 12),
		GecsNetWireCodec.encode_manifest(MSG.RECONCILE, 0, []),
		GecsNetWireCodec.encode_hide(local_id),
		GecsNetWireCodec.encode_entity(MSG.DESPAWN, local_id),
	]
	for message in messages:
		_receive(viewer.router, 1, PIPE.RELIABLE, message)
		viewer.tick()
		assert_same(viewer.world.get_entity_by_id(local_id), local)
		assert_same(local.get_component(Counter), local_counter)
		assert_eq(local_counter.count, 63)
		assert_null(viewer.get_replicated_entity(local_id))
		assert_eq(viewer.world.entities.size(), 1)


func test_slot_ranges_survive_replica_removal_and_local_id_recycling() -> void:
	var viewer := _new_client(VIEWER)
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	var server_id := _entity.id
	_server.tick()
	viewer.tick()
	assert_not_null(viewer.get_replicated_entity(server_id))
	_server.world.remove_entity(_entity)
	_server.tick()
	viewer.tick()
	assert_null(viewer.get_replicated_entity(server_id))
	var local := Entity.new()
	viewer.world.add_entity(local)
	var local_id := local.id
	assert_eq(local_id, GecsNetTypes.CLIENT_LOCAL_ID_MIN)
	viewer.world.remove_entity(local)
	var next_local := Entity.new()
	viewer.world.add_entity(next_local)
	assert_ne(next_local.id, local_id)
	assert_true(GecsNetTypes.is_client_local_id(next_local.id))
	var next_server := Entity.new()
	_server.world.add_entity(next_server)
	assert_ne(next_server.id, server_id)
	assert_true(GecsNetTypes.is_server_id(next_server.id))
	_server.tick()
	viewer.tick()
	assert_not_null(viewer.get_replicated_entity(next_server.id))
	assert_same(viewer.world.get_entity_by_id(next_local.id), next_local)


func test_server_does_not_replicate_preassigned_client_local_ids() -> void:
	var viewer := _new_client(VIEWER)
	var entity := Entity.new()
	entity.id = GecsNetTypes.CLIENT_LOCAL_ID_MAX
	var counter := Counter.new()
	entity.add_component(counter)
	_server.world.add_entity(entity)
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER)))
	_server.tick()
	viewer.tick()
	assert_eq(viewer.world.entities.size(), 1)
	var baseline := _bytes(VIEWER)
	counter.count = 12
	_server.world.remove_entity(entity)
	_server.tick()
	viewer.tick()
	assert_eq(_bytes(VIEWER), baseline)


func test_intents_require_a_ready_peer_matching_the_owner_seat() -> void:
	var owner := _new_client(OWNER)
	var viewer := _new_client(VIEWER)
	assert_true(_server.add_peer(OWNER, _meta(OWNER, [0, 1])))
	assert_true(_server.add_peer(VIEWER, _meta(VIEWER, [0, 1])))
	_server.set_entity_owner(_entity.id, OWNER, 1)
	var intents: Array = []
	_server.intent_received.connect(
		func(id: int, peer: int, seat: int, kind: int, payload: Variant) -> void:
			intents.append([id, peer, seat, kind, payload])
	)
	owner.send_intent(_entity.id, 1, INTENT_ID, 70)
	owner.send_intent(_entity.id, 0, INTENT_ID)
	viewer.send_intent(_entity.id, 1, INTENT_ID)
	owner.tick()
	viewer.tick()
	var forged := GecsNetWireCodec.encode_event(MSG.INTENT, _entity.id, 1, INTENT_ID, null)
	_receive(_router, LATE_JOINER, PIPE.RELIABLE, forged)
	assert_true(intents.is_empty())
	_server.tick()
	assert_eq(intents, [[_entity.id, OWNER, 1, INTENT_ID, 70]])
	assert_eq(_server.rejected_intents, 3)


func _new_world() -> World:
	var world := World.new()
	add_child_autofree(world)
	return world


func _new_client(peer_id: int) -> GecsNetClient:
	var client := GecsNetClient.new()
	add_child_autofree(client)
	var client_router := GecsNetMessageRouter.new()
	add_child_autofree(client_router)
	_client_routers[peer_id] = client_router
	client_router.transport_send = func(to: int, pipe: int, packet: PackedByteArray) -> void:
		if to == 1:
			_router.queue.enqueue_inbound(peer_id, pipe, packet)
	client.setup(_new_world(), _registry, client_router)
	return client


func _deliver(peer_id: int, pipe: int, packet: PackedByteArray) -> void:
	if _drop_unreliable and pipe == PIPE.UNRELIABLE_ORDERED:
		return
	if _client_routers.has(peer_id):
		_client_routers[peer_id].queue.enqueue_inbound(1, pipe, packet)


func _can_see(_target: Entity, peer_id: int) -> bool:
	return not _hidden.has(peer_id)


func _bytes(peer_id: int) -> int:
	return _router.queue.bytes_sent_by_peer.get(peer_id, 0)


func _client_counter(client: GecsNetClient) -> Counter:
	var entity := client.world.get_entity_by_id(_entity.id)
	return entity.get_component(Counter) as Counter if entity else null


static func _meta(peer_id: int, seats: Array[int] = [0]) -> GecsNetPeerMeta:
	var meta := GecsNetPeerMeta.new()
	meta.peer_id = peer_id
	meta.seats = seats
	return meta


static func _receive(
	router: GecsNetMessageRouter, sender: int, pipe: int, message: PackedByteArray
) -> void:
	router.queue.enqueue_inbound(sender, pipe, GecsNetWireCodec.pack_batch([message])[0])
