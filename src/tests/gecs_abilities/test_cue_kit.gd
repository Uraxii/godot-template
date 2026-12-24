## A cue kit keeps its authored presentation data, and ships no effect of its own.
extends GutTest


func test_new_kit_is_a_world_cue_with_nothing_to_play() -> void:
	var kit := CueKit.new()
	assert_eq(kit.audience, SpellTypes.Audience.WORLD)
	assert_null(kit.scene)
	assert_null(kit.owner_scene)
	assert_eq(kit.offset, Transform3D.IDENTITY)
	assert_eq([kit.birth_s, kit.hold_s, kit.decay_s], [0.0, 0.0, 0.0])
	assert_false(kit.reconstruct_audio)


func test_authored_kit_survives_saving_and_reopening() -> void:
	var path := "user://cue_kit_%d.tres" % OS.get_process_id()
	var authored := {
		&"key": &"warning",
		&"audience": SpellTypes.Audience.OWNER_VIEW,
		&"socket": &"off_hand",
		&"fallback_socket": &"chest",
		&"offset": Transform3D.IDENTITY.translated(Vector3(1, 2, 3)),
		&"birth_s": 0.25,
		&"hold_s": 1.5,
		&"decay_s": 0.5,
		&"priority": 3,
		&"reconstruct_audio": true,
	}
	var kit := CueKit.new()
	for property in authored:
		kit.set(property, authored[property])
	kit.scene = _packed_node(&"Effect")
	kit.owner_scene = _packed_node(&"OwnerEffect")
	assert_eq(ResourceSaver.save(kit, path), OK)
	var reopened := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CueKit
	DirAccess.remove_absolute(path)
	assert_not_null(reopened)
	if reopened == null:
		return
	for property in authored:
		assert_eq(reopened.get(property), authored[property], property)
	assert_eq(reopened.scene.get_state().get_node_name(0), &"Effect")
	assert_eq(reopened.owner_scene.get_state().get_node_name(0), &"OwnerEffect")


func _packed_node(node_name: StringName) -> PackedScene:
	var node := autofree(Node3D.new()) as Node3D
	node.name = node_name
	var scene := PackedScene.new()
	assert_eq(scene.pack(node), OK)
	return scene
