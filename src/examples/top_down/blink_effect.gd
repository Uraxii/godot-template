class_name BlinkEffect
extends SpellNode

const COMMAND := &"teleport"


func run(exec: AbilityAuthoring.Exec) -> void:
	var command := SpellPorts.Command.new()
	command.key = COMMAND
	command.target_id = exec.request.actor_id
	command.point = exec.request.target.point_or_direction
	exec.command(command)
