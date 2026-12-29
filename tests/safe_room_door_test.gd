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
	await _check_doorway_attacks()
	await _check_windup_cancel()
	await _check_ally_inside()
	await _check_noise_inside()
	await _check_edge_jitter()
	await _check_rotated()
	await _check_nearest_door()
	await _check_exception_cleanup()
	await _check_ally_follow_passage()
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
		_check(nearest > 1.0, "chasers stay at least 1 m outside the doorway (nearest %.2f m from the door plane)" % nearest)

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


## Seconds a doorway attack test runs.
const ATTACK_SECONDS := 6.0
## How far inside the doorway the survivor is parked for doorway attacks (m).
const PARKED_INSIDE := 1.0
## How far outside the doorway an attacker starts (m).
const ATTACKER_OUTSIDE := 1.2
## Seconds for the in-flight windup cancel check.
const WINDUP_CHECK_SECONDS := 3.0
## Edge jitter: cycles and time per side (s).
const JITTER_CYCLES := 6
const JITTER_HALF_PERIOD := 0.15
## Seconds to watch after jitter ends.
const JITTER_SETTLE_SECONDS := 2.0
## Rotation applied to the battlefield for the rotated-room check (degrees).
const ROTATION_DEGREES := 90.0


func _health_of(body: Node) -> Health:
	return body.get_node("Health") as Health


func _fresh_field() -> Field:
	var f := await _load()
	for a in f.node.get_node("Allies").get_children():
		(a as AllyFighter).set_physics_process(false)
		_place(a as Node3D, Vector3(6.0, STAND_Y, f.door_z + 30.0))
	return f


## A normal enemy and a brute stand at the doorway and try to hit a survivor parked just inside.
func _check_doorway_attacks() -> void:
	for brute: bool in [false, true]:
		var label := "brute" if brute else "normal enemy"
		var f := await _fresh_field()
		f.survivor.set_physics_process(false)
		_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z - PARKED_INSIDE))
		for _i in 4:
			await physics_frame
		var e: Enemy = (BRUTE if brute else ENEMY).instantiate()
		f.node.get_node("Enemies").add_child(e)
		_place(e, Vector3(0.0, STAND_Y, f.door_z + ATTACKER_OUTSIDE))
		await physics_frame
		e.hunt(f.survivor, 1000.0)
		var before := f.survivor.health.current
		var struck := false
		var windups := 0
		var last_state := e.state
		for _t in _ticks(ATTACK_SECONDS):
			await physics_frame
			await process_frame
			if e.state != last_state and e.state == Enemy.State.WINDUP:
				windups += 1
			if e.state == Enemy.State.STRIKE:
				struck = true
			last_state = e.state
		var lost := before - f.survivor.health.current
		print("DOORWAY %s damage=%.1f windups=%d struck=%s enemy_z=%.2f" % [label, lost, windups, struck, e.global_position.z])
		_check(lost <= 0.0, "%s at the doorway deals no damage to a survivor parked just inside (%.1f)" % [label, lost])
		_check(not struck, "%s at the doorway never reaches STRIKE against a survivor inside" % label)

		# Direct hitbox check: force the strike volume on while it overlaps the survivor.
		var hitbox := e.get_node("Visual/Hitbox") as Hitbox
		_place(e, Vector3(0.0, STAND_Y, f.door_z + 0.6))
		e.rotation.y = 0.0
		hitbox.active = true
		for _i in 4:
			await physics_frame
		hitbox.active = false
		var forced := before - lost - f.survivor.health.current
		print("DOORWAY %s forced_hitbox_damage=%.1f" % [label, forced])
		_check(forced <= 0.0, "%s hitbox cannot hit through the barrier (%.1f)" % [label, forced])
		f.node.queue_free()
		await physics_frame
		await physics_frame


## An enemy mid-windup cancels when its target steps into the safe room.
func _check_windup_cancel() -> void:
	var f := await _fresh_field()
	f.survivor.set_physics_process(false)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + 2.0))
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, Vector3(0.0, STAND_Y, f.door_z + 3.5))
	await physics_frame
	e.hunt(f.survivor, 1000.0)
	var started := false
	for _t in _ticks(WINDUP_CHECK_SECONDS):
		await physics_frame
		if e.state == Enemy.State.WINDUP:
			started = true
			break
	_check(started, "enemy starts a windup on the survivor outside the safe room")
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z - PARKED_INSIDE))
	var before := f.survivor.health.current
	var struck := false
	await physics_frame
	await physics_frame
	var cancelled := e.state != Enemy.State.WINDUP and e.state != Enemy.State.STRIKE
	for _t in _ticks(WINDUP_CHECK_SECONDS):
		await physics_frame
		if e.state == Enemy.State.STRIKE:
			struck = true
	var lost := before - f.survivor.health.current
	print("WINDUP_CANCEL started=%s cancelled=%s struck=%s damage=%.1f state=%s" % [started, cancelled, struck, lost, e.state])
	_check(cancelled, "windup is cancelled once the target steps into the safe room")
	_check(not struck and lost <= 0.0, "cancelled windup never strikes (damage %.1f)" % lost)
	f.node.queue_free()
	await physics_frame
	await physics_frame


## An ally inside the safe room does not draw enemies in or get chased.
func _check_ally_inside() -> void:
	var f := await _fresh_field()
	f.survivor.set_physics_process(false)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + 40.0))
	var ally := f.node.get_node("Allies/Ally1") as AllyFighter
	_place(ally, Vector3(0.0, STAND_Y, f.room.global_position.z))
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, Vector3(0.0, STAND_Y, f.door_z + CHASER_START_OFFSET))
	await physics_frame
	e.hunt(ally, 1000.0)
	var entered := false
	for _t in _ticks(CHASE_SECONDS):
		await physics_frame
		await process_frame
		if f.room.contains_point(e.global_position):
			entered = true
	print("ALLY_INSIDE entered=%s target=%s enemy_z=%.2f" % [entered, e.target, e.global_position.z])
	_check(not entered, "enemy hunting an ally inside the safe room does not enter")
	_check(e.target != ally, "enemy does not keep an ally inside the safe room as its target")
	_check(e.global_position.z > f.door_z, "enemy hunting an ally inside stays outside the doorway")
	f.node.queue_free()
	await physics_frame
	await physics_frame


## A noise inside the safe room sends enemies to the hold point, not into the room.
func _check_noise_inside() -> void:
	var f := await _fresh_field()
	f.survivor.set_physics_process(false)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + 40.0))
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, Vector3(0.0, STAND_Y, f.door_z + 8.0))
	await physics_frame
	await physics_frame
	e.investigate(Vector3(0.0, STAND_Y, f.room.global_position.z))
	var hold := f.door.hold_position()
	var remapped := e._investigate_position.distance_to(hold) < 0.01
	var entered := false
	for _t in _ticks(CHASE_SECONDS):
		await physics_frame
		await process_frame
		if f.room.contains_point(e.global_position):
			entered = true
	print("NOISE remapped=%s entered=%s enemy=%s hold=%s" % [remapped, entered, e.global_position, hold])
	_check(remapped, "noise inside the safe room is remapped to the door hold point")
	_check(not entered and e.global_position.z > f.door_z, "enemy investigating a noise inside stays outside")
	f.node.queue_free()
	await physics_frame
	await physics_frame


## Survivor jitters across the safe-room edge; the enemy must not wind up during the cooldown.
func _check_edge_jitter() -> void:
	var f := await _fresh_field()
	f.survivor.set_physics_process(false)
	var edge_z := f.room.global_position.z + 7.25
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, Vector3(0.0, STAND_Y, edge_z + 2.0))
	var windups := 0
	var last := e.state
	for c in JITTER_CYCLES * 2:
		_place(f.survivor, Vector3(0.0, STAND_Y, edge_z - 0.3 if c % 2 == 0 else edge_z + 0.3))
		if c == 0:
			await physics_frame
			e.hunt(f.survivor, 1000.0)
		for _t in _ticks(JITTER_HALF_PERIOD):
			await physics_frame
			if e.state != last and e.state == Enemy.State.WINDUP:
				windups += 1
			last = e.state
	var jitter_windups := windups
	_place(f.survivor, Vector3(0.0, STAND_Y, edge_z + 0.3))
	for _t in _ticks(JITTER_SETTLE_SECONDS):
		await physics_frame
		if e.state != last and e.state == Enemy.State.WINDUP:
			windups += 1
		last = e.state
	print("JITTER windups=%d edge_z=%.2f final_state=%s" % [windups, edge_z, e.state])
	_check(jitter_windups == 0, "enemy does not wind up while the survivor jitters across the safe-room edge (%d windups)" % jitter_windups)
	_check(windups > jitter_windups, "enemy attacks again once the survivor stays outside (%d windups after settling)" % (windups - jitter_windups))
	f.node.queue_free()
	await physics_frame
	await physics_frame


## Rotating the whole battlefield must not change the door behaviour.
func _check_rotated() -> void:
	var f := await _fresh_field()
	(f.node as Node3D).rotation.y = deg_to_rad(ROTATION_DEGREES)
	await physics_frame
	await physics_frame
	var door_pos := f.door.global_position
	var room_pos := f.room.global_position
	var outward := (door_pos - room_pos)
	outward.y = 0.0
	outward = outward.normalized()
	f.survivor.set_physics_process(false)
	_place(f.survivor, room_pos + Vector3(0.0, STAND_Y - room_pos.y, 0.0))
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, door_pos + outward * CHASER_START_OFFSET + Vector3(0.0, STAND_Y, 0.0))
	await physics_frame
	for _i in 4:
		await physics_frame
	e.hunt(f.survivor, 1000.0)
	var entered := false
	for _t in _ticks(CHASE_SECONDS):
		await physics_frame
		await process_frame
		if f.room.contains_point(e.global_position):
			entered = true
	var outside := (e.global_position - door_pos).dot(outward)
	print("ROTATED entered=%s outside=%.2f target=%s closed=%s" % [entered, outside, e.target, f.door.is_closed()])
	_check(f.door.is_closed(), "rotated: door closes with the survivor inside")
	_check(not entered and outside > 0.0, "rotated: chaser stays outside the doorway (%.2f m)" % outside)
	_check(e.target == null, "rotated: chaser drops the survivor inside")

	var trapped := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(trapped)
	_place(trapped, room_pos + Vector3(0.0, STAND_Y, 0.0) + outward.cross(Vector3.UP) * 3.0)
	var out := false
	for _t in _ticks(EXIT_SECONDS):
		await physics_frame
		await process_frame
		if (trapped.global_position - door_pos).dot(outward) > OUTSIDE_MARGIN:
			out = true
			break
	_check(out, "rotated: enemy inside walks back out")
	f.node.queue_free()
	await physics_frame
	await physics_frame


## With two rooms, an enemy inside the second room heads for that room's door.
func _check_nearest_door() -> void:
	var f := await _fresh_field()
	var room2 := SafeRoom.new()
	room2.name = "SafeRoom2"
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = Vector3(16.0, 3.0, 14.5)
	shape.shape = box
	room2.add_child(shape)
	f.node.add_child(room2)
	room2.global_position = Vector3(0.0, 1.5, 40.0)
	var door2 := SafeRoomDoor.new()
	door2.name = "SafeRoomDoor2"
	var barrier := StaticBody3D.new()
	barrier.name = "Barrier"
	door2.add_child(barrier)
	var hold := Marker3D.new()
	hold.name = "HoldPoint"
	door2.add_child(hold)
	f.node.add_child(door2)
	door2.global_position = Vector3(0.0, 0.0, 47.75)
	hold.position = Vector3(0.0, 0.1, 2.5)
	door2.safe_room = room2
	await physics_frame
	await physics_frame
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, Vector3(0.0, STAND_Y, 40.0))
	await physics_frame
	var chosen: Vector3 = e._safe_room_hold_position(e._room_containing(e.global_position))
	var want := hold.global_position
	print("NEAREST_DOOR chosen=%s want=%s first_door=%s" % [chosen, want, f.door.hold_position()])
	_check(chosen.distance_to(want) < 0.01, "enemy inside the second room uses the second room's door hold point")
	f.node.queue_free()
	await physics_frame
	await physics_frame


## Freeing or killing an enemy that is passing out removes its barrier exception.
func _check_exception_cleanup() -> void:
	var f := await _fresh_field()
	var e := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(e)
	_place(e, Vector3(2.0, STAND_Y, f.room.global_position.z))
	for _t in _ticks(0.5):
		await physics_frame
	var had := f.door.lets_through(e)
	_check(had, "enemy inside the room is allowed through the barrier")
	e.queue_free()
	await physics_frame
	await physics_frame
	for _t in _ticks(0.5):
		await physics_frame
	var barrier := f.door.get_node("Barrier") as StaticBody3D
	var left := barrier.get_collision_exceptions().size()
	print("EXCEPTION after_free=%d" % left)
	_check(left == 0, "freed enemy leaves no barrier collision exception (%d left)" % left)

	var k := ENEMY.instantiate() as Enemy
	f.node.get_node("Enemies").add_child(k)
	_place(k, Vector3(-2.0, STAND_Y, f.room.global_position.z))
	for _t in _ticks(0.5):
		await physics_frame
	_check(f.door.lets_through(k), "second enemy inside the room is allowed through the barrier")
	_health_of(k).apply_damage(10000.0)
	for _t in _ticks(0.5):
		await physics_frame
	var left_dead := barrier.get_collision_exceptions().size()
	print("EXCEPTION after_death=%d" % left_dead)
	_check(left_dead == 0, "dead enemy leaves no barrier collision exception (%d left)" % left_dead)
	f.node.queue_free()
	await physics_frame
	await physics_frame


## Allies follow the survivor through the doorway using their own follow AI.
func _check_ally_follow_passage() -> void:
	var f := await _load()
	f.survivor.set_physics_process(false)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + 8.0))
	for a in f.node.get_node("Allies").get_children():
		(a as AllyFighter).set_physics_process(true)
		(a as AllyFighter).leader = f.survivor
	_place(f.survivor, f.room.global_position * Vector3(1.0, 0.0, 1.0) + Vector3(0.0, STAND_Y, 0.0))
	var inside_count := 0
	for _t in _ticks(CROSS_SECONDS * 2.0):
		await physics_frame
		await process_frame
	for a in f.node.get_node("Allies").get_children():
		if f.room.contains_point((a as Node3D).global_position):
			inside_count += 1
	_check(inside_count == 2, "both allies follow the survivor into the safe room (%d/2)" % inside_count)
	_place(f.survivor, Vector3(0.0, STAND_Y, f.door_z + 10.0))
	for _t in _ticks(CROSS_SECONDS * 2.0):
		await physics_frame
		await process_frame
	var outside_count := 0
	for a in f.node.get_node("Allies").get_children():
		if (a as Node3D).global_position.z > f.door_z + OUTSIDE_MARGIN:
			outside_count += 1
	print("ALLY_FOLLOW inside=%d outside=%d" % [inside_count, outside_count])
	_check(outside_count == 2, "both allies follow the survivor back out of the safe room (%d/2)" % outside_count)
	f.node.queue_free()
	await physics_frame
	await physics_frame
