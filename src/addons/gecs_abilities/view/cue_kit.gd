class_name CueKit
extends Resource
## Presentation data keyed by a cue fact. This resource does not dispatch or play it.

@export var key: StringName
@export var audience := SpellTypes.Audience.WORLD
@export var scene: PackedScene
@export var owner_scene: PackedScene
@export var socket: StringName
@export var fallback_socket: StringName
@export var offset := Transform3D.IDENTITY
@export_range(0.0, 10.0, 0.01, "suffix:s") var birth_s := 0.0
@export_range(0.0, 30.0, 0.01, "suffix:s") var hold_s := 0.0
@export_range(0.0, 10.0, 0.01, "suffix:s") var decay_s := 0.0
@export var priority := 0
@export var reconstruct_audio := false
