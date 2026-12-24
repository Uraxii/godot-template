class_name SpellTargetCheck
extends Resource


## An extra condition on a resolved target. Every cast already requires a live entity target.
func passes(_request: SpellTypes.CastRequest, _ports: SpellPorts) -> bool:
	return true
