## Host only: moves each player body and publishes where it ends up.
class_name S_TopDownMove
extends System

const GROUP := "top_down_motion"
const SPEED := 220.0

var ports: TopDownPorts


func _init() -> void:
	group = GROUP


func query() -> QueryBuilder:
	return q.with_all([C_TopDownInput, C_Position2D])


func process(entities: Array[Entity], _components: Array, delta: float) -> void:
	for entity in entities:
		var input := entity.get_component(C_TopDownInput) as C_TopDownInput
		var at := entity.get_component(C_Position2D) as C_Position2D
		var body := ports.bodies[entity.id]
		if not input.move.is_zero_approx():
			var hit := body.move_and_collide(input.move * SPEED * delta)
			if hit:
				body.move_and_collide(hit.get_remainder().slide(hit.get_normal()))
		if at.value != body.position:
			at.value = body.position
