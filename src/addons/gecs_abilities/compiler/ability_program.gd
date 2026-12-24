class_name AbilityProgram
extends RefCounted

enum Storage { NONE, PACKED, FULL_ENTITY }

var id: StringName
var tags: Array[StringName]
var activation: SpellActivation
var target_provider: SpellTargetProvider
var target_checks: Array[SpellTargetCheck]
var costs: Array[SpellCost]
var max_stock: int
var recharge_ticks: int
var phase_roots: Dictionary[StringName, int]
var nodes: Array[Dictionary]
var work := SpellTypes.FlightWork.new()
var trigger_depth: int
var children_per_event: int
var children_per_root: int


## Depth is that of the candidate; counts are prior admissions, even if dispatch later refused.
func admits_trigger(depth: int, event_children: int, root_children: int) -> bool:
	return (
		depth > 0
		and depth <= trigger_depth
		and event_children >= 0
		and event_children < children_per_event
		and root_children >= 0
		and root_children < children_per_root
	)
