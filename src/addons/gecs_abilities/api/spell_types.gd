class_name SpellTypes
extends RefCounted

enum TargetKind { NONE, SELF, POINT, DIRECTION, ENTITY }
enum Audience { WORLD, OWNER_VIEW, OWNER_VIEW_AUDIO, NOT_OWNER }
enum Refusal {
	NONE, COOLDOWN, NO_STOCK, BUSY, INSUFFICIENT_POOL, INVALID_TARGET, UNSUPPORTED, WORK_LIMIT
}
enum Verdict { ACCEPTED, REFUSED }
enum AudioRoute { UNKNOWN, SHARED, ISOLATED }
enum ActionPhase { IDLE, WINDUP, ACTIVE, RECOVERY }
enum CancelOutcome { NOT_APPLIED, APPLIED, STALE }

const NO_TICK := -1


class Target:
	var kind := TargetKind.NONE
	var point_or_direction := Vector3.ZERO
	var entity_id: int

	func is_valid() -> bool:
		if not point_or_direction.is_finite():
			return false
		match kind:
			TargetKind.NONE, TargetKind.SELF:
				return true
			TargetKind.POINT:
				return true
			TargetKind.DIRECTION:
				return not point_or_direction.is_zero_approx()
			TargetKind.ENTITY:
				return entity_id > 0
		return false


class CastRequest:
	var actor_id: int
	var holder_id: int
	var controller_id: int
	var payer_id: int
	var origin_id: int
	var slot_id: StringName
	var request_id: int
	var tick := NO_TICK
	var target := Target.new()

	func is_valid() -> bool:
		return (
			actor_id > 0
			and holder_id > 0
			and not slot_id.is_empty()
			and request_id > 0
			and tick >= 0
			and target != null
			and target.is_valid()
		)


class Attribution:
	var instigator_id: int
	var caster_id: int
	var owner_id: int
	var source_ability_id: StringName
	var source_instance_id: int
	var parent_id: int
	var root_id: int


class Event:
	var key: StringName
	var producer_id: int
	var sequence: int
	var tick := NO_TICK
	var target_id: int
	var amount: float
	var flags: Array[StringName]
	var ancestry: PackedInt64Array
	var attribution: Attribution


class ActiveEffect:
	var instance_id: int
	var display_key: StringName
	var audience := Audience.OWNER_VIEW
	var expiry_tick := NO_TICK


class ReadinessSnapshot:
	var holder_id: int
	var slot_id: StringName
	var ability_id: StringName
	var tick := NO_TICK
	var ready: bool
	var deadlines: Dictionary[StringName, int]
	var stock: int
	var max_stock: int
	var recharge_tick := NO_TICK
	var progress_start_tick := NO_TICK
	var active_effects: Array[ActiveEffect]


class RequiredPhase:
	var holder_id: int
	var instance_id: int
	var key: StringName
	var audience := Audience.OWNER_VIEW
	var tick := NO_TICK
	var expiry_tick := NO_TICK


class OptionalCue:
	var key: StringName
	var audience := Audience.WORLD
	var tick := NO_TICK
	var serial: int

	func is_fresh_after(cursor: int, observed_tick: int, max_age_ticks: int) -> bool:
		return (
			cursor >= 0
			and serial > cursor
			and tick >= 0
			and observed_tick >= tick
			and observed_tick - tick < max_age_ticks
		)


class ViewTarget:
	var view_id: StringName
	var owner_id: int
	var audio_route := AudioRoute.UNKNOWN
	var owns_mix: bool

	func allows_private_audio() -> bool:
		return audio_route == AudioRoute.ISOLATED and owns_mix


class ActionState:
	var actor_id: int
	var action_id: StringName
	var activation_sequence: int
	var tick := NO_TICK
	var phase := ActionPhase.IDLE
	var deadlines: Dictionary[StringName, int]


class CancelIntent:
	var actor_id: int
	var action_id: StringName
	var activation_sequence: int
	var tick := NO_TICK
	var producer_id: int
	var sequence: int


class FlightWork:
	var live: int
	var births: int
	var queries: int
	var segments: int

	func is_valid() -> bool:
		return live >= 0 and births >= 0 and queries >= 0 and segments >= 0

	func fits_with(added: FlightWork, limit: FlightWork) -> bool:
		return (
			is_valid()
			and added.is_valid()
			and limit.is_valid()
			and added.live <= limit.live - live
			and added.births <= limit.births - births
			and added.queries <= limit.queries - queries
			and added.segments <= limit.segments - segments
		)


class BulletRef:
	var sim_id: int


class FlightCorrection:
	const VERSION := 1

	var emitter_id: int
	var epoch: int
	var authority_tick := NO_TICK
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO

	func supersedes(previous: FlightCorrection) -> bool:
		return (
			emitter_id > 0
			and epoch >= 0
			and authority_tick >= 0
			and position.is_finite()
			and velocity.is_finite()
			and (
				previous == null
				or (
					emitter_id == previous.emitter_id
					and epoch == previous.epoch
					and authority_tick > previous.authority_tick
				)
			)
		)
