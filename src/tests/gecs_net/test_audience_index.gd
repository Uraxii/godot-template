extends GutTest

const AUDIENCE := GecsNetTypes.Audience


func test_group_buckets_follow_metadata_updates_and_peer_removal() -> void:
	var index := GecsNetAudienceIndex.new()
	var meta := GecsNetPeerMeta.new()
	meta.peer_id = 2
	assert_false(index.add_peer(2, meta))
	meta.seats = [0, 1]
	meta.groups = [&"group_a"]
	meta.team_id = 4
	assert_false(index.add_peer(3, meta))
	assert_true(index.add_peer(2, meta))
	assert_eq(index.resolve_candidates(1, AUDIENCE.TEAM, 4), [2])
	assert_eq(index.resolve_candidates(1, AUDIENCE.TEAM, -1, &"group_a"), [2])
	meta.groups = [&"group_b"]
	assert_eq(index.resolve_candidates(1, AUDIENCE.TEAM, -1, &"group_a"), [2])
	assert_true(index.update_peer_meta(2, meta))
	assert_true(index.resolve_candidates(1, AUDIENCE.TEAM, -1, &"group_a").is_empty())
	assert_eq(index.resolve_candidates(1, AUDIENCE.TEAM, -1, &"group_b"), [2])
	index.set_entity_owner(1, 2, 1)
	assert_eq(index.resolve_candidates(1, AUDIENCE.OWNER_ONLY), [2])
	meta.seats = [0]
	assert_true(index.update_peer_meta(2, meta))
	assert_true(index.resolve_candidates(1, AUDIENCE.OWNER_ONLY).is_empty())
	index.remove_peer(2)
	assert_true(index.resolve_candidates(1, AUDIENCE.ALL).is_empty())
	assert_true(index.team_buckets.is_empty())
	assert_true(index.group_buckets.is_empty())
	assert_true(index.entity_owners.is_empty())
