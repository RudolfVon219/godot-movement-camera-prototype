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
	var cap := hp.max_health * survivor.breath_health_cap
	hp.current = cap - 1.0
	Input.action_press("breathe")
	await _frames(int(survivor.breath_wind_in / step) + 240)
	_check(absf(hp.current - cap) < 0.01, "breathing stops at the cap (%.2f of %.0f)" % [hp.current, cap])
	Input.action_release("breathe")
	await _frames(2)

	# --- Director scaling ---
	survivor.breath_rate_scale = 100.0
	_check(survivor.breath_rate_scale == survivor.breath_rate_scale_max, "the breath rate scale is clamped at its maximum")
	survivor.breath_rate_scale = 0.0
	_check(survivor.breath_rate_scale == survivor.breath_rate_scale_min, "the breath rate scale is clamped at its minimum")
	director.adaptive = true
	director.difficulty_level = -1.0
	director._update_difficulty(0.0)
	var easy := survivor.breath_rate_scale
	director.difficulty_level = 1.0
	director._update_difficulty(0.0)
	var hard := survivor.breath_rate_scale
	_check(easy > 1.0 and hard < 1.0 and easy <= survivor.breath_rate_scale_max and hard >= survivor.breath_rate_scale_min,
			"the director breathes faster when easing and slower when hardening, within bounds (%.2f / %.2f)" % [easy, hard])
	director.adaptive = false
	director._update_difficulty(0.0)
	_check(survivor.breath_rate_scale == 1.0, "with adaptation off the breath rate is the baseline")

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
