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
const NEAR_LEADER := 1.0
## Repeats of the determinism run.
const DETERMINISM_REPEATS := 3
## Ticks per second assumed for fixed-step waits.
const TICKS_PER_SECOND := 60.0
## Survivor stands here while Spawn3 is tested.
const SURVIVOR_SPOT := Vector3(0.0, STAND_Y, -30.0)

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
	await _check_ally_kill_height()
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
	_check(markers.size() >= 11, "checked %d spawn markers and closets" % markers.size())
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


## A-T9 (enemy): dropped below kill_height, the enemy dies and stops counting as alive.
func _check_enemy_kill_height(brute: bool) -> void:
	var f := await _load()
	await _wait_nav(f)
	var label := "brute" if brute else "enemy"
	var e := _spawn_at(f, BRUTE if brute else ENEMY, Vector3(0.0, STAND_Y, -36.0))
	await physics_frame
	await physics_frame
	var before: int = f.director.alive_enemy_count()
	_check(e.kill_height == -25.0, "%s kill_height defaults to -25.0" % label)
	_place(e, Vector3(0.0, FALL_Y, -36.0))
	var ticks := 0
	for _t in RECOVER_TICKS:
		await physics_frame
		ticks += 1
		if e.is_dead():
			break
	var after: int = f.director.alive_enemy_count()
	print("KILLHEIGHT %s dead=%s state=%s alive %d -> %d ticks=%d" % [label, e.is_dead(), Enemy.State.keys()[e.state], before, after, ticks])
	_check(e.is_dead() and e.state == Enemy.State.DEAD, "%s below kill_height dies through the normal death path" % label)
	_check(after == before - 1, "%s below kill_height drops the alive count (%d -> %d)" % [label, before, after])
	_check(e.collision_layer == 0, "fallen %s has collision off like any corpse" % label)
	await _unload(f)


## A-T9 (ally): dropped below kill_height, the ally is back near its leader within a tick,
## keeping state and health; with the leader also fallen it returns to its spawn point.
func _check_ally_kill_height() -> void:
	var f := await _load()
	await _wait_nav(f)
	var allies := f.node.get_node("Allies").get_children()
	var ally := allies[0] as AllyFighter
	var spawn := ally.global_transform
	f.survivor.set_physics_process(false)
	_place(f.survivor, SURVIVOR_SPOT)
	for _t in _ticks(0.5):
		await physics_frame
	_check(ally.kill_height == -25.0, "ally kill_height defaults to -25.0")
	var state_before := ally.state
	var health_before: float = ally.health.current
	_place(ally, Vector3(ally.global_position.x, FALL_Y, ally.global_position.z))
	var ticks := 0
	var dist := INF
	for _t in RECOVER_TICKS:
		await physics_frame
		ticks += 1
		dist = ally.global_position.distance_to(f.survivor.global_position)
		if dist <= NEAR_LEADER:
			break
	print("KILLHEIGHT ally dist_to_leader=%.2f y=%.2f ticks=%d vel=%v" % [dist, ally.global_position.y, ticks, ally.velocity])
	_check(dist <= NEAR_LEADER and ally.global_position.y > -1.0, "ally below kill_height is back near its leader within %d ticks (%.2f m)" % [RECOVER_TICKS, dist])
	_check(ally.state == state_before and is_equal_approx(ally.health.current, health_before), "fallen ally keeps its state and health")

	# Leader also below kill height: the ally goes back to where it spawned.
	f.survivor.global_position = Vector3(SURVIVOR_SPOT.x, FALL_Y, SURVIVOR_SPOT.z)
	_place(ally, Vector3(ally.global_position.x, FALL_Y, ally.global_position.z))
	await physics_frame
	var back := ally.global_position.distance_to(spawn.origin)
	print("KILLHEIGHT ally_no_leader dist_to_spawn=%.2f" % back)
	_check(back <= NEAR_LEADER, "ally below kill_height with its leader fallen returns to its spawn point (%.2f m)" % back)
	await _unload(f)
