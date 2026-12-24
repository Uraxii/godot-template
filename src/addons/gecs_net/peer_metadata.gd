class_name GecsNetPeerMeta
extends RefCounted

var peer_id: int
var team_id: int = -1
var groups: Array[StringName] = []
var seats: Array[int] = []
var custom: Dictionary = {}


func is_valid() -> bool:
	if peer_id <= 0 or seats.is_empty():
		return false
	for seat_id in seats:
		if seat_id < 0 or seat_id > GecsNetWireCodec.MAX_U16:
			return false
	return true


func copy() -> GecsNetPeerMeta:
	var metadata := GecsNetPeerMeta.new()
	metadata.peer_id = peer_id
	metadata.team_id = team_id
	metadata.groups = groups.duplicate()
	metadata.seats = seats.duplicate()
	metadata.custom = custom.duplicate(true)
	return metadata
