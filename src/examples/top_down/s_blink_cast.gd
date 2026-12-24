## Host only: turns a player's Blink intent into a cast request on the authority tick.
class_name S_BlinkCast
extends System

var spells: Spells


func query() -> QueryBuilder:
	return q.with_all([C_TopDownInput])


func process(entities: Array[Entity], _components: Array, _delta: float) -> void:
	for entity in entities:
		var input := entity.get_component(C_TopDownInput) as C_TopDownInput
		if not input.blink_pending:
			continue
		input.blink_pending = false
		input.last_request_id += 1
		var request := SpellTypes.CastRequest.new()
		request.actor_id = entity.id
		request.holder_id = entity.id
		request.controller_id = entity.id
		request.payer_id = entity.id
		request.slot_id = TopDownHost.BLINK.id
		request.request_id = input.last_request_id
		request.tick = spells.ports.tick()
		request.target.kind = SpellTypes.TargetKind.POINT
		request.target.point_or_direction = Vector3(input.blink_point.x, input.blink_point.y, 0.0)
		spells.casts.submit(request)
