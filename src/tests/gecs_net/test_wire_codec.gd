extends GutTest

const MSG_TYPE := GecsNetTypes.MsgType


func test_entity_records_use_little_endian_64_bit_ids() -> void:
	var entity_id: int = 0x0102030405060708
	var spawn := GecsNetWireCodec.encode_entity(MSG_TYPE.SPAWN, entity_id)
	assert_eq(spawn, PackedByteArray([MSG_TYPE.SPAWN, 8, 7, 6, 5, 4, 3, 2, 1]))
	assert_eq(GecsNetWireCodec.decode_message(spawn)[&"entity_id"], entity_id)
	var despawn := GecsNetWireCodec.encode_entity(MSG_TYPE.DESPAWN, entity_id)
	assert_eq(GecsNetWireCodec.decode_message(despawn)[&"msg_type"], MSG_TYPE.DESPAWN)


func test_property_records_round_trip_ids_sequences_and_values() -> void:
	for kind: int in [MSG_TYPE.COMP_UPDATE, MSG_TYPE.SNAPSHOT, MSG_TYPE.RECONCILE]:
		var message := GecsNetWireCodec.encode_property(
			kind, 0xfffffffff, 512, 65535, 0xffffffff, 42
		)
		var fields := GecsNetWireCodec.decode_message(message)
		assert_eq(fields[&"msg_type"], kind)
		assert_eq(fields[&"entity_id"], 0xfffffffff)
		assert_eq(fields[&"comp_id"], 512)
		assert_eq(fields[&"prop_id"], 65535)
		assert_eq(fields[&"seq"], 0xffffffff)
		assert_eq(fields[&"value"], 42)


func test_events_round_trip_seat_id_event_id_and_nil() -> void:
	var cue := GecsNetWireCodec.encode_event(MSG_TYPE.CUE, 17, 0, 6, null)
	var fields := GecsNetWireCodec.decode_message(cue)
	assert_eq(fields[&"cue_id"], 6)
	assert_eq(fields[&"seat_id"], 0)
	assert_null(fields[&"value"])
	var intent := GecsNetWireCodec.encode_event(MSG_TYPE.INTENT, 17, 65535, 7, Vector2(3, 4))
	fields = GecsNetWireCodec.decode_message(intent)
	assert_eq(fields[&"intent_id"], 7)
	assert_eq(fields[&"seat_id"], 65535)
	assert_eq(fields[&"value"], Vector2(3, 4))


func test_batches_respect_frame_overhead_and_mtu() -> void:
	var a := GecsNetWireCodec.encode_entity(MSG_TYPE.SPAWN, 2)
	var b := GecsNetWireCodec.encode_entity(MSG_TYPE.SPAWN, 3)
	var c := GecsNetWireCodec.encode_entity(MSG_TYPE.DESPAWN, 3)
	var packets := GecsNetWireCodec.pack_batch([a, b, c], 22)
	assert_eq(packets.size(), 2)
	assert_eq(packets[0].size(), 22)
	assert_eq(GecsNetWireCodec.unpack_batch(packets[0]), [a, b])
	assert_eq(GecsNetWireCodec.unpack_batch(packets[1]), [c])


func test_empty_and_invalid_wire_input_is_rejected() -> void:
	assert_true(GecsNetWireCodec.pack_batch([]).is_empty())
	assert_true(GecsNetWireCodec.unpack_batch(PackedByteArray()).is_empty())
	assert_true(GecsNetWireCodec.unpack_batch(PackedByteArray([1, 0, 7, 2, 0, 8])).is_empty())
	assert_true(GecsNetWireCodec.unpack_batch(PackedByteArray([0, 0])).is_empty())
	assert_true(GecsNetWireCodec.decode_message(PackedByteArray()).is_empty())
	assert_true(GecsNetWireCodec.encode_property(MSG_TYPE.COMP_UPDATE, 1, 0, 1, 1, 1).is_empty())
	var cue := GecsNetWireCodec.encode_event(MSG_TYPE.CUE, 1, 0, 1, 1)
	assert_true(GecsNetWireCodec.decode_message(cue.slice(0, cue.size() - 1)).is_empty())
	assert_true(GecsNetWireCodec.pack_batch([cue], 11).is_empty())
