extends GutTest


func test_vendored_gecs_registers_an_entity() -> void:
	var plugin := ConfigFile.new()
	assert_eq(plugin.load("res://addons/gecs/plugin.cfg"), OK)
	assert_eq(plugin.get_value("plugin", "version", ""), "9.3.4")

	var world := World.new()
	add_child_autofree(world)
	var entity := Entity.new()
	world.add_entity(entity)
	assert_gt(entity.id, 0)
	assert_same(world.get_entity_by_id(entity.id), entity)
