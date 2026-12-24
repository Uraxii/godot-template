class_name AbilityGraphNode
extends SpellNode

enum Kind { SEQUENCE, REPEAT, DELAY, CAST_SPELL, SPAWN_PROJECTILE, SPAWN_EMITTER }

@export var kind := Kind.SEQUENCE
@export var tags: Array[StringName]
@export var children: Array[SpellNode]
@export var count := 1
@export var delay_ticks: int
@export var spell_id: StringName
@export var flight: AbilityFlightSpec
@export var emitter: SpellEmitterDef
