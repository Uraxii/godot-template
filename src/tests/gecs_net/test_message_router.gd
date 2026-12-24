extends GutTest

const PIPE := GecsNetTypes.Pipe
const MSG_TYPE := GecsNetTypes.MsgType


func test_injected_transport_routes_by_peer_and_pipe_and_counts_bytes() -> void:
	var router := GecsNetMessageRouter.new()
	autofree(router)
	var sent: Array[Dictionary] = []
	router.transport_send = func(peer_id: int, pipe: int, packet: PackedByteArray) -> void:
		sent.append({&"peer_id": peer_id, &"pipe": pipe, &"packet": packet})
	var spawn := GecsNetWireCodec.encode_entity(MSG_TYPE.SPAWN, 12)
	var update := GecsNetWireCodec.encode_property(MSG_TYPE.COMP_UPDATE, 12, 1, 1, 4, 17)
	router.queue.enqueue_outbound(8, PIPE.RELIABLE, spawn)
	router.queue.enqueue_outbound(4, PIPE.UNRELIABLE_ORDERED, update)
	router.queue.enqueue_outbound(4, PIPE.RELIABLE, spawn)
	router.flush_all()
	assert_eq(sent.size(), 3)
	assert_eq(sent[0][&"peer_id"], 4)
	assert_eq(sent[0][&"pipe"], PIPE.UNRELIABLE_ORDERED)
	assert_eq(GecsNetWireCodec.unpack_batch(sent[0][&"packet"]), [update])
	assert_eq(sent[1][&"pipe"], PIPE.RELIABLE)
	assert_eq(sent[2][&"peer_id"], 8)
	assert_eq(GecsNetWireCodec.unpack_batch(sent[2][&"packet"]), [spawn])
	assert_eq(router.queue.bytes_sent_by_peer.get(99, 0), 0)
	assert_eq(router.queue.bytes_sent_by_peer[4], update.size() + spawn.size() + 4)
	router.flush_all()
	assert_eq(sent.size(), 3)


func test_inbound_only_dispatches_at_drain_and_preserves_arrival_order() -> void:
	var router := GecsNetMessageRouter.new()
	autofree(router)
	var received: Array[Array] = []
	var dispatch := func(peer_id: int, pipe: int, message: PackedByteArray) -> void:
		received.append([peer_id, pipe, message])
	var a := GecsNetWireCodec.encode_entity(MSG_TYPE.SPAWN, 2)
	var b := GecsNetWireCodec.encode_entity(MSG_TYPE.SPAWN, 3)
	var c := GecsNetWireCodec.encode_entity(MSG_TYPE.DESPAWN, 3)
	router.queue.enqueue_inbound(8, PIPE.RELIABLE, GecsNetWireCodec.pack_batch([a, b])[0])
	router.queue.enqueue_inbound(4, PIPE.UNRELIABLE_ORDERED, GecsNetWireCodec.pack_batch([c])[0])
	assert_true(received.is_empty())
	assert_eq(router.drain_and_dispatch(Callable()), 0)
	assert_eq(router.drain_and_dispatch(dispatch), 3)
	assert_eq(
		received, [[8, PIPE.RELIABLE, a], [8, PIPE.RELIABLE, b], [4, PIPE.UNRELIABLE_ORDERED, c]]
	)
	assert_eq(router.drain_and_dispatch(dispatch), 0)


func test_chunks_reassemble_out_of_order_and_do_not_mix_peers_or_pipes() -> void:
	var queue := GecsNetMessageQueue.new()
	var value := PackedByteArray()
	value.resize(2400)
	value.fill(27)
	var message := GecsNetWireCodec.encode_event(MSG_TYPE.CUE, 1, 0, 1, value)
	queue.enqueue_outbound(3, PIPE.RELIABLE, message)
	var packets := queue.flush_outbound(3, PIPE.RELIABLE)
	assert_eq(packets.size(), 2)
	for packet in packets:
		assert_lte(packet.size(), GecsNetWireCodec.MAX_PACKET_BYTES)
		assert_eq(GecsNetWireCodec.unpack_batch(packet)[0][0], MSG_TYPE.CHUNK)
	queue.enqueue_inbound(4, PIPE.RELIABLE, packets[0])
	queue.enqueue_inbound(3, PIPE.RELIABLE, packets[1])
	queue.enqueue_inbound(3, PIPE.RELIABLE, packets[1])
	queue.enqueue_inbound(3, PIPE.UNRELIABLE_ORDERED, packets[0])
	assert_true(queue.drain_inbound().is_empty())
	queue.enqueue_inbound(3, PIPE.RELIABLE, packets[0])
	queue.enqueue_inbound(4, PIPE.RELIABLE, packets[1])
	var received := queue.drain_inbound()
	assert_eq(received.size(), 2)
	assert_eq(received[0], {&"peer_id": 3, &"pipe": PIPE.RELIABLE, &"data": message})
	assert_eq(received[1], {&"peer_id": 4, &"pipe": PIPE.RELIABLE, &"data": message})
	assert_eq(GecsNetWireCodec.decode_message(received[0][&"data"])[&"value"], value)


func test_incomplete_transfer_limit_evicts_the_oldest_transfer_per_peer() -> void:
	var queue := GecsNetMessageQueue.new()
	var first := _cue_packets(1300)
	var second := _cue_packets(1300)
	queue.enqueue_inbound(3, PIPE.RELIABLE, first[0])
	queue.enqueue_inbound(3, PIPE.RELIABLE, second[0])
	for index in range(14):
		var packets := _cue_packets(1300)
		queue.enqueue_inbound(3, PIPE.RELIABLE, packets[0])
	var excess := _cue_packets(1300)
	for packet in excess:
		queue.enqueue_inbound(3, PIPE.RELIABLE, packet)
		queue.enqueue_inbound(4, PIPE.RELIABLE, packet)
	var received := queue.drain_inbound()
	assert_eq(received.size(), 2)
	assert_eq(received[0][&"peer_id"], 3)
	assert_eq(received[1][&"peer_id"], 4)
	queue.enqueue_inbound(3, PIPE.RELIABLE, first[1])
	assert_true(queue.drain_inbound().is_empty())
	queue.enqueue_inbound(3, PIPE.RELIABLE, second[1])
	assert_eq(queue.drain_inbound().size(), 1)


func test_pending_byte_limit_evicts_other_transfers_without_discarding_current() -> void:
	var queue := GecsNetMessageQueue.new()
	var current := _cue_packets(3000)
	queue.enqueue_inbound(3, PIPE.RELIABLE, current[0])
	var unfinished := _cue_packets(64000)
	for index in range(unfinished.size() - 1):
		queue.enqueue_inbound(3, PIPE.RELIABLE, unfinished[index])
	for index in range(1, current.size()):
		queue.enqueue_inbound(3, PIPE.RELIABLE, current[index])
	assert_eq(queue.drain_inbound().size(), 1)
	queue.enqueue_inbound(3, PIPE.RELIABLE, unfinished.back())
	assert_true(queue.drain_inbound().is_empty())


func test_oversized_transfer_is_discarded_and_releases_byte_budget() -> void:
	var queue := GecsNetMessageQueue.new()
	var oversized := _cue_packets(66000)
	assert_lte(oversized.size(), 64)
	for packet in oversized:
		queue.enqueue_inbound(3, PIPE.RELIABLE, packet)
	assert_true(queue.drain_inbound().is_empty())
	for packet in _cue_packets(64000):
		queue.enqueue_inbound(3, PIPE.RELIABLE, packet)
	assert_eq(queue.drain_inbound().size(), 1)


func test_disconnect_discards_incomplete_transfers() -> void:
	var queue := GecsNetMessageQueue.new()
	var excess := _cue_packets(3000)
	for index in range(excess.size() - 1):
		queue.enqueue_inbound(3, PIPE.RELIABLE, excess[index])
	queue.discard_peer(3)
	queue.enqueue_inbound(3, PIPE.RELIABLE, excess.back())
	assert_true(queue.drain_inbound().is_empty())
	for index in range(excess.size() - 1):
		queue.enqueue_inbound(3, PIPE.RELIABLE, excess[index])
	assert_eq(queue.drain_inbound().size(), 1)


func test_chunk_count_limit_rejects_oversized_transfers() -> void:
	var queue := GecsNetMessageQueue.new()
	var oversized := _cue_packets(900, 24)
	assert_gt(oversized.size(), 64)
	for packet in oversized:
		queue.enqueue_inbound(3, PIPE.RELIABLE, packet)
	assert_true(queue.drain_inbound().is_empty())
	for packet in _cue_packets(1300):
		queue.enqueue_inbound(3, PIPE.RELIABLE, packet)
	assert_eq(queue.drain_inbound().size(), 1)


static func _cue_packets(size_bytes: int, packet_bytes: int = 1300) -> Array[PackedByteArray]:
	var value := PackedByteArray()
	value.resize(size_bytes)
	var message := GecsNetWireCodec.encode_event(MSG_TYPE.CUE, 1, 0, 1, value)
	return GecsNetWireCodec.pack_batch([message], packet_bytes)
