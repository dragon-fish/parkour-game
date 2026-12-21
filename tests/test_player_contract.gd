extends ParkourTest

# Both players answer every member scripts/player_shared/player_contract.gd
# lists, and the names and causes both report mean the same thing. A caller
# outside the players is written once against the contract; a member missing
# on one player is a crash that only that player's runs ever hit.

const PLAYERS := ["res://scenes/player/player.tscn", "res://scenes/player_df/player_df.tscn"]

func test_both_players_answer_the_whole_contract() -> void:
	for path in PLAYERS:
		var player: Node = (load(path) as PackedScene).instantiate()
		assert_true(PlayerContract.is_player(player), "%s does not pass the player test" % path)
		for method in PlayerContract.METHODS:
			assert_true(player.has_method(method), "%s lacks %s()" % [path, method])
		for sig in PlayerContract.SIGNALS:
			assert_true(player.has_signal(sig), "%s lacks signal %s" % [path, sig])
		for property in PlayerContract.PROPERTIES:
			assert_true(property in player, "%s lacks %s" % [path, property])
		player.free()

func test_the_contract_causes_are_the_me_players_causes() -> void:
	assert_eq(PlayerContract.CAUSE_FALL, Health.Cause.FALL)
	assert_eq(PlayerContract.CAUSE_HARD_LANDING, Health.Cause.HARD_LANDING)
	assert_eq(PlayerContract.CAUSE_HAZARD, Health.Cause.HAZARD)
	assert_eq(PlayerContract.CAUSE_VOLUME, Health.Cause.VOLUME)

## A shared name whose ME constant says something else makes every external
## comparison false for the ME player.
func test_the_shared_move_names_are_the_me_players_names() -> void:
	var shared: Dictionary = (MoveNames as GDScript).get_script_constant_map()
	var me: Dictionary = (Move as GDScript).get_script_constant_map()
	for key in shared:
		if not (shared[key] is StringName) or not MoveNames.SHARED_WITH_ME.has(shared[key]):
			continue
		assert_true(me.has(key), "Move has no %s" % key)
		assert_eq(me.get(key), shared[key], "MoveNames.%s differs from Move.%s" % [key, key])
