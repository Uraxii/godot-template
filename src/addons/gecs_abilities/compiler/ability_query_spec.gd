class_name AbilityQuerySpec
extends Resource

@export var operation := SpellPhysicsPort.Operation.SWEEP
@export var shape := SpellPhysicsPort.Shape.SPHERE
@export var hit_mode := SpellPhysicsPort.HitMode.CLOSEST
@export var motion := SpellPhysicsPort.Motion.SNAPSHOT
@export var work_units := 1


func is_supported(port: SpellPhysicsPort) -> bool:
	if port == null:
		return false
	for capability in port.capabilities():
		if (
			capability != null
			and capability.operation == operation
			and capability.shape == shape
			and capability.hit_mode == hit_mode
			and capability.motion == motion
		):
			return true
	return false


func is_valid() -> bool:
	return (
		work_units > 0
		and operation in SpellPhysicsPort.Operation.values()
		and shape in SpellPhysicsPort.Shape.values()
		and hit_mode in SpellPhysicsPort.HitMode.values()
		and motion in SpellPhysicsPort.Motion.values()
		and (operation == SpellPhysicsPort.Operation.CAST) == (shape == SpellPhysicsPort.Shape.RAY)
	)
