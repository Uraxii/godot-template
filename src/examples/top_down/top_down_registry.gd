## Every peer builds the same replication IDs, tiers and audiences from here.
class_name TopDownRegistry
extends RefCounted

const PLAYER_ID := 1
const POSITION_ID := 2
const BLINK_STATE_ID := 3
const MOVE_INTENT := &"move"
const BLINK_INTENT := &"blink"
const BLINK_CUE := &"blink"


static func create() -> GecsNetRegistry:
	var registry := GecsNetRegistry.new()
	_add(
		registry,
		C_TopDownPlayer,
		PLAYER_ID,
		GecsNetTypes.Priority.MEDIUM,
		GecsNetTypes.Audience.ALL,
		[&"owner_peer", &"spawn_index"]
	)
	_add(
		registry,
		C_Position2D,
		POSITION_ID,
		GecsNetTypes.Priority.REALTIME,
		GecsNetTypes.Audience.ALL,
		[&"value"]
	)
	_add(
		registry,
		C_BlinkState,
		BLINK_STATE_ID,
		GecsNetTypes.Priority.MEDIUM,
		GecsNetTypes.Audience.OWNER_ONLY,
		[&"charges", &"refusal", &"refusals"]
	)
	registry.register_intent(MOVE_INTENT, 1)
	registry.register_intent(BLINK_INTENT, 2)
	registry.register_cue(BLINK_CUE, 1)
	return registry


static func _add(
	registry: GecsNetRegistry,
	script: Script,
	id: int,
	priority: GecsNetTypes.Priority,
	audience: GecsNetTypes.Audience,
	properties: Array[StringName]
) -> void:
	var config := GecsNetRegistry.SyncConfig.new()
	config.priority = priority
	config.audience = audience
	registry.register_component(script, id, config)
	for index in properties.size():
		registry.register_property(id, properties[index], index + 1)
