extends SceneTree
## Headless checks for adaptive difficulty: the performance estimate moves the right way for each
## signal, and every lever stays inside its bounds.
## Run: godot --headless --path . --script res://tests/difficulty_test.gd

var _failures := 0


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		_failures += 1


func _initialize() -> void:
	var tuning := DifficultyTuning.new()

	# --- Performance estimate ---
	var calm := PlayerPerformance.new(tuning)
	var start := calm.skill
	_check(is_equal_approx(calm.target_level(), 0.0), "a fresh estimate asks for the baseline level")
	for i in 600:
		calm.step(0.1, 1.0, tuning.full_progress_speed)
	_check(calm.skill > start, "full health, no damage and steady progress raise the estimate (%.2f -> %.2f)" % [start, calm.skill])
	_check(calm.target_level() > 0.0, "...and ask for a harder level")

	var hurt := PlayerPerformance.new(tuning)
	for i in 100:
		if i % 10 == 0:
			hurt.note_damage(20.0)
		hurt.step(0.1, maxf(0.2, 1.0 - i * 0.008), tuning.full_progress_speed)
	_check(hurt.skill < start, "taking damage steadily lowers the estimate (%.2f)" % hurt.skill)
	_check(hurt.target_level() < 0.0, "...and asks for an easier level")

	var slow := PlayerPerformance.new(tuning)
	for i in 600:
		slow.step(0.1, 1.0, -0.5)
	_check(slow.skill < start, "retreating or stalling lowers the estimate (%.2f)" % slow.skill)

	var downed := PlayerPerformance.new(tuning)
	downed.note_down()
	_check(is_equal_approx(downed.skill, start - tuning.down_penalty), "going down costs down_penalty at once")

	var dodger := PlayerPerformance.new(tuning)
	dodger.note_dodge()
	dodger.step(tuning.dodge_clean_window + 0.1, 1.0)
	_check(dodger.clean_dodges == 1 and dodger.skill > start - 0.001, "a dodge with no hit after it counts as clean")
	var punished := PlayerPerformance.new(tuning)
	punished.note_dodge()
	punished.step(0.1, 1.0)
	punished.note_damage(20.0)
	punished.step(tuning.dodge_clean_window, 1.0)
	_check(punished.punished_dodges == 1 and punished.clean_dodges == 0, "a dodge followed by a hit counts as punished")

	var extreme := PlayerPerformance.new(tuning)
	extreme.skill = 0.0
	_check(is_equal_approx(extreme.target_level(), tuning.min_level), "the lowest estimate asks for min_level, no lower")
	extreme.skill = 1.0
	_check(is_equal_approx(extreme.target_level(), tuning.max_level), "the highest estimate asks for max_level, no higher")

	# --- Lever curve ---
	_check(is_equal_approx(DifficultyTuning.scale_at(0.0, 2.0, 0.5), 1.0), "level 0 leaves every lever at x1")
	_check(is_equal_approx(DifficultyTuning.scale_at(-1.0, 2.0, 0.5), 2.0) and is_equal_approx(DifficultyTuning.scale_at(1.0, 2.0, 0.5), 0.5),
			"levels -1 and +1 give the easy and hard multipliers")
	_check(is_equal_approx(DifficultyTuning.scale_at(-5.0, 2.0, 0.5), 2.0) and is_equal_approx(DifficultyTuning.scale_at(5.0, 2.0, 0.5), 0.5),
			"levels outside -1..1 are clamped")
	_check(tuning.spawn_interval_easy > 1.0 and tuning.spawn_interval_hard < 1.0 and tuning.max_alive_easy < 1.0
			and tuning.max_alive_hard > 1.0 and tuning.enemy_damage_easy < 1.0 and tuning.enemy_damage_hard > 1.0
			and tuning.windup_easy > 1.0 and tuning.windup_hard < 1.0 and tuning.gate_size_easy < 1.0 and tuning.gate_size_hard > 1.0,
			"every easy multiplier eases and every hard one hardens")
	_check(tuning.max_level_fall_rate > tuning.max_level_rise_rate and tuning.max_level_rise_rate <= 0.05,
			"difficulty eases faster than it hardens, and hardens gradually")

	# --- Director levers ---
	var director := Director.new()
	root.add_child(director)
	await process_frame
	director.difficulty_level = -1.0
	var easy_alive := director.effective_max_alive()
	director.difficulty_level = 1.0
	var hard_alive := director.effective_max_alive()
	_check(easy_alive >= 1 and easy_alive < director.max_alive and hard_alive > director.max_alive,
			"max alive eases and hardens (%d / %d / %d)" % [easy_alive, director.max_alive, hard_alive])
	var enemy := (load("res://scenes/enemy.tscn") as PackedScene).instantiate() as Enemy
	var base_windup := enemy.windup_time
	director.difficulty_level = -1.0
	director.tune_enemy(enemy)
	_check(enemy.windup_time > base_windup, "an easier level gives new enemies a longer windup")
	enemy.free()
	director.adaptive = false
	_check(director.difficulty_level == 0.0 and director.effective_max_alive() == director.max_alive,
			"turning adaptation off returns to the baseline")
	director.queue_free()

	print("ALL CHECKS PASSED: 0 failure(s)" if _failures == 0 else "CHECKS FAILED: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
