class_name GecsNetChunkReassembler
extends RefCounted

const MAX_PENDING_TRANSFERS_PER_PEER := 16
const MAX_PENDING_BYTES_PER_PEER := 65536
const MAX_CHUNKS_PER_TRANSFER := 64


class Transfer:
	var pipe: int
	var count: int
	var slices: Dictionary[int, PackedByteArray] = {}
	var size_bytes: int = 0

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
	var pending_bytes: int = 0

	func add_slice(
		id: int, pipe: int, count: int, index: int, chunk: PackedByteArray
	) -> PackedByteArray:
		var header_bytes := GecsNetWireCodec.CHUNK_HEADER_BYTES
		var slice_bytes := chunk.size() - header_bytes
		var transfer: Transfer = transfers.get(id)
		if (
			transfer
			and (transfer.pipe != pipe or transfer.count != count or transfer.slices.has(index))
		):
			return PackedByteArray()
		var transfer_bytes := transfer.size_bytes if transfer else 0
		if transfer_bytes + slice_bytes > MAX_PENDING_BYTES_PER_PEER:
			_discard(id)
			return PackedByteArray()
		_make_room(id, slice_bytes)
		if not transfer:
			transfer = Transfer.new(pipe, count)
			transfers[id] = transfer
		pending_bytes += slice_bytes
		transfer.size_bytes += slice_bytes
		transfer.slices[index] = chunk.slice(header_bytes)
		if transfer.slices.size() < count:
			return PackedByteArray()
		var message := transfer.assemble()
		_discard(id)
		return message if message[0] != GecsNetTypes.MsgType.CHUNK else PackedByteArray()

	func _make_room(id: int, slice_bytes: int) -> void:
		if not transfers.has(id) and transfers.size() >= MAX_PENDING_TRANSFERS_PER_PEER:
			_discard(transfers.keys()[0])
		for oldest_id in transfers.keys():
			if pending_bytes + slice_bytes <= MAX_PENDING_BYTES_PER_PEER:
				break
			if oldest_id != id:
				_discard(oldest_id)

	func _discard(id: int) -> void:
		var transfer: Transfer = transfers.get(id)
		if transfer:
			pending_bytes -= transfer.size_bytes
			transfers.erase(id)


var _by_peer: Dictionary[int, PeerTransfers] = {}


func accept_chunk(peer_id: int, pipe: int, chunk: PackedByteArray) -> PackedByteArray:
	var header_bytes := GecsNetWireCodec.CHUNK_HEADER_BYTES
	var slice_bytes := chunk.size() - header_bytes
	if slice_bytes <= 0:
		return PackedByteArray()
	if chunk[0] != GecsNetTypes.MsgType.CHUNK:
		return PackedByteArray()
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.data_array = chunk
	stream.seek(1)
	var transfer_id := stream.get_u32()
	var index := stream.get_u16()
	var count := stream.get_u16()
	if count < 2 or count > MAX_CHUNKS_PER_TRANSFER or index >= count:
		return PackedByteArray()
	var peer: PeerTransfers = _by_peer.get(peer_id)
	if not peer:
		peer = PeerTransfers.new()
		_by_peer[peer_id] = peer
	var message := peer.add_slice(transfer_id, pipe, count, index, chunk)
	if peer.transfers.is_empty():
		_by_peer.erase(peer_id)
	return message


func clear_peer(peer_id: int) -> void:
	_by_peer.erase(peer_id)
