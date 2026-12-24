## Refuses a Blink whose landing point the host reports as unsafe, before any spend.
class_name BlinkLandingCheck
extends SpellTargetCheck


func passes(request: SpellTypes.CastRequest, ports: SpellPorts) -> bool:
	return ports.teleport_safe(request.actor_id, request.target.point_or_direction)
