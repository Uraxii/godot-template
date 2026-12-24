class_name AbilitySettings
extends Resource

@export var tick_rate: int
@export var trigger_depth := 4
@export var children_per_event := 8
@export var children_per_root := 32
## Most nodes one spell graph can expand to. A shared node counts once for each use.
@export var max_graph_sites := 1024
@export var min_proxy_ticks: int
@export var optional_cue_slots := 32
@export var required_outcome_slots: int
@export var required_outcome_retention_ticks: int
@export var max_correction_bytes_per_tick: int
@export var catalogue_paths: PackedStringArray
@export var max_live_bullets: int
@export var max_births_per_tick: int
@export var max_queries_per_tick: int
@export var max_segments_per_tick: int


func is_valid() -> bool:
	return (
		tick_rate > 0
		and trigger_depth >= 0
		and children_per_event >= 0
		and children_per_root >= 0
		and max_graph_sites > 0
		and min_proxy_ticks >= 0
		and optional_cue_slots >= 0
		and required_outcome_slots >= 0
		and required_outcome_retention_ticks >= 0
		and max_correction_bytes_per_tick >= 0
		and (required_outcome_slots == 0) == (required_outcome_retention_ticks == 0)
		and work_limit().is_valid()
	)


func work_limit() -> SpellTypes.FlightWork:
	var limit := SpellTypes.FlightWork.new()
	limit.live = max_live_bullets
	limit.births = max_births_per_tick
	limit.queries = max_queries_per_tick
	limit.segments = max_segments_per_tick
	return limit


## Call in stable producer order. Reserve existing flights before considering births.
func can_admit(reserved: SpellTypes.FlightWork, added: SpellTypes.FlightWork) -> bool:
	return reserved != null and added != null and reserved.fits_with(added, work_limit())
