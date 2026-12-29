extends SceneTree
## Director-level checks for adaptive difficulty, on the real battlefield scene: the director moves its
## difficulty level toward what the survivor's performance asks for, and the spawn-interval, gate-size and
## brute-chance levers change spawning (tests/difficulty_test.gd checks the estimate and the curves on
## their own). Time is stepped by hand, so the test is instant and exact.
## Run: godot --headless --path . --script res://tests/director_test.gd

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")
## Seconds per manual director step.
const STEP := 0.1
## Simulated seconds of struggling or cruising before the level is read.
const SESSION_SECONDS := 150.0
## Simulated seconds over which spawns are counted.
const COUNT_SECONDS := 150.0
## Health lost per step while struggling (10 HP/s, well over the damage rate that counts as struggling).
const STRUGGLE_DAMAGE_PER_STEP := 1.0
## Fraction of full health the survivor is topped back up to each step while struggling.
const STRUGGLE_HEALTH_FRACTION := 0.6
## Metres walked toward the goal per step while cruising (3 m/s, a little over the 2.5 m/s that counts as full progress).
const CRUISE_METRES_PER_STEP := 0.3
## While cruising, the survivor walks back to its start after passing Spawn6's z, so it can keep approaching the goal.
const CRUISE_RESET_SPAWN := "SpawnPoints/Spawn6"
## The level a fresh director may sit at after the frames it ran while loading, and still count as the baseline.
const BASELINE_TOLERANCE := 0.05
## The spawn checks stand the survivor on the route centre line (x=0) at Spawn4's z, where spawn points are in range.
const SPAWN_CHECK_SPAWN := "SpawnPoints/Spawn4"
## Enemies a gate plans to send in the gate-size check.
const PLANNED_GATE_ENEMIES := 8
## Director.spawn_seed for every battlefield in this test, so brute rolls and spawn picks repeat.
const DIRECTOR_SEED := 7
## Spawns rolled per level in the brute-chance check.
const BRUTE_ROLLS := 600
## The level the spawn checks hold the director at, for each end of the range.
const EASY := -1.0
const HARD := 1.0

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


## Route centre line (x=0) at standing height, level with the named battlefield marker's z.
func _centre_line_at(field: Node, marker_path: String) -> Vector3:
	var marker := field.get_node(marker_path) as Marker3D
	return Vector3(0.0, marker.global_position.y, marker.global_position.z)


## A fresh battlefield with the director ready to be stepped by hand. Returns [field, director, survivor].
func _field() -> Array:
	var field: Node = BATTLEFIELD.instantiate()
	(field.get_node("Director") as Director).spawn_seed = DIRECTOR_SEED
	root.add_child(field)
	await process_frame
	var director := field.get_node("Director") as Director
	director.hide_spawns_from_camera = false
	director.max_alive = 1000
	return [field, director, field.get_node("Survivor")]


func _drop(field: Node) -> void:
	field.queue_free()
	await process_frame


## Hurts the survivor every step for SESSION_SECONDS, keeping it alive and standing.
func _struggle(director: Director, survivor: Survivor) -> void:
	for i in int(SESSION_SECONDS / STEP):
		survivor.health.current = survivor.health.max_health * STRUGGLE_HEALTH_FRACTION
		survivor.health.apply_damage(STRUGGLE_DAMAGE_PER_STEP)
		director._physics_process(STEP)


## Full health, walking steadily toward the goal for SESSION_SECONDS.
func _cruise(director: Director, survivor: Survivor) -> void:
	var start_z := survivor.global_position.z
	var reset_z := _centre_line_at(survivor.get_parent(), CRUISE_RESET_SPAWN).z
	for i in int(SESSION_SECONDS / STEP):
		survivor.global_position.z -= CRUISE_METRES_PER_STEP
		if survivor.global_position.z < reset_z:
			survivor.global_position.z = start_z
			director._last_goal_distance = NAN
		director._physics_process(STEP)


## Holds the director at a fixed difficulty level, with the survivor where spawn points are in range.
func _freeze(director: Director, survivor: Survivor, level: float) -> void:
	director.adaptive = false
	director.difficulty_level = level
	survivor.global_position = _centre_line_at(survivor.get_parent(), SPAWN_CHECK_SPAWN)
	director.stress = 0.0


## Enemies the director spawns by itself in COUNT_SECONDS of build-up at its current level.
func _spawns_per_session(director: Director) -> int:
	var spawned: Array[Enemy] = []
	var on_spawn := func(e: Enemy) -> void: spawned.append(e)
	director.enemy_spawned.connect(on_spawn)
	var total := 0
	for i in int(COUNT_SECONDS / STEP):
		director._physics_process(STEP)
		director.stress = 0.0
		total += spawned.size()
		for e in spawned:
			e.free()
		spawned.clear()
	director.enemy_spawned.disconnect(on_spawn)
	return total


## How many of BRUTE_ROLLS spawns at the current level are brutes.
func _brutes(director: Director) -> int:
	var brutes := 0
	for i in BRUTE_ROLLS:
		var e := director.spawn_enemy()
		if e == null:
			continue
		if e.scene_file_path == director.brute_scene.resource_path:
			brutes += 1
		e.free()
	return brutes


## Enemies the gate may send right now.
func _gate_count(director: Director, field: Node) -> int:
	var gate := field.get_node("Gates/Gate1") as Gate
	gate.armed = true
	gate.planned_count = PLANNED_GATE_ENEMIES
	return director.request_gate_enemies(gate)


func _run() -> void:
	# The brute roll and spawn picks draw from the director's own RNG (spawn_seed), not the global one.

	# --- The level follows performance ---
	var parts := await _field()
	var struggling_field: Node = parts[0]
	var struggling: Director = parts[1]
	_check(struggling.adaptive and absf(struggling.difficulty_level) < BASELINE_TOLERANCE, "a new director starts adaptive, at the baseline level")
	var struggling_survivor: Survivor = parts[2]
	_struggle(struggling, struggling_survivor)
	var struggle_level := struggling.difficulty_level
	_check(struggle_level < -0.3, "a survivor who keeps getting hurt pulls the level down (%.2f)" % struggle_level)
	_check(struggle_level >= struggling.difficulty_tuning.min_level - 0.0001, "...and not below min_level")
	_check(struggling._spawn_interval(struggling.build_up_spawn_interval) > struggling.build_up_spawn_interval,
			"...so the next spawn is further off than at the baseline")
	_check(_gate_count(struggling, struggling_field) < PLANNED_GATE_ENEMIES, "...and a gate sends fewer than it planned")
	await _drop(struggling_field)

	parts = await _field()
	var cruising_field: Node = parts[0]
	var cruising: Director = parts[1]
	var cruising_survivor: Survivor = parts[2]
	_cruise(cruising, cruising_survivor)
	var cruise_level := cruising.difficulty_level
	_check(cruise_level > 0.3, "a survivor who walks on untouched pushes the level up (%.2f)" % cruise_level)
	_check(cruise_level <= cruising.difficulty_tuning.max_level + 0.0001, "...and not above max_level")
	_check(cruising._spawn_interval(cruising.build_up_spawn_interval) < cruising.build_up_spawn_interval,
			"...so the next spawn comes sooner than at the baseline")
	_check(_gate_count(cruising, cruising_field) > PLANNED_GATE_ENEMIES, "...and a gate sends more than it planned")
	await _drop(cruising_field)

	# --- The levers reach spawning (the level is held fixed, so only the levers are tested) ---
	parts = await _field()
	var field: Node = parts[0]
	var director: Director = parts[1]
	var survivor: Survivor = parts[2]
	var spawns: Dictionary[float, int] = {}
	var brutes: Dictionary[float, int] = {}
	var gate_sizes: Dictionary[float, int] = {}
	for level: float in [EASY, 0.0, HARD]:
		_freeze(director, survivor, level)
		spawns[level] = _spawns_per_session(director)
		gate_sizes[level] = _gate_count(director, field)
		director.brute_chance = 0.2
		brutes[level] = _brutes(director)
	print("spawns in %.0f s at level -1/0/+1: %d / %d / %d" % [COUNT_SECONDS, spawns[EASY], spawns[0.0], spawns[HARD]])
	print("gate sends of %d planned: %d / %d / %d" % [PLANNED_GATE_ENEMIES, gate_sizes[EASY], gate_sizes[0.0], gate_sizes[HARD]])
	print("brutes in %d spawns: %d / %d / %d" % [BRUTE_ROLLS, brutes[EASY], brutes[0.0], brutes[HARD]])
	_check(spawns[EASY] > 0 and spawns[EASY] < spawns[0.0] and spawns[0.0] < spawns[HARD],
			"spawn interval lever: fewer spawns when easy, more when hard")
	_check(gate_sizes[EASY] < gate_sizes[0.0] and gate_sizes[0.0] < gate_sizes[HARD] and gate_sizes[0.0] == PLANNED_GATE_ENEMIES,
			"gate size lever: smaller gate waves when easy, bigger when hard, the plan at the baseline")
	_check(brutes[EASY] < brutes[0.0] and brutes[0.0] < brutes[HARD],
			"brute chance lever: fewer brutes when easy, more when hard")

	# Respawn/teleport must not be read as a huge retreat.
	survivor.global_position = _centre_line_at(field, CRUISE_RESET_SPAWN)
	director._last_goal_distance = NAN
	for i in 20:
		survivor.global_position.z -= 0.3
		director._physics_process(STEP)
	var progress_before := director.performance.progress_speed
	_check(progress_before > 0.2, "walking toward the goal builds progress_speed (%.2f)" % progress_before)
	var dist_before := Vector2(director.goal.global_position.x - survivor.global_position.x,
			director.goal.global_position.z - survivor.global_position.z).length()
	survivor.respawn()
	var dist_after := Vector2(director.goal.global_position.x - survivor.global_position.x,
			director.goal.global_position.z - survivor.global_position.z).length()
	_check(absf(dist_after - dist_before) > Director.GOAL_TELEPORT_DISTANCE,
			"respawn jumps goal distance by more than the teleport guard (%.1f -> %.1f m)" % [dist_before, dist_after])
	director._physics_process(STEP)
	_check(is_equal_approx(director.performance.progress_speed, progress_before),
			"respawn leaves progress_speed unchanged (%.4f -> %.4f)" % [progress_before, director.performance.progress_speed])

	# Spawn hiding uses the same three-height SightCheck as the gates.
	director.hide_spawns_from_camera = true
	director.min_spawn_distance = 0.0
	director.max_spawn_distance = 500.0
	survivor.global_position = _centre_line_at(field, SPAWN_CHECK_SPAWN)
	survivor.reset_physics_interpolation()
	var rig: CameraRig = field.get_node("CameraRig")
	rig.rotation.y = 0.0
	rig._yaw = 0.0
	rig._apply_rotation()
	for i in 12:
		await physics_frame
	var camera := rig.get_node("SpringArm3D/Camera3D") as Camera3D
	var spawn5: Node3D = field.get_node("SpawnPoints/Spawn5")
	_check(not SightCheck.is_hidden(camera, spawn5.global_position),
			"Spawn5 is visible over the alarm prop from z=-70 (the old +1 m ray missed this)")
	var hidden_other: Node3D = null
	for child in director.spawn_points.get_children():
		var point := child as Node3D
		if point == null or point == spawn5:
			continue
		if SightCheck.is_hidden(camera, point.global_position):
			hidden_other = point
			break
	_check(hidden_other != null, "at least one spawn besides Spawn5 is hidden under this camera setup")
	var saw_hidden := false
	var saw_spawn5 := false
	var saw_null := false
	var saw_visible := false
	for i in 40:
		var picked := director._pick_spawn_point()
		if picked == null:
			saw_null = true
			continue
		if picked == spawn5:
			saw_spawn5 = true
		if not SightCheck.is_hidden(camera, picked.global_position):
			saw_visible = true
		else:
			saw_hidden = true
	_check(not saw_null, "40 spawn picks all return a point when a hidden candidate exists")
	_check(saw_hidden and not saw_visible, "every picked spawn is hidden at feet, chest and head")
	_check(not saw_spawn5, "Spawn5 is never chosen across 40 draws while its head is in view")
	await _drop(field)

	print("ALL CHECKS PASSED: 0 failure(s)" if _failures == 0 else "CHECKS FAILED: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
