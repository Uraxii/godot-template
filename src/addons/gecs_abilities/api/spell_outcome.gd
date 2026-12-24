class_name SpellOutcome
extends RefCounted

var actor_id: int
var holder_id: int
var slot_id: StringName
var request_id: int
var verdict := SpellTypes.Verdict.ACCEPTED
var refusal := SpellTypes.Refusal.NONE
var pool_key: StringName
var audience := SpellTypes.Audience.OWNER_VIEW
var authority_tick := SpellTypes.NO_TICK
var serial: int


func is_valid() -> bool:
	if (
		actor_id <= 0
		or holder_id <= 0
		or slot_id.is_empty()
		or request_id <= 0
		or authority_tick < 0
		or serial <= 0
		or audience != SpellTypes.Audience.OWNER_VIEW
	):
		return false
	match verdict:
		SpellTypes.Verdict.ACCEPTED:
			return refusal == SpellTypes.Refusal.NONE and pool_key.is_empty()
		SpellTypes.Verdict.REFUSED:
			return (
				refusal != SpellTypes.Refusal.NONE
				and refusal in SpellTypes.Refusal.values()
				and (pool_key.is_empty() or refusal == SpellTypes.Refusal.INSUFFICIENT_POOL)
			)
	return false


## First observation seeds the cursor from current state; it does not deliver old feedback.
func is_fresh_after(cursor: int, observed_tick: int, retention_ticks: int) -> bool:
	return (
		is_valid()
		and cursor >= 0
		and serial > cursor
		and retention_ticks > 0
		and observed_tick >= authority_tick
		and observed_tick - authority_tick < retention_ticks
	)


func to_payload() -> Dictionary:
	return {
		"actor_id": actor_id,
		"holder_id": holder_id,
		"slot_id": String(slot_id),
		"request_id": request_id,
		"verdict": verdict,
		"refusal": refusal,
		"pool_key": String(pool_key),
		"audience": audience,
		"tick": authority_tick,
		"serial": serial,
	}


static func from_payload(payload: Dictionary) -> SpellOutcome:
	for key in [
		"actor_id", "holder_id", "request_id", "verdict", "refusal", "audience", "tick", "serial"
	]:
		if typeof(payload.get(key)) != TYPE_INT:
			return null
	for key in ["slot_id", "pool_key"]:
		if typeof(payload.get(key)) != TYPE_STRING:
			return null
	var outcome := SpellOutcome.new()
	outcome.actor_id = payload["actor_id"]
	outcome.holder_id = payload["holder_id"]
	outcome.slot_id = StringName(payload["slot_id"])
	outcome.request_id = payload["request_id"]
	outcome.verdict = payload["verdict"] as SpellTypes.Verdict
	outcome.refusal = payload["refusal"] as SpellTypes.Refusal
	outcome.pool_key = StringName(payload["pool_key"])
	outcome.audience = payload["audience"] as SpellTypes.Audience
	outcome.authority_tick = payload["tick"]
	outcome.serial = payload["serial"]
	return outcome if outcome.is_valid() else null
