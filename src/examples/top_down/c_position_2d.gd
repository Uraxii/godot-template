class_name C_Position2D
extends Component

@export var value := Vector2.ZERO:
	set(new_value):
		var old_value := value
		value = new_value
		property_changed.emit(self, "value", old_value, new_value)
