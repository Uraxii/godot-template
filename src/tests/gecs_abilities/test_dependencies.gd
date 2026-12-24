## GECS Abilities can move to a project that only has Godot and GECS.
extends GutTest

const ROOT := "res://addons/gecs_abilities"
const GECS_ROOT := "res://addons/gecs"
const TOKEN := r"""#[^\n]*|"[^"\n]*"|'[^'\n]*'|[A-Za-z_][A-Za-z_0-9]*"""
const LITERAL_ARGUMENT := r"""^\s*\(\s*(?:"[^"\n]+"|'[^'\n]+')\s*\)"""
const RESOURCE_FILE := r"""^[^\s]+\.(?:gd|tscn|tres|res|scn|gdshader|gdshaderinc)$"""

var _tokens := RegEx.create_from_string(TOKEN)
var _literal_argument := RegEx.create_from_string(LITERAL_ARGUMENT)
var _resource_file := RegEx.create_from_string(RESOURCE_FILE)


func test_only_gecs_and_ability_addon_dependencies() -> void:
	var external := _external_symbols()
	var checked := 0
	var violations := PackedStringArray()
	for extension in ["gd", "tscn", "tres", "cfg", "gdshader", "gdshaderinc"]:
		for path in _files(extension, ROOT):
			checked += 1
			for reference in _violations(FileAccess.get_file_as_string(path), path, external):
				violations.append("%s: external or dynamic dependency %s" % [path, reference])
	for binary in _files("res", ROOT) + _files("scn", ROOT):
		violations.append("%s: use a text resource so its dependencies can be checked" % binary)
	assert_gt(checked, 0, "found add-on files to check")
	assert_eq(violations, PackedStringArray(), "reach the game through a host port")


func test_fixture_rejects_paths_global_types_autoloads_and_dynamic_loads() -> void:
	var file := ROOT.path_join("api/test.gd")
	var external := {"GameFixture": "res://game/game_fixture.gd"}
	var source := (
		'extends "../../../game/game_fixture.gd"\n'
		+ 'const Other = preload("res://addons/gecs_other/file.gd")\n'
		+ "var typed: GameFixture\n"
		+ 'var registered = get_node("/root/GameFixture")\n'
		+ "var computed = load(config_path)\n"
		+ 'var unresolved = preload("uid://missing")\n'
	)
	assert_eq(_violations(source, file, external).size(), 6)
	var portable := (
		'const Own = preload("../spell.gd")\n'
		+ 'const Ge = preload("res://addons/gecs/ecs/world.gd")\n'
		+ "# GameFixture and load(path) in a comment\n"
		+ 'var name_key = "GameFixture"\n'
	)
	assert_eq(_violations(portable, file, external).size(), 0)


func _files(extension: String, directory: String) -> PackedStringArray:
	var found := PackedStringArray()
	for name in DirAccess.get_files_at(directory):
		if name.get_extension() == extension:
			found.append(directory.path_join(name))
	for name in DirAccess.get_directories_at(directory):
		found.append_array(_files(extension, directory.path_join(name)))
	return found


func _external_symbols() -> Dictionary:
	var external := {}
	for entry in ProjectSettings.get_global_class_list():
		var path: String = entry["path"]
		if not _allowed(path):
			external[entry["class"]] = path
	for property in ProjectSettings.get_property_list():
		var key: String = property["name"]
		if key.begins_with("autoload/"):
			var path := String(ProjectSettings.get_setting(key)).trim_prefix("*")
			if not _allowed(path):
				external[key.trim_prefix("autoload/")] = path
	return external


func _violations(source: String, file: String, external: Dictionary) -> PackedStringArray:
	var violations := PackedStringArray()
	for token in _tokens.search_all(source):
		var value := token.get_string()
		if value.begins_with("#"):
			continue
		if value.begins_with('"') or value.begins_with("'"):
			var literal := value.substr(1, value.length() - 2).c_unescape()
			if _forbidden_literal(literal, file, external):
				violations.append(literal)
		elif file.ends_with(".gd"):
			if value in external or value == "ResourceLoader":
				violations.append(value)
			elif value in ["load", "preload"]:
				if _literal_argument.search(source.substr(token.get_end())) == null:
					violations.append(value)
	return violations


func _forbidden_literal(literal: String, file: String, external: Dictionary) -> bool:
	if literal.begins_with("/root/"):
		return literal.trim_prefix("/root/").get_slice("/", 0) in external
	if literal.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(literal)
		return not ResourceUID.has_id(uid) or not _allowed(ResourceUID.get_id_path(uid))
	if literal.begins_with("res://"):
		return not _allowed(literal)
	if _resource_file.search(literal):
		if literal.is_absolute_path() or literal.contains("://"):
			return true
		return not _allowed(file.get_base_dir().path_join(literal))
	return false


func _allowed(path: String) -> bool:
	var simplified := path.simplify_path()
	return simplified.begins_with(ROOT + "/") or simplified.begins_with(GECS_ROOT + "/")
