class_name SpellActivation
extends Resource

enum Kind { INSTANT, CAST_TIME, CHANNEL, TOGGLE, EMPOWER, TRIGGERED_ONLY }

@export var kind := Kind.INSTANT
@export var windup_ticks: int
@export var pulse_ticks: int
@export var recovery_ticks: int
