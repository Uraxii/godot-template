class_name GecsNetTypes
extends RefCounted

enum Priority { REALTIME = 0, HIGH = 1, MEDIUM = 2, LOW = 3 }
enum Pipe { UNRELIABLE_ORDERED = 0, RELIABLE = 1 }
enum Audience { ALL = 0, OWNER_ONLY = 1, TEAM = 2, CUSTOM = 3 }
enum HiddenPolicy { DESPAWN_ON_HIDE = 0, KEEP_SHELL = 1 }
enum MsgType {
	SPAWN = 1,
	DESPAWN = 2,
	COMP_UPDATE = 3,
	SNAPSHOT = 4,
	RECONCILE = 5,
	CUE = 6,
	INTENT = 7,
	CHUNK = 8,
}


static func pipe_for_priority(priority: int) -> int:
	if priority == Priority.REALTIME or priority == Priority.HIGH:
		return Pipe.UNRELIABLE_ORDERED
	return Pipe.RELIABLE
