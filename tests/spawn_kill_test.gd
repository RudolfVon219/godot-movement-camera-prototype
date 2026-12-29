extends SceneTree
## Milestone A3 checks: Spawn3 sits clear of Gate1WallR on the approach side, spawns from it land
## on the navmesh and reach the survivor, and enemies and allies that fall below kill_height are
## handled (enemy dies through its normal death path, ally returns to its leader or spawn point).
## Run: godot --headless --path . --script res://tests/spawn_kill_test.gd

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")
const ENEMY := preload("res://scenes/enemy.tscn")
const BRUTE := preload("res://scenes/brute.tscn")

## Expected Spawn3 position after the move off Gate1WallR.
const SPAWN3_EXPECTED := Vector3(6.0, 0.1, -42.5)
## Brute body capsule, the largest body that spawns at a marker.
const BRUTE_RADIUS := 0.9
const BRUTE_HEIGHT := 3.3
## Stand height of markers.
const STAND_Y := 0.1
## Seconds allowed for the navigation map to finish its first sync.
const NAV_READY_SECONDS := 3.0
## Seconds a spawned enemy gets to close in on the survivor.
const APPROACH_SECONDS := 6.0
## How much closer to the survivor the spawned enemy must get (m).
const MIN_APPROACH_GAIN := 3.0
## Closest point on the navmesh may sit this far from the marker (m).
const NAVMESH_TOLERANCE := 0.5
## Height to drop a body to, below kill_height.
const FALL_Y := -30.0
## Ticks allowed for the kill-height handling after a drop.
const RECOVER_TICKS := 2
## Ally counts as back near its leader within this distance (m).
const NEAR_LEADER := 2.0
## A recovered ally should not land on top of its leader; it comes back about 1 m behind (m).
const MIN_BEHIND := 0.5
## Repeats of the determinism run.
const DETERMINISM_REPEATS := 3
## Ticks per second assumed for fixed-step waits.
const TICKS_PER_SECOND := 60.0
## Survivor stands here while Spawn3 is tested.
const SURVIVOR_SPOT := Vector3(0.0, STAND_Y, -24.0)
## Director spawn window (m): the approach-test survivor must stand inside it from Spawn3.
const SPAWN_WINDOW_MIN := 14.0
const SPAWN_WINDOW_MAX := 50.0
## Expected number of spawn markers plus gate closets.
const EXPECTED_MARKERS := 17
## Path end may stop this far from the target (m).
const PATH_END_TOLERANCE := 1.0
## Seconds a leader is held in the air to stand in for a mid-jump leader.
const AIRBORNE_SECONDS := 0.6
## Upward and sideways speed given to the leader to put it mid-jump (m/s).
const JUMP_UP_SPEED := 6.0
const JUMP_SIDE_SPEED := 4.0
## Later ticks watched for a second death or a corpse that keeps falling.
const LATER_TICKS_SECONDS := 1.0
## Ticks a corpse with corpse_time 0 gets to be removed after dropping out.
const CORPSE_REMOVE_TICKS := 3

var _failures := 0


class Field:
	var node: Node3D
	var survivor: Survivor
	var director: Director


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _ticks(seconds: float) -> int:
	return roundi(seconds * TICKS_PER_SECOND)


func _run() -> void:
	await _check_spawn_clearance()
	var hashes: Array[String] = []
	for i in DETERMINISM_REPEATS:
		hashes.append(await _check_spawn3_reaches_survivor(i == 0))
	print("DETERMINISM hashes: %s" % ", ".join(hashes))
	var same := true
	for h in hashes:
		same = same and h == hashes[0]
	_check(same, "%d repeated Spawn3 approaches give identical per-tick positions" % DETERMINISM_REPEATS)
	await _check_enemy_kill_height(false)
	await _check_enemy_kill_height(true)
	await _check_corpse_time_zero()
	await _check_ally_kill_height()
	await _check_ally_spawn_fallback()
	await _check_ally_midjump_leader()
	await _check_downed_ally_fall()
	await _check_lazy_spawn_capture()
	if _failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("CHECKS FAILED: %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _load() -> Field:
	var f := Field.new()
	f.node = BATTLEFIELD.instantiate()
	root.add_child(f.node)
	f.director = f.node.get_node("Director")
	f.director.set("active", false)
	f.director.set_physics_process(false)
	for n in f.node.get_node("Enemies").get_children():
		n.queue_free()
	f.survivor = f.node.get_node("Survivor") as Survivor
	for a in f.node.get_node("Allies").get_children():
		(a as AllyFighter).set_physics_process(false)
	await physics_frame
	await physics_frame
	return f


func _unload(f: Field) -> void:
	f.node.queue_free()
	await physics_frame
	await physics_frame


func _place(body: Node3D, pos: Vector3) -> void:
	body.global_position = pos
	if body is CharacterBody3D:
		(body as CharacterBody3D).velocity = Vector3.ZERO
	body.reset_physics_interpolation()


func _wait_nav(f: Field) -> bool:
	var map := f.node.get_world_3d().navigation_map
	for _t in _ticks(NAV_READY_SECONDS):
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			return true
		await physics_frame
	return NavigationServer3D.map_get_iteration_id(map) > 0


## A-T8: every spawn marker and gate closet fits a brute capsule without touching world geometry.
func _check_spawn_clearance() -> void:
	var f := await _load()
	var spawn3 := f.node.get_node("SpawnPoints/Spawn3") as Node3D
	_check(spawn3.global_position.is_equal_approx(SPAWN3_EXPECTED),
			"Spawn3 is at %s (got %s)" % [SPAWN3_EXPECTED, spawn3.global_position])
	var markers: Array[Node3D] = []
	for c in f.node.get_node("SpawnPoints").get_children():
		markers.append(c as Node3D)
	for gate in f.node.get_node("Gates").get_children():
		var closets := gate.get_node_or_null("Closets")
		if closets != null:
			for c in closets.get_children():
				markers.append(c as Node3D)
	var shape := CapsuleShape3D.new()
	shape.radius = BRUTE_RADIUS
	shape.height = BRUTE_HEIGHT
	var space := f.node.get_world_3d().direct_space_state
	var blocked: Array[String] = []
	for m in markers:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = shape
		q.collision_mask = Layers.WORLD
		q.transform = Transform3D(Basis(), m.global_position + Vector3(0.0, BRUTE_HEIGHT * 0.5, 0.0))
		var hits := space.intersect_shape(q, 4)
		if not hits.is_empty():
			var names: Array[String] = []
			for h in hits:
				var collider: Node = h["collider"]
				names.append(str(collider.name))
			blocked.append("%s(%s)" % [m.name, ",".join(names)])
	print("CLEARANCE markers=%d blocked=%s" % [markers.size(), blocked])
	_check(markers.size() == EXPECTED_MARKERS, "checked all %d spawn markers and closets (got %d)" % [EXPECTED_MARKERS, markers.size()])
	_check(blocked.is_empty(), "no spawn marker or closet overlaps world geometry with a brute capsule (%s)" % ("none" if blocked.is_empty() else ", ".join(blocked)))
	await _unload(f)


func _spawn_at(f: Field, scene: PackedScene, pos: Vector3) -> Enemy:
	var e := scene.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, pos)
	return e


## Spawn3 lands on the navmesh and an enemy spawned there walks toward the survivor.
func _check_spawn3_reaches_survivor(report: bool) -> String:
	var f := await _load()
	var nav_ok := await _wait_nav(f)
	if report:
		_check(nav_ok, "navigation map is ready")
	f.survivor.set_physics_process(false)
	_place(f.survivor, SURVIVOR_SPOT)
	var spawn3 := (f.node.get_node("SpawnPoints/Spawn3") as Node3D).global_position
	var map := f.node.get_world_3d().navigation_map
	var closest := NavigationServer3D.map_get_closest_point(map, spawn3)
	var flat := Vector2(closest.x - spawn3.x, closest.z - spawn3.z).length()
	var path := NavigationServer3D.map_get_path(map, spawn3, f.survivor.global_position, true)
	if report:
		print("SPAWN3 navmesh_offset=%.3f path_points=%d" % [flat, path.size()])
		_check(flat <= NAVMESH_TOLERANCE, "Spawn3 lies on the navmesh (closest point %.2f m away)" % flat)
		_check(path.size() >= 2, "a navmesh path runs from Spawn3 to the survivor (%d points)" % path.size())
		var path_end := INF
		if not path.is_empty():
			var last: Vector3 = path[path.size() - 1]
			path_end = Vector2(last.x - f.survivor.global_position.x, last.z - f.survivor.global_position.z).length()
		print("SPAWN3 path_end_to_survivor=%.3f" % path_end)
		_check(path_end <= PATH_END_TOLERANCE, "the path from Spawn3 ends at the survivor (%.2f m away)" % path_end)
		var window := Vector2(spawn3.x - f.survivor.global_position.x, spawn3.z - f.survivor.global_position.z).length()
		print("SPAWN3 survivor_distance=%.2f" % window)
		_check(window >= SPAWN_WINDOW_MIN and window <= SPAWN_WINDOW_MAX,
				"the survivor stands inside the director's %.0f-%.0f m spawn window from Spawn3 (%.2f m)" % [SPAWN_WINDOW_MIN, SPAWN_WINDOW_MAX, window])
	var e := _spawn_at(f, ENEMY, spawn3)
	e.hunt(f.survivor)
	var start := Vector2(e.global_position.x - f.survivor.global_position.x, e.global_position.z - f.survivor.global_position.z).length()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var lowest := e.global_position.y
	for _t in _ticks(APPROACH_SECONDS):
		await physics_frame
		lowest = minf(lowest, e.global_position.y)
		ctx.update(("%v;" % e.global_position).to_utf8_buffer())
	var end := Vector2(e.global_position.x - f.survivor.global_position.x, e.global_position.z - f.survivor.global_position.z).length()
	if report:
		print("SPAWN3 approach start=%.2f end=%.2f lowest_y=%.2f" % [start, end, lowest])
		_check(start - end >= MIN_APPROACH_GAIN, "enemy spawned at Spawn3 closes in on the survivor (%.2f m -> %.2f m)" % [start, end])
		_check(lowest > -1.0 and not e.is_dead(), "enemy spawned at Spawn3 stays on the floor and alive")
	var digest := ctx.finish().hex_encode()
	await _unload(f)
	return digest


## A-T9 (enemy): dropped below kill_height, the enemy dies, stops counting as alive, and its
## corpse is removed at once instead of falling forever. died fires once.
func _check_enemy_kill_height(brute: bool) -> void:
	var f := await _load()
	await _wait_nav(f)
	var label := "brute" if brute else "enemy"
	var e := _spawn_at(f, BRUTE if brute else ENEMY, Vector3(0.0, STAND_Y, -36.0))
	await physics_frame
	await physics_frame
	var deaths: Array[int] = [0]
	e.health.died.connect(func() -> void: deaths[0] += 1)
	var before: int = f.director.alive_enemy_count()
	_check(e.kill_height == -25.0, "%s kill_height defaults to -25.0" % label)
	_place(e, Vector3(0.0, FALL_Y, -36.0))
	var gone_ticks := -1
	for i in _ticks(LATER_TICKS_SECONDS):
		await physics_frame
		if not is_instance_valid(e) or e.is_queued_for_deletion():
			gone_ticks = i + 1
			break
	var after: int = f.director.alive_enemy_count()
	print("KILLHEIGHT %s removed_after_ticks=%d died_count=%d alive %d -> %d" % [label, gone_ticks, deaths[0], before, after])
	_check(deaths[0] == 1, "%s below kill_height dies through the normal death path (died fired %d time)" % [label, deaths[0]])
	_check(after == before - 1, "%s below kill_height drops the alive count (%d -> %d)" % [label, before, after])
	_check(gone_ticks >= 1 and gone_ticks <= RECOVER_TICKS, "%s that fell below kill_height is removed at once, not left falling (tick %d)" % [label, gone_ticks])
	_check(deaths[0] == 1, "%s fires died only once across later ticks" % label)
	await _unload(f)


## A corpse with corpse_time 0 stays forever; if it drops below kill_height it is removed.
func _check_corpse_time_zero() -> void:
	var f := await _load()
	await _wait_nav(f)
	var e := _spawn_at(f, ENEMY, Vector3(0.0, STAND_Y, -36.0))
	e.corpse_time = 0.0
	await physics_frame
	await physics_frame
	e.health.apply_damage(e.health.current)
	await physics_frame
	_check(is_instance_valid(e) and e.is_dead() and not e.is_queued_for_deletion(), "corpse_time 0: enemy killed on the floor stays as a corpse")
	_place(e, Vector3(0.0, FALL_Y, -36.0))
	var removed := false
	for _i in CORPSE_REMOVE_TICKS:
		await physics_frame
		if not is_instance_valid(e) or e.is_queued_for_deletion():
			removed = true
			break
	print("CORPSE0 removed=%s" % str(removed))
	_check(removed, "corpse_time 0: corpse that drops below kill_height is removed")
	await _unload(f)


func _drop(body: Node3D) -> void:
	_place(body, Vector3(body.global_position.x, FALL_Y, body.global_position.z))


func _ally_setup() -> Array:
	var f := await _load()
	await _wait_nav(f)
	var ally := f.node.get_node("Allies").get_child(0) as AllyFighter
	ally.set_physics_process(true)
	_place(f.survivor, SURVIVOR_SPOT)
	for _t in _ticks(0.5):
		await physics_frame
	return [f, ally]


## A-T9 (ally): dropped below kill_height, the ally comes back behind its leader within a tick,
## keeping state and health.
func _check_ally_kill_height() -> void:
	var setup := await _ally_setup()
	var f: Field = setup[0]
	var ally: AllyFighter = setup[1]
	_check(ally.kill_height == -25.0, "ally kill_height defaults to -25.0")
	var state_before := ally.state
	var health_before: float = ally.health.current
	_drop(ally)
	var ticks := 0
	var dist := INF
	for _t in RECOVER_TICKS:
		await physics_frame
		ticks += 1
		dist = ally.global_position.distance_to(f.survivor.global_position)
		if ally.global_position.y > -1.0:
			break
	print("KILLHEIGHT ally dist_to_leader=%.2f y=%.2f ticks=%d vel=%v" % [dist, ally.global_position.y, ticks, ally.velocity])
	_check(dist <= NEAR_LEADER and dist >= MIN_BEHIND and ally.global_position.y > -1.0,
			"ally below kill_height is back near its leader, about 1 m behind, within %d ticks (%.2f m)" % [RECOVER_TICKS, dist])
	_check(ally.is_on_floor() or ally.global_position.y < 1.0, "recovered ally is on solid ground")
	_check(ally.state == state_before and is_equal_approx(ally.health.current, health_before), "fallen ally keeps its state and health")
	await _unload(f)


## Leader also below kill height, or missing: the ally goes back to where it spawned.
func _check_ally_spawn_fallback() -> void:
	var setup := await _ally_setup()
	var f: Field = setup[0]
	var ally: AllyFighter = setup[1]
	var spawn: Vector3 = ally.get("_spawn_transform").origin
	# Physics off so the survivor does not respawn itself before the ally checks.
	f.survivor.set_physics_process(false)
	f.survivor.global_position = Vector3(SURVIVOR_SPOT.x, FALL_Y, SURVIVOR_SPOT.z)
	_drop(ally)
	await physics_frame
	var back := ally.global_position.distance_to(spawn)
	print("KILLHEIGHT ally_leader_fallen dist_to_spawn=%.2f" % back)
	_check(back <= NEAR_LEADER and ally.global_position.y > -1.0, "ally below kill_height with its leader fallen returns to its spawn point (%.2f m)" % back)

	ally.leader = null
	_drop(ally)
	await physics_frame
	back = ally.global_position.distance_to(spawn)
	print("KILLHEIGHT ally_no_leader dist_to_spawn=%.2f" % back)
	_check(back <= NEAR_LEADER and ally.global_position.y > -1.0, "ally below kill_height with no leader returns to its spawn point (%.2f m)" % back)

	# A stored spawn point below kill_height is never used: no teleport loop.
	var bad: Transform3D = ally.get("_spawn_transform")
	bad.origin.y = FALL_Y
	ally.set("_spawn_transform", bad)
	_drop(ally)
	var stayed_below := 0
	for _i in _ticks(LATER_TICKS_SECONDS):
		await physics_frame
		if ally.global_position.y < ally.kill_height and is_equal_approx(ally.global_position.y, FALL_Y):
			stayed_below += 1
	print("KILLHEIGHT ally_bad_spawn y=%.2f teleports_to_bad_spawn=%d" % [ally.global_position.y, stayed_below])
	_check(stayed_below == 0, "ally never returns to a stored spawn point below kill_height")
	await _unload(f)


## Leader mid-jump: the ally comes back to where the leader last stood, not to the airborne spot.
func _check_ally_midjump_leader() -> void:
	var setup := await _ally_setup()
	var f: Field = setup[0]
	var ally: AllyFighter = setup[1]
	var grounded := f.survivor.global_position
	# Real jump, drifting sideways, so the airborne spot differs from the last grounded spot.
	f.survivor.velocity = Vector3(JUMP_SIDE_SPEED, JUMP_UP_SPEED, 0.0)
	var airborne := false
	for _t in _ticks(AIRBORNE_SECONDS):
		await physics_frame
		if not f.survivor.is_on_floor() and f.survivor.global_position.y > grounded.y + 0.3:
			airborne = true
			# Hold the leader in the air, still drifting, like a long jump over a gap.
			f.survivor.velocity.y = JUMP_UP_SPEED * 0.5
			if Vector2(f.survivor.global_position.x - grounded.x, f.survivor.global_position.z - grounded.z).length() > MIN_BEHIND * 3.0:
				break
	var drift := Vector2(f.survivor.global_position.x - grounded.x, f.survivor.global_position.z - grounded.z).length()
	print("MIDJUMP airborne=%s leader_y=%.2f drift=%.2f" % [airborne, f.survivor.global_position.y, drift])
	_check(airborne and drift > MIN_BEHIND, "leader is mid-jump and away from where it took off (drift %.2f m)" % drift)
	var air_xz := Vector2(f.survivor.global_position.x, f.survivor.global_position.z)
	_drop(ally)
	await physics_frame
	var to_ground := Vector2(ally.global_position.x - grounded.x, ally.global_position.z - grounded.z).length()
	print("KILLHEIGHT ally_midjump dist_to_grounded=%.2f y=%.2f leader_y=%.2f" % [to_ground, ally.global_position.y, f.survivor.global_position.y])
	_check(ally.global_position.y < grounded.y + 1.0 and ally.global_position.y > grounded.y - 1.0,
			"ally whose leader is mid-jump comes back at ground height (y %.2f)" % ally.global_position.y)
	_check(to_ground <= NEAR_LEADER, "ally whose leader is mid-jump comes back near the leader's last grounded spot (%.2f m)" % to_ground)
	var to_air := Vector2(ally.global_position.x - air_xz.x, ally.global_position.z - air_xz.y).length()
	_check(to_air > to_ground, "ally does not come back under the leader's airborne spot (%.2f m from it)" % to_air)
	await _unload(f)


## A DOWNED ally that falls comes back and stays DOWNED with its health.
func _check_downed_ally_fall() -> void:
	var setup := await _ally_setup()
	var f: Field = setup[0]
	var ally: AllyFighter = setup[1]
	ally.health.apply_damage(ally.health.current)
	await physics_frame
	_check(ally.state == AllyFighter.State.DOWNED, "ally is DOWNED before the fall")
	var health_before: float = ally.health.current
	_drop(ally)
	await physics_frame
	var dist := ally.global_position.distance_to(f.survivor.global_position)
	print("KILLHEIGHT downed_ally dist_to_leader=%.2f y=%.2f state=%s" % [dist, ally.global_position.y, AllyFighter.State.keys()[ally.state]])
	_check(dist <= NEAR_LEADER and ally.global_position.y > -1.0, "DOWNED ally below kill_height is back near its leader (%.2f m)" % dist)
	_check(ally.state == AllyFighter.State.DOWNED and is_equal_approx(ally.health.current, health_before), "fallen DOWNED ally stays DOWNED with its health")
	await _unload(f)


## An ally placed after add_child stores that placement as its spawn point.
func _check_lazy_spawn_capture() -> void:
	var f := await _load()
	await _wait_nav(f)
	var template := f.node.get_node("Allies").get_child(0) as AllyFighter
	var ally_scene: PackedScene = load("res://scenes/ally_fighter.tscn")
	var ally := ally_scene.instantiate() as AllyFighter
	f.node.get_node("Allies").add_child(ally)
	var placed := Vector3(-3.0, STAND_Y, -20.0)
	ally.global_position = placed
	ally.leader = null
	await physics_frame
	await physics_frame
	var stored: Vector3 = ally.get("_spawn_transform").origin
	_drop(ally)
	await physics_frame
	var back := ally.global_position.distance_to(placed)
	print("LAZY stored=%v placed=%v dist=%.2f template=%s" % [stored, placed, back, template.name])
	_check(stored.distance_to(placed) < 0.5, "ally placed after add_child stores that placement as its spawn point")
	_check(back <= NEAR_LEADER and ally.global_position.y > -1.0, "such an ally falls back to where it was placed (%.2f m)" % back)
	await _unload(f)
