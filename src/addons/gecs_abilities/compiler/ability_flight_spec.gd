class_name AbilityFlightSpec
extends Resource

enum EntityNeed { GAME_COMPONENT = 1, GECS_RELATIONSHIP = 2, CUSTOM_BODY = 4, NODE_IDENTITY = 8 }

@export_flags("Game component", "GECS relationship", "Custom body", "Node identity")
var entity_needs: int
@export var require_packed: bool
@export var segments_per_tick := 1
@export var queries_per_segment: Array[AbilityQuerySpec]
@export var fork_children: int
@export var fork_generations: int
@export var on_contact: SpellNode
@export var max_contacts_per_flight: int
@export var on_expire: SpellNode
