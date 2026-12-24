class_name GecsNetChunkReassembler
extends RefCounted

const _MAX_TRANSFERS_PER_PEER := 8


class Transfer:
	var pipe: int
	var count: int
	var slices: Dictionary[int, PackedByteArray] = {}

	func _init(source_pipe: int, chunk_count: int) -> void:
		pipe = source_pipe
		count = chunk_count

	func assemble() -> PackedByteArray:
		var message := PackedByteArray()
		for index in range(count):
			message.append_array(slices[index])
		return message


class PeerTransfers:
	var transfers: Dictionary[int, Transfer] = {}

	func get_or_start(id: int, pipe: int, count: int) -> Transfer:
		if transfers.has(id):
			return transfers[id]
		if transfers.size() == _MAX_TRANSFERS_PER_PEER:
			transfers.erase(transfers.keys()[0])
		var transfer := Transfer.new(pipe, count)
		transfers[id] = transfer
		return transfer


var _by_peer: Dictionary[int, PeerTransfers] = {}


func accept_chunk(peer_id: int, pipe: int, chunk: PackedByteArray) -> PackedByteArray:
	var header_bytes := GecsNetWireCodec.CHUNK_HEADER_BYTES
	if chunk.size() <= header_bytes or chunk[0] != GecsNetTypes.MsgType.CHUNK:
		return PackedByteArray()
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.data_array = chunk
	stream.seek(1)
	var transfer_id := stream.get_u32()
	var index := stream.get_u16()
	var count := stream.get_u16()
	if count < 2 or index >= count:
		return PackedByteArray()
	var peer: PeerTransfers = _by_peer.get(peer_id)
	if not peer:
		peer = PeerTransfers.new()
		_by_peer[peer_id] = peer
	var transfer := peer.get_or_start(transfer_id, pipe, count)
	if transfer.pipe != pipe or transfer.count != count or transfer.slices.has(index):
		return PackedByteArray()
	transfer.slices[index] = chunk.slice(header_bytes)
	if transfer.slices.size() < count:
		return PackedByteArray()
	var message := transfer.assemble()
	peer.transfers.erase(transfer_id)
	if peer.transfers.is_empty():
		_by_peer.erase(peer_id)
	return message if message[0] != GecsNetTypes.MsgType.CHUNK else PackedByteArray()


func discard_peer(peer_id: int) -> void:
	_by_peer.erase(peer_id)
