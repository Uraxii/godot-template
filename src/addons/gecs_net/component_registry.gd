class_name GecsNetRegistry
extends RefCounted

const MAX_ID := 0xffff


class SyncConfig:
	var priority: GecsNetTypes.Priority = GecsNetTypes.Priority.MEDIUM
	var audience: GecsNetTypes.Audience = GecsNetTypes.Audience.ALL
	var team_id: int = -1
	var group: StringName = &""
	var settle_ticks: int = 2
	var can_sync: Callable


class Names:
	var ids: Dictionary[StringName, int] = {}
	var names: Dictionary[int, StringName] = {}

	func register(entry: StringName, id: int) -> bool:
		if entry == &"" or id <= 0 or id > MAX_ID:
			return false
		if ids.has(entry) or names.has(id):
			return ids.get(entry, 0) == id
		ids[entry] = id
		names[id] = entry
		return true


var _component_ids: Dictionary[Script, int] = {}
var _component_scripts: Dictionary[int, Script] = {}
var _sync_configs: Dictionary[int, SyncConfig] = {}
var _properties: Dictionary[int, Names] = {}
var _cues := Names.new()
var _intents := Names.new()


## Use the same explicit IDs on every peer. Zero denotes an unknown ID.
func register_component(script: Script, id: int, config: SyncConfig = null) -> bool:
	if not script or id <= 0 or id > MAX_ID:
		return false
	if _component_ids.has(script) or _component_scripts.has(id):
		return get_component_id(script) == id
	_component_ids[script] = id
	_component_scripts[id] = script
	_sync_configs[id] = config if config else SyncConfig.new()
	_properties[id] = Names.new()
	return true


func get_component_id(script: Script) -> int:
	return _component_ids.get(script, 0)


func get_component_script(id: int) -> Script:
	return _component_scripts.get(id)


func get_sync_config(comp_id: int) -> SyncConfig:
	return _sync_configs.get(comp_id)


func register_property(comp_id: int, property: StringName, id: int) -> bool:
	var names: Names = _properties.get(comp_id)
	return names != null and names.register(property, id)


func get_property_id(comp_id: int, property: StringName) -> int:
	var names: Names = _properties.get(comp_id)
	return names.ids.get(property, 0) if names else 0


func get_property_name(comp_id: int, id: int) -> StringName:
	var names: Names = _properties.get(comp_id)
	return names.names.get(id, &"") if names else &""


func get_property_ids(comp_id: int) -> Array[int]:
	var properties: Names = _properties.get(comp_id)
	if not properties:
		return []
	var ids: Array[int] = properties.names.keys()
	ids.sort()
	return ids


func register_cue(cue: StringName, id: int) -> bool:
	return _cues.register(cue, id)


func get_cue_id(cue: StringName) -> int:
	return _cues.ids.get(cue, 0)


func get_cue_name(id: int) -> StringName:
	return _cues.names.get(id, &"")


func register_intent(intent: StringName, id: int) -> bool:
	return _intents.register(intent, id)


func get_intent_id(intent: StringName) -> int:
	return _intents.ids.get(intent, 0)


func get_intent_name(id: int) -> StringName:
	return _intents.names.get(id, &"")
