class_name GecsNetAudienceIndex
extends RefCounted

const AUDIENCE := GecsNetTypes.Audience

var all_peers: Dictionary[int, GecsNetPeerMeta] = {}
var team_buckets: Dictionary[int, Dictionary] = {}
var group_buckets: Dictionary[StringName, Dictionary] = {}
var entity_owners: Dictionary[int, Dictionary] = {}
var entity_relevance_predicate: Callable


func add_peer(peer_id: int, meta: GecsNetPeerMeta) -> bool:
	if all_peers.has(peer_id) or not _is_valid_meta(peer_id, meta):
		return false
	_index_peer(meta.copy())
	return true


func remove_peer(peer_id: int) -> void:
	if not all_peers.has(peer_id):
		return
	_unindex_peer(all_peers[peer_id])
	for entity_id in entity_owners.keys():
		if entity_owners[entity_id][&"peer_id"] == peer_id:
			clear_entity_owner(entity_id)


func update_peer_meta(peer_id: int, meta: GecsNetPeerMeta) -> bool:
	if not all_peers.has(peer_id) or not _is_valid_meta(peer_id, meta):
		return false
	_unindex_peer(all_peers[peer_id])
	_index_peer(meta.copy())
	return true


func set_entity_owner(entity_id: int, peer_id: int, seat_id: int) -> void:
	entity_owners[entity_id] = {&"peer_id": peer_id, &"seat_id": seat_id}


func clear_entity_owner(entity_id: int) -> void:
	entity_owners.erase(entity_id)


func owns_entity(entity_id: int, peer_id: int, seat_id: int) -> bool:
	var meta: GecsNetPeerMeta = all_peers.get(peer_id)
	var owner: Dictionary = entity_owners.get(entity_id, {})
	return (
		meta != null
		and seat_id in meta.seats
		and owner.get(&"peer_id") == peer_id
		and owner.get(&"seat_id") == seat_id
	)


func resolve_candidates(
	entity_id: int, audience: int, team_id: int = -1, group: StringName = &""
) -> Array[int]:
	match audience:
		AUDIENCE.ALL, AUDIENCE.CUSTOM:
			return all_peers.keys()
		AUDIENCE.OWNER_ONLY:
			var owner: Dictionary = entity_owners.get(entity_id, {})
			var peer_id: int = owner.get(&"peer_id", 0)
			var seat_id: int = owner.get(&"seat_id", -1)
			var peers: Array[int] = []
			if owns_entity(entity_id, peer_id, seat_id):
				peers.append(peer_id)
			return peers
		AUDIENCE.TEAM:
			var peers: Array[int] = []
			peers.assign(_bucket(team_id, group).keys())
			return peers
		_:
			return []


func can_peer_see_entity(entity: Entity, peer_id: int) -> bool:
	return (
		all_peers.has(peer_id)
		and (
			not entity_relevance_predicate.is_valid()
			or entity_relevance_predicate.call(entity, peer_id) == true
		)
	)


func can_peer_see_component(
	entity: Entity, component: Component, comp_config: GecsNetRegistry.SyncConfig, peer_id: int
) -> bool:
	return (
		can_peer_see_entity(entity, peer_id)
		and is_in_audience(
			entity.id, peer_id, comp_config.audience, comp_config.team_id, comp_config.group
		)
		and (
			not comp_config.can_sync.is_valid()
			or comp_config.can_sync.call(entity, component, peer_id) == true
		)
	)


func is_in_audience(
	entity_id: int, peer_id: int, audience: int, team_id: int = -1, group: StringName = &""
) -> bool:
	if not all_peers.has(peer_id):
		return false
	match audience:
		AUDIENCE.ALL, AUDIENCE.CUSTOM:
			return true
		AUDIENCE.OWNER_ONLY:
			var owner: Dictionary = entity_owners.get(entity_id, {})
			return owns_entity(entity_id, peer_id, owner.get(&"seat_id", -1))
		AUDIENCE.TEAM:
			return _bucket(team_id, group).has(peer_id)
		_:
			return false


func _bucket(team_id: int, group: StringName) -> Dictionary:
	if group != &"":
		return group_buckets.get(group, {})
	return team_buckets.get(team_id, {})


func _index_peer(meta: GecsNetPeerMeta) -> void:
	all_peers[meta.peer_id] = meta
	if meta.team_id != -1:
		_add_to_bucket(team_buckets, meta.team_id, meta.peer_id)
	for group in meta.groups:
		_add_to_bucket(group_buckets, group, meta.peer_id)


func _unindex_peer(meta: GecsNetPeerMeta) -> void:
	all_peers.erase(meta.peer_id)
	_remove_from_bucket(team_buckets, meta.team_id, meta.peer_id)
	for group in meta.groups:
		_remove_from_bucket(group_buckets, group, meta.peer_id)


static func _add_to_bucket(buckets: Dictionary, key: Variant, peer_id: int) -> void:
	var peers: Dictionary = buckets.get_or_add(key, {})
	peers[peer_id] = true


static func _remove_from_bucket(buckets: Dictionary, key: Variant, peer_id: int) -> void:
	var peers: Dictionary = buckets.get(key, {})
	peers.erase(peer_id)
	if peers.is_empty():
		buckets.erase(key)


static func _is_valid_meta(peer_id: int, meta: GecsNetPeerMeta) -> bool:
	return meta != null and meta.peer_id == peer_id and meta.is_valid()
