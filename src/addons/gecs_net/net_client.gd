class_name GecsNetClient
extends Node

signal cue_received(entity_id: int, cue_id: int, payload: Variant)

const MSG := GecsNetTypes.MsgType
const RELIABLE := GecsNetTypes.Pipe.RELIABLE
const SERVER_ID := 1


class Replica:
	var comp_ids: Dictionary[int, bool] = {}
	var visible: bool = true


var world: World
var registry: GecsNetRegistry
var router: GecsNetMessageRouter
var last_seq: Dictionary[int, Dictionary] = {}

var _replicas: Dictionary[int, Replica] = {}
var _replicated_entities: Dictionary[int, Entity] = {}
var _reconcile_ids: Dictionary[int, bool] = {}
var _next_replica_id: int = -1


func setup(
	replica_world: World, replication_registry: GecsNetRegistry, messages: GecsNetMessageRouter
) -> void:
	world = replica_world
	world.set_entity_range(GecsNetTypes.CLIENT_LOCAL_ID_MIN - 1, GecsNetTypes.CLIENT_LOCAL_ID_MAX)
	registry = replication_registry
	router = messages


func tick() -> void:
	if not world or not registry or not router:
		return
	router.drain_and_dispatch(_dispatch)
	router.flush_all()


func send_intent(entity_id: int, seat_id: int, intent_id: int, payload: Variant = null) -> void:
	if not router:
		return
	var message := GecsNetWireCodec.encode_event(MSG.INTENT, entity_id, seat_id, intent_id, payload)
	router.queue.enqueue_outbound(SERVER_ID, RELIABLE, message)


func get_replicated_entity(server_entity_id: int) -> Entity:
	var entity: Entity = _replicated_entities.get(server_entity_id)
	if not is_instance_valid(entity) or world.get_entity_by_id(entity.id) != entity:
		return null
	return entity


func _dispatch(peer_id: int, pipe: int, message: PackedByteArray) -> void:
	if peer_id != SERVER_ID or (pipe != RELIABLE and message[0] != MSG.COMP_UPDATE):
		return
	var fields := GecsNetWireCodec.decode_message(message)
	if fields.is_empty():
		return
	var entity_id: int = fields[&"entity_id"]
	var msg_type: int = fields[&"msg_type"]
	if (
		not GecsNetTypes.is_server_id(entity_id)
		and not (msg_type == MSG.RECONCILE and entity_id == 0)
	):
		return
	match msg_type:
		MSG.SPAWN:
			_ensure_entity(entity_id)
		MSG.DESPAWN:
			_despawn(entity_id)
		MSG.COMP_UPDATE:
			_apply_property(entity_id, fields, false)
		MSG.SNAPSHOT, MSG.RECONCILE:
			_apply_full_state(entity_id, fields)
		MSG.CUE:
			var cue_id: int = fields[&"cue_id"]
			if registry.get_cue_name(cue_id) != &"":
				cue_received.emit(entity_id, cue_id, fields[&"value"])


func _ensure_entity(entity_id: int) -> Entity:
	if not _replicas.has(entity_id):
		_replicas[entity_id] = Replica.new()
	var entity := get_replicated_entity(entity_id)
	if not entity:
		entity = Entity.new()
		entity.id = _allocate_replica_id(entity_id)
		_replicated_entities[entity_id] = entity
		world.add_entity(entity)
	return entity


func _allocate_replica_id(server_entity_id: int) -> int:
	if not world.has_entity_with_id(server_entity_id):
		return server_entity_id
	while world.has_entity_with_id(_next_replica_id):
		_next_replica_id -= 1
	var replica_id := _next_replica_id
	_next_replica_id -= 1
	return replica_id


func _despawn(entity_id: int) -> void:
	if not _replicas.erase(entity_id):
		return
	last_seq.erase(entity_id)
	var entity := get_replicated_entity(entity_id)
	_replicated_entities.erase(entity_id)
	if entity:
		world.remove_entity(entity)


func _apply_full_state(entity_id: int, fields: Dictionary[StringName, Variant]) -> void:
	var reconcile: bool = fields[&"msg_type"] == MSG.RECONCILE
	if entity_id == 0:
		if fields.has(&"comp_ids") and fields[&"comp_ids"].is_empty():
			_finish_reconcile()
		return
	if fields.has(&"hidden"):
		var replica: Replica = _replicas.get(entity_id)
		if replica:
			_apply_manifest(entity_id, [], false)
		return
	if fields.has(&"comp_ids"):
		var comp_ids: Array[int] = fields[&"comp_ids"]
		_apply_manifest(entity_id, comp_ids, true)
		if reconcile:
			_reconcile_ids[entity_id] = true
		return
	_apply_property(entity_id, fields, true)


func _apply_manifest(entity_id: int, comp_ids: Array[int], visible: bool) -> void:
	var entity := _ensure_entity(entity_id)
	var replica := _replicas[entity_id]
	for comp_id in replica.comp_ids:
		if comp_id not in comp_ids:
			var script := registry.get_component_script(comp_id)
			var component := entity.get_component(script)
			if component:
				entity.remove_component(component)
	replica.comp_ids.clear()
	replica.visible = visible
	for comp_id in comp_ids:
		var script := registry.get_component_script(comp_id)
		if not script:
			continue
		if not entity.has_component(script):
			var component: Component = script.new() as Component
			if not component:
				continue
			entity.add_component(component)
		replica.comp_ids[comp_id] = true


func _apply_property(
	entity_id: int, fields: Dictionary[StringName, Variant], allow_equal: bool
) -> void:
	var replica: Replica = _replicas.get(entity_id)
	var comp_id: int = fields[&"comp_id"]
	if not replica or not replica.visible or not replica.comp_ids.has(comp_id):
		return
	var entity := get_replicated_entity(entity_id)
	if not entity:
		return
	var component := entity.get_component(registry.get_component_script(comp_id))
	var prop_id: int = fields[&"prop_id"]
	var prop_name := registry.get_property_name(comp_id, prop_id)
	if not component or prop_name == &"":
		return
	var by_component: Dictionary = last_seq.get_or_add(entity_id, {})
	var stamps: Dictionary = by_component.get_or_add(comp_id, {})
	var seq: int = fields[&"seq"]
	var previous: int = stamps.get(prop_id, -1)
	if seq < previous or (seq == previous and not allow_equal):
		return
	component.set(prop_name, fields[&"value"])
	stamps[prop_id] = seq


func _finish_reconcile() -> void:
	for entity_id in _replicas.keys():
		if _replicas[entity_id].visible and not _reconcile_ids.has(entity_id):
			_despawn(entity_id)
	_reconcile_ids.clear()
