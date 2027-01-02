extends SceneTree
## Milestone B checks for respawn, revive and gamepad input (B6 harness).
## B-T1: bleed-out reset -> _check_bleed_out(); also the related reset cases _check_manual(),
##       _check_removed_enemies(), _check_corpses(), _check_fall() and _check_scene_order().
##       All six verify the reset state via _check_reset helper.
##       Additional B-T1 checks: _check_safe_room(), _check_pre_reset_kills(), _check_recreation_data(), _check_revive()
## B-T2: difficulty kept -> _check_bleed_out(), _check_manual()
## B-T3: reset twice -> _check_idempotence(), _check_reentrancy() (re-entrant state via _check_reset helper)
## B-T4: seeded RNG -> tests/seeded_rng_test.gd, _check_rng_unchanged() (reset preserves the director RNG),
##       _check_idempotence() (same seed repeats spawns and gate plans across respawns)
## B-T5: no global RNG -> tests/seeded_rng_test.gd, .github/workflows/smoke-test.yml, .cursor/skills/verify-godot-prototype/verify.sh
## B-T6: goal distance after leaving a safe room -> _check_safe_goal_distance()
## B-T7: ally revive -> _check_ally_revive() (including _check_ally_revive_interrupts()), _check_ally_revive_gaps(), _check_gamepad_revive()
## B-T8: gamepad map and right-stick camera -> _check_gamepad_map(), _check_gamepad_play(), _check_gamepad_revive()
## B-T9: existing suites -> .github/workflows/smoke-test.yml, .cursor/skills/verify-godot-prototype/verify.sh
## B-T10: design guards -> _check_design_guards(), _check_gamepad_map() (no adaptive toggle)
## Run: godot --headless --path . --script res://tests/respawn_revive_input_test.gd

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")
const SEED := 7
const SHORT_BLEED := 0.1
const SHORT_CORPSE := 0.15
const WAIT_CORPSE := 0.4
const DELAY := 6.0
const STEP := 1.0 / 60.0
const KILL_DAMAGE := 99999.0

var _failures := 0

class Field:
	var node: Node3D
	var director: Director
	var survivor: Survivor
	var initial := {}
	var counts := {"respawned": 0, "run_reset": 0, "bled_out": 0}
	var difficulty_at_bleed := {}
	var plan: Array = []


func _initialize() -> void:
	_run()


func _check(condition: Variant, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _run() -> void:
	await process_frame
	await _check_bleed_out()
	await _check_manual()
	await _check_removed_enemies()
	await _check_corpses()
	await _check_idempotence()
	await _check_revive()
	await _check_safe_room()
	await _check_fall()
	await _check_scene_order()
	await _check_reentrancy()
	await _check_pre_reset_kills()
	await _check_recreation_data()
	await _check_rng_unchanged()
	await _check_safe_goal_distance()
	await _check_ally_revive()
	await _check_ally_revive_gaps()
	await _check_gamepad_map()
	await _check_gamepad_play()
	await _check_gamepad_revive()
	await _check_design_guards()
	if _failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("CHECKS FAILED: %d" % _failures)
	quit(0 if _failures == 0 else 1)


## director_before names the sibling the Director is moved in front of before the scene enters the
## tree, to check that the reset does not depend on the saved scene order.
func _load(gate_seed: int = 0, director_before: String = "", before_enter: Callable = Callable()) -> Field:
	var f := Field.new()
	f.node = BATTLEFIELD.instantiate()
	f.director = f.node.get_node("Director") as Director
	if director_before != "":
		# Moving a node in an instantiated scene keeps its ready order, so save and reload the
		# reordered scene, as the editor would after dragging the Director in the scene dock.
		f.node.move_child(f.director, f.node.get_node(director_before).get_index())
		var packed := PackedScene.new()
		var pack_error := packed.pack(f.node)
		assert(pack_error == OK)
		f.node.free()
		f.node = packed.instantiate()
		f.director = f.node.get_node("Director") as Director
	f.director.spawn_seed = SEED
	f.director.gate_seed = gate_seed
	f.director.adaptive = true
	if before_enter.is_valid():
		before_enter.call(f.node)
	root.add_child(f.node)
	f.survivor = f.node.get_node("Survivor") as Survivor
	f.survivor.set_physics_process(false)
	f.director.set_physics_process(false)
	f.director.hide_spawns_from_camera = false
	for n in f.node.get_node("Enemies").get_children():
		var e := n as Enemy
		e.set_physics_process(false)
		f.initial[String(e.name)] = {
			"transform": e.global_transform,
			"state": e.state,
			"health": e.health.max_health,
			"layer": e.collision_layer,
			"mask": e.collision_mask,
			"monitorable": e.hurtbox.monitorable,
			"visual_rotation": (e.get_node("Visual") as Node3D).rotation,
			"visual_scale": (e.get_node("Visual") as Node3D).scale,
		}
	for a in f.node.get_node("Allies").get_children():
		(a as Node).set_physics_process(false)
	for n in f.node.get_node("Gates").get_children():
		var g := n as Gate
		g.set_physics_process(false)
		g.hide_from_camera = false
		g.min_load_distance = 0.0
	f.plan = _plan(f)
	var counts := f.counts
	if f.survivor.has_signal("respawned"):
		f.survivor.connect("respawned", func() -> void: counts["respawned"] += 1)
	if f.director.has_signal("run_reset"):
		f.director.connect("run_reset", func() -> void: counts["run_reset"] += 1)
	f.survivor.bled_out.connect(func() -> void:
		counts["bled_out"] += 1
		f.difficulty_at_bleed = _difficulty(f.director))
	return f


func _drop(f: Field) -> void:
	f.node.queue_free()
	await process_frame
	await process_frame


func _plan(f: Field) -> Array:
	var result: Array = []
	for n in f.node.get_node("Gates").get_children():
		result.append([(n as Gate).armed, (n as Gate).planned_count])
	return result


func _difficulty(d: Director) -> Dictionary:
	return {
		"level": d.difficulty_level,
		"min": d.difficulty_min,
		"max": d.difficulty_max,
		"adaptive": d.adaptive,
		"skill": d.performance.skill,
		"downs": d.performance.downs,
		"damage_rate": d.performance.damage_rate,
	}


func _alive(e: Variant) -> bool:
	if e == null or not is_instance_valid(e):
		return false
	var n: Node = e
	return not n.is_queued_for_deletion()


func _placed(f: Field, enemy_name: String) -> Enemy:
	var e := f.node.get_node_or_null("Enemies/" + enemy_name) as Enemy
	if _alive(e):
		return e
	return null


func _gates(f: Field) -> Array[Gate]:
	var result: Array[Gate] = []
	for n in f.node.get_node("Gates").get_children():
		result.append(n as Gate)
	return result


## Leaves the encounter in a state that differs from the start in every reset field.
func _disturb(f: Field) -> Array[int]:
	var d := f.director
	d.max_alive = 50
	var previous: Array[int] = []
	var gs := _gates(f)
	for g in gs:
		g.armed = true
	var fired := gs[0]
	_check(fired.load_enemies(), "setup: Gate1 loads")
	for e in fired.enemies:
		previous.append(e.get_instance_id())
	fired.strike()
	var loaded := gs[1]
	_check(loaded.load_enemies(), "setup: Gate2 loads")
	for e in loaded.enemies:
		previous.append(e.get_instance_id())
	gs[2].stand_down()
	gs[2]._retry_left = 0.2

	var spawned := d.spawn_enemy()
	_check(spawned != null, "setup: director spawns an enemy")
	if spawned != null:
		previous.append(spawned.get_instance_id())
	d.trigger_crescendo(f.survivor.global_position)
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		e.set_physics_process(false)
		if not previous.has(e.get_instance_id()) and not f.initial.has(String(e.name)):
			previous.append(e.get_instance_id())

	var enemy := _placed(f, "Enemy1")
	if enemy != null:
		enemy.global_position += Vector3(3.0, 0.0, 2.0)
		enemy.rotation.y += 0.7
		enemy.velocity = Vector3(1.0, 2.0, 3.0)
		enemy.health.apply_damage(10.0)
		enemy.target = f.survivor
		enemy._patrol_index = 1
		enemy._poise_damage = 12.0
		enemy._poise_timer = 1.0
		enemy._safe_room_lock_left = 0.5
		enemy._enter(Enemy.State.STRIKE)
		enemy._crowd.submit(Vector3(2.0, 0.0, 0.0))
	var brute := _placed(f, "Brute1")
	if brute != null:
		brute.global_position += Vector3(-2.0, 0.0, 3.0)
		brute.health.apply_damage(20.0)
		brute._enter(Enemy.State.WINDUP)
	d._phase_time = 3.0
	d._spawn_timer = 0.25
	d._last_goal_distance = 42.0
	d.difficulty_level = -0.4
	d.difficulty_min = -0.6
	d.difficulty_max = 0.3
	return previous


func _check_reset(f: Field, label: String, previous: Array[int]) -> void:
	var d := f.director
	_check(d.stress == 0.0 and d.phase == Director.Phase.BUILD_UP and d.get_phase_time() == 0.0,
		label + ": stress is zero and the phase is a fresh BUILD_UP")
	_check(is_equal_approx(d._spawn_timer, d.initial_delay) and is_equal_approx(d._current_peak_duration, d.peak_duration),
		label + ": spawn delay and peak duration are back to their starting values")
	_check(is_nan(d._last_goal_distance) and d._safe_room_count == 0,
		label + ": goal-distance sample and safe-room count are cleared")
	var remaining := 0
	for id in previous:
		var e: Variant = instance_from_id(id)
		if _alive(e):
			var enemy: Enemy = e
			if not enemy.is_dead():
				remaining += 1
	_check(remaining == 0 and d.alive_enemy_count() == f.initial.size(),
		label + ": spawned and gate enemies are gone and only level-placed enemies live (%d alive)" % d.alive_enemy_count())
	for enemy_name: String in f.initial:
		var e := _placed(f, enemy_name)
		var start: Dictionary = f.initial[enemy_name]
		if e == null:
			_check(false, label + ": " + enemy_name + " is restored")
			continue
		var visual := e.get_node("Visual") as Node3D
		var start_transform: Transform3D = start["transform"]
		var start_health: float = start["health"]
		var start_rotation: Vector3 = start["visual_rotation"]
		var start_scale: Vector3 = start["visual_scale"]
		_check(e.global_transform.is_equal_approx(start_transform) and e.velocity == Vector3.ZERO,
			label + ": " + enemy_name + " returns to its starting transform at rest")
		_check(e.state == start["state"] and e.target == null and is_equal_approx(e.health.current, start_health)
			and e.collision_layer == start["layer"] and e.collision_mask == start["mask"],
			label + ": " + enemy_name + " regains its starting state, health and collision (%s)" % e.get_state_name())
		_check(not e.hitbox.active and not (e.get_node("Visual/Tell") as Node3D).visible
			and not (e.get_node("Visual/StrikeZone") as Node3D).visible
			and visual.rotation.is_equal_approx(start_rotation)
			and visual.scale.is_equal_approx(start_scale),
			label + ": " + enemy_name + " has no leftover attack or death pose")
		_check(e._patrol_index == 0 and e._poise_damage == 0.0 and e._safe_room_lock_left == 0.0 and not e._crowd.is_pending(),
			label + ": " + enemy_name + " clears patrol, poise, safe-room lock and pending movement")
	var gates_ok := true
	for g in _gates(f):
		if g.state != Gate.State.IDLE or not g.enemies.is_empty() or g._retry_left != 0.0:
			gates_ok = false
	_check(gates_ok, label + ": every gate is IDLE with no enemies and no retry wait")


func _kill_survivor(f: Field) -> void:
	f.survivor.health.invulnerable = false
	f.survivor.health.apply_damage(KILL_DAMAGE)


func _press_r(f: Field, send: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_R
	event.keycode = KEY_R
	event.pressed = true
	if send:
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	else:
		f.survivor._unhandled_input(event)


func _check_bleed_out() -> void:
	var f := _load()
	var previous := _disturb(f)
	var perf := f.director.performance
	f.survivor.bleed_out_time = SHORT_BLEED
	_kill_survivor(f)
	_check(f.survivor.is_downed() and f.counts["run_reset"] == 0 and f.director.phase == Director.Phase.PEAK,
		"B-T1: going down does not reset the encounter before bleed-out")
	f.survivor.set_physics_process(true)
	var waited := 0
	while f.counts["bled_out"] == 0 and waited < 120:
		await physics_frame
		waited += 1
	f.survivor.set_physics_process(false)
	_check(f.counts["bled_out"] == 1 and not f.survivor.is_downed(), "B-T1: the survivor bleeds out and respawns")
	_check(f.counts["respawned"] == 1 and f.counts["run_reset"] == 1,
		"B-T1: one bleed-out emits Survivor.respawned and Director.run_reset exactly once")
	_check_reset(f, "B-T1 bleed-out", previous)
	_check(not f.difficulty_at_bleed.is_empty() and _difficulty(f.director) == f.difficulty_at_bleed
		and f.director.performance == perf and perf.downs == 1,
		"B-T2: bleed-out keeps difficulty, its bounds and the recorded down")
	await physics_frame
	await physics_frame
	var freed := true
	for id in previous:
		if is_instance_id_valid(id):
			freed = false
	_check(freed, "B-T1: removed enemies are freed on the next frames")

	# Gates can fire again and the first director spawn waits for the initial delay.
	var g := _gates(f)[0]
	g.armed = true
	var reloaded := g.load_enemies()
	var sprung := g.strike() if reloaded else 0
	_check(reloaded and sprung > 0, "B-T1: a gate that had fired can load and strike again after respawn")
	for e in get_nodes_in_group(Enemy.GROUP):
		(e as Enemy).set_physics_process(false)

	var d := f.director
	d.stress = 0.0
	var spawns := [0]
	d.enemy_spawned.connect(func(_e: Enemy) -> void: spawns[0] += 1)
	for i in roundi((DELAY - 0.1) / STEP):
		d._update_spawning(STEP)
	_check(spawns[0] == 0, "B-T1: no director spawn occurs before the initial delay after respawn")
	for i in roundi(0.2 / STEP):
		d._update_spawning(STEP)
	_check(spawns[0] == 1, "B-T1: the director spawns again once the initial delay has passed")
	await _drop(f)


func _check_manual() -> void:
	var f := _load()
	var previous := _disturb(f)
	var before := _difficulty(f.director)
	_press_r(f, true)
	await process_frame
	var release := InputEventKey.new()
	release.physical_keycode = KEY_R
	release.keycode = KEY_R
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	_check(f.counts["respawned"] == 1 and f.counts["run_reset"] == 1 and f.counts["bled_out"] == 0,
		"manual R resets the director once without emitting bled_out")
	_check_reset(f, "manual R", previous)
	_check(_difficulty(f.director) == before, "B-T2: manual R keeps difficulty and performance")
	await _drop(f)

	# R while downed also resets once, and the later bleed-out timer does not reset again.
	f = _load()
	previous = _disturb(f)
	f.survivor.bleed_out_time = SHORT_BLEED
	_kill_survivor(f)
	before = _difficulty(f.director)
	_press_r(f)
	_check(f.counts["run_reset"] == 1 and f.counts["bled_out"] == 0 and not f.survivor.is_downed(),
		"manual R while downed resets the encounter once")
	_check(_difficulty(f.director) == before, "B-T2: manual R while downed keeps difficulty")
	f.survivor._tick_timers(1.0)
	_check(f.counts["run_reset"] == 1 and f.counts["bled_out"] == 0,
		"the cancelled bleed-out does not cause a second reset")
	_check_reset(f, "manual R while downed", previous)
	await _drop(f)


func _check_removed_enemies() -> void:
	var f := _load(12345)
	var d := f.director
	var enemy := _placed(f, "Enemy1")
	var brute := _placed(f, "Brute1")
	var route := enemy.patrol_route
	enemy.corpse_time = SHORT_CORPSE
	enemy.health.apply_damage(KILL_DAMAGE)
	brute.global_position.y = brute.kill_height - 1.0
	brute._move_and_slide()
	var ids: Array[int] = [enemy.get_instance_id(), brute.get_instance_id()]
	await create_timer(WAIT_CORPSE).timeout
	await physics_frame
	_check(not is_instance_id_valid(ids[0]) and not is_instance_id_valid(ids[1]),
		"setup: dead and fallen level-placed enemies were removed")
	d.spawn_enemy()
	f.survivor.bleed_out_time = SHORT_BLEED
	_kill_survivor(f)
	f.survivor._tick_timers(1.0)
	_check_reset(f, "removed level enemies", [] as Array[int])
	enemy = _placed(f, "Enemy1")
	brute = _placed(f, "Brute1")
	_check(enemy != null and enemy.patrol_route == route and route != null,
		"a recreated Enemy1 keeps its patrol route")
	_check(brute != null and brute.scene_file_path == "res://scenes/brute.tscn",
		"a recreated Brute1 is still a brute")
	_check(d.last_gate_seed == 12345 and _plan(f) == f.plan,
		"an explicit gate_seed keeps its gate plan across respawn")
	await _drop(f)


func _check_corpses() -> void:
	var f := _load()
	var enemy := _placed(f, "Enemy1")
	var brute := _placed(f, "Brute1")
	enemy.corpse_time = SHORT_CORPSE
	enemy.health.apply_damage(KILL_DAMAGE)
	brute.global_position.y = brute.kill_height - 1.0
	brute._move_and_slide()
	# Reset in the same frame as death, before deferred collision changes and deletion.
	f.survivor.respawn()
	_check_reset(f, "same-frame corpse reset", [] as Array[int])
	await process_frame
	await create_timer(WAIT_CORPSE).timeout
	await physics_frame
	enemy = _placed(f, "Enemy1")
	brute = _placed(f, "Brute1")
	_check(enemy != null and not enemy.is_dead() and enemy.hurtbox.monitorable,
		"a restored corpse survives its old removal timer and can be hit again")
	_check(brute != null and not brute.is_dead() and brute.hurtbox.monitorable,
		"a level enemy whose fall queued its removal is restored")

	# Die, restore, die again: the first life's timer must not remove the second corpse early.
	if enemy != null:
		enemy.corpse_time = SHORT_CORPSE
		enemy.health.apply_damage(KILL_DAMAGE)
		f.survivor.respawn()
		enemy = _placed(f, "Enemy1")
		enemy.corpse_time = 2.0
		enemy.health.apply_damage(KILL_DAMAGE)
		await create_timer(WAIT_CORPSE).timeout
		await physics_frame
		_check(_alive(enemy) and enemy.is_dead(), "an earlier death's timer does not remove a later corpse")

	# A normal death after restoration still removes the corpse.
	if _alive(enemy):
		f.survivor.respawn()
		enemy = _placed(f, "Enemy1")
		enemy.corpse_time = SHORT_CORPSE
		enemy.health.apply_damage(KILL_DAMAGE)
		var id := enemy.get_instance_id()
		await create_timer(WAIT_CORPSE).timeout
		await physics_frame
		_check(not is_instance_id_valid(id), "a restored enemy that dies again is removed by its own corpse timer")
	await _drop(f)


func _snapshot(f: Field) -> Array:
	var d := f.director
	var enemies: Array = []
	var nodes := get_nodes_in_group(Enemy.GROUP)
	for n in nodes:
		var e := n as Enemy
		if _alive(e):
			enemies.append([String(e.name), e.global_transform, e.state, e.health.current, e.velocity,
				e.collision_layer, e.collision_mask])
	enemies.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]) < str(b[0]))
	var gates: Array = []
	for g in _gates(f):
		gates.append([g.state, g.armed, g.planned_count, g.enemies.size(), g._retry_left])
	return [d.stress, d.phase, d.get_phase_time(), d._spawn_timer, d._current_peak_duration,
		is_nan(d._last_goal_distance), d._safe_room_count, enemies, gates, _difficulty(d)]


func _check_idempotence() -> void:
	var f := _load()
	_disturb(f)
	if not f.director.has_method("reset_after_bleed_out"):
		_check(false, "B-T3: Director.reset_after_bleed_out exists")
		_check(false, "B-T3: calling the reset twice gives the same state")
		await _drop(f)
		return
	f.director.call("reset_after_bleed_out")
	var first := _snapshot(f)
	f.director.call("reset_after_bleed_out")
	var second := _snapshot(f)
	await physics_frame
	await physics_frame
	_check(first == second and second == _snapshot(f), "B-T3: calling the reset twice gives the same state")
	_check(_plan(f) == f.plan, "B-T3: replanning on reset keeps this run's gate plan")
	await _drop(f)

	# Two runs with the same seed respond to the same respawns in the same way.
	var runs: Array = []
	for i in 2:
		var run := _load()
		run.director.max_alive = 50
		var sequence: Array = []
		for life in 2:
			for j in 3:
				var e := run.director.spawn_enemy()
				if e != null:
					sequence.append([e.global_position, e.scene_file_path])
			run.survivor.respawn()
			sequence.append(_plan(run))
			await physics_frame
		runs.append(sequence)
		await _drop(run)
	_check(runs[0] == runs[1], "the same seed gives the same spawns and gate plans across respawns")


func _check_revive() -> void:
	var f := _load()
	_disturb(f)
	_kill_survivor(f)
	var stress := f.director.stress
	var alive := f.director.alive_enemy_count()
	f.survivor.revive()
	_check(not f.survivor.is_downed() and f.counts["respawned"] == 0 and f.counts["run_reset"] == 0,
		"reviving a downed survivor does not reset the encounter")
	_check(f.director.phase == Director.Phase.PEAK and f.director.stress == stress
		and f.director.alive_enemy_count() == alive and _gates(f)[0].state == Gate.State.FIRED,
		"revival keeps the current phase, stress, enemies and gates")
	await _drop(f)


func _check_safe_room() -> void:
	var f := _load()
	var room := f.node.get_node("SafeRoom") as SafeRoom
	f.survivor.global_position = room.global_position
	f.survivor.set_physics_process(false)
	# The physics area needs the body to move through a physics step to register overlap.
	for i in 5:
		await physics_frame
	_check(room.contains(f.survivor) and f.director.phase == Director.Phase.SAFE,
		"setup: the survivor is inside the safe room")
	_press_r(f)
	_check(f.director.phase == Director.Phase.BUILD_UP and f.director._safe_room_count == 0,
		"respawning out of the safe room returns to BUILD_UP")
	for i in 5:
		await physics_frame
	_check(not room.contains(f.survivor) and f.director.phase == Director.Phase.BUILD_UP
		and f.director._safe_room_count == 0,
		"the delayed safe-room exit does not turn the fresh run into RELAX")
	f.survivor.global_position = room.global_position
	for i in 5:
		await physics_frame
	_check(f.director.phase == Director.Phase.SAFE and f.director._safe_room_count == 1,
		"entering the safe room again after respawn still enters SAFE")

	# A respawn point inside a safe room keeps that room's count.
	room.global_position = f.survivor._spawn_transform.origin
	_press_r(f)
	_check(f.director._safe_room_count == 1 and f.director.phase == Director.Phase.SAFE,
		"a respawn point inside a safe room keeps the safe room")
	await _drop(f)


func _check_fall() -> void:
	var f := _load()
	var previous := _disturb(f)
	f.survivor.global_position.y = f.survivor.kill_height - 1.0
	f.survivor._physics_process(STEP)
	_check(f.counts["run_reset"] == 1 and not f.survivor.is_downed(),
		"respawning after falling out of the world also resets the encounter once")
	_check_reset(f, "survivor fall", previous)
	await _drop(f)


func _level_names(f: Field) -> Array[String]:
	var names: Array[String] = []
	for n in f.node.get_node("Enemies").get_children():
		if _alive(n):
			names.append(String(n.name))
	names.sort()
	return names


func _check_scene_order() -> void:
	for before: String in ["Enemies", "Survivor", "NavigationRegion3D"]:
		var f := _load(0, before)
		await process_frame
		var recorded: int = f.director._level_enemies.size()
		_check(f.node.get_node("Director").get_index() < f.node.get_node(before).get_index(),
			"setup: the Director is saved before %s" % before)
		_check(recorded == f.initial.size(),
			"Director before %s: the level-enemy snapshot records both level enemies (%d)" % [before, recorded])
		var enemy := _placed(f, "Enemy1")
		var brute := _placed(f, "Brute1")
		enemy.corpse_time = SHORT_CORPSE
		enemy.health.apply_damage(KILL_DAMAGE)
		brute.global_position.y = brute.kill_height - 1.0
		brute._move_and_slide()
		await create_timer(WAIT_CORPSE).timeout
		await physics_frame
		_press_r(f)
		# Check at once: recreated enemies run their own physics and would walk off their spawn.
		_check_reset(f, "Director before " + before, [] as Array[int])
		await process_frame
		await process_frame
		_check(_level_names(f) == ["Brute1", "Enemy1"],
			"Director before %s: a reset restores removed level enemies (%s)" % [before, _level_names(f)])
		await _drop(f)


func _check_reentrancy() -> void:
	var f := _load()
	var previous := _disturb(f)
	var d := f.director
	var nested := [0]
	var again := func(_a: Variant = null, _b: Variant = null) -> void:
		if nested[0] == 0:
			nested[0] = 1
			d.reset_after_bleed_out()
	d.phase_changed.connect(again)
	for g in _gates(f):
		if g.has_signal("state_changed"):
			g.state_changed.connect(again)
	_press_r(f)
	_check(nested[0] == 1, "setup: a listener ran during the reset and asked for another reset")
	_check(f.counts["run_reset"] == 1,
		"a reset requested from inside a reset is ignored (%d run_reset)" % f.counts["run_reset"])
	_check_reset(f, "re-entrant reset", previous)
	_press_r(f)
	_check(f.counts["run_reset"] == 2, "a later respawn still resets the encounter")
	await _drop(f)


func _check_pre_reset_kills() -> void:
	var src := FileAccess.get_file_as_string("res://tests/playthrough.gd")
	_check(src.contains("respawn_starting"), "the playthrough counts kills from the pre-reset signal")
	for how: String in ["manual R", "fall"]:
		var f := _load()
		var enemy := _placed(f, "Enemy1")
		var seen := {"dead_in_group": false, "calls": 0}
		if f.survivor.has_signal("respawn_starting"):
			f.survivor.connect("respawn_starting", func() -> void:
				seen["calls"] += 1
				seen["dead_in_group"] = enemy.is_dead() and enemy.is_in_group(Enemy.GROUP))
		enemy.health.apply_damage(KILL_DAMAGE)
		if how == "manual R":
			_press_r(f)
		else:
			f.survivor.global_position.y = f.survivor.kill_height - 1.0
			f.survivor._physics_process(STEP)
		_check(seen["calls"] == 1 and seen["dead_in_group"],
			"%s: a pre-reset signal fires once, while an enemy killed just before is still dead and in the enemy group" % how)
		await _drop(f)
	# Bleed-out respawns too, and bled_out comes before the respawn.
	var f := _load()
	var calls := [0]
	if f.survivor.has_signal("respawn_starting"):
		f.survivor.connect("respawn_starting", func() -> void: calls[0] += 1)
	f.survivor.bleed_out_time = SHORT_BLEED
	_kill_survivor(f)
	f.survivor._tick_timers(1.0)
	_check(calls[0] == 1 and f.counts["bled_out"] == 1, "bleed-out: the pre-reset signal fires once")
	await _drop(f)


func _check_recreation_data() -> void:
	# Scene groups and metadata are on the enemy when the scene starts, as a saved scene has them.
	var f := _load(0, "", func(node: Node) -> void:
		var placed := node.get_node("Enemies/Enemy1")
		placed.add_to_group("level_extra", true)
		placed.set_meta("note", "kept"))
	var enemy := _placed(f, "Enemy1")
	var brute := _placed(f, "Brute1")
	_check(enemy.is_in_group("level_extra") and enemy.get_meta("note", "") == "kept",
		"setup: Enemy1 starts with an extra group and metadata")
	var owner_before := enemy.owner
	_check(owner_before == f.node, "setup: a level enemy is owned by the battlefield root")
	enemy.corpse_time = SHORT_CORPSE
	enemy.health.apply_damage(KILL_DAMAGE)
	brute.global_position.y = brute.kill_height - 1.0
	brute._move_and_slide()
	await create_timer(WAIT_CORPSE).timeout
	await physics_frame
	_press_r(f)
	await process_frame
	await process_frame
	enemy = _placed(f, "Enemy1")
	_check(enemy != null and enemy.is_in_group("level_extra"), "a recreated level enemy keeps its scene groups")
	_check(enemy != null and enemy.has_meta("note") and enemy.get_meta("note") == "kept",
		"a recreated level enemy keeps its metadata")
	_check(enemy != null and enemy.owner == owner_before, "a recreated level enemy keeps its owner")
	_check(enemy != null and enemy.is_in_group(Enemy.GROUP), "a recreated level enemy is in the enemy group")
	await _drop(f)

	# A record whose parent is gone cannot be rebuilt; the reset must survive it.
	f = _load()
	enemy = _placed(f, "Enemy1")
	enemy.corpse_time = SHORT_CORPSE
	enemy.health.apply_damage(KILL_DAMAGE)
	await create_timer(WAIT_CORPSE).timeout
	await physics_frame
	var container := f.node.get_node("Enemies")
	container.get_parent().remove_child(container)
	container.free()
	f.director.reset_after_bleed_out()
	_check(true, "a reset with a missing level-enemy parent does not crash")
	f.node.queue_free()
	await process_frame
	await process_frame


func _check_rng_unchanged() -> void:
	var f := _load()
	var d := f.director
	_disturb(f)
	var state := d.rng.state
	var seed_before := d.rng.seed
	_press_r(f)
	_check(d.rng.state == state and d.rng.seed == seed_before, "a reset does not advance or reseed the director rng")
	d.plan_gates(0, true)
	var plan := _plan(f)
	_press_r(f)
	_check(d.last_gate_seed == 0 and _plan(f) == plan, "a gate plan whose seed is 0 is kept across a reset")
	await _drop(f)

## B3: the goal distance kept going stale while the survivor was in the safe room, because
## _update_difficulty returned early in SAFE before sampling it.
func _goal_distance(f: Field) -> float:
	var to_goal := f.director.goal.global_position - f.survivor.global_position
	return Vector2(to_goal.x, to_goal.z).length()


func _tick(f: Field, frames: int = 1) -> void:
	for i in frames:
		f.director._physics_process(STEP)


func _place(f: Field, x: float, z: float) -> void:
	f.survivor.global_position = Vector3(x, 0.1, z)


## Walks the survivor in a straight line, ticking the director every frame like play does.
func _walk(f: Field, from: Vector3, to: Vector3, frames: int) -> void:
	for i in frames:
		f.survivor.global_position = from.lerp(to, float(i + 1) / float(frames))
		f.director._physics_process(STEP)


func _settle(frames: int = 5) -> void:
	for i in frames:
		await physics_frame



## Outside a safe room, one small step toward the goal shows whether the previous distance
## sample was current. A dropped sample leaves progress_speed at zero.
func _check_small_progress(f: Field, message: String) -> void:
	var d := f.director
	var away := f.survivor.global_position - d.goal.global_position
	away.y = 0.0
	f.survivor.global_position -= away.normalized() * 0.05
	d.performance.progress_speed = 0.0
	_tick(f)
	var expected := (0.05 / STEP) * minf(1.0, STEP / d.performance.tuning.progress_window)
	_check(absf(d.performance.progress_speed - expected) < 0.00001,
		"%s (%.6f, expected %.6f)" % [message, d.performance.progress_speed, expected])


func _check_safe_goal_distance() -> void:
	# Case 1: walk in through the entrance, cross the room (more than 5 m), leave by the entrance.
	var f := _load()
	var room := f.node.get_node("SafeRoom") as SafeRoom
	var d := f.director
	_place(f, 0.0, -112.0)
	await _settle()
	_walk(f, Vector3(0.0, 0.1, -112.0), Vector3(0.0, 0.1, -117.5), 60)
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE,
		"setup: the survivor walked up to the safe room")
	var progress_before := d.performance.progress_speed
	_check_small_progress(f, "setup: walking up to the safe room keeps the goal distance current")
	d.performance.progress_speed = progress_before
	_walk(f, f.survivor.global_position, Vector3(0.0, 0.1, -119.5), 20)
	await _settle()
	_check(room.contains(f.survivor) and d.phase == Director.Phase.SAFE, "setup: the survivor walked into the safe room")
	var skill_safe := d.performance.skill
	var progress_safe := d.performance.progress_speed
	var level_safe := d.difficulty_level
	# Cross to the back corner and back to the entrance side, over 5 m of movement.
	_walk(f, Vector3(0.0, 0.1, -119.5), Vector3(7.0, 0.1, -132.0), 120)
	_walk(f, Vector3(7.0, 0.1, -132.0), Vector3(7.0, 0.1, -119.5), 120)
	_check(d.phase == Director.Phase.SAFE and d.performance.skill == skill_safe
		and d.performance.progress_speed == progress_safe and d.difficulty_level == level_safe,
		"B-T6: moving inside the safe room does not change the performance estimate or difficulty")
	# Leave through the entrance, 1 m outside, beside where the survivor came in.
	_walk(f, Vector3(7.0, 0.1, -119.5), Vector3(7.0, 0.1, -117.5), 20)
	await _settle()
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE, "setup: the survivor left the safe room")
	progress_before = d.performance.progress_speed
	# First director tick after leaving, standing still.
	_tick(f)
	_check(absf(d.performance.progress_speed - progress_before) < 0.01,
		"B-T6: standing still after leaving is not read as a progress spike (%.4f -> %.4f)"
		% [progress_before, d.performance.progress_speed])
	_check_small_progress(f, "B-T6: a small step after the first sample outside is measured from the current distance")
	# Walking on toward the goal afterwards is measured normally.
	progress_before = d.performance.progress_speed
	var start := f.survivor.global_position
	_walk(f, start, start + Vector3(0.0, 0.0, -3.0), 60)
	_check(d.performance.progress_speed > progress_before,
		"walking toward the goal after leaving still builds progress (%.4f -> %.4f)"
		% [progress_before, d.performance.progress_speed])
	await _drop(f)

	# Case 2: leave from the back corner, the exit farthest (in goal distance) from where the
	# survivor came in.
	f = _load()
	room = f.node.get_node("SafeRoom") as SafeRoom
	d = f.director
	_place(f, 0.0, -112.0)
	await _settle()
	_walk(f, Vector3(0.0, 0.1, -112.0), Vector3(0.0, 0.1, -117.5), 60)
	_walk(f, Vector3(0.0, 0.1, -117.5), Vector3(0.0, 0.1, -119.5), 20)
	await _settle()
	_check(room.contains(f.survivor) and d.phase == Director.Phase.SAFE, "setup: the survivor walked into the safe room again")
	_walk(f, Vector3(0.0, 0.1, -119.5), Vector3(7.5, 0.1, -132.5), 150)
	_walk(f, Vector3(7.5, 0.1, -132.5), Vector3(7.5, 0.1, -134.0), 20)
	await _settle()
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE,
		"setup: the survivor left through the back of the safe room")
	progress_before = d.performance.progress_speed
	_tick(f)
	_check(absf(d.performance.progress_speed - progress_before) < 0.01,
		"B-T6: leaving by the far side and standing still is not a progress spike (%.4f -> %.4f)"
		% [progress_before, d.performance.progress_speed])
	await _drop(f)

	# Case 3: B1's reset clears the stored distance to NAN. Respawning inside a safe room must keep
	# that cleared value at the reset, and the SAFE refresh then records the current distance.
	f = _load()
	room = f.node.get_node("SafeRoom") as SafeRoom
	d = f.director
	room.global_position = Vector3(f.survivor._spawn_transform.origin.x, 1.5, f.survivor._spawn_transform.origin.z)
	_place(f, f.survivor._spawn_transform.origin.x, f.survivor._spawn_transform.origin.z)
	await _settle()
	_tick(f, 3)
	_press_r(f)
	_check(d.phase == Director.Phase.SAFE and is_nan(d._last_goal_distance),
		"a respawn inside a safe room keeps SAFE and the reset's cleared goal distance")
	_tick(f, 3)
	start = f.survivor.global_position
	_walk(f, start, start + Vector3(0.0, 0.0, 8.75), 100)
	await _settle()
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE,
		"setup: the survivor left the safe room after respawning inside it")
	_check_small_progress(f, "after respawning inside the safe room, leaving measures progress from the refreshed distance")
	await _drop(f)

	# Case 4: the stored distance is from far away (the survivor was moved into the safe room in one
	# step, e.g. a teleport), so a stale value differs from the exit by more than the teleport guard.
	f = _load()
	room = f.node.get_node("SafeRoom") as SafeRoom
	d = f.director
	_place(f, 0.0, -100.0)
	await _settle()
	_tick(f, 3)
	_check(d.phase != Director.Phase.SAFE,
		"setup: the survivor is outside, far from the safe room")
	progress_before = d.performance.progress_speed
	_check_small_progress(f, "setup: goal distance sampled outside, far from the safe room")
	d.performance.progress_speed = progress_before
	var far_distance := _goal_distance(f)
	_place(f, 0.0, -126.0)
	await _settle()
	_check(room.contains(f.survivor) and d.phase == Director.Phase.SAFE, "setup: the survivor was moved into the safe room")
	_tick(f, 30)
	_walk(f, Vector3(0.0, 0.1, -126.0), Vector3(0.0, 0.1, -117.0), 60)
	await _settle()
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE, "setup: the survivor left the safe room")
	var exit_distance := _goal_distance(f)
	_check(absf(far_distance - exit_distance) > Director.GOAL_TELEPORT_DISTANCE,
		"setup: the distance before moving into the safe room differs from the exit by more than the teleport guard (%.2f vs %.2f)"
		% [far_distance, exit_distance])
	# Move on the first director tick outside: a preceding tick would replace even a stale baseline.
	_check_small_progress(f, "B-T6: after a move into the safe room, the first sample outside is not dropped as a teleport")
	await _drop(f)

# --- B4: the survivor revives a downed ally ---------------------------------------------------

const REVIVE_RADIUS := 1.8
const REVIVE_HOLD := 3.0
## Frames in one full hold at 60 physics ticks per second.
const HOLD_FRAMES := 180


func _revive_node(f: Field) -> Node:
	return f.node.get_node_or_null("AllyRevive")


func _allies(f: Field) -> Array[AllyFighter]:
	var out: Array[AllyFighter] = []
	for a in f.node.get_node("Allies").get_children():
		out.append(a as AllyFighter)
	return out


func _down_ally(ally: AllyFighter) -> void:
	ally.health.invulnerable = false
	ally.health.apply_damage(KILL_DAMAGE)


## Runs physics frames with the revive component ticking by hand, as it does in play.
func _revive_frames(f: Field, frames: int) -> void:
	var r := _revive_node(f)
	for i in frames:
		await physics_frame
		if r != null:
			r._physics_process(STEP)


func _revive_state(f: Field) -> String:
	var r := _revive_node(f)
	if r == null:
		return "missing"
	var st: int = r.get("state")
	return ["IDLE", "REVIVING"][st]


func _revive_progress(f: Field) -> float:
	var r := _revive_node(f)
	if r == null:
		return -1.0
	var p: float = r.call("get_progress")
	return p


func _hud_text(f: Field) -> String:
	var hud := f.node.get_node_or_null("CombatHud") as CombatHud
	return "" if hud == null else hud.build_status_text()


func _flat(text: String) -> String:
	return text.replace("\n", " | ")


func _hold(on: bool) -> void:
	if not InputMap.has_action("interact"):
		return
	if on:
		Input.action_press("interact")
	else:
		Input.action_release("interact")


## Puts ally 1 down 1 m from the survivor, with interact released.
func _revive_setup() -> Field:
	var f := _load()
	_hold(false)
	var allies := _allies(f)
	allies[0].global_position = f.survivor.global_position + Vector3(1.0, 0.0, 0.0)
	allies[1].global_position = f.survivor.global_position + Vector3(12.0, 0.0, 0.0)
	_down_ally(allies[0])
	var r := _revive_node(f)
	if r != null:
		r.set_physics_process(false)
	await _revive_frames(f, 1)
	# Let the survivor settle on the floor, so dodge and breathing are allowed as in play.
	f.survivor.set_physics_process(true)
	await _settle(30)
	f.survivor.set_physics_process(false)
	return f


func _check_ally_revive() -> void:
	var bound := false
	if InputMap.has_action("interact"):
		for event in InputMap.action_get_events("interact"):
			var key := event as InputEventKey
			if key != null and key.physical_keycode == KEY_E:
				bound = true
	_check(bound, "B4: the interact action is bound to E")

	# Hold in range for the full hold time.
	var f := await _revive_setup()
	var ally := _allies(f)[0]
	var r := _revive_node(f)
	_check(r != null, "B4: the battlefield has an AllyRevive component")
	_check(ally.state == AllyFighter.State.DOWNED, "setup: ally 1 is downed")
	_check(_hud_text(f).to_lower().contains("revive"), "B4: the HUD prompts when a downed ally is in range (%s)" % _flat(_hud_text(f)))
	var events := {"started": 0, "cancelled": 0, "completed": 0, "by_survivor": 0}
	var progress_log: Array[float] = []
	if r != null:
		r.connect("revive_started", func(_a: AllyFighter) -> void: events["started"] += 1)
		r.connect("revive_cancelled", func(_a: AllyFighter) -> void: events["cancelled"] += 1)
		r.connect("revive_completed", func(_a: AllyFighter) -> void: events["completed"] += 1)
	if ally.has_signal("revived_by_survivor"):
		ally.connect("revived_by_survivor", func() -> void: events["by_survivor"] += 1)
	if ally.has_signal("revive_progress_changed"):
		ally.connect("revive_progress_changed", func(p: float) -> void: progress_log.append(p))
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES / 2)
	_check(_revive_state(f) == "REVIVING" and absf(_revive_progress(f) - 0.5) < 0.02,
		"B-T7: holding interact in range for half the hold time gives about 50%% progress (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	_check(_hud_text(f).contains("Reviving ally: 50%"), "B4: the HUD shows the revive progress (%s)" % _flat(_hud_text(f)))
	_check(ally.state == AllyFighter.State.DOWNED, "B4: the ally stays downed before the hold completes")
	await _revive_frames(f, HOLD_FRAMES / 2 - 2)
	_check(ally.state == AllyFighter.State.DOWNED, "B4: the revive does not complete before the full hold time")
	await _revive_frames(f, 3)
	_check(ally.state == AllyFighter.State.FOLLOW, "B-T7: holding interact in range for the hold time revives the ally (state %s)" % ally.get_state_name())
	_check(is_equal_approx(ally.health.current, ally.health.max_health * ally.recover_health_fraction),
		"B4: the revived ally has recover_health_fraction of its health (%.1f)" % ally.health.current)
	_check(is_zero_approx((ally.get_node("Visual") as Node3D).rotation.x), "B4: the revived ally stands upright again")
	_check(events["started"] == 1 and events["completed"] == 1 and events["cancelled"] == 0 and events["by_survivor"] == 1,
		"B4: started, completed and revived_by_survivor fire once each (started %d, completed %d, cancelled %d, by_survivor %d)"
		% [events["started"], events["completed"], events["cancelled"], events["by_survivor"]])
	var progress: Array[float] = progress_log
	_check(not progress.is_empty() and is_equal_approx(progress[progress.size() - 1], 1.0),
		"B4: revive_progress_changed reports progress up to 1")
	_check(_revive_state(f) == "IDLE" and not _hud_text(f).contains("Reviving ally"), "B4: the revive ends and the HUD line goes away")
	_hold(false)
	await _drop(f)

	# Release halfway.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES / 2)
	_hold(false)
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)) and ally.state == AllyFighter.State.DOWNED,
		"B-T7: releasing interact halfway resets progress and the ally stays downed (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES / 2 + 2)
	_check(ally.state == AllyFighter.State.DOWNED, "B4: after a release, the hold starts again from zero")
	_hold(false)
	await _drop(f)

	# Walk out of range.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES / 2)
	f.survivor.global_position = ally.global_position + Vector3(REVIVE_RADIUS + 0.3, 0.0, 0.0)
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)) and ally.state == AllyFighter.State.DOWNED,
		"B-T7: walking out of range cancels the revive (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	await _revive_frames(f, HOLD_FRAMES)
	_check(ally.state == AllyFighter.State.DOWNED, "B4: holding interact out of range never revives the ally")
	_hold(false)
	await _drop(f)

	# Out of range at the start: nothing starts. Just inside the radius: starts.
	f = await _revive_setup()
	ally = _allies(f)[0]
	f.survivor.global_position = ally.global_position + Vector3(0.0, 0.0, REVIVE_RADIUS + 0.05)
	_hold(true)
	await _revive_frames(f, 5)
	_check(_revive_state(f) == "IDLE", "B4: interact out of range does not start a revive (%s)" % _revive_state(f))
	_check(not _hud_text(f).to_lower().contains("revive"), "B4: no HUD prompt when the downed ally is out of range")
	f.survivor.global_position = ally.global_position + Vector3(0.0, 0.0, REVIVE_RADIUS - 0.05)
	await _revive_frames(f, 2)
	_check(_revive_state(f) == "IDLE", "B4: walking into range while interact is already held does not start a revive (%s)" % _revive_state(f))
	_hold(false)
	await _revive_frames(f, 1)
	_hold(true)
	await _revive_frames(f, 2)
	_check(_revive_state(f) == "REVIVING", "B4: a fresh press of interact just inside the radius starts a revive (%s)" % _revive_state(f))
	_hold(false)
	await _drop(f)

	# Not holding: no progress.
	f = await _revive_setup()
	ally = _allies(f)[0]
	await _revive_frames(f, HOLD_FRAMES + 5)
	_check(_revive_state(f) == "IDLE" and ally.state == AllyFighter.State.DOWNED, "B4: standing near a downed ally without interact does not revive it")
	await _drop(f)

	await _check_ally_revive_interrupts()


## Interrupts, resets, and the other survivor states.
func _check_ally_revive_interrupts() -> void:
	# Dodge.
	var f := await _revive_setup()
	var ally := _allies(f)[0]
	_hold(true)
	await _revive_frames(f, 30)
	_check(f.survivor.dodge(Vector3.RIGHT), "setup: the survivor dodges")
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)),
		"B4: dodging cancels the revive (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	await _revive_frames(f, HOLD_FRAMES / 2 + 10)
	_check(ally.state == AllyFighter.State.DOWNED, "B4: after a dodge, the revive needs a fresh full hold")
	_hold(false)
	await _drop(f)

	# Hit.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, 30)
	f.survivor.health.invulnerable = false
	var landed := f.survivor.hurtbox.take_hit(HitData.create(5.0, ally))
	_check(landed, "setup: the survivor is hit")
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)),
		"B4: being hit cancels the revive (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	await _revive_frames(f, 60)
	_check(_revive_state(f) == "IDLE", "B4: no revive starts while the survivor is staggered (%s)" % f.survivor.get_state_name())
	_hold(false)
	await _drop(f)

	# Survivor downed.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, 30)
	_kill_survivor(f)
	await _revive_frames(f, 1)
	_check(f.survivor.is_downed() and _revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)),
		"B4: the survivor going down cancels the revive (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	await _revive_frames(f, HOLD_FRAMES)
	_check(ally.state == AllyFighter.State.DOWNED, "B4: a downed survivor cannot revive an ally")
	_hold(false)
	await _drop(f)

	# Ally recovers on its own.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, 30)
	ally._physics_process(ally.recover_time + 0.1)
	_check(ally.state == AllyFighter.State.FOLLOW, "setup: the ally gets up on its own")
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)),
		"B4: the ally recovering on its own cancels the revive (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	_hold(false)
	await _drop(f)

	# Respawn (R) while reviving: the revive is cancelled, the ally stays downed where it is.
	f = await _revive_setup()
	ally = _allies(f)[0]
	var spot := ally.global_position
	_hold(true)
	await _revive_frames(f, 30)
	_press_r(f)
	await _revive_frames(f, 1)
	_check(f.counts["run_reset"] == 1, "setup: manual R resets the encounter")
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)),
		"B4: a respawn cancels a revive in progress (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	_check(ally.state == AllyFighter.State.DOWNED and ally.global_position.is_equal_approx(spot),
		"B4: after a respawn the ally is still downed where it was")
	# Keep holding interact past the cancelling tick, with the ally back in range of the survivor.
	ally.global_position = f.survivor.global_position + Vector3(1.0, 0.0, 0.0)
	await _revive_frames(f, HOLD_FRAMES + 5)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)) and ally.state == AllyFighter.State.DOWNED,
		"B4: after a respawn, interact still held does not restart the revive (%s, %.3f, ally %s)"
		% [_revive_state(f), _revive_progress(f), ally.get_state_name()])
	_hold(false)
	await _revive_frames(f, 1)
	_hold(true)
	await _revive_frames(f, 2)
	_check(_revive_state(f) == "REVIVING", "B4: after a respawn, a fresh press of interact starts a new revive (%s)" % _revive_state(f))
	_hold(false)
	await _drop(f)

	# Bleed-out while downed, with interact held: respawn cancels, and the held key does not
	# instantly restart unless the ally is in range of the start.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, 30)
	f.survivor.bleed_out_time = SHORT_BLEED
	_kill_survivor(f)
	f.survivor.set_physics_process(true)
	await _revive_frames(f, 20)
	f.survivor.set_physics_process(false)
	_check(f.counts["bled_out"] == 1 and f.counts["run_reset"] == 1, "setup: the survivor bled out and respawned")
	_check(ally.state == AllyFighter.State.DOWNED, "B4: bleed-out leaves the downed ally downed")
	# Put the downed ally in range of the respawn point while interact stays held.
	ally.global_position = f.survivor.global_position + Vector3(1.0, 0.0, 0.0)
	await _revive_frames(f, HOLD_FRAMES + 5)
	var in_range := Vector2(ally.global_position.x - f.survivor.global_position.x, ally.global_position.z - f.survivor.global_position.z).length() <= REVIVE_RADIUS
	_check(in_range and Input.is_action_pressed("interact"), "setup: the downed ally is in range and interact is held")
	_check(not f.survivor.is_downed() and _revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f))
		and ally.state == AllyFighter.State.DOWNED,
		"B4: after bleed-out, interact still held does not revive an ally in range of the respawn point (%s, %.3f)"
		% [_revive_state(f), _revive_progress(f)])
	_hold(false)
	await _drop(f)

	# Breathing continues while reviving.
	f = await _revive_setup()
	ally = _allies(f)[0]
	f.survivor.health.apply_damage(30.0)
	Input.action_press("breathe")
	f.survivor._physics_process(STEP)
	_check(f.survivor.is_breathing(), "setup: the survivor is breathing")
	_hold(true)
	for i in 30:
		await physics_frame
		f.survivor._physics_process(STEP)
		var rn := _revive_node(f)
		if rn != null:
			rn._physics_process(STEP)
	_check(f.survivor.is_breathing() and _revive_state(f) == "REVIVING",
		"B4: holding interact does not stop breathing, and breathing does not stop the revive (%s, %s)" % [f.survivor.is_breathing(), _revive_state(f)])
	Input.action_release("breathe")
	_hold(false)
	await _drop(f)

	# Closest downed ally is picked.
	f = await _revive_setup()
	var allies := _allies(f)
	ally = allies[0]
	var other := allies[1]
	ally.global_position = f.survivor.global_position + Vector3(1.5, 0.0, 0.0)
	other.global_position = f.survivor.global_position + Vector3(-0.8, 0.0, 0.0)
	_down_ally(other)
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES + 2)
	_check(other.state == AllyFighter.State.FOLLOW and ally.state == AllyFighter.State.DOWNED,
		"B4: the closest downed ally is revived (ally1 %s, ally2 %s)" % [ally.get_state_name(), other.get_state_name()])
	_hold(false)
	await _drop(f)

	# Self-recovery still works when nobody revives.
	f = await _revive_setup()
	ally = _allies(f)[0]
	ally._physics_process(ally.recover_time + 0.1)
	_check(ally.state == AllyFighter.State.FOLLOW, "B4: a downed ally still gets up on its own after recover_time")
	await _drop(f)


func _flat_to(f: Field, ally: AllyFighter) -> float:
	return Vector2(ally.global_position.x - f.survivor.global_position.x, ally.global_position.z - f.survivor.global_position.z).length()


## Fresh-press rule, immediate cancels, freed allies, target lock, safe rooms and pausing.
func _check_ally_revive_gaps() -> void:
	# Walking into range while interact is held from earlier.
	var f := _load()
	_hold(false)
	var allies := _allies(f)
	var ally := allies[0]
	var other := allies[1]
	ally.global_position = f.survivor.global_position + Vector3(6.0, 0.0, 0.0)
	other.global_position = f.survivor.global_position + Vector3(12.0, 0.0, 0.0)
	_down_ally(ally)
	var r := _revive_node(f)
	if r != null:
		r.set_physics_process(false)
	await _revive_frames(f, 1)
	_hold(true)
	await _revive_frames(f, 3)
	ally.global_position = f.survivor.global_position + Vector3(1.0, 0.0, 0.0)
	await _revive_frames(f, 10)
	_check(_revive_state(f) == "IDLE", "B4: walking up to a downed ally while interact is held does not start a revive (%s)" % _revive_state(f))
	_hold(false)
	await _revive_frames(f, 1)
	_hold(true)
	await _revive_frames(f, 2)
	_check(_revive_state(f) == "REVIVING", "B4: a fresh press in range starts the revive (%s)" % _revive_state(f))
	_hold(false)
	await _drop(f)

	# A completed revive with interact still held does not carry over to a second ally.
	f = await _revive_setup()
	ally = _allies(f)[0]
	other = _allies(f)[1]
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES + 2)
	_check(ally.state == AllyFighter.State.FOLLOW, "setup: the first ally was revived")
	other.global_position = f.survivor.global_position + Vector3(-1.0, 0.0, 0.0)
	_down_ally(other)
	await _revive_frames(f, HOLD_FRAMES + 5)
	_check(_revive_state(f) == "IDLE" and other.state == AllyFighter.State.DOWNED,
		"B4: after a completed revive, interact still held does not start reviving a second ally (%s, ally2 %s)"
		% [_revive_state(f), other.get_state_name()])
	_hold(false)
	await _revive_frames(f, 1)
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES + 2)
	_check(other.state == AllyFighter.State.FOLLOW, "B4: a fresh press revives the second ally (ally2 %s)" % other.get_state_name())
	_hold(false)
	await _drop(f)

	# A cancelled revive with interact still held does not restart.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_hold(true)
	await _revive_frames(f, 30)
	f.survivor.global_position += Vector3(0.0, 0.0, REVIVE_RADIUS + 1.0)
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE", "setup: leaving range cancelled the revive")
	f.survivor.global_position = ally.global_position + Vector3(1.0, 0.0, 0.0)
	await _revive_frames(f, 10)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)),
		"B4: after a cancelled revive, coming back while interact is held does not restart it (%s)" % _revive_state(f))
	_hold(false)
	await _drop(f)

	# Cancels clear progress and fire revive_cancelled at once, before the next tick.
	for kind: String in ["dodge", "hit", "respawn"]:
		f = await _revive_setup()
		ally = _allies(f)[0]
		r = _revive_node(f)
		var seen := {"n": 0}
		if r != null:
			r.connect("revive_cancelled", func(_a: AllyFighter) -> void: seen["n"] += 1)
		_hold(true)
		await _revive_frames(f, 30)
		_check(_revive_state(f) == "REVIVING" and _hud_text(f).contains("Reviving ally"), "setup: reviving before the %s" % kind)
		match kind:
			"dodge":
				f.survivor.dodge(Vector3.RIGHT)
			"hit":
				f.survivor.health.invulnerable = false
				f.survivor.hurtbox.take_hit(HitData.create(5.0, ally))
			"respawn":
				_press_r(f)
		_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)) and seen["n"] == 1
				and not _hud_text(f).contains("Reviving ally"),
			"B4: a %s cancels the revive immediately, before the next tick (%s, %.3f, cancelled %d, HUD %s)"
			% [kind, _revive_state(f), _revive_progress(f), seen["n"], _flat(_hud_text(f))])
		_hold(false)
		await _drop(f)

	# The target is freed mid-revive.
	f = await _revive_setup()
	ally = _allies(f)[0]
	r = _revive_node(f)
	var cancelled := {"n": 0}
	if r != null:
		r.connect("revive_cancelled", func(_a: AllyFighter) -> void: cancelled["n"] += 1)
	_hold(true)
	await _revive_frames(f, 30)
	ally.free()
	await _revive_frames(f, 1)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)) and cancelled["n"] == 1,
		"B4: freeing the ally mid-revive cancels it and emits revive_cancelled (%s, cancelled %d)" % [_revive_state(f), cancelled["n"]])
	_hold(false)
	await _drop(f)

	# The target is queued for deletion mid-revive.
	f = await _revive_setup()
	ally = _allies(f)[0]
	r = _revive_node(f)
	cancelled = {"n": 0}
	if r != null:
		r.connect("revive_cancelled", func(_a: AllyFighter) -> void: cancelled["n"] += 1)
	_hold(true)
	await _revive_frames(f, 30)
	ally.queue_free()
	await _revive_frames(f, 2)
	_check(_revive_state(f) == "IDLE" and is_zero_approx(_revive_progress(f)) and cancelled["n"] == 1,
		"B4: queue-freeing the ally mid-revive cancels it and emits revive_cancelled (%s, cancelled %d)" % [_revive_state(f), cancelled["n"]])
	_hold(false)
	await _drop(f)

	# A closer second ally does not steal the revive: the target locks at the start.
	f = await _revive_setup()
	ally = _allies(f)[0]
	other = _allies(f)[1]
	r = _revive_node(f)
	ally.global_position = f.survivor.global_position + Vector3(1.2, 0.0, 0.0)
	_hold(true)
	await _revive_frames(f, 30)
	other.global_position = f.survivor.global_position + Vector3(-0.4, 0.0, 0.0)
	_down_ally(other)
	var locked: Variant = r.get("target") if r != null else null
	_check(locked == ally, "B4: the revive target is the ally picked at the start")
	await _revive_frames(f, HOLD_FRAMES)
	_check(ally.state == AllyFighter.State.FOLLOW and other.state == AllyFighter.State.DOWNED,
		"B4: a closer ally that goes down mid-revive does not take over (ally1 %s, ally2 %s)"
		% [ally.get_state_name(), other.get_state_name()])
	_hold(false)
	await _drop(f)

	# Safe room: the revive does not check safe rooms, so it works inside one.
	f = await _revive_setup()
	ally = _allies(f)[0]
	var room := f.node.get_node("SafeRoom") as SafeRoom
	f.survivor.global_position = Vector3(0.0, 0.1, -125.75)
	ally.global_position = f.survivor.global_position + Vector3(1.0, 0.0, 0.0)
	await _settle(10)
	_check(room.contains_point(f.survivor.global_position) and room.contains_point(ally.global_position),
		"setup: the survivor and the downed ally are inside the safe room")
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES + 2)
	_check(ally.state == AllyFighter.State.FOLLOW, "B4: a downed ally inside the safe room can be revived (ally %s)" % ally.get_state_name())
	_hold(false)
	await _drop(f)

	# Pausing freezes progress; the component runs on its own here, as in play.
	f = await _revive_setup()
	ally = _allies(f)[0]
	r = _revive_node(f)
	_hold(true)
	await _revive_frames(f, 30)
	if r != null:
		r.set_physics_process(true)
	var before := _revive_progress(f)
	paused = true
	for i in 30:
		await physics_frame
	var during := _revive_progress(f)
	paused = false
	_check(before > 0.0 and is_equal_approx(during, before) and _revive_state(f) == "REVIVING",
		"B4: pausing freezes revive progress (%.3f -> %.3f)" % [before, during])
	for i in 5:
		await physics_frame
	_check(_revive_progress(f) > during, "B4: revive progress continues after unpausing (%.3f -> %.3f)" % [during, _revive_progress(f)])
	if r != null:
		r.set_physics_process(false)
	_hold(false)
	await _drop(f)

	# A downed survivor cannot start a revive, even with a fresh press and the ally in range.
	f = await _revive_setup()
	ally = _allies(f)[0]
	_kill_survivor(f)
	await _revive_frames(f, 1)
	_hold(true)
	await _revive_frames(f, HOLD_FRAMES + 5)
	_check(f.survivor.is_downed() and _flat_to(f, ally) <= REVIVE_RADIUS and _revive_state(f) == "IDLE"
		and ally.state == AllyFighter.State.DOWNED,
		"B4: a downed survivor holding interact in range makes no revive progress (%s, %s)" % [_revive_state(f), ally.get_state_name()])
	_hold(false)
	await _drop(f)

## B5 / B-T8: gamepad input map. Every gameplay action has a gamepad binding as in the Milestone B
## spec, keyboard and mouse bindings are kept, no gamepad input drives two gameplay actions, the
## sticks move the player and turn the camera, and the X button revives with the fresh-press rule.

## action -> [kind, index, sign] gamepad bindings required by the spec. "button" is a joypad button,
## "axis" a stick axis with the given sign. Zoom uses the D-pad by name: Godot 4 numbers D-pad up 11
## and D-pad down 12 (the spec's 12 / 13 are the Godot 3 numbers).
const PAD_BINDINGS := {
	"move_left": [["axis", JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [["axis", JOY_AXIS_LEFT_X, 1.0]],
	"move_forward": [["axis", JOY_AXIS_LEFT_Y, -1.0]],
	"move_back": [["axis", JOY_AXIS_LEFT_Y, 1.0]],
	"jump": [["button", JOY_BUTTON_A, 0.0]],
	"dodge": [["button", JOY_BUTTON_B, 0.0]],
	"interact": [["button", JOY_BUTTON_X, 0.0]],
	"breathe": [["button", JOY_BUTTON_Y, 0.0]],
	"sprint": [["button", JOY_BUTTON_LEFT_SHOULDER, 0.0]],
	"zoom_in": [["button", JOY_BUTTON_DPAD_UP, 0.0]],
	"zoom_out": [["button", JOY_BUTTON_DPAD_DOWN, 0.0]],
	"toggle_profile": [["button", JOY_BUTTON_BACK, 0.0]],
	"respawn": [["button", JOY_BUTTON_START, 0.0]],
	"camera_left": [["axis", JOY_AXIS_RIGHT_X, -1.0]],
	"camera_right": [["axis", JOY_AXIS_RIGHT_X, 1.0]],
	"camera_up": [["axis", JOY_AXIS_RIGHT_Y, -1.0]],
	"camera_down": [["axis", JOY_AXIS_RIGHT_Y, 1.0]],
}
## Keyboard and mouse bindings on main before B5, which B5 must keep.
const KEPT_BINDINGS := {
	"move_forward": ["key:87", "key:4194320"],
	"move_back": ["key:83", "key:4194322"],
	"move_left": ["key:65", "key:4194319"],
	"move_right": ["key:68", "key:4194321"],
	"jump": ["key:32"],
	"sprint": ["key:4194325"],
	"toggle_profile": ["key:4194306"],
	"respawn": ["key:82"],
	"zoom_in": ["mouse:4"],
	"zoom_out": ["mouse:5"],
	"dodge": ["key:67", "mouse:2"],
	"breathe": ["key:66"],
	"interact": ["key:69"],
}
const STICK_DEADZONE := 0.2
const PAD_LOOK_SECONDS := 0.5
const PAD_MOVE_SECONDS := 1.0


func _binding_id(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		return "key:%d" % (key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode)
	if event is InputEventMouseButton:
		return "mouse:%d" % (event as InputEventMouseButton).button_index
	if event is InputEventJoypadButton:
		return "button:%d" % (event as InputEventJoypadButton).button_index
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		return "axis:%d:%+.0f" % [motion.axis, signf(motion.axis_value)]
	return event.as_text()


func _pad_id(binding: Array) -> String:
	if binding[0] == "button":
		return "button:%d" % binding[1]
	return "axis:%d:%+.0f" % [binding[1], binding[2]]


func _action_ids(action: String) -> PackedStringArray:
	var ids := PackedStringArray()
	if InputMap.has_action(action):
		for event in InputMap.action_get_events(action):
			ids.append(_binding_id(event))
	return ids


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _pad_button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = pressed
	_send(event)


func _stick(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = axis
	event.axis_value = value
	_send(event)


func _gameplay_actions() -> PackedStringArray:
	var actions := PackedStringArray()
	for action in InputMap.get_actions():
		if not String(action).begins_with("ui_"):
			actions.append(String(action))
	return actions


func _check_gamepad_map() -> void:
	for action: String in PAD_BINDINGS:
		var ids := _action_ids(action)
		var has_pad := false
		for id in ids:
			has_pad = has_pad or id.begins_with("button:") or id.begins_with("axis:")
		_check(InputMap.has_action(action) and has_pad,
			"B-T8: %s has a gamepad binding (%s)" % [action, ", ".join(ids)])
		for binding: Array in PAD_BINDINGS[action]:
			_check(ids.has(_pad_id(binding)), "B5: %s is bound to %s (%s)" % [action, _pad_id(binding), ", ".join(ids)])
		if action.begins_with("camera_") or action.begins_with("move_"):
			_check(InputMap.has_action(action) and is_equal_approx(InputMap.action_get_deadzone(action), STICK_DEADZONE),
				"B5: %s has deadzone %.1f" % [action, STICK_DEADZONE])
	for action: String in KEPT_BINDINGS:
		var ids := _action_ids(action)
		for kept: String in KEPT_BINDINGS[action]:
			_check(ids.has(kept), "B5: %s keeps its keyboard or mouse binding %s (%s)" % [action, kept, ", ".join(ids)])

	# No gamepad input drives two gameplay actions, and no gameplay action is left without one.
	var owners := {}
	var uncovered := PackedStringArray()
	for action in _gameplay_actions():
		var pad := false
		for id in _action_ids(action):
			if id.begins_with("button:") or id.begins_with("axis:"):
				pad = true
				var list: PackedStringArray = owners.get(id, PackedStringArray())
				list.append(action)
				owners[id] = list
		if not pad:
			uncovered.append(action)
	var shared := PackedStringArray()
	for id: String in owners:
		var list: PackedStringArray = owners[id]
		if list.size() > 1:
			shared.append("%s -> %s" % [id, ", ".join(list)])
	_check(shared.is_empty(), "B5: no gamepad input drives two gameplay actions (%s)" % "; ".join(shared))
	_check(uncovered.is_empty(), "B5: every gameplay action has a gamepad binding (missing: %s)" % ", ".join(uncovered))
	var adaptive := PackedStringArray()
	for action in InputMap.get_actions():
		if String(action).contains("adaptive"):
			adaptive.append(String(action))
	_check(adaptive.is_empty(), "B-T10: no adaptive toggle action exists (%s)" % ", ".join(adaptive))

	# Built-in UI actions that share a gamepad input with a gameplay action (reported, not failed:
	# they only act on focused UI controls, and this project has none).
	for action in _gameplay_actions():
		for id in _action_ids(action):
			if not (id.begins_with("button:") or id.begins_with("axis:")):
				continue
			for ui in InputMap.get_actions():
				if String(ui).begins_with("ui_") and _action_ids(String(ui)).has(id):
					print("INFO: %s shares %s with built-in %s" % [action, id, ui])


func _check_gamepad_play() -> void:
	# Left stick moves the player, and a deflection inside the deadzone does not.
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	var player := main.get_node("Player") as Player
	var rig := main.get_node("CameraRig") as CameraRig
	for i in 30:
		await physics_frame
	var start := player.global_position
	_stick(JOY_AXIS_LEFT_X, 0.1)
	for i in 30:
		await physics_frame
	var drift := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	_check(drift < 0.05, "B5: left stick inside the deadzone does not move the player (%.3f m)" % drift)
	_stick(JOY_AXIS_LEFT_X, 1.0)
	for i in int(PAD_MOVE_SECONDS * 60.0):
		await physics_frame
	var moved := player.global_position - start
	_stick(JOY_AXIS_LEFT_X, 0.0)
	_check(moved.x > 0.5 and absf(moved.z) < 0.3, "B5: left stick right moves the player to the right (%.2f, %.2f)" % [moved.x, moved.z])
	start = player.global_position
	_stick(JOY_AXIS_LEFT_Y, -1.0)
	for i in int(PAD_MOVE_SECONDS * 60.0):
		await physics_frame
	moved = player.global_position - start
	_stick(JOY_AXIS_LEFT_Y, 0.0)
	_check(moved.z < -0.5, "B5: left stick up moves the player forward (%.2f, %.2f)" % [moved.x, moved.z])

	# Pad buttons reach the actions through the Input Map.
	_pad_button(JOY_BUTTON_A, true)
	_check(Input.is_action_pressed("jump"), "B5: gamepad A presses jump")
	_pad_button(JOY_BUTTON_A, false)
	_pad_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_check(Input.is_action_pressed("sprint"), "B5: gamepad left shoulder presses sprint")
	_pad_button(JOY_BUTTON_LEFT_SHOULDER, false)
	_pad_button(JOY_BUTTON_DPAD_UP, true)
	_check(Input.is_action_pressed("zoom_in") and not Input.is_action_pressed("zoom_out"), "B5: D-pad up presses zoom_in only")
	_pad_button(JOY_BUTTON_DPAD_UP, false)
	_pad_button(JOY_BUTTON_DPAD_DOWN, true)
	_check(Input.is_action_pressed("zoom_out") and not Input.is_action_pressed("zoom_in"), "B5: D-pad down presses zoom_out only")
	_pad_button(JOY_BUTTON_DPAD_DOWN, false)
	var distance_before := rig.get_desired_distance()
	_pad_button(JOY_BUTTON_DPAD_UP, true)
	await process_frame
	await process_frame
	_pad_button(JOY_BUTTON_DPAD_UP, false)
	await process_frame
	_check(rig.get_desired_distance() < distance_before, "B5: D-pad up zooms the camera in (%.2f -> %.2f)" % [distance_before, rig.get_desired_distance()])

	# Right stick turns the camera; mouse look still works.
	var yaw := rig.rotation.y
	_stick(JOY_AXIS_RIGHT_X, 1.0)
	for i in int(PAD_LOOK_SECONDS * 60.0):
		await process_frame
	var yaw_right := rig.rotation.y
	_stick(JOY_AXIS_RIGHT_X, 0.0)
	await process_frame
	_check(yaw_right < yaw - 0.1, "B-T8: right stick right turns the camera right (yaw %.3f -> %.3f)" % [yaw, yaw_right])
	var held := rig.rotation.y
	for i in 10:
		await process_frame
	_check(is_equal_approx(rig.rotation.y, held), "B5: the camera stops turning when the right stick is released")
	_stick(JOY_AXIS_RIGHT_X, -1.0)
	for i in int(PAD_LOOK_SECONDS * 60.0):
		await process_frame
	var yaw_left := rig.rotation.y
	_stick(JOY_AXIS_RIGHT_X, 0.0)
	await process_frame
	_check(yaw_left > yaw_right + 0.1, "B5: right stick left turns the camera left (yaw %.3f -> %.3f)" % [yaw_right, yaw_left])
	_stick(JOY_AXIS_RIGHT_X, 0.1)
	for i in 10:
		await process_frame
	_check(is_equal_approx(rig.rotation.y, yaw_left), "B5: right stick inside the deadzone does not turn the camera")
	_stick(JOY_AXIS_RIGHT_X, 0.0)
	var arm := rig.get_node("SpringArm3D") as SpringArm3D
	var pitch := arm.rotation.x
	_stick(JOY_AXIS_RIGHT_Y, -1.0)
	for i in int(PAD_LOOK_SECONDS * 60.0):
		await process_frame
	var pitch_up := arm.rotation.x
	_stick(JOY_AXIS_RIGHT_Y, 0.0)
	_stick(JOY_AXIS_RIGHT_Y, 1.0)
	for i in int(PAD_LOOK_SECONDS * 60.0) * 2:
		await process_frame
	var pitch_down := arm.rotation.x
	_stick(JOY_AXIS_RIGHT_Y, 0.0)
	await process_frame
	_check(pitch_up > pitch + 0.1, "B5: right stick up looks up (pitch %.3f -> %.3f)" % [pitch, pitch_up])
	_check(pitch_down < pitch_up - 0.1, "B5: right stick down looks down (pitch %.3f -> %.3f)" % [pitch_up, pitch_down])
	yaw = rig.rotation.y
	# Headless runs cannot capture the mouse, so mouse look is checked through look(), the call
	# the mouse-motion branch of CameraRig._unhandled_input makes, plus that branch itself.
	rig.look(Vector2(100.0 * rig.mouse_sensitivity, 0.0))
	_check(rig.rotation.y < yaw - 0.01, "B5: mouse look still turns the camera (yaw %.3f -> %.3f)" % [yaw, rig.rotation.y])
	var camera_source := FileAccess.get_file_as_string("res://scripts/camera_rig.gd")
	_check(camera_source.contains("event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED")
			and camera_source.contains("look(motion.relative * mouse_sensitivity)"),
		"B5: CameraRig still turns the camera from captured mouse motion")
	# General help lists keyboard, mouse and gamepad controls together.
	var hud := main.get_node("Hud") as Hud
	var help_label := hud.get_node("%HelpLabel") as Label
	var help := help_label.text.split("\n")
	var expected_help := PackedStringArray([
		"W/Up, S/Down, A/Left, D/Right / Left stick  Move",
		"Shift / LB  Sprint",
		"Space / A  Jump",
		"Tab / Back  Toggle heavy / light movement",
		"Mouse / right stick  Look around",
		"Mouse Wheel Up, Mouse Wheel Down / D-pad Up/Down  Zoom camera",
		"E / X  Revive ally (battlefield)",
		"R / Start  Respawn",
		"Escape  Release mouse (click to capture)",
	])
	for expected: String in expected_help:
		_check(help.has(expected), "B5: HUD help shows \"%s\"" % expected)
	var panels := help_label.get_parent() as Control
	# Headless windows are tiny, so compare with the project's configured window size.
	var width: int = ProjectSettings.get_setting("display/window/size/viewport_width")
	var height: int = ProjectSettings.get_setting("display/window/size/viewport_height")
	var viewport_size := Vector2(width, height)
	_check(panels.get_combined_minimum_size().x <= viewport_size.x - 32.0
			and panels.get_combined_minimum_size().y <= viewport_size.y - 32.0,
		"B5: HUD help fits the viewport (%s in %s)" % [panels.get_combined_minimum_size(), viewport_size])
	var pad_jump := InputEventJoypadButton.new()
	pad_jump.button_index = JOY_BUTTON_RIGHT_SHOULDER
	var old_jump := InputMap.action_get_events("jump")
	for event in old_jump:
		if event is InputEventJoypadButton:
			InputMap.action_erase_event("jump", event)
	InputMap.action_add_event("jump", pad_jump)
	_check(hud.build_help_text().split("\n").has("Space / RB  Jump"), "B5: rebinding the gamepad changes the HUD help")
	InputMap.action_erase_events("jump")
	for event in old_jump:
		InputMap.action_add_event("jump", event)

	# Direct frames make pitch-limit and timing checks independent of the real frame rate.
	rig.set_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_check(root.gui_get_focus_owner() == null, "B5: no GUI control has focus during normal play")
	yaw = rig.rotation.y
	_stick(JOY_AXIS_RIGHT_X, 1.0)
	rig._process(0.1)
	_check(rig.rotation.y < yaw - 0.01, "B5: right stick turns the camera while the mouse is released")

	var menu_button := Button.new()
	main.add_child(menu_button)
	menu_button.grab_focus()
	_check(root.gui_get_focus_owner() == menu_button, "B5: test menu button takes GUI focus")
	_stick(JOY_AXIS_RIGHT_Y, -1.0)
	yaw = rig.rotation.y
	pitch = arm.rotation.x
	rig._process(0.1)
	_check(is_equal_approx(rig.rotation.y, yaw) and is_equal_approx(arm.rotation.x, pitch),
		"B5: a focused GUI control blocks right-stick look")
	var has_override := false
	for property: Dictionary in rig.get_property_list():
		var usage: int = property["usage"]
		if property["name"] == "gamepad_look_when_ui_focused" and (usage & PROPERTY_USAGE_EDITOR) != 0:
			has_override = true
	_check(has_override, "B5: allowing right-stick look with GUI focus is an exported option")
	if has_override:
		rig.set("gamepad_look_when_ui_focused", true)
		rig._process(0.05)
		_check(rig.rotation.y < yaw - 0.01 and arm.rotation.x > pitch + 0.01,
			"B5: the override allows right-stick look while a GUI control has focus")
		rig.set("gamepad_look_when_ui_focused", false)
	menu_button.release_focus()
	menu_button.free()
	yaw = rig.rotation.y
	rig._process(0.05)
	_check(rig.rotation.y < yaw - 0.01, "B5: right-stick look resumes when the GUI control loses focus")

	# One long frame turns the camera as far as several short ones.
	var base_yaw := rig.rotation.y
	rig._pitch = 0.0
	rig.look(Vector2.ZERO)
	rig._process(0.2)
	var long_yaw := rig.rotation.y
	var long_pitch := arm.rotation.x
	rig._yaw = base_yaw
	rig._pitch = 0.0
	rig.look(Vector2.ZERO)
	for i in 4:
		rig._process(0.05)
	_check(absf(long_yaw - base_yaw) > 0.1 and long_pitch > 0.1,
		"B5: the timing check moves both yaw and pitch")
	_check(absf(long_yaw - rig.rotation.y) < 0.0001 and absf(long_pitch - arm.rotation.x) < 0.0001,
		"B5: one 0.2 s frame equals four 0.05 s frames (yaw %.4f / %.4f, pitch %.4f / %.4f)"
			% [long_yaw, rig.rotation.y, long_pitch, arm.rotation.x])
	var stick_now := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	_check(absf((base_yaw - long_yaw) - stick_now.x * rig.gamepad_look_speed * 0.2) < 0.0001
			and absf(long_pitch + stick_now.y * rig.gamepad_look_speed * 0.2) < 0.0001,
		"B5: right-stick rotation is scaled by the frame delta")

	_stick(JOY_AXIS_RIGHT_X, 0.0)
	_stick(JOY_AXIS_RIGHT_Y, -1.0)
	for i in 8:
		rig._process(0.25)
	_check(is_equal_approx(rad_to_deg(arm.rotation.x), 60.0),
		"B5: holding the right stick up clamps pitch at 60 degrees (%.2f)" % rad_to_deg(arm.rotation.x))
	_stick(JOY_AXIS_RIGHT_Y, 1.0)
	for i in 8:
		rig._process(0.25)
	_check(is_equal_approx(rad_to_deg(arm.rotation.x), -70.0),
		"B5: holding the right stick down clamps pitch at -70 degrees (%.2f)" % rad_to_deg(arm.rotation.x))
	_stick(JOY_AXIS_RIGHT_Y, 0.0)
	rig.set_process(true)

	main.queue_free()
	await process_frame
	await process_frame


## Sends a pad button press or release to the battlefield, through the Input Map.
func _pad_revive_frames(f: Field, frames: int) -> void:
	await _revive_frames(f, frames)


func _check_gamepad_revive() -> void:
	# Fresh press of X starts a revive, and holding X keeps it going.
	var f := await _revive_setup()
	var ally := _allies(f)[0]
	_pad_button(JOY_BUTTON_X, true)
	await _pad_revive_frames(f, HOLD_FRAMES / 2)
	_check(_revive_state(f) == "REVIVING" and _revive_progress(f) > 0.3,
		"B5: pressing and holding gamepad X in range revives (%s, %.3f)" % [_revive_state(f), _revive_progress(f)])
	await _pad_revive_frames(f, HOLD_FRAMES / 2 + 5)
	_check(ally.state == AllyFighter.State.FOLLOW, "B5: holding gamepad X for the hold time revives the ally (%s)" % ally.get_state_name())

	# X still held after the revive: a second ally goes down in range, and no revive starts without a fresh press.
	var other := _allies(f)[1]
	other.global_position = f.survivor.global_position + Vector3(-1.0, 0.0, 0.0)
	_down_ally(other)
	await _pad_revive_frames(f, 30)
	_check(_revive_state(f) == "IDLE" and other.state == AllyFighter.State.DOWNED,
		"B5: gamepad X held from an earlier revive does not start the next one (%s)" % _revive_state(f))
	_pad_button(JOY_BUTTON_X, false)
	await _pad_revive_frames(f, 2)
	_pad_button(JOY_BUTTON_X, true)
	await _pad_revive_frames(f, 10)
	_check(_revive_state(f) == "REVIVING", "B5: a fresh press of gamepad X starts the next revive (%s)" % _revive_state(f))

	# Releasing X cancels.
	_pad_button(JOY_BUTTON_X, false)
	await _pad_revive_frames(f, 2)
	_check(_revive_state(f) == "IDLE" and other.state == AllyFighter.State.DOWNED,
		"B5: releasing gamepad X cancels the revive (%s)" % _revive_state(f))
	await _drop(f)

	# X pressed out of range and held: walking into range does not start a revive.
	f = await _revive_setup()
	ally = _allies(f)[0]
	ally.global_position = f.survivor.global_position + Vector3(6.0, 0.0, 0.0)
	_pad_button(JOY_BUTTON_X, true)
	await _pad_revive_frames(f, 3)
	ally.global_position = f.survivor.global_position + Vector3(1.0, 0.0, 0.0)
	await _pad_revive_frames(f, 30)
	_check(_revive_state(f) == "IDLE" and ally.state == AllyFighter.State.DOWNED,
		"B5: gamepad X pressed out of range and held does not start a revive on entering range (%s)" % _revive_state(f))
	_pad_button(JOY_BUTTON_X, false)
	await _drop(f)

const PICKUP_NAMES: Array[String] = ["pickup", "healthpack", "healthkit", "medkit", "medpack", "collectible", "collectable", "powerup"]
const PICKUP_WORDS: Array[String] = ["ammo", "item", "loot", "orb", "heal", "heals", "healing", "drop", "drops", "health", "potion"]
const CONTACT_SIGNALS: Array[String] = ["body_entered", "area_entered", "body_shape_entered", "area_shape_entered"]
const CONTACT_PATTERN := "(?:body|area)(?:_shape)?_entered"
const RESTORE_PATTERN := "(?:heal|revive|revive_now|restore(?:_[a-z0-9_]+)?|replenish(?:_[a-z0-9_]+)?|regenerate(?:_[a-z0-9_]+)?|recover_health|add_health|give_health|grant_health|increase_health|refill(?:_[a-z0-9_]+)?)"

var _pickup_regexes: Dictionary = {}
var _contact_script_cache: Dictionary = {}


func _pickup_re(pattern: String) -> RegEx:
	if not _pickup_regexes.has(pattern):
		var r := RegEx.new()
		if r.compile(pattern) != OK:
			push_error("Invalid pickup guard pattern: " + pattern)
		_pickup_regexes[pattern] = r
	var cached: RegEx = _pickup_regexes[pattern]
	return cached


func _looks_like_pickup(text: String) -> bool:
	var normal := text.to_lower().replace("_", "").replace("-", "").replace(" ", "")
	for name_part in PICKUP_NAMES:
		if normal.contains(name_part):
			return true

	# The existing health components and their HUD display are not pickups.
	var cleaned := text
	if cleaned in ["Health", "HealthBar", "HealthCaption"]:
		return false
	cleaned = cleaned.replace("res://scripts/combat/health.gd", "")
	if cleaned.begins_with("[node "):
		for allowed: String in ["Health", "HealthBar", "HealthCaption"]:
			cleaned = cleaned.replace(" name=\"" + allowed + "\"", " name=\"\"")
	elif cleaned.begins_with("[ext_resource ") and text.contains("path=\"res://scripts/combat/health.gd\""):
		cleaned = _pickup_re(" id=\"(?:[0-9]+_)?health\"").sub(cleaned, "", true)
	# Random UIDs are not descriptive names.
	cleaned = _pickup_re("uid://[a-z0-9]+").sub(cleaned, "", true)

	for m in _pickup_re("[A-Z]+(?=[A-Z][a-z])|[A-Z]?[a-z]+|[A-Z]+").search_all(cleaned):
		var token := m.get_string().to_lower()
		for word in PICKUP_WORDS:
			if token == word or token == word + "s":
				return true
		for compound: String in ["ammo", "loot", "potion", "health"]:
			if token.contains(compound):
				return true
	return false


func _pickup_indent(line: String) -> int:
	var i := 0
	while i < line.length() and (line[i] == "\t" or line[i] == " "):
		i += 1
	return i


## Splits a script into functions; the empty key holds declarations outside functions.
func _pickup_script_blocks(source: String) -> Dictionary:
	var blocks: Dictionary = {"": ""}
	var current := ""
	var function_indent := 0
	var declaration := _pickup_re("^[ \\t]*(?:static[ \\t]+)?func[ \\t]+([A-Za-z_][A-Za-z0-9_]*)[ \\t]*\\(")
	for raw_line in source.split("\n"):
		var line := raw_line.replace("\r", "").get_slice("#", 0)
		if line.strip_edges().is_empty():
			continue
		var m := declaration.search(line)
		if m != null:
			current = m.get_string(1)
			function_indent = _pickup_indent(line)
			line = line.substr(0, m.get_start(1)) + line.substr(m.get_end(1))
			if not blocks.has(current):
				blocks[current] = ""
		elif current != "" and _pickup_indent(line) <= function_indent:
			current = ""
		blocks[current] = str(blocks[current]) + line + "\n"
	return blocks


func _restores_health(code: String) -> bool:
	if _pickup_re("\\b" + RESTORE_PATTERN + "\\s*(?:\\(|\\.\\s*(?:call|call_deferred|callv|bind)\\b)").search(code) != null:
		return true
	if _pickup_re("\\b(?:call|call_deferred|callv)\\s*\\(\\s*&?[\"']" + RESTORE_PATTERN + "[\"']").search(code) != null:
		return true
	return _pickup_re("(?:\\b(?:health|hp)\\s*\\.\\s*current\\s*(?:\\+=|=(?!=))|\\bhealth\\s*\\.\\s*reset\\s*\\(|\\b(?:hp|current_health)\\s*\\+=)").search(code) != null


func _pickup_arguments(code: String, start: int) -> String:
	var depth := 0
	for i in range(start, code.length()):
		if code[i] == "(":
			depth += 1
		elif code[i] == ")":
			if depth == 0:
				return code.substr(start, i - start)
			depth -= 1
	return code.substr(start)


## Follows contact handlers and the local or inherited functions they call.
## Healing elsewhere, such as the safe room's periodic healing or AllyRevive, is allowed.
func _contact_healing(sources: Array[String], extra_entry: String = "") -> bool:
	var functions: Dictionary = {}
	var entries: Array[String] = []
	var legacy := _pickup_re("\\bconnect\\s*\\(\\s*&?[\"']" + CONTACT_PATTERN + "[\"']\\s*,")
	var direct := _pickup_re("\\b" + CONTACT_PATTERN + "\\s*\\.\\s*connect\\s*\\(")
	var contact := _pickup_re(CONTACT_PATTERN)
	var awaited := _pickup_re("\\bawait\\b[^\\n]*" + CONTACT_PATTERN)
	var identifiers := _pickup_re("[A-Za-z_][A-Za-z0-9_]*")

	for source in sources:
		var blocks := _pickup_script_blocks(source)
		for key: String in blocks:
			var code := str(blocks[key])
			if key != "":
				if not functions.has(key):
					functions[key] = code
				if contact.search(key) != null:
					entries.append(key)
			if awaited.search(code) != null and key != "":
				entries.append(key)
			for pattern: RegEx in [direct, legacy]:
				for m in pattern.search_all(code):
					var argument := _pickup_arguments(code, m.get_end())
					var callback := argument.strip_edges()
					# A directly connected restoring method, or a lambda that restores health.
					if _restores_health(argument):
						return true
					var reference := _pickup_re("^[A-Za-z_][A-Za-z0-9_.$% /]*?\\.([A-Za-z_][A-Za-z0-9_]*)\\s*(?:,|$)").search(callback)
					if reference != null and RegEx.create_from_string("^" + RESTORE_PATTERN + "$").search(reference.get_string(1)) != null:
						return true
					for id in identifiers.search_all(argument):
						entries.append(id.get_string())

	if extra_entry != "":
		entries.append(extra_entry)
		if _pickup_re("^" + RESTORE_PATTERN + "$").search(extra_entry) != null:
			return true

	var visited: Dictionary = {}
	var calls := _pickup_re("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?:\\(|\\.\\s*(?:call|call_deferred|callv|bind)\\b)")
	while not entries.is_empty():
		var name_entry: String = entries.pop_back()
		if visited.has(name_entry) or not functions.has(name_entry):
			continue
		visited[name_entry] = true
		var body := str(functions[name_entry])
		if _restores_health(body):
			return true
		for call_match in calls.search_all(body):
			var called := call_match.get_string(1)
			if functions.has(called) and not visited.has(called):
				entries.append(called)
	return false


func _script_contact_healing(script: Script, extra_entry: String = "") -> bool:
	var key := "%d:%s" % [script.get_instance_id(), extra_entry]
	if _contact_script_cache.has(key):
		var cached: bool = _contact_script_cache[key]
		return cached
	var sources: Array[String] = []
	var current := script
	while current != null:
		var source := current.source_code
		if source.is_empty() and current.resource_path.ends_with(".gd"):
			source = FileAccess.get_file_as_string(current.resource_path)
		sources.append(source)
		current = current.get_base_script()
	var result := _contact_healing(sources, extra_entry)
	_contact_script_cache[key] = result
	return result


func _pickup_scripts(dir_path: String) -> Array[String]:
	var files: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("Cannot scan " + dir_path)
		return files
	for file in dir.get_files():
		if file.ends_with(".gd"):
			files.append(dir_path.path_join(file))
	for subdir in dir.get_directories():
		files.append_array(_pickup_scripts(dir_path.path_join(subdir)))
	files.sort()
	return files


func _scan_pickup_nodes(f: Field, check_scripts: bool = true) -> PackedStringArray:
	var pickups := PackedStringArray()
	var nodes: Array[Node] = [f.node]
	while not nodes.is_empty():
		var n: Node = nodes.pop_back()
		nodes.append_array(n.get_children(true))
		var labels := PackedStringArray([String(n.name), n.scene_file_path])
		for group: StringName in n.get_groups():
			labels.append(String(group))
		var script: Script = n.get_script()
		if script != null:
			labels.append(script.resource_path)
			labels.append(String(script.get_global_name()))
		var found := false
		for label in labels:
			if _looks_like_pickup(label):
				found = true
				break
		if script != null and _script_contact_healing(script):
			found = true
		# Also catches handlers connected in a scene or on a different node.
		for signal_name in CONTACT_SIGNALS:
			if not n.has_signal(signal_name):
				continue
			for connection: Dictionary in n.get_signal_connection_list(signal_name):
				var callback: Callable = connection["callable"]
				var target: Object = callback.get_object()
				if target == null:
					continue
				var method := String(callback.get_method())
				if _pickup_re("^" + RESTORE_PATTERN + "$").search(method) != null:
					found = true
				var target_script: Script = target.get_script()
				if target_script != null and _script_contact_healing(target_script, method):
					found = true
		var node_name := String(n.name)
		if node_name == "Health" and not (n is Health):
			found = true
		if found:
			pickups.append(String(f.node.get_path_to(n)))

	if check_scripts:
		var files := _pickup_scripts("res://scripts")
		_check(not files.is_empty(), "B-T10: gameplay scripts are available to scan for pickups")
		for file in files:
			var loaded: Script = load(file)
			var suspicious := _looks_like_pickup(file)
			if loaded == null:
				suspicious = true
			elif _script_contact_healing(loaded):
				suspicious = true
			if suspicious:
				pickups.append(file)
	return pickups


func _check_design_guards() -> void:
	var f := _load()
	var p := f.survivor
	_check(is_equal_approx(p.dodge_speed, 11.0) and is_equal_approx(p.dodge_duration, 0.32)
		and is_equal_approx(p.iframe_duration, 0.24),
		"B-T10: heavy dodge keeps speed 11.0, duration 0.32 and iframes 0.24 (%.2f, %.2f, %.2f)"
		% [p.dodge_speed, p.dodge_duration, p.iframe_duration])

	var names_ok := true
	for label: String in ["Health", "HealthBar", "HealthCaption", "res://scripts/combat/health.gd", "[node name=\"Health\" type=\"Node\" parent=\".\"]", "AbsorbWall"]:
		names_ok = names_ok and not _looks_like_pickup(label)
	for label: String in ["AmmoBox", "Item", "Loot", "Orb", "HealStation", "EnemyDrop", "HealthStation", "potion_01"]:
		names_ok = names_ok and _looks_like_pickup(label)
	_check(names_ok, "B-T10: pickup names include the wider word list without flagging existing health components")

	var pickups := _scan_pickup_nodes(f)
	var scene_text := FileAccess.get_file_as_string(BATTLEFIELD.resource_path)
	for raw_line in scene_text.split("\n"):
		var line := raw_line.replace("\r", "")
		if line.begins_with("[node ") or line.begins_with("[ext_resource "):
			if _looks_like_pickup(line):
				pickups.append(line)
	for dependency in ResourceLoader.get_dependencies(BATTLEFIELD.resource_path):
		if _looks_like_pickup(dependency):
			pickups.append(dependency)
	_check(not scene_text.is_empty() and pickups.is_empty(), "B-T10: the battlefield has no pickup nodes or scenes (%s)" % ", ".join(pickups))

	# Exercise the director and a gate without waiting for the normal spawn delay.
	var alive_before := f.director.alive_enemy_count()
	f.director._spawn_timer = 0.0
	_tick(f)
	var director_spawned := f.director.alive_enemy_count() > alive_before
	f.director.brute_chance = 1.0
	var brute := f.director.spawn_enemy()
	var gate := _gates(f)[0]
	gate.armed = true
	var gate_loaded := gate.load_enemies()
	if gate_loaded:
		gate.strike()
	f.director.trigger_crescendo(f.survivor.global_position)
	await _settle(5)
	_check(director_spawned and brute != null and gate_loaded,
		"B-T10: director, brute and gate spawn before the runtime pickup scan")
	var runtime_pickups := _scan_pickup_nodes(f, false)
	_check(runtime_pickups.is_empty(), "B-T10: the battlefield has no pickups after runtime spawning (%s)" % ", ".join(runtime_pickups))
	await _drop(f)
