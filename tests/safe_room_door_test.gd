extends SceneTree
## Milestone A2 checks: the safe-room door (SafeRoomDoor) on the enemy-only safe_barrier physics
## layer keeps enemies out of the safe room while the survivor and allies walk through.
## Run: godot --headless --path . --script res://tests/safe_room_door_test.gd

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")
const ENEMY := preload("res://scenes/enemy.tscn")
const BRUTE := preload("res://scenes/brute.tscn")

## Enemies sent after the survivor into the safe room.
const CHASER_COUNT := 4
## Seconds the chasers get to reach the door and settle.
const CHASE_SECONDS := 8.0
## Seconds allowed for an enemy already inside the room to walk back out.
const EXIT_SECONDS := 5.0
## Seconds the survivor or an ally gets to cross the doorway.
const CROSS_SECONDS := 6.0
## Physics ticks per second assumed for the fixed-step waits.
const TICKS_PER_SECOND := 60.0
## Chasers start this far outside the doorway, on the route centre line (m).
const CHASER_START_OFFSET := 6.0
const CHASER_SPACING := 1.6
## Stand height.
const STAND_Y := 0.1
## Repeats of the determinism run.
const DETERMINISM_REPEATS := 3
## Distance outside the doorway past which a body has crossed out (m).
const OUTSIDE_MARGIN := 1.0

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _ticks(seconds: float) -> int:
	return roundi(seconds * TICKS_PER_SECOND)


func _run() -> void:
	_check_layers()
	var first := await _scenario()
	var hashes: Array[String] = [first.hash]
	for i in DETERMINISM_REPEATS - 1:
		var again := await _scenario(false)
		hashes.append(again.hash)
	print("DETERMINISM hashes: %s" % ", ".join(hashes))
	var same := true
	for h in hashes:
		same = same and h == hashes[0]
	_check(same, "%d repeated safe-room chases give identical per-tick positions" % DETERMINISM_REPEATS)
	if _failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("CHECKS FAILED: %d" % _failures)
	quit(0 if _failures == 0 else 1)


func _check_layers() -> void:
	_check(Layers.SAFE_BARRIER == 256, "Layers.SAFE_BARRIER is bit 256 (layer 9)")
	_check(str(ProjectSettings.get_setting("layer_names/3d_physics/layer_9", "")) == "safe_barrier", "physics layer 9 is named safe_barrier")
	var enemy := ENEMY.instantiate() as Enemy
	var brute := BRUTE.instantiate() as Enemy
	_check(enemy.collision_mask & Layers.SAFE_BARRIER != 0, "enemy collision mask includes the safe barrier")
	_check(brute.collision_mask & Layers.SAFE_BARRIER != 0, "brute collision mask includes the safe barrier")
	enemy.free()
	brute.free()


class Field:
	var node: Node
	var survivor: Survivor
	var room: SafeRoom
	var door: SafeRoomDoor
	var door_z: float


func _load() -> Field:
	var f := Field.new()
	f.node = BATTLEFIELD.instantiate()
	root.add_child(f.node)
	var director := f.node.get_node("Director")
	director.set("active", false)
	director.set_physics_process(false)
	for n in f.node.get_node("Enemies").get_children():
		n.queue_free()
	f.survivor = f.node.get_node("Survivor") as Survivor
	f.room = f.node.get_node("SafeRoom") as SafeRoom
	f.door = f.node.get_node("SafeRoomDoor") as SafeRoomDoor
	f.door_z = f.door.position.z
	await physics_frame
	# Allies wait inside the room, out of the chasers' way, until the passage checks.
	var side := 1.0
	for a in f.node.get_node("Allies").get_children():
		(a as AllyFighter).set_physics_process(false)
		_place(a as Node3D, Vector3(5.0 * side, STAND_Y, f.room.global_position.z - 3.0))
		side = -side
	await physics_frame
	await physics_frame
	return f


func _place(body: Node3D, pos: Vector3) -> void:
	body.global_position = pos
	if body is CharacterBody3D:
		(body as CharacterBody3D).velocity = Vector3.ZERO
	body.reset_physics_interpolation()


## Survivor walks into the safe room, chasers follow; then passage and exit checks.
func _scenario(report: bool = true) -> Dictionary:
	var f := await _load()
	var barrier := f.door.get_node("Barrier") as StaticBody3D
	if report:
		_check(barrier.collision_layer == Layers.SAFE_BARRIER and barrier.collision_mask == 0, "door barrier is on the safe_barrier layer only")
		_check(f.survivor.collision_mask & Layers.SAFE_BARRIER == 0, "survivor does not collide with the safe barrier")
		for a in f.node.get_node("Allies").get_children():
			_check((a as AllyFighter).collision_mask & Layers.SAFE_BARRIER == 0, "%s does not collide with the safe barrier" % a.name)
		_check(not f.door.is_closed(), "door starts OPEN with no survivor inside")

	# Survivor stands inside the safe room.
	f.survivor.set_physics_process(false)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.room.global_position.z))
	for _i in 4:
		await physics_frame
	if report:
		_check(f.room.contains(f.survivor), "survivor is inside the safe room")
		_check(f.door.is_closed(), "door closes when the survivor enters the safe room")

	var chasers: Array[Enemy] = []
	for i in CHASER_COUNT:
		var e: Enemy = (BRUTE if i == CHASER_COUNT - 1 else ENEMY).instantiate()
		f.node.get_node("Enemies").add_child(e)
		var x := (float(i) - float(CHASER_COUNT - 1) * 0.5) * CHASER_SPACING
		_place(e, Vector3(x, STAND_Y, f.door_z + CHASER_START_OFFSET))
		chasers.append(e)
	await physics_frame
	for e in chasers:
		e.hunt(f.survivor, CHASE_SECONDS * 4.0)

	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	var entered := 0
	for _t in _ticks(CHASE_SECONDS):
		await physics_frame
		await process_frame
		for i in chasers.size():
			var p := chasers[i].global_position
			hasher.update(("%d:%.5f,%.5f;" % [i, p.x, p.z]).to_utf8_buffer())
			if f.room.contains_point(p):
				entered += 1
	var inside := 0
	var dropped := 0
	var nearest := INF
	for e in chasers:
		if f.room.contains_point(e.global_position):
			inside += 1
		if e.target == null:
			dropped += 1
		nearest = minf(nearest, e.global_position.z - f.door_z)
	var summary := "CHASE inside=%d entered_ticks=%d dropped_target=%d/%d nearest_outside=%.2f m door_closed=%s" % [inside, entered, dropped, chasers.size(), nearest, f.door.is_closed()]
	print(summary)
	if report:
		_check(entered == 0 and inside == 0, "no chasing enemy enters the safe room (%d inside, %d enemy-ticks inside)" % [inside, entered])
		_check(dropped == chasers.size(), "chasers drop the survivor as target while the survivor is inside (%d/%d)" % [dropped, chasers.size()])
		_check(nearest > -0.5, "chasers stay outside the doorway (nearest %.2f m from the door plane)" % nearest)

	# An enemy already inside walks back out through the barrier.
	var trapped := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(trapped)
	_place(trapped, Vector3(3.0, STAND_Y, f.room.global_position.z))
	var out := false
	for _t in _ticks(EXIT_SECONDS):
		await physics_frame
		await process_frame
		if trapped.global_position.z > f.door_z + OUTSIDE_MARGIN:
			out = true
			break
	if report:
		print("TRAPPED end z=%.2f door z=%.2f state=%s" % [trapped.global_position.z, f.door_z, trapped.state])
		_check(out, "an enemy already inside the safe room walks back out within %.0f s" % EXIT_SECONDS)
	trapped.queue_free()

	# Survivor leaves: door opens. Then survivor and allies cross the doorway both ways.
	f.survivor.set_physics_process(true)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + CHASER_START_OFFSET))
	for _i in 6:
		await physics_frame
	if report:
		_check(not f.room.contains(f.survivor), "survivor left the safe room")
		_check(not f.door.is_closed(), "door opens when the survivor leaves the safe room")
	for e in chasers:
		e.queue_free()
	await physics_frame

	var survivor_in := await _walk_through(f.survivor, f, true)
	var survivor_out := await _walk_through(f.survivor, f, false)
	if report:
		_check(survivor_in, "survivor walks into the safe room through the doorway")
		_check(survivor_out, "survivor walks back out of the safe room through the doorway")
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + CHASER_START_OFFSET + 4.0))
	for a in f.node.get_node("Allies").get_children():
		var ally := a as AllyFighter
		ally.set("leader", null)
		var ally_in := await _walk_through(ally, f, true)
		var ally_out := await _walk_through(ally, f, false)
		if report:
			_check(ally_in, "%s walks into the safe room through the doorway" % ally.name)
			_check(ally_out, "%s walks back out of the safe room through the doorway" % ally.name)
		_place(ally, Vector3(4.0, STAND_Y, f.door_z + CHASER_START_OFFSET + 6.0))

	var result := {"hash": hasher.finish().hex_encode()}
	f.node.queue_free()
	await physics_frame
	await physics_frame
	return result


## Drives a body straight through the doorway by setting its velocity each tick.
## inward = true walks from outside to inside. Returns whether it reached the other side.
func _walk_through(body: CharacterBody3D, f: Field, inward: bool) -> bool:
	var start_z := f.door_z + (3.0 if inward else -3.0)
	var goal_z := f.door_z + (-3.0 if inward else 3.0)
	_place(body, Vector3(0.0, STAND_Y, start_z))
	await physics_frame
	var reached := false
	for _t in _ticks(CROSS_SECONDS):
		var dir := signf(goal_z - body.global_position.z)
		body.velocity.x = 0.0
		body.velocity.z = dir * 4.0
		body.move_and_slide()
		await physics_frame
		if (inward and body.global_position.z <= goal_z) or (not inward and body.global_position.z >= goal_z):
			reached = true
			break
	body.velocity = Vector3.ZERO
	return reached
