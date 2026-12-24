## Walls, player bodies and drawing for the top-down example.
class_name TopDownArena
extends Node2D

const BOUNDS := Rect2(0, 0, 960, 540)
const WALLS: Array[Rect2] = [Rect2(440, 120, 80, 300), Rect2(200, 100, 120, 40)]
const BORDER := 40.0
const RADIUS := 16.0
const WALL_LAYER := 1
const PLAYER_LAYER := 2
const SPAWNS: Array[Vector2] = [
	Vector2(120, 270), Vector2(840, 270), Vector2(120, 450), Vector2(840, 450)
]
const COLORS: Array[Color] = [Color.DODGER_BLUE, Color.ORANGE_RED, Color.LIME_GREEN, Color.GOLD]
const FLASH_SECONDS := 0.25

var world: World
var local_peer: int = 0

var _flashes: Array[Dictionary] = []


func _ready() -> void:
	var outer := BOUNDS.grow(BORDER)
	var borders: Array[Rect2] = [
		Rect2(outer.position, Vector2(outer.size.x, BORDER)),
		Rect2(Vector2(outer.position.x, BOUNDS.end.y), Vector2(outer.size.x, BORDER)),
		Rect2(outer.position, Vector2(BORDER, outer.size.y)),
		Rect2(Vector2(BOUNDS.end.x, outer.position.y), Vector2(BORDER, outer.size.y)),
	]
	for rect in WALLS + borders:
		var body := StaticBody2D.new()
		body.collision_layer = WALL_LAYER
		body.position = rect.get_center()
		var shape := RectangleShape2D.new()
		shape.size = rect.size
		_add_shape(body, shape)
		add_child(body)


func add_body(at: Vector2) -> CharacterBody2D:
	var body := CharacterBody2D.new()
	body.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	body.collision_layer = PLAYER_LAYER
	body.collision_mask = WALL_LAYER
	body.position = at
	_add_shape(body, _circle())
	add_child(body)
	return body


## True when a player fits at the point: inside the arena and clear of every wall.
func is_free(point: Vector2) -> bool:
	if not point.is_finite() or not BOUNDS.grow(-RADIUS).has_point(point):
		return false
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _circle()
	query.transform = global_transform * Transform2D(0.0, point)
	query.collision_mask = WALL_LAYER
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func flash(from: Vector2, to: Vector2) -> void:
	_flashes.append({&"from": from, &"to": to, &"left": FLASH_SECONDS})


func _process(delta: float) -> void:
	for flash_data in _flashes:
		flash_data[&"left"] -= delta
	_flashes = _flashes.filter(func(data: Dictionary) -> bool: return data[&"left"] > 0.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(BOUNDS, Color(0.12, 0.13, 0.16))
	for rect in WALLS:
		draw_rect(rect, Color(0.45, 0.47, 0.52))
	for data in _flashes:
		draw_line(data[&"from"], data[&"to"], Color(1, 1, 1, 0.7), 3.0)
	if not is_instance_valid(world):
		return
	for entity in world.entities:
		var player := entity.get_component(C_TopDownPlayer) as C_TopDownPlayer
		var at := entity.get_component(C_Position2D) as C_Position2D
		if not player or not at:
			continue
		draw_circle(at.value, RADIUS, COLORS[player.spawn_index % COLORS.size()])
		if player.owner_peer == local_peer:
			draw_arc(at.value, RADIUS + 4.0, 0.0, TAU, 32, Color.WHITE, 2.0)


static func _circle() -> CircleShape2D:
	var shape := CircleShape2D.new()
	shape.radius = RADIUS
	return shape


static func _add_shape(body: CollisionObject2D, shape: Shape2D) -> void:
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.add_child(collision)
