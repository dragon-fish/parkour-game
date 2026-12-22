extends ParkourTest

# dfgk packages/parkour/test/level-rules.test.ts, the cases about the body's own
# rules: health, regeneration and what a landing costs. The zone, checkpoint and
# respawn cases belong to this project's Arena and volumes, which the df player
# meets through the shared contract (test_df_player covers that side).

var w: DfWorld

func before_each() -> void:
	w = null

func test_damage_and_regeneration_respect_elapsed_time() -> void:
	w = DfWorld.make(self)
	var rules := DfLevelRules.new(w.character)
	rules.damage(10)
	rules.damage(5)
	assert_eq(rules.hp, 85.0)
	rules.tick(4.9)
	assert_eq(rules.hp, 85.0)
	rules.tick(0.4)
	assert_almost_eq(rules.hp, 91.0, 1e-6)
	rules.tick(20)
	assert_eq(rules.hp, 100.0)

func test_noclip_takes_no_damage() -> void:
	w = DfWorld.make(self)
	var rules := DfLevelRules.new(w.character)
	w.character.toggle_noclip()
	rules.damage(50)
	assert_eq(rules.hp, 100.0)

func test_real_landings_charge_one_impact_and_rolls_protect_only_recoverable_falls() -> void:
	w = DfWorld.make(self)
	var c := w.character
	var rules := DfLevelRules.new(c)
	var fall := func(height: float, roll: bool) -> float:
		rules.reset()
		c.teleport(Vector3(0, height, 0), 0.0)
		w.input.release_crouch()
		var i := 0
		while i < 180 and not c.grounded:
			if roll and c.footing.y < 2:
				w.input.press_crouch()
			w.step(1)
			rules.tick(1.0 / 60.0)
			i += 1
		assert_true(c.grounded)
		return rules.hp
	assert_eq(fall.call(3.0, false), 100.0)
	assert_eq(fall.call(6.0, false), 85.0)
	assert_eq(fall.call(6.0, true), 100.0)
	assert_eq(fall.call(14.0, true), 0.0)
	assert_lt(c.impact_velocity.y, 0.0)
	assert_eq(c.velocity.y, 0.0)
