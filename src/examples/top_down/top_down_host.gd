## The authority: it owns the players, checks every intent and casts Blink.
class_name TopDownHost
extends TopDownPeer

const BLINK: SpellDef = preload("blink.tres")
const MAX_CLIENTS := 3

var server := GecsNetServer.new()
var ports := TopDownPorts.new()
var spells: Spells

var _blink: AbilityProgram
var _players: Dictionary[int, Entity] = {}


func _ready() -> void:
	super()
	add_child(server)
	server.setup(world, registry, router)
	server.intent_received.connect(_on_intent)
	ports.arena = arena
	ports.blinked.connect(_on_blinked)
	var settings := AbilitySettings.new()
	settings.tick_rate = Engine.physics_ticks_per_second
	var definitions: Array[SpellDef] = [BLINK]
	_blink = AbilityCatalog.compile_all(definitions, settings).programs[BLINK.id]
	spells = Spells.install(world, ports, settings, 0)
	var cast := S_BlinkCast.new()
	cast.spells = spells
	world.add_system(cast)
	var move := S_TopDownMove.new()
	move.ports = ports
	world.add_system(move)


func listen(port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, MAX_CLIENTS)
	if error != OK:
		return error
	multiplayer.peer_connected.connect(add_peer)
	multiplayer.peer_disconnected.connect(remove_peer)
	multiplayer.multiplayer_peer = peer
	return OK


func add_peer(peer_id: int) -> void:
	var meta := GecsNetPeerMeta.new()
	meta.peer_id = peer_id
	meta.seats = [SEAT]
	if server.add_peer(peer_id, meta):
		server.set_entity_owner(add_player(peer_id).id, peer_id, SEAT)


func remove_peer(peer_id: int) -> void:
	server.remove_peer(peer_id)
	var entity := player_of(peer_id)
	if not entity:
		return
	_players.erase(peer_id)
	spells.casts.revoke(entity.id)
	ports.bodies[entity.id].queue_free()
	ports.bodies.erase(entity.id)
	world.remove_entity(entity)


## Peer zero is the host's own player.
func add_player(owner_peer: int) -> Entity:
	var player := C_TopDownPlayer.new()
	player.owner_peer = owner_peer
	player.spawn_index = _free_spawn()
	var at := C_Position2D.new()
	at.value = TopDownArena.SPAWNS[player.spawn_index]
	var state := C_BlinkState.new()
	state.charges = _blink.max_stock
	var entity := Entity.new()
	world.add_entity(entity, [player, at, state, C_TopDownInput.new()])
	ports.bodies[entity.id] = arena.add_body(at.value)
	spells.casts.grant(entity.id, BLINK.id, _blink)
	_players[owner_peer] = entity
	return entity


func player_of(peer_id: int) -> Entity:
	return _players.get(peer_id)


func local_player() -> Entity:
	return player_of(0)


func send_move(direction: Vector2) -> bool:
	return _apply_intent(local_player(), TopDownRegistry.MOVE_INTENT, direction)


func send_blink(point: Vector2) -> bool:
	return _apply_intent(local_player(), TopDownRegistry.BLINK_INTENT, point)


func step(delta: float) -> void:
	server.tick()
	ports.now += 1
	world.process(delta)
	world.process(delta, S_SpellCasts.GROUP)
	world.process(delta, S_TopDownMove.GROUP)
	_publish_blink_state()


func _free_spawn() -> int:
	var used: Array = _players.values().map(
		func(entity: Entity) -> int:
			return (entity.get_component(C_TopDownPlayer) as C_TopDownPlayer).spawn_index
	)
	var index := 0
	while index in used:
		index += 1
	return index % TopDownArena.SPAWNS.size()


func _on_intent(
	entity_id: int, _peer_id: int, _seat_id: int, intent_id: int, payload: Variant
) -> void:
	_apply_intent(world.get_entity_by_id(entity_id), registry.get_intent_name(intent_id), payload)


## The payload comes from the network, so its type and range are checked here.
func _apply_intent(entity: Entity, intent: StringName, payload: Variant) -> bool:
	if not entity or not payload is Vector2 or not (payload as Vector2).is_finite():
		return false
	var input := entity.get_component(C_TopDownInput) as C_TopDownInput
	if not input:
		return false
	match intent:
		TopDownRegistry.MOVE_INTENT:
			input.move = (payload as Vector2).limit_length(1.0)
		TopDownRegistry.BLINK_INTENT:
			input.blink_point = payload
			input.blink_pending = true
		_:
			return false
	return true


func _publish_blink_state() -> void:
	for outcome in spells.casts.outcomes():
		if outcome.verdict != SpellTypes.Verdict.REFUSED:
			continue
		var entity := world.get_entity_by_id(outcome.holder_id)
		if entity:
			var state := entity.get_component(C_BlinkState) as C_BlinkState
			state.refusal = outcome.refusal
			state.refusals += 1
	for entity: Entity in _players.values():
		var state := entity.get_component(C_BlinkState) as C_BlinkState
		var stock := spells.casts.readiness(entity.id, BLINK.id).stock
		if state.charges != stock:
			state.charges = stock


func _on_blinked(actor_id: int, from: Vector2, to: Vector2) -> void:
	_show_blink(from, to)
	server.send_cue(actor_id, TopDownRegistry.BLINK_CUE, {"from": from, "to": to})
