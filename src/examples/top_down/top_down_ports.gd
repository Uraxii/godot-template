## The host side of GECS Abilities, backed by Godot 2D physics.
class_name TopDownPorts
extends SpellPorts

signal blinked(actor_id: int, from: Vector2, to: Vector2)

var arena: TopDownArena
var bodies: Dictionary[int, CharacterBody2D] = {}
var now: int = 0


func tick() -> int:
	return now


func live(id: int) -> bool:
	return bodies.has(id)


func position(id: int) -> Vector3:
	var body: CharacterBody2D = bodies.get(id)
	return Vector3(body.position.x, body.position.y, 0.0) if body else Vector3.ZERO


func teleport_safe(actor: int, point: Vector3) -> bool:
	return bodies.has(actor) and point.z == 0.0 and arena.is_free(Vector2(point.x, point.y))


func apply_command(command: SpellPorts.Command) -> SpellPorts.CommandResult:
	var result := SpellPorts.CommandResult.new()
	if command.key != BlinkEffect.COMMAND or not teleport_safe(command.target_id, command.point):
		return result
	var body := bodies[command.target_id]
	var from := body.position
	body.position = Vector2(command.point.x, command.point.y)
	body.force_update_transform()
	result.applied = true
	blinked.emit(command.target_id, from, body.position)
	return result
