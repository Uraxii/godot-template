extends Node

const FIXTURE := preload("check_fixture.gd")
const HOST_SCENARIO := preload("host_scenario.gd")
const CLIENT_SCENARIO := preload("client_scenario.gd")

var _host: HOST_SCENARIO
var _client: CLIENT_SCENARIO


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not args[1].is_valid_int() or not DirAccess.dir_exists_absolute(args[2]):
		push_error("Expected role, port, and checkpoint directory")
		get_tree().quit(1)
		return
	var role := args[0]
	var fixture := FIXTURE.new()
	fixture.role = role
	fixture.directory = args[2]
	fixture.tree = get_tree()
	add_child(fixture.world)
	fixture.router.name = "Router"
	add_child(fixture.router)
	var port := args[1].to_int()
	if role == FIXTURE.HOST:
		_host = HOST_SCENARIO.new()
		add_child(_host)
		_host.start(fixture, port)
	elif role in FIXTURE.CLIENTS:
		_client = CLIENT_SCENARIO.new()
		add_child(_client)
		_client.start(fixture, port)
	else:
		fixture.fail("Unknown role")


func _physics_process(_delta: float) -> void:
	if _host:
		_host.tick()
	elif _client:
		_client.tick()
