class_name C_TopDownPlayer
extends Component

## Zero is the host's own player.
@export var owner_peer: int = 0:
	set(value):
		var old := owner_peer
		owner_peer = value
		property_changed.emit(self, "owner_peer", old, value)

@export var spawn_index: int = 0:
	set(value):
		var old := spawn_index
		spawn_index = value
		property_changed.emit(self, "spawn_index", old, value)
