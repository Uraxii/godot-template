class_name GecsNetMessageQueue
extends RefCounted


class PeerOutbox:
	var unreliable: Array[PackedByteArray] = []
	var reliable: Array[PackedByteArray] = []

	func messages_for(pipe: int) -> Array[PackedByteArray]:
		return unreliable if pipe == GecsNetTypes.Pipe.UNRELIABLE_ORDERED else reliable

	func is_empty() -> bool:
		return reliable.is_empty() and unreliable.is_empty()


## Cumulative packet payload bytes flushed to each peer, excluding transport overhead.
var bytes_sent_by_peer: Dictionary[int, int] = {}

var _outbound: Dictionary[int, PeerOutbox] = {}
var _inbound: Array[Dictionary] = []
var _chunks := GecsNetChunkReassembler.new()


func enqueue_outbound(peer_id: int, pipe: int, msg: PackedByteArray) -> void:
	if not _is_pipe(pipe) or msg.is_empty() or peer_id <= 0:
		return
	var outbox: PeerOutbox = _outbound.get(peer_id)
	if not outbox:
		outbox = PeerOutbox.new()
		_outbound[peer_id] = outbox
	outbox.messages_for(pipe).append(msg)


func flush_outbound(
	peer_id: int, pipe: int, max_bytes: int = GecsNetWireCodec.MAX_PACKET_BYTES
) -> Array[PackedByteArray]:
	var outbox: PeerOutbox = _outbound.get(peer_id)
	if not outbox or not _is_pipe(pipe):
		return []
	var messages := outbox.messages_for(pipe)
	var packets := GecsNetWireCodec.pack_batch(messages, max_bytes)
	if packets.is_empty():
		return packets
	messages.clear()
	if outbox.is_empty():
		_outbound.erase(peer_id)
	for packet in packets:
		bytes_sent_by_peer[peer_id] = bytes_sent_by_peer.get(peer_id, 0) + packet.size()
	return packets


func get_outbound_peer_ids() -> Array[int]:
	var peer_ids: Array[int] = _outbound.keys()
	peer_ids.sort()
	return peer_ids


func enqueue_inbound(peer_id: int, pipe: int, packet: PackedByteArray) -> void:
	if not _is_pipe(pipe) or peer_id <= 0:
		return
	for frame in GecsNetWireCodec.unpack_batch(packet):
		var msg := frame
		if frame[0] == GecsNetTypes.MsgType.CHUNK:
			msg = _chunks.accept_chunk(peer_id, pipe, frame)
		if not msg.is_empty():
			_inbound.append({&"peer_id": peer_id, &"pipe": pipe, &"data": msg})


func drain_inbound() -> Array[Dictionary]:
	var messages := _inbound
	_inbound = []
	return messages


func discard_peer(peer_id: int) -> void:
	_outbound.erase(peer_id)
	_chunks.discard_peer(peer_id)
	_inbound = _inbound.filter(
		func(message: Dictionary) -> bool: return message[&"peer_id"] != peer_id
	)


static func _is_pipe(pipe: int) -> bool:
	return pipe == GecsNetTypes.Pipe.UNRELIABLE_ORDERED or pipe == GecsNetTypes.Pipe.RELIABLE
