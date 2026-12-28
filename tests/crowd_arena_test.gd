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
