## What the host and a client share. The owner calls step() once per physics tick.
class_name TopDownPeer
extends Node

const SEAT := 0

var world := World.new()
var router := GecsNetMessageRouter.new()
var registry := TopDownRegistry.create()
var arena := TopDownArena.new()
var blink_cues: int = 0


func _ready() -> void:
	# The router's RPC path must match on every peer.
	router.name = "Router"
	add_child(arena)
	add_child(world)
	add_child(router)
	arena.world = world
	ECS.world = world


func _exit_tree() -> void:
	if ECS.world == world:
		ECS.world = null


func local_player() -> Entity:
	return null


func send_move(_direction: Vector2) -> bool:
	return false


func send_blink(_point: Vector2) -> bool:
	return false


func step(_delta: float) -> void:
	pass


func _show_blink(from: Vector2, to: Vector2) -> void:
	blink_cues += 1
	arena.flash(from, to)
