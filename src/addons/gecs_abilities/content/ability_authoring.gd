class_name AbilityAuthoring
extends RefCounted

enum ActivationKind { INSTANT, CAST_TIME, CHANNEL, TOGGLE, EMPOWER, TRIGGERED_ONLY }


class Exec:
	var request: SpellTypes.CastRequest
	var attribution: SpellTypes.Attribution

	func command(_command: SpellPorts.Command) -> SpellPorts.CommandResult:
		return SpellPorts.CommandResult.new()

	## Draw by stable scope and index. Other nodes do not advance this draw.
	func roll(_scope_id: int, _draw_index: int) -> float:
		return 0.0

	## Zero duration binds this effect to the active cast. Positive ticks are independent.
	func add_aura(_display_key: StringName, _duration_ticks: int) -> bool:
		return false

	func cast_child(_definition: StringName, _target: SpellTypes.Target) -> void:
		pass

	func cue(_fact: SpellTypes.OptionalCue) -> void:
		pass
