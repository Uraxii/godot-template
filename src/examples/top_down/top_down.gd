## Playable entry point. Arguments after `--`: nothing, `host [port]` or `client [port] [address]`.
extends Node

const DEFAULT_PORT := 7777
const HELP := "WASD or arrows: move    Left click: Blink"

var _peer: TopDownPeer
var _sent_direction := Vector2.ZERO
var _label := Label.new()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var joining := not args.is_empty() and args[0] == "client"
	var port := args[1].to_int() if args.size() > 1 else DEFAULT_PORT
	_peer = TopDownClient.new() if joining else TopDownHost.new()
	_peer.name = "Peer"
	add_child(_peer)
	add_child(_label)
	_label.position = Vector2(8, 548)
	var error: Error
	if joining:
		var address := args[2] if args.size() > 2 else "127.0.0.1"
		error = (_peer as TopDownClient).join(address, port)
	else:
		(_peer as TopDownHost).add_player(0)
		error = (_peer as TopDownHost).listen(port)
	if error != OK:
		push_warning("Cannot %s on port %d" % ["join" if joining else "host", port])


func _physics_process(delta: float) -> void:
	var direction := Vector2(
		_axis(KEY_A, KEY_LEFT, KEY_D, KEY_RIGHT), _axis(KEY_W, KEY_UP, KEY_S, KEY_DOWN)
	)
	if direction != _sent_direction and _peer.send_move(direction):
		_sent_direction = direction
	_peer.step(delta)
	_update_label()


func _unhandled_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		var local := _peer.arena.make_input_local(click) as InputEventMouseButton
		_peer.send_blink(local.position)


func _update_label() -> void:
	var client := _peer as TopDownClient
	if client and client.disconnected:
		_label.text = "Disconnected from the host. Restart to join again."
		return
	var player := _peer.local_player()
	var state := player.get_component(C_BlinkState) as C_BlinkState if player else null
	if not state:
		_label.text = "Waiting for the host"
		return
	var refused := ""
	if state.refusals > 0:
		var reason: String = SpellTypes.Refusal.find_key(state.refusal)
		refused = "    Last refusal: %s" % reason.to_lower()
	_label.text = "%s    Blink charges: %d%s" % [HELP, state.charges, refused]


static func _axis(low: Key, low_alt: Key, high: Key, high_alt: Key) -> float:
	var negative := Input.is_physical_key_pressed(low) or Input.is_physical_key_pressed(low_alt)
	var positive := Input.is_physical_key_pressed(high) or Input.is_physical_key_pressed(high_alt)
	return float(positive) - float(negative)
