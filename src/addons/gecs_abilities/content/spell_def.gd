class_name SpellDef
extends Resource

@export var id: StringName
@export var tags: Array[StringName]
@export var activation: SpellActivation
@export var target_provider: SpellTargetProvider
@export var target_checks: Array[SpellTargetCheck]
@export var costs: Array[SpellCost]
@export var max_stock: int
@export var recharge_ticks: int
@export var on_cast: SpellNode
@export var on_pulse: SpellNode
@export var on_release: SpellNode
@export var on_cancel: SpellNode
