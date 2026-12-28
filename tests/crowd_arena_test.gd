extends SceneTree
## Milestone A1 checks: RVO crowd avoidance (CrowdAgent), per-body avoidance radii, the deterministic
## navigation threading flags, and repeat determinism of enemy positions.
## Run: godot --headless --path . --fixed-fps 60 --script res://tests/crowd_arena_test.gd

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")
const ENEMY := preload("res://scenes/enemy.tscn")
const BRUTE := preload("res://scenes/brute.tscn")
const ALLY := preload("res://scenes/ally_fighter.tscn")

const NORMAL_RADIUS := 0.6
const BRUTE_RADIUS := 0.9
const ALLY_RADIUS := 0.4
## The 3 navigation threading flags Ferrus proved are required for bit-exact avoidance.
const REQUIRED_SYNC_FLAGS: Array[String] = [
	"navigation/world/map_use_async_iterations",
	"navigation/world/region_use_async_iterations",
	"navigation/avoidance/thread_model/avoidance_use_multiple_threads",
]
## Enemies in the crossing crowd.
const CROWD_SIZE := 12
## Half-width of the starting grid (columns) and spacing between neighbours (m).
const GRID_COLUMNS := 4
const GRID_SPACING := 1.3
## Physics ticks the crowd is simulated for (10 s at 60 Hz).
const SIM_TICKS := 600
## Ticks allowed for the navigation map to sync before measuring.
const SETTLE_TICKS := 30
## Repeats of the determinism run.
const DETERMINISM_REPEATS := 3
## Severe overlap: centre distance below this fraction of the two capsule radii summed.
const SEVERE_FRACTION := 0.9
## Required drop in severe overlap pair-frames with avoidance on, versus off.
const MIN_OVERLAP_REDUCTION := 0.9
## Required drop in any-contact overlap pair-frames with avoidance on, versus off.
const MIN_ANY_OVERLAP_REDUCTION := 0.8
## Centre of the open stretch of the route used for the crowd (between the start and Gate1).
const ARENA_Z := -14.0
const STAND_Y := 0.1

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _run() -> void:
	_check_flags()
	await _check_radii()
	var off := await _simulate(false)
	var on := await _simulate(true)
	var off_overlap: int = off.overlap
	var on_overlap: int = on.overlap
	var off_severe: int = off.severe
	var on_severe: int = on.severe
	var reduction := 1.0 - float(on_overlap) / maxf(float(off_overlap), 1.0)
	var severe_reduction := 1.0 - float(on_severe) / maxf(float(off_severe), 1.0)
	print("OVERLAP off: overlap_pf=%d severe_pf=%d max_pen=%.3f | on: overlap_pf=%d severe_pf=%d max_pen=%.3f | reduction=%.1f%% severe_reduction=%.1f%%" % [
		off.overlap, off.severe, off.max_pen, on.overlap, on.severe, on.max_pen, reduction * 100.0, severe_reduction * 100.0])
	_check(off_overlap > 0, "baseline crowd without avoidance overlaps (overlap pair-frames %d)" % off_overlap)
	_check(severe_reduction >= MIN_OVERLAP_REDUCTION, "avoidance cuts severe overlap pair-frames by at least 90%% (%.1f%%)" % (severe_reduction * 100.0))
	_check(reduction >= MIN_ANY_OVERLAP_REDUCTION, "avoidance cuts overlap pair-frames by at least 80%% (%.1f%%)" % (reduction * 100.0))
	var off_moved: float = off.moved
	var on_moved: float = on.moved
	_check(off_moved > 1.0 and on_moved > 1.0, "crowd moved in both modes (off %.1f m, on %.1f m)" % [off.moved, on.moved])

	var hashes: Array[String] = []
	for i in DETERMINISM_REPEATS:
		var run := await _simulate(true)
		hashes.append(run.hash)
	print("DETERMINISM hashes: %s" % ", ".join(hashes))
	var same := true
	for h in hashes:
		same = same and h == hashes[0]
	_check(same, "%d repeated avoidance runs give identical per-tick enemy positions" % DETERMINISM_REPEATS)

	await _check_allies()
	await _check_missed_callback()
	if _failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("CHECKS FAILED: %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _check_flags() -> void:
	for key in REQUIRED_SYNC_FLAGS:
		var present := ProjectSettings.has_setting(key)
		var value: Variant = ProjectSettings.get_setting(key, true)
		var is_false: bool = present and value is bool and value == false
		_check(is_false, "%s is false" % key)


func _agent_of(body: Node) -> NavigationAgent3D:
	return body.get_node("NavigationAgent3D") as NavigationAgent3D


func _check_radii() -> void:
	var field: Node = BATTLEFIELD.instantiate()
	root.add_child(field)
	await physics_frame
	var normal := ENEMY.instantiate() as Enemy
	var brute := BRUTE.instantiate() as Enemy
	var ally := ALLY.instantiate() as AllyFighter
	field.get_node("Enemies").add_child(normal)
	field.get_node("Enemies").add_child(brute)
	field.get_node("Allies").add_child(ally)
	await physics_frame
	await physics_frame
	for pair: Array in [[normal, NORMAL_RADIUS, "normal enemy"], [brute, BRUTE_RADIUS, "brute"], [ally, ALLY_RADIUS, "ally"]]:
		var body: Node = pair[0]
		var want: float = pair[1]
		var agent := _agent_of(body)
		_check(is_equal_approx(agent.radius, want), "%s avoidance radius is %.1f m (got %.2f)" % [pair[2], want, agent.radius])
		_check(agent.avoidance_enabled, "%s has avoidance enabled" % pair[2])
		_check(is_equal_approx(agent.neighbor_distance, CrowdAgent.NEIGHBOR_DISTANCE) and agent.max_neighbors == CrowdAgent.MAX_NEIGHBORS
			and is_equal_approx(agent.time_horizon_agents, CrowdAgent.TIME_HORIZON_AGENTS)
			and is_equal_approx(agent.time_horizon_obstacles, CrowdAgent.TIME_HORIZON_OBSTACLES), "%s uses the tuned RVO preset" % pair[2])
		var shape := (body.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D
		_check(is_equal_approx(shape.radius, want), "%s avoidance radius matches its body capsule (%.2f)" % [pair[2], shape.radius])
	field.queue_free()
	await physics_frame


func _radius_of(body: Node) -> float:
	return ((body.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D).radius


## Runs one crowd simulation. Two groups start on opposite sides and hunt targets past each other,
## so they cross. Returns overlap stats and a hash of per-tick positions.
func _simulate(avoidance: bool) -> Dictionary:
	var field: Node = BATTLEFIELD.instantiate()
	root.add_child(field)
	var director := field.get_node("Director")
	director.set("active", false)
	director.set_physics_process(false)
	for n in field.get_node("Enemies").get_children():
		n.queue_free()
	for n in field.get_node("Allies").get_children():
		n.queue_free()
	var survivor := field.get_node("Survivor") as Node3D
	survivor.set_physics_process(false)
	await physics_frame
	await physics_frame

	var crowd: Array[Enemy] = []
	var starts: Array[Vector3] = []
	var goals: Array[Marker3D] = []
	var rows := CROWD_SIZE / 2 / GRID_COLUMNS
	for i in CROWD_SIZE:
		var side := -1.0 if i < CROWD_SIZE / 2 else 1.0
		var k := i % (CROWD_SIZE / 2)
		var col := float(k % GRID_COLUMNS) - float(GRID_COLUMNS - 1) * 0.5
		var row := float(k / GRID_COLUMNS) - float(rows - 1) * 0.5
		var start := Vector3(col * GRID_SPACING, STAND_Y, ARENA_Z + side * (6.0 + row * GRID_SPACING))
		var goal := Marker3D.new()
		field.add_child(goal)
		goal.global_position = Vector3(col * GRID_SPACING, STAND_Y, ARENA_Z - side * 8.0)
		var e: Enemy = (BRUTE if i % 6 == 5 else ENEMY).instantiate()
		field.get_node("Enemies").add_child(e)
		e.global_position = start
		e.reset_physics_interpolation()
		crowd.append(e)
		starts.append(start)
		goals.append(goal)
	for _s in SETTLE_TICKS:
		await physics_frame
	for i in crowd.size():
		crowd[i].global_position = starts[i]
		crowd[i].crowd_avoidance = avoidance
		crowd[i].hunt(goals[i], 1000.0)

	var overlap := 0
	var severe := 0
	var max_pen := 0.0
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	for _t in SIM_TICKS:
		await physics_frame
		# Let the avoidance callback (same tick, after _physics_process) land before sampling.
		await process_frame
		for i in crowd.size():
			var p := crowd[i].global_position
			hasher.update(("%d:%.6f,%.6f;" % [i, p.x, p.z]).to_utf8_buffer())
			for j in range(i + 1, crowd.size()):
				var q := crowd[j].global_position
				var d := Vector2(p.x - q.x, p.z - q.z).length()
				var touch := _radius_of(crowd[i]) + _radius_of(crowd[j])
				if d < touch:
					overlap += 1
					max_pen = maxf(max_pen, touch - d)
				if d < SEVERE_FRACTION * touch:
					severe += 1
	var moved := 0.0
	for i in crowd.size():
		moved += Vector2(crowd[i].global_position.x - starts[i].x, crowd[i].global_position.z - starts[i].z).length()
	var result := {
		"overlap": overlap, "severe": severe, "max_pen": max_pen, "moved": moved / crowd.size(),
		"hash": hasher.finish().hex_encode(),
	}
	field.queue_free()
	await physics_frame
	await physics_frame
	return result


## Allies in the mixed crowd check.
const ALLY_COUNT := 2
## Ticks the mixed crowd runs (6 s at 60 Hz).
const MIXED_TICKS := 360
## Seconds the allies remember nothing special; hunt memory long enough to cover the run.
const HUNT_MEMORY := 1000.0
## Horizontal speed given to a body when a missed avoidance callback is simulated (m/s).
const MISSED_SPEED := 3.0
## Minimum horizontal distance a flushed missed tick must cover (m).
const MIN_FLUSH_DISTANCE := 0.01


func _check_allies() -> void:
	var field: Node = BATTLEFIELD.instantiate()
	root.add_child(field)
	var director := field.get_node("Director")
	director.set("active", false)
	director.set_physics_process(false)
	for n in field.get_node("Enemies").get_children():
		n.queue_free()
	var survivor := field.get_node("Survivor") as Node3D
	survivor.set_physics_process(false)
	var allies: Array[AllyFighter] = []
	for n in field.get_node("Allies").get_children():
		allies.append(n as AllyFighter)
	await physics_frame
	await physics_frame
	# Send the survivor down the route so both allies follow it through the enemies.
	survivor.global_position = Vector3(0.0, STAND_Y, ARENA_Z - 16.0)
	var enemies: Array[Enemy] = []
	for i in CROWD_SIZE:
		var side := -1.0 if i < CROWD_SIZE / 2 else 1.0
		var k := i % (CROWD_SIZE / 2)
		var col := float(k % GRID_COLUMNS) - float(GRID_COLUMNS - 1) * 0.5
		var e: Enemy = (BRUTE if i % 6 == 5 else ENEMY).instantiate()
		field.get_node("Enemies").add_child(e)
		e.global_position = Vector3(col * GRID_SPACING + side * 0.6, STAND_Y, ARENA_Z + side * 3.0)
		e.reset_physics_interpolation()
		enemies.append(e)
	for _s in SETTLE_TICKS:
		await physics_frame
	for e in enemies:
		e.hunt(survivor, HUNT_MEMORY)
	var ally_start: Array[Vector3] = []
	for a in allies:
		ally_start.append(a.global_position)

	var ally_enemy_pf := 0
	var ally_ally_pf := 0
	var bodies: Array[Node3D] = []
	for e in enemies:
		bodies.append(e)
	for a in allies:
		bodies.append(a)
	for _t in MIXED_TICKS:
		await physics_frame
		await process_frame
		for a in allies:
			for e in enemies:
				if _xz_distance(a, e) < _radius_of(a) + _radius_of(e):
					ally_enemy_pf += 1
		if allies.size() >= ALLY_COUNT and _xz_distance(allies[0], allies[1]) < _radius_of(allies[0]) + _radius_of(allies[1]):
			ally_ally_pf += 1
	var ally_moved := 0.0
	for i in allies.size():
		ally_moved += _xz_distance_to(allies[i], ally_start[i])
	print("ALLIES count=%d moved_total=%.2f m ally_enemy_overlap_pf=%d ally_ally_overlap_pf=%d" % [allies.size(), ally_moved, ally_enemy_pf, ally_ally_pf])
	_check(allies.size() == ALLY_COUNT, "mixed crowd has %d allies (got %d)" % [ALLY_COUNT, allies.size()])
	_check(ally_moved > 1.0, "allies moved while avoiding the crowd (%.2f m total)" % ally_moved)
	var following_avoid := true
	for a in allies:
		following_avoid = following_avoid and _agent_of(a).avoidance_enabled
	_check(following_avoid, "moving allies keep avoidance enabled")

	# Down one ally: it must leave avoidance and keep ticking on the direct path.
	var downed := allies[0]
	var health := downed.get_node("Health") as Health
	health.apply_damage(health.max_health)
	await physics_frame
	await physics_frame
	await process_frame
	var down_pos := downed.global_position
	var down_y := downed.global_position.y
	for _t in SETTLE_TICKS:
		await physics_frame
		await process_frame
	print("DOWNED state=%s avoidance=%s pending=%s dy=%.4f" % [downed.get_state_name(), _agent_of(downed).avoidance_enabled, downed._crowd.is_pending(), downed.global_position.y - down_y])
	_check(downed.state == AllyFighter.State.DOWNED, "ally enters DOWNED after losing all health")
	_check(not _agent_of(downed).avoidance_enabled, "DOWNED ally disables avoidance")
	_check(not downed._crowd.is_pending(), "DOWNED ally has no unanswered avoidance submit")
	_check(absf(downed.global_position.y - down_y) < 0.05 and downed.global_position.y > -1.0, "DOWNED ally stays on the floor (direct path still moves it)")
	_check(_xz_distance_to(downed, down_pos) < 0.5, "DOWNED ally stays in place horizontally")
	field.queue_free()
	await physics_frame
	await physics_frame


func _xz_distance(a: Node3D, b: Node3D) -> float:
	return Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()


func _xz_distance_to(a: Node3D, p: Vector3) -> float:
	return Vector2(a.global_position.x - p.x, a.global_position.z - p.z).length()


## Simulates a missed velocity_computed callback on one enemy and one ally: the avoidance result
## is dropped for one tick, and the next physics tick must flush the move and clear the flag.
func _check_missed_callback() -> void:
	var field: Node = BATTLEFIELD.instantiate()
	root.add_child(field)
	var director := field.get_node("Director")
	director.set("active", false)
	director.set_physics_process(false)
	for n in field.get_node("Enemies").get_children():
		n.queue_free()
	var enemy := ENEMY.instantiate() as Enemy
	field.get_node("Enemies").add_child(enemy)
	enemy.global_position = Vector3(0.0, STAND_Y, ARENA_Z)
	var ally := field.get_node("Allies/Ally1") as AllyFighter
	await physics_frame
	for _s in SETTLE_TICKS:
		await physics_frame
	await _check_missed_for(enemy, enemy._crowd, "enemy")
	await _check_missed_for(ally, ally._crowd, "ally")
	field.queue_free()
	await physics_frame
	await physics_frame


func _check_missed_for(body: CharacterBody3D, crowd: CrowdAgent, label: String) -> void:
	var agent := _agent_of(body)
	# Stop the callback from reaching CrowdAgent, so the submit stays unanswered.
	agent.velocity_computed.disconnect(crowd._on_velocity_computed)
	body.set_physics_process(false)
	var before := body.global_position
	crowd.submit(Vector3(MISSED_SPEED, 0.0, 0.0))
	await physics_frame
	await process_frame
	var stuck := _xz_distance_to(body, before)
	_check(crowd.is_pending(), "%s: dropped avoidance callback leaves the submit pending" % label)
	_check(stuck < MIN_FLUSH_DISTANCE, "%s: body did not move on the tick whose callback was dropped (%.4f m)" % [label, stuck])
	# Keep avoidance off for the recovery tick so it cannot submit again; the flush must clear the flag.
	body.set("crowd_avoidance", false)
	body.set_physics_process(true)
	await physics_frame
	await process_frame
	var flushed := _xz_distance_to(body, before)
	var cleared := not crowd.is_pending()
	print("MISSED %s stuck=%.4f m after_flush=%.4f m pending_after_flush=%s" % [label, stuck, flushed, crowd.is_pending()])
	_check(flushed >= MIN_FLUSH_DISTANCE, "%s: next physics tick flushed the missed move (%.4f m)" % [label, flushed])
	_check(cleared, "%s: flush cleared the pending flag" % label)
	body.set("crowd_avoidance", true)
	agent.velocity_computed.connect(crowd._on_velocity_computed)
	await physics_frame
	await process_frame
	_check(not crowd.is_pending() and agent.avoidance_enabled, "%s: avoidance answers again on later ticks" % label)
