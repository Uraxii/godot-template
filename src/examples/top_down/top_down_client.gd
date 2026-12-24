## Sends intents for its own player and shows what the host replicates.
class_name TopDownClient
extends TopDownPeer

var client := GecsNetClient.new()


func _ready() -> void:
	super()
	add_child(client)
	client.setup(world, registry, router)
	client.cue_received.connect(_on_cue)


func join(address: String, port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error == OK:
		multiplayer.multiplayer_peer = peer
	return error


func local_player() -> Entity:
	var own_peer := _own_peer()
	for entity in world.entities:
		var player := entity.get_component(C_TopDownPlayer) as C_TopDownPlayer
		if player and player.owner_peer == own_peer:
			return entity
	return null


func send_move(direction: Vector2) -> bool:
	return _send(TopDownRegistry.MOVE_INTENT, direction)


func send_blink(point: Vector2) -> bool:
	return _send(TopDownRegistry.BLINK_INTENT, point)


func step(_delta: float) -> void:
	client.tick()
	arena.local_peer = _own_peer()


## No player has the ID returned while the connection is down.
func _own_peer() -> int:
	var peer := multiplayer.multiplayer_peer
	if not peer or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return -1
	return multiplayer.get_unique_id()


func _send(intent: StringName, payload: Vector2) -> bool:
	var player := local_player()
	if not player:
		return false
	client.send_intent(player.id, SEAT, registry.get_intent_id(intent), payload)
	return true


func _on_cue(_entity_id: int, cue_id: int, payload: Variant) -> void:
	if registry.get_cue_name(cue_id) == TopDownRegistry.BLINK_CUE and payload is Dictionary:
		_show_blink(payload.get("from", Vector2.ZERO), payload.get("to", Vector2.ZERO))
