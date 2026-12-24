extends GutTest

const PRIORITY := GecsNetTypes.Priority
const AUDIENCE := GecsNetTypes.Audience
const PIPE := GecsNetTypes.Pipe


func test_component_property_and_configuration_lookup() -> void:
	var registry := GecsNetRegistry.new()
	var config := GecsNetRegistry.SyncConfig.new()
	assert_eq(config.audience, AUDIENCE.ALL)
	config.priority = PRIORITY.HIGH
	config.audience = AUDIENCE.CUSTOM
	config.settle_ticks = 3
	config.can_sync = func(_entity: Entity, _component: Component, peer_id: int) -> bool:
		return peer_id == 7
	assert_true(registry.register_component(Component, 9, config))
	assert_eq(registry.get_component_id(Component), 9)
	assert_same(registry.get_component_script(9), Component)
	assert_same(registry.get_sync_config(9), config)
	assert_true(registry.get_sync_config(9).can_sync.call(null, null, 7))
	assert_true(registry.register_property(9, &"position", 2))
	assert_eq(registry.get_property_id(9, &"position"), 2)
	assert_eq(registry.get_property_name(9, 2), &"position")


func test_registry_rejects_collisions_and_returns_unknown_sentinels() -> void:
	var registry := GecsNetRegistry.new()
	assert_false(registry.register_component(Component, 0))
	assert_true(registry.register_component(Component, 65535))
	assert_false(registry.register_component(Component, 1))
	assert_false(registry.register_component(CN_NetworkIdentity, 65535))
	assert_eq(registry.get_component_id(CN_NetworkIdentity), 0)
	assert_null(registry.get_component_script(1))
	assert_null(registry.get_sync_config(1))
	assert_false(registry.register_property(1, &"position", 2))
	assert_true(registry.register_property(65535, &"position", 2))
	assert_false(registry.register_property(65535, &"velocity", 2))
	assert_eq(registry.get_property_name(65535, 1), &"")
	assert_eq(registry.get_property_id(1, &"position"), 0)


func test_cue_and_intent_use_separate_id_spaces() -> void:
	var registry := GecsNetRegistry.new()
	assert_true(registry.register_cue(&"hit", 2))
	assert_true(registry.register_intent(&"attack", 2))
	assert_false(registry.register_cue(&"miss", 2))
	assert_false(registry.register_intent(&"jump", 65536))
	assert_eq(registry.get_cue_id(&"hit"), 2)
	assert_eq(registry.get_cue_name(2), &"hit")
	assert_eq(registry.get_intent_id(&"attack"), 2)
	assert_eq(registry.get_intent_name(2), &"attack")
	assert_eq(registry.get_cue_id(&"attack"), 0)
	assert_eq(registry.get_intent_name(0), &"")


func test_priorities_select_the_expected_pipe() -> void:
	assert_eq(GecsNetTypes.pipe_for_priority(PRIORITY.REALTIME), PIPE.UNRELIABLE_ORDERED)
	assert_eq(GecsNetTypes.pipe_for_priority(PRIORITY.HIGH), PIPE.UNRELIABLE_ORDERED)
	assert_eq(GecsNetTypes.pipe_for_priority(PRIORITY.MEDIUM), PIPE.RELIABLE)
	assert_eq(GecsNetTypes.pipe_for_priority(PRIORITY.LOW), PIPE.RELIABLE)
