# gdlint: ignore=class-name
class_name S_SpellCasts
extends System

const GROUP := "spells_pre_motion"

var runner: SpellCastRunner
var ports: SpellPorts


func _init() -> void:
	group = GROUP


func query() -> QueryBuilder:
	return super.query()


func process(_entities: Array[Entity], _components: Array, _delta: float) -> void:
	if multiplayer.is_server():
		runner.step(ports.tick())
