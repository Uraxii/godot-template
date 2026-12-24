extends RefCounted

const HOST := "host"
const CLIENT_A := "client_a"
const CLIENT_B := "client_b"
const LATE_CLIENT := "late_client"
const CLIENTS := [CLIENT_A, CLIENT_B, LATE_CLIENT]

const SHARED_ID := 101
const HIDDEN_ID := 102
const VALUE_PROP_ID := 1
const MOTION_ID := 1
const HEALTH_ID := 2
const INVENTORY_ID := 3
const CUE_ID := 1
const CUE_PAYLOAD := "sent before late join"
const SHARED_INITIAL := Vector2i(10, 20)
const SHARED_UPDATED := Vector2i(11, 21)
const HIDDEN_INITIAL := Vector2i(30, 40)
const HIDDEN_UPDATED := Vector2i(31, 41)
const PRIVATE_INITIAL := 50
const PRIVATE_UPDATED := 51
const POISONED_HEALTH := -7

const HIDE_REQUESTED := "hide_requested"
const REVEAL_REQUESTED := "reveal_requested"
const PERTURB_REQUESTED := "perturb_requested"
const FINISH_REQUESTED := "finish_requested"
const HOST_CLOSED := "host_closed"


class ReplicatedValue:
	extends Component

	var value: int:
		set(next):
			var old := value
			value = next
			property_changed.emit(self, "value", old, value)


class Motion:
	extends ReplicatedValue


class Health:
	extends ReplicatedValue


class Inventory:
	extends ReplicatedValue


var role: String
var directory: String
var tree: SceneTree
var world := World.new()
var router := GecsNetMessageRouter.new()
var registry := _create_registry()


func reached(checkpoint: String) -> bool:
	return FileAccess.file_exists(directory.path_join(checkpoint))


func checkpoint(marker: String) -> bool:
	var file := FileAccess.open(directory.path_join(marker), FileAccess.WRITE)
	if not file:
		fail("Cannot write checkpoint %s" % marker)
		return false
	file.close()
	return true


func finish() -> void:
	print("GECS Net PASS: ", role)
	tree.quit()


func fail(reason: String) -> void:
	push_error("%s: %s" % [role, reason])
	tree.quit(1)


func has_values(entity_id: int, expected: Vector2i) -> bool:
	return has_value(entity_id, Motion, expected.x) and has_value(entity_id, Health, expected.y)


func has_value(entity_id: int, script: Script, expected: int) -> bool:
	var component := get_value(entity_id, script)
	return component != null and component.value == expected


func get_value(entity_id: int, script: Script) -> ReplicatedValue:
	var entity := world.get_entity_by_id(entity_id)
	return entity.get_component(script) as ReplicatedValue if entity else null


static func _create_registry() -> GecsNetRegistry:
	const SETTLE_AFTER_CHECK_TICKS := 3600
	var registry := GecsNetRegistry.new()
	var motion := GecsNetRegistry.SyncConfig.new()
	motion.priority = GecsNetTypes.Priority.REALTIME
	motion.settle_ticks = SETTLE_AFTER_CHECK_TICKS
	var health := GecsNetRegistry.SyncConfig.new()
	health.priority = GecsNetTypes.Priority.MEDIUM
	var inventory := GecsNetRegistry.SyncConfig.new()
	inventory.audience = GecsNetTypes.Audience.OWNER_ONLY
	registry.register_component(Motion, MOTION_ID, motion)
	registry.register_component(Health, HEALTH_ID, health)
	registry.register_component(Inventory, INVENTORY_ID, inventory)
	for comp_id: int in [MOTION_ID, HEALTH_ID, INVENTORY_ID]:
		registry.register_property(comp_id, &"value", VALUE_PROP_ID)
	registry.register_cue(&"pulse", CUE_ID)
	return registry
