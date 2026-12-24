## Host-only intent of one player. It is not registered for replication.
class_name C_TopDownInput
extends Component

var move := Vector2.ZERO
var blink_pending := false
var blink_point := Vector2.ZERO
var last_request_id: int = 0
