extends Node

const ENTITY_NAME := &"EnetSmokeEntity"
const CLIENT_ID_BASE := 1000


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[1].is_valid_int() or args[0] not in ["host", "client"]:
		push_error("Expected host or client and a port")
		get_tree().quit(1)
		return

	var world := World.new()
	add_child(world)
	ECS.world = world
	var session := NetworkSession.new()
	add_child(session)
	var port := args[1].to_int()
	if args[0] == "host":
		if session.host(port) != OK:
			get_tree().quit(1)
			return
		var entity := Entity.new()
		entity.name = ENTITY_NAME
		world.add_entity(entity, [CN_NetworkIdentity.new()])
		print("ENet host ready")
	else:
		world.set_entity_range(CLIENT_ID_BASE)
		if session.join("127.0.0.1", port) != OK:
			get_tree().quit(1)
			return
		session.network_sync.entity_spawned.connect(_on_entity_spawned)


func _on_entity_spawned(entity: Entity) -> void:
	if entity.name == ENTITY_NAME and entity.has_component(CN_ServerAuthority):
		print("ENet client received the GECS entity")
		get_tree().quit()
