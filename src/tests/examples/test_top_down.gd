## The top-down host checks movement, Blink targets and intent payloads.
extends GutTest

const DELTA := 1.0 / 60.0

var _host: TopDownHost
var _player: Entity


func before_each() -> void:
	_host = TopDownHost.new()
	add_child_autofree(_host)
	_player = _host.add_player(0)
	await wait_physics_frames(2)


func test_movement_is_clamped_and_stops_at_a_wall() -> void:
	_host.send_move(Vector2(100, 0))
	_host.step(DELTA)
	var start := TopDownArena.SPAWNS[0]
	assert_almost_eq(_at().x, start.x + S_TopDownMove.SPEED * DELTA, 0.01)
	for tick in 200:
		_host.step(DELTA)
	assert_almost_eq(_at().x, TopDownArena.WALLS[0].position.x - TopDownArena.RADIUS, 1.0)


func test_blink_crosses_a_wall_and_spends_one_charge() -> void:
	_blink(Vector2(700, 270))
	assert_eq(_at(), Vector2(700, 270))
	assert_eq(_state().charges, 2)
	assert_eq(_state().refusals, 0)
	assert_eq(_host.blink_cues, 1)


func test_blocked_and_outside_points_are_refused_without_a_spend() -> void:
	var blocked: Array[Vector2] = [Vector2(480, 270), Vector2(430, 270), Vector2(2000, 270)]
	for index in blocked.size():
		_blink(blocked[index])
		assert_eq(_at(), TopDownArena.SPAWNS[0])
		assert_eq(_state().charges, 3)
		assert_eq(_state().refusals, index + 1)
		assert_eq(_state().refusal, SpellTypes.Refusal.INVALID_TARGET)
	assert_eq(_host.blink_cues, 0)


func test_a_fourth_blink_has_no_charge() -> void:
	for index in 4:
		_blink(Vector2(100 + 40 * index, 350))
	assert_eq(_at(), Vector2(180, 350))
	assert_eq(_state().charges, 0)
	assert_eq(_state().refusal, SpellTypes.Refusal.NO_STOCK)


func test_malformed_intents_do_nothing() -> void:
	var payloads: Array = [null, "300,270", Vector3(300, 270, 0), Vector2(NAN, 0), Vector2(INF, 0)]
	for payload: Variant in payloads:
		for intent in [TopDownRegistry.MOVE_INTENT, TopDownRegistry.BLINK_INTENT]:
			var intent_id := _host.registry.get_intent_id(intent)
			_host.server.intent_received.emit(_player.id, 2, 0, intent_id, payload)
	_host.step(DELTA)
	assert_eq(_at(), TopDownArena.SPAWNS[0])
	assert_eq(_state().charges, 3)


func test_a_leaving_peer_takes_its_player() -> void:
	_host.add_peer(7)
	var entity := _host.player_of(7)
	assert_eq((entity.get_component(C_TopDownPlayer) as C_TopDownPlayer).spawn_index, 1)
	var id := entity.id
	_host.remove_peer(7)
	assert_null(_host.player_of(7))
	assert_false(_host.ports.live(id))
	assert_null(_host.spells.casts.readiness(id, TopDownHost.BLINK.id))
	_host.step(DELTA)


func test_a_client_drops_its_snapshot_when_the_host_leaves() -> void:
	var client := TopDownClient.new()
	add_child_autofree(client)
	client.world.add_entity(Entity.new())
	client.multiplayer.server_disconnected.emit()
	assert_true(client.disconnected)
	assert_true(client.world.entities.is_empty())


func _blink(point: Vector2) -> void:
	_host.send_blink(point)
	_host.step(DELTA)


func _at() -> Vector2:
	return (_player.get_component(C_Position2D) as C_Position2D).value


func _state() -> C_BlinkState:
	return _player.get_component(C_BlinkState) as C_BlinkState
