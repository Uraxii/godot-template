## Drives the real top-down host and clients through one valid and one blocked Blink.
extends Node

enum Step { VALID, BLOCKED, LATE_JOIN, FINISH }

const START := Vector2(120, 270)
const LANDING := Vector2(300, 270)
const INSIDE_WALL := Vector2(480, 270)
const SETTLE_TICKS := 15

var _role: String
var _directory: String
var _peer: TopDownPeer
var _step: Step = Step.VALID
var _sent := false
var _waited: int = 0
var _done := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not args[1].is_valid_int() or not DirAccess.dir_exists_absolute(args[2]):
		_fail("Expected role, port, and checkpoint directory")
		return
	_role = args[0]
	_directory = args[2]
	_peer = TopDownHost.new() if _role == "host" else TopDownClient.new()
	_peer.name = "Peer"
	add_child(_peer)
	var port := args[1].to_int()
	if _role == "host":
		if (_peer as TopDownHost).listen(port) != OK:
			_fail("Cannot start the host")
			return
		print("Top Down host ready")
	elif (_peer as TopDownClient).join("127.0.0.1", port) != OK:
		_fail("Cannot join the host")


func _physics_process(delta: float) -> void:
	if _done:
		return
	_peer.step(delta)
	match _role:
		"host":
			_run_host()
		"client":
			_run_client()
		"late_client":
			_run_late_client()


func _run_host() -> void:
	var entity := _first_client_player()
	match _step:
		Step.VALID:
			if entity and _is_at(entity, LANDING, 2) and _reached("client_converged"):
				if not _host_state_holds(entity, 0):
					return
				_pass("valid Blink accepted")
				_mark("host_accepted")
				_step = Step.BLOCKED
		Step.BLOCKED:
			if _reached("client_refused"):
				if not _host_state_holds(entity, 1):
					return
				_pass("blocked Blink refused without moving or spending")
				print("Top Down ready for late_client")
				_step = Step.LATE_JOIN
		Step.LATE_JOIN:
			if _reached("late_client_checked") and _host_state_holds(entity, 1):
				_step = Step.FINISH
				multiplayer.multiplayer_peer.close()
				_mark("host_closed")
				_finish()


func _run_client() -> void:
	if _reached("host_closed"):
		_close_after_disconnect()
		return
	var entity := _peer.local_player()
	if not entity:
		return
	match _step:
		Step.VALID:
			if not _sent and _is_at(entity, START, 3):
				_sent = _peer.send_blink(LANDING)
			elif _sent and _is_at(entity, LANDING, 2) and _peer.blink_cues == 1:
				_pass("converged on the valid Blink")
				_mark("client_converged")
				_sent = false
				_step = Step.BLOCKED
		Step.BLOCKED:
			if not _sent and _reached("host_accepted"):
				_sent = _peer.send_blink(INSIDE_WALL)
				return
			var state := entity.get_component(C_BlinkState) as C_BlinkState
			if state.refusals != 1 or not _settled():
				return
			if (
				state.refusal != SpellTypes.Refusal.INVALID_TARGET
				or not _is_at(entity, LANDING, 2)
				or _peer.blink_cues != 1
			):
				_fail("The blocked Blink changed the client")
				return
			_pass("blocked Blink did not move or spend")
			_mark("client_refused")
			_step = Step.FINISH


func _run_late_client() -> void:
	if _reached("host_closed"):
		_close_after_disconnect()
		return
	var own := _peer.local_player()
	var other := _first_client_player()
	if _step != Step.VALID or not own or not other or other == own or not _settled():
		return
	var at := other.get_component(C_Position2D) as C_Position2D
	if at.value != LANDING or other.has_component(C_BlinkState) or _peer.blink_cues != 0:
		_fail("Late join got position %s and %d cues" % [at.value, _peer.blink_cues])
		return
	_pass("late join has the post-Blink state and no old cues")
	_mark("late_client_checked")
	_step = Step.FINISH


## The first client to join takes spawn zero.
func _first_client_player() -> Entity:
	for entity in _peer.world.entities:
		var player := entity.get_component(C_TopDownPlayer) as C_TopDownPlayer
		if player and player.spawn_index == 0:
			return entity
	return null


func _is_at(entity: Entity, point: Vector2, charges: int) -> bool:
	var at := entity.get_component(C_Position2D) as C_Position2D
	var state := entity.get_component(C_BlinkState) as C_BlinkState
	return at != null and state != null and at.value == point and state.charges == charges


func _host_state_holds(entity: Entity, refusals: int) -> bool:
	var host := _peer as TopDownHost
	var holds := (
		entity != null
		and _is_at(entity, LANDING, 2)
		and host.ports.bodies[entity.id].position == LANDING
		and host.spells.casts.readiness(entity.id, &"blink").stock == 2
		and (entity.get_component(C_BlinkState) as C_BlinkState).refusals == refusals
		and host.blink_cues == 1
	)
	if not holds:
		_fail("The host state is wrong")
	return holds


func _settled() -> bool:
	_waited += 1
	return _waited >= SETTLE_TICKS


func _reached(checkpoint: String) -> bool:
	return FileAccess.file_exists(_directory.path_join(checkpoint))


func _mark(checkpoint: String) -> void:
	if not FileAccess.open(_directory.path_join(checkpoint), FileAccess.WRITE):
		_fail("Cannot write checkpoint %s" % checkpoint)


func _pass(result: String) -> void:
	print("Top Down PASS: ", result)


func _close_after_disconnect() -> void:
	if _step != Step.FINISH:
		_fail("The host closed before the check finished")
		return
	if not (_peer as TopDownClient).disconnected:
		return
	if not _peer.world.entities.is_empty():
		_fail("The client kept players after the host left")
		return
	multiplayer.multiplayer_peer.close()
	_finish()


func _finish() -> void:
	_done = true
	_pass(_role)
	get_tree().quit()


func _fail(reason: String) -> void:
	_done = true
	push_error("%s: %s" % [_role, reason])
	get_tree().quit(1)
