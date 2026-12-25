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
	var edge := DifficultyTuning.new()
	edge.neutral_skill = 1.0
	var at_one := PlayerPerformance.new(edge)
	at_one.skill = 1.0
	_check(not is_nan(at_one.target_level()), "neutral_skill 1.0 does not divide by zero at skill 1")
	# skill has no setter, so a direct assignment can sit below 0 and take the
	# lower branch (`skill < n`). With neutral_skill 0 that branch used to divide by n.
	edge.neutral_skill = 0.0
	var at_zero := PlayerPerformance.new(edge)
	at_zero.skill = -0.1
	_check(not is_nan(at_zero.target_level()),
			"neutral_skill 0.0 does not divide by zero on the lower branch (skill < 0)")

	# --- Lever curve ---
	_check(is_equal_approx(DifficultyTuning.scale_at(0.0, 2.0, 0.5), 1.0), "level 0 leaves every lever at x1")
	_check(is_equal_approx(DifficultyTuning.scale_at(-1.0, 2.0, 0.5), 2.0) and is_equal_approx(DifficultyTuning.scale_at(1.0, 2.0, 0.5), 0.5),
			"levels -1 and +1 give the easy and hard multipliers")
	_check(is_equal_approx(DifficultyTuning.scale_at(-5.0, 2.0, 0.5), 2.0) and is_equal_approx(DifficultyTuning.scale_at(5.0, 2.0, 0.5), 0.5),
			"levels outside -1..1 are clamped")
	_check(tuning.spawn_interval_easy > 1.0 and tuning.spawn_interval_hard < 1.0 and tuning.max_alive_easy < 1.0
			and tuning.max_alive_hard > 1.0 and tuning.gate_size_easy < 1.0 and tuning.gate_size_hard > 1.0
			and tuning.peak_duration_easy < 1.0 and tuning.peak_duration_hard > 1.0 and tuning.relax_duration_easy > 1.0
			and tuning.relax_duration_hard < 1.0 and tuning.breath_rate_easy > 1.0 and tuning.breath_rate_hard < 1.0
			and tuning.breath_cap_easy > 1.0 and tuning.breath_cap_hard < 1.0,
			"every easy multiplier eases and every hard one hardens (breathing included)")
	var mono := true
	var prev_rate := INF
	var prev_cap := INF
	var max_rate := 0.0
	var max_cap := 0.0
	for i in 21:
		var level := -1.0 + i * 0.1
		var r := 3.0 * DifficultyTuning.scale_at(level, tuning.breath_rate_easy, tuning.breath_rate_hard)
		var c := 0.7 * DifficultyTuning.scale_at(level, tuning.breath_cap_easy, tuning.breath_cap_hard)
		mono = mono and r <= prev_rate + 0.0001 and c <= prev_cap + 0.0001
		prev_rate = r
		prev_cap = c
		max_rate = maxf(max_rate, r)
		max_cap = maxf(max_cap, c)
	_check(mono, "the breathing rate and cap never rise as the level rises")
	_check(max_rate <= 4.001 and max_cap <= 0.8001, "breathing never exceeds 4 HP/s or 80%% (max %.2f HP/s, %.1f%%)" % [max_rate, max_cap * 100.0])
	# --- Time windows: struggling players get more time, cruising slightly less, baseline unchanged ---
	_check(tuning.relax_duration_easy > 1.0 and tuning.relax_duration_hard < 1.0 and tuning.relax_duration_hard >= 0.8
			and tuning.peak_duration_easy < 1.0 and tuning.crescendo_peak_easy < 1.0 and tuning.crescendo_peak_hard >= 1.0
			and tuning.crescendo_peak_hard <= 1.25 and tuning.bleed_out_easy > 1.0 and tuning.bleed_out_easy <= 1.5
			and tuning.bleed_out_hard < 1.0 and tuning.bleed_out_hard >= 0.8,
			"time levers: more relax and bleed-out time and shorter peaks when struggling, modestly less when cruising")
	var time_mono := true
	var prev_relax := INF
	var prev_bleed := INF
	var prev_cres := -INF
	for i in 21:
		var lv := -1.0 + i * 0.1
		var relax := DifficultyTuning.scale_at(lv, tuning.relax_duration_easy, tuning.relax_duration_hard)
		var bleed := DifficultyTuning.scale_at(lv, tuning.bleed_out_easy, tuning.bleed_out_hard)
		var cres := DifficultyTuning.scale_at(lv, tuning.crescendo_peak_easy, tuning.crescendo_peak_hard)
		time_mono = time_mono and relax <= prev_relax + 0.0001 and bleed <= prev_bleed + 0.0001 and cres >= prev_cres - 0.0001
		prev_relax = relax
		prev_bleed = bleed
		prev_cres = cres
	_check(time_mono, "relax and bleed-out time fall, and the crescendo peak grows, as the level rises")
	_check(is_equal_approx(DifficultyTuning.scale_at(0.0, tuning.bleed_out_easy, tuning.bleed_out_hard), 1.0)
			and is_equal_approx(DifficultyTuning.scale_at(0.0, tuning.relax_duration_easy, tuning.relax_duration_hard), 1.0)
			and is_equal_approx(DifficultyTuning.scale_at(0.0, tuning.crescendo_peak_easy, tuning.crescendo_peak_hard), 1.0),
			"at level 0 the time levers are x1 (baseline unchanged)")
	_check(not ("enemy_damage_easy" in tuning) and not ("windup_easy" in tuning), "enemy damage and windup are not difficulty levers")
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
	var survivor_node := Survivor.new()
	director.survivor = survivor_node
	director.adaptive = true
	director.difficulty_level = -1.0
	_check(is_equal_approx(director.relax_time_scale(), tuning.relax_duration_easy), "the director's relax time follows the level (x%.2f at -1)" % director.relax_time_scale())
	director.difficulty_level = 1.0
	_check(director.relax_time_scale() < 1.0, "...and is shorter when cruising")
	director.survivor = null
	survivor_node.free()
	director.adaptive = false
	_check(director.difficulty_level == 0.0 and director.effective_max_alive() == director.max_alive,
			"turning adaptation off returns to the baseline")
	director.queue_free()

	print("ALL CHECKS PASSED: 0 failure(s)" if _failures == 0 else "CHECKS FAILED: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
