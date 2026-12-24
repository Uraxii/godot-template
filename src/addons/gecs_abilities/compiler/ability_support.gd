class_name AbilitySupport
extends Resource

enum Operation { SET_COUNT, ADD_FORK }

@export var id: StringName
@export var priority: int
@export var required := true
@export var match_kind := AbilityGraphNode.Kind.SPAWN_PROJECTILE
@export var match_tag: StringName
@export var operation := Operation.SET_COUNT
@export var count := 1
@export var generations := 1
