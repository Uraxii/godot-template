class_name GecsNetMessageRouter
extends Node

var queue := GecsNetMessageQueue.new()
## Optional send adapter called with peer ID, pipe, and packet.
var transport_send: Callable


func flush_all() -> void:
	if not has_transport():
		return
	for peer_id in queue.get_outbound_peer_ids():
		_flush_pipe(peer_id, GecsNetTypes.Pipe.UNRELIABLE_ORDERED)
		_flush_pipe(peer_id, GecsNetTypes.Pipe.RELIABLE)


func drain_and_dispatch(handler: Callable) -> int:
	if not handler.is_valid():
		return 0
	var messages := queue.drain_inbound()
	for message in messages:
		handler.call(message[&"peer_id"], message[&"pipe"], message[&"data"])
	return messages.size()


func has_transport() -> bool:
	if transport_send.is_valid():
		return true
	if not is_inside_tree() or not multiplayer.has_multiplayer_peer():
		return false
	var peer := multiplayer.multiplayer_peer
	return (
		not peer is OfflineMultiplayerPeer
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	)


func _flush_pipe(peer_id: int, pipe: int) -> void:
	for packet in queue.flush_outbound(peer_id, pipe):
		if transport_send.is_valid():
			transport_send.call(peer_id, pipe, packet)
		elif pipe == GecsNetTypes.Pipe.UNRELIABLE_ORDERED:
			_rpc_unreliable.rpc_id(peer_id, packet)
		else:
			_rpc_reliable.rpc_id(peer_id, packet)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_unreliable(packet: PackedByteArray) -> void:
	queue.enqueue_inbound(
		multiplayer.get_remote_sender_id(), GecsNetTypes.Pipe.UNRELIABLE_ORDERED, packet
	)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_reliable(packet: PackedByteArray) -> void:
	queue.enqueue_inbound(multiplayer.get_remote_sender_id(), GecsNetTypes.Pipe.RELIABLE, packet)
