class_name SpellTargetProvider
extends Resource

@export var kind := SpellTypes.TargetKind.NONE


func resolve(request: SpellTypes.CastRequest) -> SpellTypes.Target:
	if request == null:
		return null
	if kind == SpellTypes.TargetKind.NONE or kind == SpellTypes.TargetKind.SELF:
		var resolved := SpellTypes.Target.new()
		resolved.kind = kind
		return resolved
	if request.target == null or request.target.kind != kind or not request.target.is_valid():
		return null
	return request.target
