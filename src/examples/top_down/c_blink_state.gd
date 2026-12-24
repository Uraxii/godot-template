class_name C_BlinkState
extends Component

@export var charges: int = 0:
	set(value):
		var old := charges
		charges = value
		property_changed.emit(self, "charges", old, value)

@export var refusal: int = SpellTypes.Refusal.NONE:
	set(value):
		var old := refusal
		refusal = value
		property_changed.emit(self, "refusal", old, value)

@export var refusals: int = 0:
	set(value):
		var old := refusals
		refusals = value
		property_changed.emit(self, "refusals", old, value)
