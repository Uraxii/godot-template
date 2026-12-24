class_name SpellPorts
extends RefCounted

var physics: SpellPhysicsPort
var arbitration: ActionArbitrationPort


class PoolDebit:
	var payer_id: int
	var key: StringName
	var amount: float


class CostPlan:
	var debits: Array[PoolDebit]


class Command:
	var key: StringName
	var target_id: int
	var amount: float
	var point := Vector3.ZERO
	var attribution: SpellTypes.Attribution


class CommandResult:
	var applied: bool
	var applied_amount: float


class ClaimResult:
	var claimed: bool
	var captured: Dictionary


## The host supplies the authority tick. No clock runs in the base port.
func tick() -> int:
	return SpellTypes.NO_TICK


func live(_id: int) -> bool:
	return false


func moving(_id: int) -> bool:
	return false


func position(_id: int) -> Vector3:
	return Vector3.ZERO


func anchor(id: int, _name: StringName) -> Vector3:
	return position(id)


func relation(_from_id: int, _to_id: int) -> StringName:
	return &""


func health(_id: int) -> float:
	return 0.0


## A game-wide condition on a resolved target, on top of the liveness and spell checks.
func target_valid(_request: SpellTypes.CastRequest) -> bool:
	return true


func available_pool(_payer: int, _key: StringName) -> float:
	return 0.0


## A nonempty cost plan commits atomically or spends nothing.
func apply_cost(plan: CostPlan) -> bool:
	return plan != null and plan.debits.is_empty()


func apply_command(_command: Command) -> CommandResult:
	return CommandResult.new()


func teleport_safe(_actor: int, _point: Vector3) -> bool:
	return false


func claim(_id: int, _claimant: int) -> ClaimResult:
	return ClaimResult.new()


func on_killed(_target: int, _attribution: SpellTypes.Attribution) -> void:
	pass


## Submit a fact for the host's event path, not a synchronous listener call.
func emit_event(_event: SpellTypes.Event) -> void:
	pass


func local_views() -> Array[SpellTypes.ViewTarget]:
	return []
