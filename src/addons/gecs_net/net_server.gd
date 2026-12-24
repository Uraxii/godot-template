class_name GecsNetServer
extends Node

signal intent_received(entity_id: int, peer_id: int, seat_id: int, intent_id: int, payload: Variant)

const MSG := GecsNetTypes.MsgType
const PIPE := GecsNetTypes.Pipe


class Stamp:
	var entity_id: int
	var comp_id: int
	var prop_id: int
	var seq: int = 0
	var settle_at: int

	func _init(id: int, key: Vector2i) -> void:
		entity_id = id
		comp_id = key.x
		prop_id = key.y


class Replica:
	var entity: Entity
	var stamps: Dictionary[Vector2i, Stamp] = {}

	func _init(source: Entity) -> void:
		entity = source


class PeerView:
	var visible: Dictionary[int, bool] = {}
	var known_components: Dictionary[int, Array] = {}


class Cue:
	var entity_id: int
	var audience: int
	var team_id: int
	var group: StringName
	var can_sync: Callable
	var message: PackedByteArray
	var recipients: Dictionary[int, bool] = {}


var world: World
var registry: GecsNetRegistry
var router: GecsNetMessageRouter
var audience_index := GecsNetAudienceIndex.new()
var hidden_policy: GecsNetTypes.HiddenPolicy = GecsNetTypes.HiddenPolicy.DESPAWN_ON_HIDE
var reconcile_interval_ticks: int = 120
var peer_visible_entities: Dictionary[int, Dictionary] = {}
var rejected_intents: int = 0

var _replicas: Dictionary[int, Replica] = {}
var _views: Dictionary[int, PeerView] = {}
var _refresh_entities: Dictionary[int, bool] = {}
var _refresh_peers: Dictionary[int, bool] = {}
var _removed_entities: Dictionary[int, bool] = {}
var _dirty: Dictionary[Stamp, bool] = {}
var _settling: Dictionary[Stamp, bool] = {}
var _cues: Array[Cue] = []
var _tick_number: int = 0


func setup(
	source_world: World, replication_registry: GecsNetRegistry, messages: GecsNetMessageRouter
) -> void:
	if world:
		return
	world = source_world
	world.set_entity_range(GecsNetTypes.SERVER_ID_MIN - 1, GecsNetTypes.SERVER_ID_MAX)
	registry = replication_registry
	router = messages
	world.entity_added.connect(_on_entity_added)
	world.entity_removed.connect(_on_entity_removed)
	for entity in world.entities:
		_on_entity_added(entity)


func add_peer(peer_id: int, meta: GecsNetPeerMeta) -> bool:
	if not audience_index.add_peer(peer_id, meta):
		return false
	var view := PeerView.new()
	_views[peer_id] = view
	peer_visible_entities[peer_id] = view.visible
	_refresh_peers[peer_id] = true
	return true


func remove_peer(peer_id: int) -> void:
	audience_index.remove_peer(peer_id)
	_views.erase(peer_id)
	peer_visible_entities.erase(peer_id)
	_refresh_peers.erase(peer_id)
	for cue in _cues:
		cue.recipients.erase(peer_id)
	if router:
		router.queue.discard_peer(peer_id)


func update_peer_meta(peer_id: int, meta: GecsNetPeerMeta) -> void:
	if audience_index.update_peer_meta(peer_id, meta):
		_refresh_peers[peer_id] = true


func set_entity_owner(entity_id: int, peer_id: int, seat_id: int = 0) -> void:
	audience_index.set_entity_owner(entity_id, peer_id, seat_id)
	if _replicas.has(entity_id):
		refresh_visibility(_replicas[entity_id].entity)


func clear_entity_owner(entity_id: int) -> void:
	audience_index.clear_entity_owner(entity_id)
	if _replicas.has(entity_id):
		refresh_visibility(_replicas[entity_id].entity)


## Call after changes to external data consulted by either relevance predicate.
func refresh_visibility(entity: Entity) -> void:
	if entity and _replicas.has(entity.id):
		_refresh_entities[entity.id] = true


func mark_property_dirty(entity: Entity, component: Component, prop_name: StringName) -> void:
	var replica: Replica = _replicas.get(entity.id)
	if not replica:
		return
	var comp_id := registry.get_component_id(component.get_script())
	var prop_id := registry.get_property_id(comp_id, prop_name)
	if prop_id == 0:
		return
	var key := Vector2i(comp_id, prop_id)
	var stamp: Stamp = replica.stamps.get(key)
	if not stamp:
		stamp = Stamp.new(entity.id, key)
		replica.stamps[key] = stamp
	stamp.seq = mini(stamp.seq + 1, GecsNetWireCodec.MAX_U32)
	_dirty[stamp] = true


func send_cue(
	entity_id: int,
	cue_name_or_id: Variant,
	payload: Variant,
	audience: int = GecsNetTypes.Audience.ALL,
	team_id: int = -1,
	group: StringName = &"",
	can_sync: Callable = Callable()
) -> void:
	var cue_id := _cue_id(cue_name_or_id)
	if cue_id == 0 or not _replicas.has(entity_id):
		return
	var cue := Cue.new()
	cue.entity_id = entity_id
	cue.audience = audience
	cue.team_id = team_id
	cue.group = group
	cue.can_sync = can_sync
	var entity := _replicas[entity_id].entity
	for peer_id in audience_index.resolve_candidates(entity_id, audience, team_id, group):
		if _can_receive_cue(entity, peer_id, cue):
			cue.recipients[peer_id] = true
	if not cue.recipients.is_empty():
		cue.message = GecsNetWireCodec.encode_event(MSG.CUE, entity_id, 0, cue_id, payload)
		_cues.append(cue)


func tick() -> void:
	if not world or not registry or not router:
		return
	_tick_number += 1
	router.drain_and_dispatch(_dispatch)
	if not router.has_transport():
		return
	_flush_removals()
	_refresh_views()
	_send_dirty()
	_send_settled()
	_send_cues()
	if reconcile_interval_ticks > 0 and _tick_number % reconcile_interval_ticks == 0:
		_reconcile()
	router.flush_all()


func _dispatch(peer_id: int, pipe: int, message: PackedByteArray) -> void:
	if message[0] != MSG.INTENT:
		return
	if pipe != PIPE.RELIABLE or not audience_index.all_peers.has(peer_id):
		rejected_intents += 1
		return
	var fields := GecsNetWireCodec.decode_message(message)
	var entity_id: int = fields.get(&"entity_id", 0)
	var seat_id: int = fields.get(&"seat_id", -1)
	var intent_id: int = fields.get(&"intent_id", 0)
	if (
		not _replicas.has(entity_id)
		or not audience_index.owns_entity(entity_id, peer_id, seat_id)
		or registry.get_intent_name(intent_id) == &""
	):
		rejected_intents += 1
		return
	intent_received.emit(entity_id, peer_id, seat_id, intent_id, fields[&"value"])


func _on_entity_added(entity: Entity) -> void:
	if not GecsNetTypes.is_server_id(entity.id):
		return
	_replicas[entity.id] = Replica.new(entity)
	entity.component_property_changed.connect(_on_property_changed)
	entity.component_added.connect(_on_component_added)
	entity.component_removed.connect(_on_component_removed)
	refresh_visibility(entity)


func _on_entity_removed(entity: Entity) -> void:
	var replica: Replica = _replicas.get(entity.id)
	if not replica:
		return
	entity.component_property_changed.disconnect(_on_property_changed)
	entity.component_added.disconnect(_on_component_added)
	entity.component_removed.disconnect(_on_component_removed)
	for stamp in replica.stamps.values():
		_dirty.erase(stamp)
		_settling.erase(stamp)
	_replicas.erase(entity.id)
	_refresh_entities.erase(entity.id)
	audience_index.clear_entity_owner(entity.id)
	_removed_entities[entity.id] = true


func _on_component_added(entity: Entity, component: Resource) -> void:
	var comp_id := registry.get_component_id(component.get_script())
	if comp_id == 0:
		return
	for prop_id in registry.get_property_ids(comp_id):
		mark_property_dirty(
			entity, component as Component, registry.get_property_name(comp_id, prop_id)
		)
	refresh_visibility(entity)


func _on_component_removed(entity: Entity, component: Resource) -> void:
	if registry.get_component_id(component.get_script()) != 0:
		refresh_visibility(entity)


func _on_property_changed(
	entity: Entity, component: Resource, property: String, _old: Variant, _new: Variant
) -> void:
	mark_property_dirty(entity, component as Component, StringName(property))


func _refresh_views() -> void:
	for peer_id in _refresh_peers:
		for replica in _replicas.values():
			_refresh_view(replica, peer_id)
	for entity_id in _refresh_entities:
		for peer_id in _views:
			if not _refresh_peers.has(peer_id):
				_refresh_view(_replicas[entity_id], peer_id)
	_refresh_peers.clear()
	_refresh_entities.clear()


func _refresh_view(replica: Replica, peer_id: int, reconcile: bool = false) -> void:
	var view := _views[peer_id]
	var entity_id := replica.entity.id
	if not audience_index.can_peer_see_entity(replica.entity, peer_id):
		_hide_entity(view, peer_id, entity_id)
		return
	var components := _visible_components(replica.entity, peer_id)
	var comp_ids: Array[int] = components.keys()
	comp_ids.sort()
	if not view.visible.has(entity_id):
		var spawn := GecsNetWireCodec.encode_entity(MSG.SPAWN, entity_id)
		router.queue.enqueue_outbound(peer_id, PIPE.RELIABLE, spawn)
	elif not reconcile and view.known_components[entity_id] == comp_ids:
		return
	view.visible[entity_id] = true
	view.known_components[entity_id] = comp_ids
	_send_full_state(
		peer_id, replica, components, comp_ids, MSG.RECONCILE if reconcile else MSG.SNAPSHOT
	)


func _visible_components(entity: Entity, peer_id: int) -> Dictionary[int, Component]:
	var components: Dictionary[int, Component] = {}
	for component: Component in entity.components.values():
		var comp_id := registry.get_component_id(component.get_script())
		var config := registry.get_sync_config(comp_id)
		if config and audience_index.can_peer_see_component(entity, component, config, peer_id):
			components[comp_id] = component
	return components


func _send_full_state(
	peer_id: int,
	replica: Replica,
	components: Dictionary[int, Component],
	comp_ids: Array[int],
	kind: int
) -> void:
	var entity_id := replica.entity.id
	var manifest := GecsNetWireCodec.encode_manifest(kind, entity_id, comp_ids)
	router.queue.enqueue_outbound(peer_id, PIPE.RELIABLE, manifest)
	for comp_id in comp_ids:
		for prop_id in registry.get_property_ids(comp_id):
			var stamp: Stamp = replica.stamps.get(Vector2i(comp_id, prop_id))
			var seq := stamp.seq if stamp else 0
			var value: Variant = components[comp_id].get(
				registry.get_property_name(comp_id, prop_id)
			)
			var message := GecsNetWireCodec.encode_property(
				kind, entity_id, comp_id, prop_id, seq, value
			)
			router.queue.enqueue_outbound(peer_id, PIPE.RELIABLE, message)


func _hide_entity(view: PeerView, peer_id: int, entity_id: int) -> void:
	if not view.visible.erase(entity_id):
		return
	if hidden_policy == GecsNetTypes.HiddenPolicy.KEEP_SHELL:
		view.known_components[entity_id] = []
		router.queue.enqueue_outbound(
			peer_id, PIPE.RELIABLE, GecsNetWireCodec.encode_hide(entity_id)
		)
	else:
		_despawn(view, peer_id, entity_id)


func _despawn(view: PeerView, peer_id: int, entity_id: int) -> void:
	view.visible.erase(entity_id)
	if view.known_components.erase(entity_id):
		var message := GecsNetWireCodec.encode_entity(MSG.DESPAWN, entity_id)
		router.queue.enqueue_outbound(peer_id, PIPE.RELIABLE, message)


func _flush_removals() -> void:
	for entity_id in _removed_entities:
		for peer_id in _views:
			_despawn(_views[peer_id], peer_id, entity_id)
	_removed_entities.clear()


func _send_dirty() -> void:
	for stamp in _dirty:
		var config := registry.get_sync_config(stamp.comp_id)
		var pipe := GecsNetTypes.pipe_for_priority(config.priority)
		_send_update(stamp, config, pipe)
		if pipe == PIPE.UNRELIABLE_ORDERED:
			stamp.settle_at = _tick_number + maxi(1, config.settle_ticks)
			_settling[stamp] = true
		else:
			_settling.erase(stamp)
	_dirty.clear()


func _send_settled() -> void:
	for stamp in _settling.keys():
		if stamp.settle_at > _tick_number:
			continue
		_settling.erase(stamp)
		_send_update(stamp, registry.get_sync_config(stamp.comp_id), PIPE.RELIABLE)


func _send_update(stamp: Stamp, config: GecsNetRegistry.SyncConfig, pipe: int) -> void:
	var entity := _replicas[stamp.entity_id].entity
	var component := entity.get_component(registry.get_component_script(stamp.comp_id))
	if not component:
		return
	var peers := audience_index.resolve_candidates(
		entity.id, config.audience, config.team_id, config.group
	)
	var message := PackedByteArray()
	for peer_id in peers:
		var view := _views[peer_id]
		if not view.visible.has(entity.id) or stamp.comp_id not in view.known_components[entity.id]:
			continue
		if not audience_index.can_peer_see_component(entity, component, config, peer_id):
			continue
		if message.is_empty():
			var value: Variant = component.get(
				registry.get_property_name(stamp.comp_id, stamp.prop_id)
			)
			message = GecsNetWireCodec.encode_property(
				MSG.COMP_UPDATE, entity.id, stamp.comp_id, stamp.prop_id, stamp.seq, value
			)
		router.queue.enqueue_outbound(peer_id, pipe, message)


func _send_cues() -> void:
	for cue in _cues:
		var replica: Replica = _replicas.get(cue.entity_id)
		if not replica:
			continue
		for peer_id in cue.recipients:
			if (
				_views[peer_id].visible.has(cue.entity_id)
				and _can_receive_cue(replica.entity, peer_id, cue)
			):
				router.queue.enqueue_outbound(peer_id, PIPE.RELIABLE, cue.message)
	_cues.clear()


func _cue_id(cue_name_or_id: Variant) -> int:
	if not registry:
		return 0
	if cue_name_or_id is int:
		return cue_name_or_id if registry.get_cue_name(cue_name_or_id) != &"" else 0
	if cue_name_or_id is StringName or cue_name_or_id is String:
		return registry.get_cue_id(StringName(cue_name_or_id))
	return 0


func _can_receive_cue(entity: Entity, peer_id: int, cue: Cue) -> bool:
	return (
		audience_index.can_peer_see_entity(entity, peer_id)
		and audience_index.is_in_audience(entity.id, peer_id, cue.audience, cue.team_id, cue.group)
		and (not cue.can_sync.is_valid() or cue.can_sync.call(entity, peer_id) == true)
	)


func _reconcile() -> void:
	var end := GecsNetWireCodec.encode_manifest(MSG.RECONCILE, 0, [])
	for peer_id in _views:
		for replica in _replicas.values():
			_refresh_view(replica, peer_id, true)
		router.queue.enqueue_outbound(peer_id, PIPE.RELIABLE, end)
