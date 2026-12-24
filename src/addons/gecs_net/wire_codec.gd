class_name GecsNetWireCodec
extends RefCounted

const MAX_PACKET_BYTES := 1300
const FRAME_HEADER_BYTES := 2
const CHUNK_HEADER_BYTES := 9
const MAX_U16 := 0xffff
const MAX_U32 := 0xffffffff

const _ENTITY_HEADER_BYTES := 9
const _PROPERTY_HEADER_BYTES := 17
const _EVENT_HEADER_BYTES := 13
const _VAR_HEADER_BYTES := 4
const _MANIFEST_HEADER_BYTES := 13
const _MANIFEST_MARKER := 0
const _ID_BYTES := 2

static var _transfer_id: int = 0


static func encode_entity(msg_type: int, entity_id: int) -> PackedByteArray:
	if msg_type != GecsNetTypes.MsgType.SPAWN and msg_type != GecsNetTypes.MsgType.DESPAWN:
		return PackedByteArray()
	return _entity_stream(msg_type, entity_id).data_array


static func encode_hide(entity_id: int) -> PackedByteArray:
	return _entity_stream(GecsNetTypes.MsgType.SNAPSHOT, entity_id).data_array


## A zero entity ID with no components terminates the reliable reconcile set.
static func encode_manifest(msg_type: int, entity_id: int, comp_ids: Array[int]) -> PackedByteArray:
	if msg_type != GecsNetTypes.MsgType.SNAPSHOT and msg_type != GecsNetTypes.MsgType.RECONCILE:
		return PackedByteArray()
	if comp_ids.size() > MAX_U16:
		return PackedByteArray()
	var stream := _entity_stream(msg_type, entity_id)
	stream.put_u16(_MANIFEST_MARKER)
	stream.put_u16(comp_ids.size())
	for comp_id in comp_ids:
		if not _is_registered_id(comp_id):
			return PackedByteArray()
		stream.put_u16(comp_id)
	return stream.data_array


## Snapshot and reconciliation records use the same property layout as live updates.
static func encode_property(
	msg_type: int, entity_id: int, comp_id: int, prop_id: int, seq: int, value: Variant
) -> PackedByteArray:
	if not _is_property_message(msg_type):
		return PackedByteArray()
	if not _is_registered_id(comp_id) or not _is_registered_id(prop_id):
		return PackedByteArray()
	if seq < 0 or seq > MAX_U32:
		return PackedByteArray()
	var stream := _entity_stream(msg_type, entity_id)
	stream.put_u16(comp_id)
	stream.put_u16(prop_id)
	stream.put_u32(seq)
	stream.put_data(var_to_bytes(value))
	return stream.data_array


static func encode_event(
	msg_type: int, entity_id: int, seat_id: int, event_id: int, value: Variant
) -> PackedByteArray:
	if msg_type != GecsNetTypes.MsgType.CUE and msg_type != GecsNetTypes.MsgType.INTENT:
		return PackedByteArray()
	if seat_id < 0 or seat_id > MAX_U16 or not _is_registered_id(event_id):
		return PackedByteArray()
	var stream := _entity_stream(msg_type, entity_id)
	stream.put_u16(seat_id)
	stream.put_u16(event_id)
	stream.put_data(var_to_bytes(value))
	return stream.data_array


static func decode_message(message: PackedByteArray) -> Dictionary[StringName, Variant]:
	if message.size() < _ENTITY_HEADER_BYTES:
		return {}
	var stream := _message_stream(message)
	var msg_type := stream.get_u8()
	var entity_id := stream.get_64()
	var fields: Dictionary[StringName, Variant] = {&"msg_type": msg_type, &"entity_id": entity_id}
	match msg_type:
		GecsNetTypes.MsgType.SPAWN, GecsNetTypes.MsgType.DESPAWN:
			return fields if message.size() == _ENTITY_HEADER_BYTES else {}
		GecsNetTypes.MsgType.SNAPSHOT, GecsNetTypes.MsgType.RECONCILE:
			return _decode_full_state(stream, fields)
		GecsNetTypes.MsgType.COMP_UPDATE:
			return _decode_property(stream, fields)
		GecsNetTypes.MsgType.CUE, GecsNetTypes.MsgType.INTENT:
			return _decode_event(stream, fields)
		_:
			return {}


## Each packet contains u16-length-prefixed frames. Chunk frames occupy their own packets.
static func pack_batch(
	messages: Array[PackedByteArray], max_bytes: int = MAX_PACKET_BYTES
) -> Array[PackedByteArray]:
	var packets: Array[PackedByteArray] = []
	var packet := PackedByteArray()
	var limit := mini(max_bytes, MAX_PACKET_BYTES)
	for message in messages:
		if message.is_empty():
			return []
		var frame_bytes := FRAME_HEADER_BYTES + message.size()
		if packet.size() + frame_bytes > limit and not packet.is_empty():
			packets.append(packet)
			packet = PackedByteArray()
		if frame_bytes <= limit:
			_append_frame(packet, message)
		elif not _append_chunks(packets, message, limit):
			return []
	if not packet.is_empty():
		packets.append(packet)
	return packets


static func unpack_batch(packet: PackedByteArray) -> Array[PackedByteArray]:
	var messages: Array[PackedByteArray] = []
	if packet.size() > MAX_PACKET_BYTES:
		return messages
	var offset: int = 0
	while offset < packet.size():
		if packet.size() - offset < FRAME_HEADER_BYTES:
			return []
		var size := packet.decode_u16(offset)
		offset += FRAME_HEADER_BYTES
		if size == 0 or size > packet.size() - offset:
			return []
		messages.append(packet.slice(offset, offset + size))
		offset += size
	return messages


static func _entity_stream(msg_type: int, entity_id: int) -> StreamPeerBuffer:
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.put_u8(msg_type)
	stream.put_64(entity_id)
	return stream


static func _message_stream(message: PackedByteArray) -> StreamPeerBuffer:
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.data_array = message
	return stream


static func _is_property_message(msg_type: int) -> bool:
	return (
		msg_type
		in [
			GecsNetTypes.MsgType.COMP_UPDATE,
			GecsNetTypes.MsgType.SNAPSHOT,
			GecsNetTypes.MsgType.RECONCILE
		]
	)


static func _is_registered_id(id: int) -> bool:
	return id > 0 and id <= MAX_U16


static func _decode_full_state(
	stream: StreamPeerBuffer, fields: Dictionary[StringName, Variant]
) -> Dictionary[StringName, Variant]:
	var bytes := stream.data_array
	if (
		bytes.size() == _ENTITY_HEADER_BYTES
		and fields[&"msg_type"] == GecsNetTypes.MsgType.SNAPSHOT
	):
		fields[&"hidden"] = true
		return fields
	if bytes.size() < _MANIFEST_HEADER_BYTES:
		return {}
	if bytes.decode_u16(_ENTITY_HEADER_BYTES) != _MANIFEST_MARKER:
		return _decode_property(stream, fields)
	stream.get_u16()
	var count := stream.get_u16()
	if bytes.size() != _MANIFEST_HEADER_BYTES + count * _ID_BYTES:
		return {}
	var comp_ids: Array[int] = []
	for index in range(count):
		var comp_id := stream.get_u16()
		if not _is_registered_id(comp_id):
			return {}
		comp_ids.append(comp_id)
	fields[&"comp_ids"] = comp_ids
	return fields


static func _decode_property(
	stream: StreamPeerBuffer, fields: Dictionary[StringName, Variant]
) -> Dictionary[StringName, Variant]:
	if not _has_value(stream.data_array, _PROPERTY_HEADER_BYTES):
		return {}
	var comp_id := stream.get_u16()
	var prop_id := stream.get_u16()
	if not _is_registered_id(comp_id) or not _is_registered_id(prop_id):
		return {}
	fields[&"comp_id"] = comp_id
	fields[&"prop_id"] = prop_id
	fields[&"seq"] = stream.get_u32()
	fields[&"value"] = bytes_to_var(stream.data_array.slice(_PROPERTY_HEADER_BYTES))
	return fields


static func _decode_event(
	stream: StreamPeerBuffer, fields: Dictionary[StringName, Variant]
) -> Dictionary[StringName, Variant]:
	if not _has_value(stream.data_array, _EVENT_HEADER_BYTES):
		return {}
	fields[&"seat_id"] = stream.get_u16()
	var event_id := stream.get_u16()
	if not _is_registered_id(event_id):
		return {}
	var id_key := &"cue_id" if fields[&"msg_type"] == GecsNetTypes.MsgType.CUE else &"intent_id"
	fields[id_key] = event_id
	fields[&"value"] = bytes_to_var(stream.data_array.slice(_EVENT_HEADER_BYTES))
	return fields


static func _has_value(message: PackedByteArray, offset: int) -> bool:
	var size := message.size() - offset
	return (
		size >= _VAR_HEADER_BYTES
		and size % _VAR_HEADER_BYTES == 0
		and message.decode_var_size(offset) == size
	)


static func _append_frame(packet: PackedByteArray, message: PackedByteArray) -> void:
	var offset := packet.size()
	packet.resize(offset + FRAME_HEADER_BYTES)
	packet.encode_u16(offset, message.size())
	packet.append_array(message)


static func _append_chunks(
	packets: Array[PackedByteArray], message: PackedByteArray, limit: int
) -> bool:
	var slice_bytes := limit - FRAME_HEADER_BYTES - CHUNK_HEADER_BYTES
	if slice_bytes <= 0 or message.size() > slice_bytes * MAX_U16:
		return false
	var count := ceili(float(message.size()) / slice_bytes)
	_transfer_id = (_transfer_id + 1) & MAX_U32
	for index in range(count):
		var stream := StreamPeerBuffer.new()
		stream.big_endian = false
		stream.put_u8(GecsNetTypes.MsgType.CHUNK)
		stream.put_u32(_transfer_id)
		stream.put_u16(index)
		stream.put_u16(count)
		var offset := index * slice_bytes
		stream.put_data(message.slice(offset, offset + slice_bytes))
		var packet := PackedByteArray()
		_append_frame(packet, stream.data_array)
		packets.append(packet)
	return true
