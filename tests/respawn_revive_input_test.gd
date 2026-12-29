extends SceneTree
## Milestone B checks for respawn and revive. B1: bleed-out and manual respawn (R) restart the
## director's encounter while keeping adaptive difficulty. Revival keeps the current encounter.
## B6 can extend this harness with ally-revive and gamepad checks.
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



func _check_safe_goal_distance() -> void:
	# Case 1: walk in through the entrance, cross the room (more than 5 m), leave by the entrance.
	var f := _load()
	var room := f.node.get_node("SafeRoom") as SafeRoom
	var d := f.director
	_place(f, 0.0, -112.0)
	await _settle()
	_walk(f, Vector3(0.0, 0.1, -112.0), Vector3(0.0, 0.1, -117.5), 60)
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE
		and is_equal_approx(d._last_goal_distance, _goal_distance(f)),
		"setup: walking up to the safe room keeps the goal distance current (%.2f m)" % d._last_goal_distance)
	_walk(f, Vector3(0.0, 0.1, -117.5), Vector3(0.0, 0.1, -119.5), 20)
	await _settle()
	_check(room.contains(f.survivor) and d.phase == Director.Phase.SAFE, "setup: the survivor walked into the safe room")
	var entry_distance := d._last_goal_distance
	var skill_safe := d.performance.skill
	var progress_safe := d.performance.progress_speed
	var level_safe := d.difficulty_level
	# Cross to the back corner and back to the entrance side, over 5 m of movement.
	_walk(f, Vector3(0.0, 0.1, -119.5), Vector3(7.0, 0.1, -132.0), 120)
	var corner_distance := _goal_distance(f)
	_walk(f, Vector3(7.0, 0.1, -132.0), Vector3(7.0, 0.1, -119.5), 120)
	_check(d.phase == Director.Phase.SAFE and d.performance.skill == skill_safe
		and d.performance.progress_speed == progress_safe and d.difficulty_level == level_safe,
		"moving inside the safe room does not change the performance estimate or difficulty")
	_check(is_equal_approx(d._last_goal_distance, _goal_distance(f)),
		"the goal distance stays current while moving inside the safe room (stored %.2f, actual %.2f, corner was %.2f)"
		% [d._last_goal_distance, _goal_distance(f), corner_distance])
	# Leave through the entrance, 1 m outside, beside where the survivor came in.
	_walk(f, Vector3(7.0, 0.1, -119.5), Vector3(7.0, 0.1, -117.5), 20)
	await _settle()
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE, "setup: the survivor left the safe room")
	var before_exit_sample := d._last_goal_distance
	var exit_distance := _goal_distance(f)
	var progress_before := d.performance.progress_speed
	# First director tick after leaving, standing still.
	_tick(f)
	var jump := absf(before_exit_sample - exit_distance)
	_check(jump <= Director.GOAL_TELEPORT_DISTANCE and absf(before_exit_sample - exit_distance) < 0.05,
		"the first sample after leaving starts from the exit position, not a stale one (stored %.2f vs actual %.2f, entry was %.2f)"
		% [before_exit_sample, exit_distance, entry_distance])
	_check(absf(d.performance.progress_speed - progress_before) < 0.01,
		"standing still after leaving is not read as a progress spike (%.4f -> %.4f)"
		% [progress_before, d.performance.progress_speed])
	_check(is_equal_approx(d._last_goal_distance, _goal_distance(f)),
		"the goal distance is current after the first sample outside")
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
	before_exit_sample = d._last_goal_distance
	exit_distance = _goal_distance(f)
	progress_before = d.performance.progress_speed
	_tick(f)
	jump = absf(before_exit_sample - exit_distance)
	_check(jump <= Director.GOAL_TELEPORT_DISTANCE and absf(before_exit_sample - exit_distance) < 0.05,
		"leaving by the far side: the first sample starts from the exit position (stored %.2f vs actual %.2f)"
		% [before_exit_sample, exit_distance])
	_check(absf(d.performance.progress_speed - progress_before) < 0.01,
		"leaving by the far side and standing still is not a progress spike (%.4f -> %.4f)"
		% [progress_before, d.performance.progress_speed])
	await _drop(f)

	# Case 4: the stored distance is from far away (the survivor was moved into the safe room in one
	# step, e.g. a teleport), so a stale value differs from the exit by more than the teleport guard.
	f = _load()
	room = f.node.get_node("SafeRoom") as SafeRoom
	d = f.director
	_place(f, 0.0, -100.0)
	await _settle()
	_tick(f, 3)
	_check(d.phase != Director.Phase.SAFE and is_equal_approx(d._last_goal_distance, _goal_distance(f)),
		"setup: goal distance sampled outside, far from the safe room (%.2f m)" % d._last_goal_distance)
	var far_distance := d._last_goal_distance
	_place(f, 0.0, -126.0)
	await _settle()
	_check(room.contains(f.survivor) and d.phase == Director.Phase.SAFE, "setup: the survivor was moved into the safe room")
	_tick(f, 30)
	_walk(f, Vector3(0.0, 0.1, -126.0), Vector3(0.0, 0.1, -117.0), 60)
	await _settle()
	_check(not room.contains(f.survivor) and d.phase != Director.Phase.SAFE, "setup: the survivor left the safe room")
	before_exit_sample = d._last_goal_distance
	exit_distance = _goal_distance(f)
	progress_before = d.performance.progress_speed
	_tick(f)
	_check(absf(before_exit_sample - exit_distance) <= Director.GOAL_TELEPORT_DISTANCE,
		"after a move into the safe room, the first sample outside is not dropped as a teleport (stored %.2f vs actual %.2f, far sample %.2f)"
		% [before_exit_sample, exit_distance, far_distance])
	_check(is_equal_approx(d._last_goal_distance, exit_distance),
		"after a move into the safe room, the first sample outside records the exit distance")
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
	_check(is_equal_approx(d._last_goal_distance, _goal_distance(f)),
		"inside the safe room the cleared goal distance is refreshed (%.2f vs %.2f)" % [d._last_goal_distance, _goal_distance(f)])
	await _drop(f)
