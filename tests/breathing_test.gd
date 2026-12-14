extends SceneTree
## Headless checks for catching your breath: health comes back only while the breathe action is
## held (after the wind-in) and the survivor is unhurt, a hit interrupts it, the cap holds, and the
## director only scales the rate, within bounds, and never heals by itself.
## Run: godot --headless --path . --script res://tests/breathing_test.gd

var _failures := 0


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		_failures += 1


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _initialize() -> void:
	_run()


func _run() -> void:
	var field := (load("res://scenes/battlefield.tscn") as PackedScene).instantiate()
	root.add_child(field)
	await _frames(10)
	var survivor: Survivor = field.get_node("Survivor")
	var director: Director = field.get_node("Director")
	director.active = false
	for path: String in ["Enemies", "Allies", "Gates"]:
		field.get_node(path).process_mode = Node.PROCESS_MODE_DISABLED
	for e in get_nodes_in_group(Enemy.GROUP):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(5)
	var hp := survivor.health
	var step := 1.0 / Engine.physics_ticks_per_second

	# --- Wind-in, then regen while held ---
	hp.current = 50.0
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in * 0.6 / step))
	_check(survivor.is_breathing() and hp.current == 50.0, "no health comes back during the wind-in")
	await _frames(int(survivor.breath_wind_in * 0.4 / step) + 60)
	_check(hp.current > 50.0 and survivor.is_recovering_breath(), "holding breathe past the wind-in gives health back (%.1f)" % hp.current)
	_check(survivor.get_horizontal_speed() <= survivor.breath_move_speed + 0.05, "breathing slows the survivor to a near standstill")

	# --- Release stops it ---
	Input.action_release("breathe")
	await _frames(2)
	var after_release := hp.current
	await _frames(60)
	_check(not survivor.is_breathing() and hp.current == after_release, "releasing breathe stops the regen")

	# --- A hit interrupts it ---
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in / step) + 10)
	var hit := HitData.new()
	hit.damage = 5.0
	hit.direction = Vector3.FORWARD
	var applied := hp.apply_damage(5.0, hit)
	survivor.hurtbox.hit_received.emit(hit, applied)
	await _frames(1)
	_check(not survivor.is_breathing(), "taking a hit interrupts breathing")
	var after_hit := hp.current
	await _frames(int(survivor.hit_grace_duration * 0.8 / step))
	_check(hp.current == after_hit, "no regen while still reeling from the hit, even with breathe held")
	Input.action_release("breathe")
	await _frames(2)

	# --- Sprint blocks it ---
	Input.action_press("sprint")
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in / step) + 30)
	_check(not survivor.is_breathing(), "breathe does nothing while sprint is held")
	Input.action_release("sprint")
	Input.action_release("breathe")
	await _frames(2)

	# --- Cap ---
	var cap := survivor.breath_cap_hp()
	hp.current = cap - 1.0
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in / step) + 240)
	_check(absf(hp.current - cap) < 0.01, "breathing stops at the cap (%.2f of %.0f)" % [hp.current, cap])
	Input.action_release("breathe")
	await _frames(2)

	# --- Director scaling: rate and cap follow the difficulty level ---
	survivor.breath_rate_scale = 100.0
	survivor.breath_cap_scale = 100.0
	_check(survivor.breath_rate_scale == survivor.breath_scale_max and survivor.breath_cap_scale == survivor.breath_scale_max,
			"the breath rate and cap scales are clamped at their maximum")
	survivor.breath_rate_scale = 0.0
	survivor.breath_cap_scale = 0.0
	_check(survivor.breath_rate_scale == survivor.breath_scale_min and survivor.breath_cap_scale == survivor.breath_scale_min,
			"the breath rate and cap scales are clamped at their minimum")
	director.adaptive = true
	var rates: Array[float] = []
	var caps: Array[float] = []
	for level: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		director.difficulty_level = level
		director._update_difficulty(0.0)
		rates.append(survivor.breath_rate())
		caps.append(survivor.breath_cap_hp() / hp.max_health)
	print("      rate by level: ", rates, "  cap by level: ", caps)
	var mono := true
	for i in rates.size() - 1:
		mono = mono and rates[i] > rates[i + 1] and caps[i] > caps[i + 1]
	_check(mono, "breathing rate and cap fall as the difficulty level rises (worse play breathes better)")
	_check(absf(rates[0] - 4.0) < 0.01 and absf(caps[0] - 0.8) < 0.005, "struggling (level -1): 4 HP/s up to 80%%")
	_check(absf(rates[2] - 3.0) < 0.01 and absf(caps[2] - 0.7) < 0.005, "baseline (level 0): 3 HP/s up to 70%%")
	_check(rates[4] >= 2.0 and rates[4] <= 2.5 and caps[4] >= 0.55 and caps[4] <= 0.6, "cruising (level +1): 2-2.5 HP/s up to 55-60%%")
	var bounded := true
	for level: float in [-3.0, -1.0, 0.3, 1.0, 3.0]:
		director.difficulty_level = clampf(level, -1.0, 1.0)
		director._update_difficulty(0.0)
		bounded = bounded and survivor.breath_rate() <= 4.0 + 0.001 and survivor.breath_cap_hp() <= 0.8 * hp.max_health + 0.001
	survivor.breath_rate_scale = survivor.breath_scale_max
	survivor.breath_cap_scale = survivor.breath_scale_max
	bounded = bounded and survivor.breath_rate() <= 4.0 + 0.001 and survivor.breath_cap_hp() <= 0.8 * hp.max_health + 0.001
	_check(bounded, "breathing never goes above 4 HP/s or 80%% of max health")
	director.difficulty_level = -1.0
	director._update_difficulty(0.0)
	hp.current = 70.0
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in / step) + 300)
	_check(absf(hp.current - 0.8 * hp.max_health) < 0.05, "struggling players breathe up to 80%% (%.2f)" % hp.current)
	Input.action_release("breathe")
	await _frames(2)
	director.difficulty_level = 1.0
	director._update_difficulty(0.0)
	hp.current = 40.0
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in / step) + 900)
	_check(absf(hp.current - survivor.breath_cap_hp()) < 0.05 and hp.current < 0.61 * hp.max_health,
			"cruising players breathe only up to their lower cap (%.2f)" % hp.current)
	Input.action_release("breathe")
	await _frames(2)
	director.adaptive = false
	director._update_difficulty(0.0)
	_check(survivor.breath_rate_scale == 1.0 and survivor.breath_cap_scale == 1.0
			and absf(survivor.breath_rate() - 3.0) < 0.01 and absf(survivor.breath_cap_hp() - 0.7 * hp.max_health) < 0.01,
			"with adaptation off, breathing is the baseline 3 HP/s up to 70%%")

	# --- Bleed-out time follows the level ---
	director.adaptive = true
	director.difficulty_level = -1.0
	director._update_difficulty(0.0)
	_check(is_equal_approx(survivor.bleed_out_scale, 1.5), "struggling players get 1.5x bleed-out time")
	director.difficulty_level = 0.0
	director._update_difficulty(0.0)
	_check(is_equal_approx(survivor.bleed_out_scale, 1.0), "the baseline bleed-out time is unchanged")
	director.difficulty_level = 1.0
	director._update_difficulty(0.0)
	_check(survivor.bleed_out_scale < 1.0 and survivor.bleed_out_scale >= 0.8, "cruising players get modestly less")
	director.difficulty_level = -1.0
	director._update_difficulty(0.0)
	survivor.health.apply_damage(9999.0)
	await _frames(2)
	_check(survivor.is_downed() and absf(survivor.get_bleed_out_left() - survivor.bleed_out_time * 1.5) < 0.2,
			"going down at level -1 starts a 1.5x bleed-out timer (%.1f s)" % survivor.get_bleed_out_left())
	survivor.revive()
	await _frames(2)

	# --- The director never heals ---
	director.adaptive = true
	director.difficulty_level = -1.0
	director.active = true
	director._spawn_timer = 1.0e9
	hp.current = 40.0
	await _frames(180)
	_check(hp.current == 40.0, "the director never heals on its own, even at the easiest level")

	print("ALL CHECKS PASSED: 0 failure(s)" if _failures == 0 else "CHECKS FAILED: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
