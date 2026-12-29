extends SceneTree
## Opt-in headless enemy-count scaling bench. Not used by default CI.
## Args after `--`:
##   --enemies=N          alive enemies to hold (default 5)
##   --warmup=N           physics frames discarded (default 60)
##   --frames=N           measured physics frames (default 180)
##   --ablate=none|enemy|nav|ally|director|noise|collision
##   --seed=N
## Prints one PERF json line.
##
## Measures CPU sim / nav / physics only. Headless has no real GPU present.

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
## Enemies are placed on rings around the survivor: radius RING_BASE_RADIUS + (i % RING_COUNT) * RING_RADIUS_STEP,
## shifted RING_AHEAD metres down the route (-Z).
const RING_BASE_RADIUS := 8.0
const RING_RADIUS_STEP := 1.4
const RING_COUNT := 5
const RING_AHEAD := 6.0
const ENEMY_SPAWN_HEIGHT := 0.1

var enemy_count := 5
var warmup_frames := 60
var measure_frames := 180
var ablate := "none"
var seed_value := 1


func _arg(name: String, default: String) -> String:
	var found := default
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			found = a.substr(name.length() + 3)
	return found


func _initialize() -> void:
	enemy_count = int(_arg("enemies", "5"))
	warmup_frames = int(_arg("warmup", "60"))
	measure_frames = int(_arg("frames", "180"))
	ablate = _arg("ablate", "none")
	seed_value = int(_arg("seed", "1"))
	seed(seed_value)
	_run()


func _alive_enemies() -> Array[Enemy]:
	var out: Array[Enemy] = []
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		if e != null and not e.is_dead():
			out.append(e)
	return out


func _disable_nav_agents(root_node: Node) -> void:
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is NavigationAgent3D:
			var agent := n as NavigationAgent3D
			agent.avoidance_enabled = false
			agent.process_mode = Node.PROCESS_MODE_DISABLED
		for c in n.get_children():
			stack.append(c)


func _apply_ablation(field: Node) -> void:
	match ablate:
		"none":
			pass
		"enemy":
			for e in _alive_enemies():
				e.set_physics_process(false)
				e.set_process(false)
		"nav":
			_disable_nav_agents(field)
		"ally":
			for n in field.get_node("Allies").get_children():
				var ally := n as AllyFighter
				if ally != null:
					ally.set_physics_process(false)
					ally.set_process(false)
		"director":
			var director := field.get_node("Director") as Director
			director.active = false
			director.set_physics_process(false)
		"noise":
			for e in _alive_enemies():
				e.hearing_multiplier = 0.0
		"collision":
			for e in _alive_enemies():
				e.collision_layer = 0
				e.collision_mask = 0
		_:
			push_error("unknown --ablate=%s" % ablate)
			quit(2)


func _place_enemies(field: Node, survivor: Node3D) -> void:
	var container := field.get_node("Enemies") as Node3D
	# Remove scene-placed enemies so the alive count is exactly --enemies.
	for child in container.get_children():
		container.remove_child(child)
		child.free()
	var origin := survivor.global_position
	for i in enemy_count:
		var enemy := ENEMY_SCENE.instantiate() as Enemy
		container.add_child(enemy)
		# Ring around the survivor so bodies stay active without stacking on one point.
		var angle := TAU * float(i) / float(maxi(enemy_count, 1))
		var radius := RING_BASE_RADIUS + float(i % RING_COUNT) * RING_RADIUS_STEP
		enemy.global_position = origin + Vector3(cos(angle) * radius, ENEMY_SPAWN_HEIGHT, sin(angle) * radius - RING_AHEAD)
		enemy.hearing_multiplier = 1.0


func _percentile(sorted_vals: Array[float], p: float) -> float:
	if sorted_vals.is_empty():
		return -1.0
	var idx := roundi(float(sorted_vals.size() - 1) * p)
	idx = clampi(idx, 0, sorted_vals.size() - 1)
	return sorted_vals[idx]


func _monitor_int(monitor: Performance.Monitor) -> int:
	return int(Performance.get_monitor(monitor))


func _run() -> void:
	var field: Node = BATTLEFIELD.instantiate()
	# The director draws from its own RNG; pass the bench seed before it enters the tree.
	var bench_director := field.get_node_or_null("Director") as Director
	if bench_director != null:
		bench_director.spawn_seed = seed_value if seed_value != 0 else 1
	root.add_child(field)
	# SceneTree._initialize runs before nodes are inside the tree; wait a frame
	# before reading global transforms (same pattern as tests/playthrough.gd).
	await physics_frame
	NavigationServer3D.map_set_use_async_iterations(root.get_world_3d().navigation_map, false)
	var region := (field as Battlefield).navigation_region
	NavigationServer3D.region_set_use_async_iterations(region.get_rid(), false)

	# Wait until a start-to-goal path exists. Playthrough uses the same path check
	# after a few physics frames; the bake signal can be missed if it fires in _ready.
	var survivor_probe := field.get_node("Survivor") as Node3D
	var goal_probe := (field.get_node("SafeRoom") as Node3D).global_position
	var bake_wait := 0
	var path_ready := false
	while bake_wait < 180:
		await physics_frame
		bake_wait += 1
		var nav_path := NavigationServer3D.map_get_path(
				survivor_probe.get_world_3d().navigation_map,
				survivor_probe.global_position,
				goal_probe,
				true)
		if nav_path.size() > 1:
			path_ready = true
			break
	if not path_ready:
		push_error("No navigation path after bake wait; async nav or bake failed.")
		quit(1)
		return

	var survivor := field.get_node("Survivor") as Node3D
	var director := field.get_node("Director") as Director
	director.active = false
	director.adaptive = false
	# Keep gates from adding extra enemies during the timed window.
	for node in get_nodes_in_group(Gate.GROUP):
		var gate := node as Gate
		gate.armed = false
		gate.active = false

	_place_enemies(field, survivor)
	# Hold the alive count still: allies otherwise shoot spawned enemies down
	# during the timed window, which would mix N with combat attrition.
	_make_invulnerable(field)
	# Let spawned bodies enter the tree and acquire the nav map.
	for i in 10:
		await physics_frame

	_apply_ablation(field)

	var alive_before := _alive_enemies().size()
	var node_count_before := _monitor_int(Performance.OBJECT_NODE_COUNT)
	var orphan_before := _monitor_int(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var static_before := int(OS.get_static_memory_usage())
	var peak_static := int(OS.get_static_memory_peak_usage())

	for i in warmup_frames:
		await physics_frame

	var samples: Array[float] = []
	var wall_start := Time.get_ticks_usec()
	var last := wall_start
	for i in measure_frames:
		await physics_frame
		var now := Time.get_ticks_usec()
		samples.append(float(now - last) / 1000.0)
		last = now
		peak_static = maxi(peak_static, int(OS.get_static_memory_peak_usage()))
	var wall_ms := float(Time.get_ticks_usec() - wall_start) / 1000.0

	# TIME_* monitors update about once per real second. The timed window is
	# usually well under 1 s, so wait until they refresh, then sample them.
	var monitor_wait_start := Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - monitor_wait_start) / 1000000.0 < 1.15:
		await physics_frame
	var phys_monitor: Array[float] = []
	var nav_monitor: Array[float] = []
	var process_monitor: Array[float] = []
	for i in 30:
		await physics_frame
		phys_monitor.append(float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
		nav_monitor.append(float(Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS)) * 1000.0)
		process_monitor.append(float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0)

	samples.sort()
	phys_monitor.sort()
	nav_monitor.sort()
	process_monitor.sort()

	var alive_after := _alive_enemies().size()
	var frame_max := -1.0
	var frame_min := -1.0
	if not samples.is_empty():
		frame_min = samples[0]
		frame_max = samples[samples.size() - 1]
	var payload := {
		"enemies_requested": enemy_count,
		"enemies_alive_before": alive_before,
		"enemies_alive_after": alive_after,
		"ablate": ablate,
		"seed": seed_value,
		"warmup_frames": warmup_frames,
		"measure_frames": measure_frames,
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"bake_wait_frames": bake_wait,
		"wall_ms": wall_ms,
		"frame_ms_median": _percentile(samples, 0.50),
		"frame_ms_p95": _percentile(samples, 0.95),
		"frame_ms_p99": _percentile(samples, 0.99),
		"frame_ms_max": frame_max,
		"frame_ms_min": frame_min,
		"frame_ms_mean": _mean(samples),
		"physics_monitor_ms_median": _percentile(phys_monitor, 0.50),
		"physics_monitor_ms_p95": _percentile(phys_monitor, 0.95),
		"navigation_monitor_ms_median": _percentile(nav_monitor, 0.50),
		"navigation_monitor_ms_p95": _percentile(nav_monitor, 0.95),
		"process_monitor_ms_median": _percentile(process_monitor, 0.50),
		"process_monitor_ms_p95": _percentile(process_monitor, 0.95),
		"object_node_count": _monitor_int(Performance.OBJECT_NODE_COUNT),
		"object_orphan_node_count": _monitor_int(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"object_node_count_before": node_count_before,
		"object_orphan_before": orphan_before,
		"static_memory_bytes": int(OS.get_static_memory_usage()),
		"static_memory_peak_bytes": peak_static,
		"static_memory_before_bytes": static_before,
		"physics_3d_active_objects": _monitor_int(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		"physics_3d_collision_pairs": _monitor_int(Performance.PHYSICS_3D_COLLISION_PAIRS),
		"physics_3d_island_count": _monitor_int(Performance.PHYSICS_3D_ISLAND_COUNT),
		"navigation_agent_count": _count_nav_agents(field),
		"headless": true,
		"measures": "CPU simulation, navigation, and physics wall time; not GPU rendering",
	}
	print("PERF " + JSON.stringify(payload))
	quit()


func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return -1.0
	var s := 0.0
	for v in values:
		s += v
	return s / float(values.size())


func _make_invulnerable(field: Node) -> void:
	var survivor := field.get_node("Survivor") as Survivor
	if survivor != null and survivor.health != null:
		survivor.health.invulnerable = true
	for n in field.get_node("Allies").get_children():
		var ally := n as AllyFighter
		if ally != null and ally.health != null:
			ally.health.invulnerable = true
	for e in _alive_enemies():
		if e.health != null:
			e.health.invulnerable = true


func _count_nav_agents(root_node: Node) -> int:
	var n := 0
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is NavigationAgent3D:
			n += 1
		for c in node.get_children():
			stack.append(c)
	return n
