class_name ActionArbitrationPort
extends RefCounted


func active_actions(_actor_id: int, _tick: int) -> Array[SpellTypes.ActionState]:
	return []


## The owner applies an edge once, before motion. Stale activation identities do not cancel.
func cancel(_intent: SpellTypes.CancelIntent) -> SpellTypes.CancelOutcome:
	return SpellTypes.CancelOutcome.NOT_APPLIED
