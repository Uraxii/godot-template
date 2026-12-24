class_name SpellPhysicsPort
extends RefCounted

enum Shape { RAY, SPHERE, CAPSULE, BOX }
enum Operation { CAST, OVERLAP, SWEEP }
enum HitMode { CLOSEST, ALL }
enum Motion { SNAPSHOT, RELATIVE }
enum Status { OK, UNSUPPORTED, INVALID_QUERY }
enum ContactKind { SOLID_BEGIN, SOLID_END, SENSOR_BEGIN, SENSOR_END }


class Capability:
	var operation := Operation.CAST
	var shape := Shape.RAY
	var hit_mode := HitMode.CLOSEST
	var motion := Motion.SNAPSHOT

	func matches(query: Query) -> bool:
		return (
			operation == query.operation
			and shape == query.shape
			and hit_mode == query.hit_mode
			and motion == query.motion
		)


class Query:
	var operation := Operation.CAST
	var shape := Shape.RAY
	var hit_mode := HitMode.CLOSEST
	var motion := Motion.SNAPSHOT
	var from := Transform3D.IDENTITY
	var to := Transform3D.IDENTITY
	var radius: float
	var height: float
	var half_extents := Vector3.ZERO
	var category_bits: int
	var mask_bits: int

	func is_valid() -> bool:
		if (
			not from.is_finite()
			or not to.is_finite()
			or operation not in Operation.values()
			or shape not in Shape.values()
			or hit_mode not in HitMode.values()
			or motion not in Motion.values()
		):
			return false
		match shape:
			Shape.RAY:
				return operation == Operation.CAST and from.origin != to.origin
			Shape.SPHERE:
				return operation != Operation.CAST and is_finite(radius) and radius > 0
			Shape.CAPSULE:
				return (
					operation != Operation.CAST
					and is_finite(radius)
					and radius > 0
					and is_finite(height)
					and height >= 2.0 * radius
				)
			Shape.BOX:
				return (
					operation != Operation.CAST
					and half_extents.is_finite()
					and half_extents.x > 0
					and half_extents.y > 0
					and half_extents.z > 0
				)
		return false


class ColliderRef:
	var stable_id: int
	var actor_id: int


class Hit:
	var collider: ColliderRef
	var position := Vector3.ZERO
	var normal := Vector3.ZERO
	var fraction := -1.0

	func is_swept() -> bool:
		return fraction >= 0.0 and fraction <= 1.0


class ContactFact:
	var tick := SpellTypes.NO_TICK
	var first: ColliderRef
	var second: ColliderRef
	var kind := ContactKind.SOLID_BEGIN


class QueryResult:
	var status := Status.UNSUPPORTED
	var hits: Array[Hit]
	var overlaps: Array[ColliderRef]


func capabilities() -> Array[Capability]:
	return []


func provides_step_contacts() -> bool:
	return false


func supports(query: Query) -> bool:
	if query == null or not query.is_valid():
		return false
	for capability in capabilities():
		if capability.matches(query):
			return true
	return false


func cast(query: Query) -> QueryResult:
	return _dispatch(query, Operation.CAST)


func overlap(query: Query) -> QueryResult:
	return _dispatch(query, Operation.OVERLAP)


func sweep(query: Query) -> QueryResult:
	return _dispatch(query, Operation.SWEEP)


## Hosts may override with a batch transport. Result order matches request order.
func sweep_flights(batch: Array[Query]) -> Array[QueryResult]:
	var results: Array[QueryResult] = []
	for query in batch:
		results.append(sweep(query))
	return results


func step_contacts(_tick: int) -> Array[ContactFact]:
	return []


func _dispatch(query: Query, operation: Operation) -> QueryResult:
	if query == null or query.operation != operation or not query.is_valid():
		var result := QueryResult.new()
		result.status = Status.INVALID_QUERY
		return result
	if not supports(query):
		return QueryResult.new()
	return query_supported(query)


## Override for declared query combinations. OK with no result means a miss.
func query_supported(_query: Query) -> QueryResult:
	return QueryResult.new()
