extends SceneTree
## Headless behaviour test. Run from the project root with:
##   godot --headless --script res://tests/smoke_test.gd
## Exits with code 0 when every check passes, 1 otherwise.

## Metres along the route from the alarm's centre at which the survivor sets it off (inside its trigger box).
const ALARM_TRIGGER_OFFSET: float = -2.8
## Metres along the route from the safe room's centre at which the survivor has clearly left it.
const SAFE_ROOM_EXIT_OFFSET: float = 18.0
## A gate counts as "just before the safe room" when it is within this many metres before the safe room's centre.
const GATE_BEFORE_SAFE_ROOM_RANGE: float = 20.0
## Metres beyond a gate at which the survivor looks back at its closets.
const BEYOND_GATE_LOOK_BACK: float = 21.5
## Metres before a gate, inside its load distance, at which the survivor approaches it.
const GATE_APPROACH_DISTANCE: float = 25.0
## Metres outside a gate's strike distance at which dormant enemies must still wait.
const OUTSIDE_STRIKE_MARGIN: float = 1.5
## Metres inside a gate's strike distance at which the survivor sets the strike off.
const INSIDE_STRIKE_MARGIN: float = 1.0
## Metres beyond a gate's unload distance at which backtracking unloads it.
const BEYOND_UNLOAD_MARGIN: float = 5.0

# Waits and timeouts are in seconds, converted with the physics tick rate, so changing the rate
# does not retune the checks.

## Time for a body that was just placed to land and for input to register.
const SETTLE_SECONDS: float = 0.1
## Physics frames for a queued input event, signal or free to be processed.
const EVENT_FRAMES: int = 3
## Time for a freshly added scene to become ready and start its physics.
const LOAD_SECONDS: float = 0.5
## Time to reach top speed from standing still, and again to stop.
const TOP_SPEED_SECONDS: float = 1.5
## Time for the camera spring arm to settle at its final distance.
const CAMERA_SETTLE_SECONDS: float = 2.0
## How far the measured top speed may differ from the profile's speed (m/s).
const TOP_SPEED_TOLERANCE: float = 0.05
## Speed below which the player counts as stopped (m/s).
const STOPPED_SPEED: float = 0.01
## How long the jump measurement runs (s).
const JUMP_WINDOW_SECONDS: float = 2.0
## Longest a turn measurement may take (s).
const TURN_TIMEOUT_SECONDS: float = 10.0
## Remaining yaw error at which a turn counts as done (rad).
const TURN_TOLERANCE: float = 0.05
## Walk time up the gentle ramp (s).
const RAMP_WALK_SECONDS: float = 3.5
## Walk time up the stairs (s).
const STAIRS_WALK_SECONDS: float = 5.0
## A jump must lift the player at least this high (m).
const MIN_JUMP_HEIGHT: float = 0.3
## Scroll steps that are certain to hit the zoom limit.
const ZOOM_STEPS_TO_LIMIT: int = 40

## Time the player walks into the tall box, long enough to climb it if it did not block (s).
const WALL_PUSH_SECONDS: float = 2.0
## Time over which a chasing enemy must close in on the survivor (s).
const CHASE_OBSERVE_SECONDS: float = 0.7
## Time the survivor walks or sprints while the director's spawn clock is measured (s).
const NOISE_SAMPLE_SECONDS: float = 1.0
## Time for enemies to settle after the director stops driving spawns (s).
const ENEMY_SETTLE_SECONDS: float = 1.0
## Time the survivor walks or sprints while a facing-away enemy listens (s).
const HEARING_SAMPLE_SECONDS: float = 0.75
## Time a dormant enemy is watched for reactions and growls (s).
const DORMANT_OBSERVE_SECONDS: float = 0.75
## Time for the camera to catch up after the survivor is placed or turned (s).
const CAMERA_CATCH_UP_SECONDS: float = 1.5
## Time for the camera to finish turning after the rig is turned to face a new way (s).
const CAMERA_TURN_SECONDS: float = 1.0
## Time a gate is given to load after the survivor is placed within its load distance (s).
const GATE_LOAD_WAIT_SECONDS: float = 1.5
## Time a fired gate is watched after the survivor walks back inside its strike distance (s).
const GATE_REENTRY_SECONDS: float = 1.0
## Time the survivor stands still while dormant gate enemies just outside the strike distance are watched (s).
const GATE_WATCH_SECONDS: float = 2.0
## Time to heal in the safe room, and time away from a fired gate before walking back (s).
const SHORT_PAUSE_SECONDS: float = 0.5
## Longest wait for an enemy to notice the survivor and chase (s).
const NOTICE_TIMEOUT_SECONDS: float = 2.0
## Longest wait for a strike or attack windup in a fight (s).
const ATTACK_TIMEOUT_SECONDS: float = 10.0
## Longest wait for the survivor to recover from a hit or dodge (s).
const RECOVERY_TIMEOUT_SECONDS: float = 2.0
## Longest wait for a dodge to end or an enemy to finish its strike (s).
const ACTION_END_TIMEOUT_SECONDS: float = 1.0
## Longest wait for an ally to revive the survivor, or for allied fire to kill an enemy (s).
const ALLY_TIMEOUT_SECONDS: float = 15.0
## Longest wait for the first allied shot to land (s).
const FIRST_SHOT_TIMEOUT_SECONDS: float = 4.0
## Longest wait for the director to spawn an enemy in BUILD_UP (s).
const SPAWN_TIMEOUT_SECONDS: float = 1.0
## Longest wait for the director to change phase on its own timers (s).
const PHASE_TIMEOUT_SECONDS: float = 2.0
## Longest wait for a trigger, safe room or dormant enemy to react (s).
const REACT_TIMEOUT_SECONDS: float = 0.5
## Longest wait for a gate to load on approach (s).
const GATE_LOAD_TIMEOUT_SECONDS: float = 2.0
## Longest wait for sprung gate enemies to start chasing (s).
const SPRING_TIMEOUT_SECONDS: float = 1.5
## Longest wait for a sprung gate enemy to strike after its windup (s).
const STRIKE_TIMEOUT_SECONDS: float = 2.0

## World position of the marker called `marker_name` under Level/TestMarkers (scenes/level.tscn).
func _marker(marker_name: String) -> Vector3:
	return (_main.get_node("Level/TestMarkers/" + marker_name) as Marker3D).global_position


var _failures: int = 0
var _main: Node
var _player: Player
var _rig: CameraRig
## Sprint speed of the heavy profile, captured before the movement scene is freed.
var survivor_heavy_sprint: float = 0.0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS  ", message)
	else:
		print("FAIL  ", message)
		_failures += 1


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _tick_count(seconds: float) -> int:
	return ceili(seconds * Engine.physics_ticks_per_second)


func _seconds(seconds: float) -> void:
	await _frames(_tick_count(seconds))


func _release_all() -> void:
	for action: String in ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint"]:
		Input.action_release(action)


func _place_player(pos: Vector3) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()
	_release_all()


func _tap(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)


func _measure_top_speed(sprint: bool) -> float:
	_place_player(_marker("OpenAreaA"))
	await _seconds(SETTLE_SECONDS)
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	await _seconds(TOP_SPEED_SECONDS)
	var speed := _player.get_horizontal_speed()
	_release_all()
	await _seconds(TOP_SPEED_SECONDS)
	return speed


func _measure_jump_height() -> float:
	_place_player(_marker("OpenAreaB"))
	await _seconds(SETTLE_SECONDS)
	var start_y := _player.global_position.y
	var peak := start_y
	Input.action_press("jump")
	for i in _tick_count(JUMP_WINDOW_SECONDS):
		await physics_frame
		peak = maxf(peak, _player.global_position.y)
		Input.action_release("jump")
	return peak - start_y


func _measure_turn_time() -> float:
	# Face -Z (default), then request +X. Returns frames until the visual faces it.
	_place_player(_marker("OpenAreaC"))
	await _seconds(SETTLE_SECONDS)
	var visual: Node3D = _player.get_node("Visual")
	visual.rotation.y = 0.0
	Input.action_press("move_right")
	var frames := 0
	while absf(angle_difference(visual.rotation.y, -PI / 2.0)) > TURN_TOLERANCE and frames < _tick_count(TURN_TIMEOUT_SECONDS):
		await physics_frame
		frames += 1
	_release_all()
	return float(frames)


## Walks forward for `seconds` and returns the highest point reached.
func _walk_and_get_peak_height(start: Vector3, seconds: float, sprint: bool = false) -> float:
	_place_player(start)
	await _seconds(SETTLE_SECONDS)
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	var peak := 0.0
	for i in _tick_count(seconds):
		await physics_frame
		peak = maxf(peak, _player.global_position.y)
	_release_all()
	return peak


func _run() -> void:
	# --- Input map ---
	for action: String in ["move_forward", "move_back", "move_left", "move_right", "jump",
			"sprint", "toggle_profile", "respawn", "zoom_in", "zoom_out", "dodge", "breathe", "interact", "camera_left", "camera_right", "camera_up", "camera_down"]:
		_check(InputMap.has_action(action), "input action defined: %s" % action)

	# --- Scene loads ---
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "main scene loads")
	_main = scene.instantiate()
	root.add_child(_main)
	_player = _main.get_node("Player")
	_rig = _main.get_node("CameraRig")
	await _seconds(LOAD_SECONDS)
	_check(_player.is_on_floor(), "player lands and stands on the floor")
	_check(_player.profile == _player.heavy_profile, "starts with the heavy profile")
	_check(get_first_node_in_group("level") != null, "level geometry is in the scene")
	_test_hud_help()
	var start_arm: SpringArm3D = _rig.get_node("SpringArm3D")
	_check(is_equal_approx(start_arm.rotation.x, deg_to_rad(_rig.start_pitch_degrees)),
			"the camera starts at start_pitch_degrees (%.0f)" % _rig.start_pitch_degrees)
	var steep_rig := (load("res://scenes/camera_rig.tscn") as PackedScene).instantiate() as CameraRig
	steep_rig.start_pitch_degrees = steep_rig.min_pitch_degrees - 10.0
	root.add_child(steep_rig)
	_check(is_equal_approx((steep_rig.get_node("SpringArm3D") as SpringArm3D).rotation.x, deg_to_rad(steep_rig.min_pitch_degrees)),
			"start_pitch_degrees is clamped into the pitch limits")
	steep_rig.free()

	# --- Profile property ---
	var emitted: Array[MovementProfile] = []
	_player.profile_changed.connect(func(p: MovementProfile) -> void: emitted.append(p))
	_player.profile = _player.light_profile
	_check(emitted == [_player.light_profile], "assigning Player.profile emits profile_changed exactly once")
	_player.profile = _player.heavy_profile

	# --- Walking and sprinting ---
	var walk := await _measure_top_speed(false)
	var sprint := await _measure_top_speed(true)
	var heavy_walk := _player.heavy_profile.walk_speed
	_check(absf(walk - heavy_walk) < TOP_SPEED_TOLERANCE, "heavy walk reaches top speed (%.2f vs %.2f)" % [walk, heavy_walk])
	var heavy_sprint := _player.heavy_profile.sprint_speed
	_check(absf(sprint - heavy_sprint) < TOP_SPEED_TOLERANCE, "heavy sprint reaches top speed (%.2f vs %.2f)" % [sprint, heavy_sprint])
	_check(_player.get_horizontal_speed() < STOPPED_SPEED, "player stops when input is released")

	# --- Export invariants ---
	var probe := MovementProfile.new()
	probe.sprint_speed = probe.walk_speed - 1.0
	_check(probe.sprint_speed >= probe.walk_speed, "sprint_speed cannot be set below walk_speed")
	probe.walk_speed = probe.sprint_speed + 5.0
	_check(probe.sprint_speed >= probe.walk_speed, "raising walk_speed past sprint_speed raises sprint_speed")
	var rig_probe := CameraRig.new()
	rig_probe.min_distance = rig_probe.max_distance + 5.0
	_check(rig_probe.min_distance <= rig_probe.max_distance, "raising min_distance past max_distance raises max_distance")
	rig_probe.max_distance = rig_probe.min_distance - 3.0
	_check(rig_probe.min_distance <= rig_probe.max_distance, "lowering max_distance below min_distance lowers min_distance")
	rig_probe.free()
	for profile_resource: MovementProfile in [_player.heavy_profile, _player.light_profile]:
		_check(profile_resource.sprint_speed >= profile_resource.walk_speed,
				"%s: sprint_speed >= walk_speed" % profile_resource.display_name)

	# --- Heavy vs light toggle ---
	var heavy_turn := await _measure_turn_time()
	var heavy_jump := await _measure_jump_height()
	_tap("toggle_profile")
	await _frames(EVENT_FRAMES)
	_check(_player.profile == _player.light_profile, "toggle_profile switches to the light profile")
	var light_walk := await _measure_top_speed(false)
	var light_turn := await _measure_turn_time()
	var light_jump := await _measure_jump_height()
	_check(light_walk > walk + 1.0, "light walks faster than heavy (%.2f > %.2f)" % [light_walk, walk])
	_check(light_turn < heavy_turn, "light turns faster than heavy (%d < %d frames)" % [light_turn, heavy_turn])
	_check(light_jump > heavy_jump, "light jumps higher than heavy (%.2f > %.2f m)" % [light_jump, heavy_jump])
	_check(heavy_jump > MIN_JUMP_HEIGHT, "heavy jump leaves the ground (%.2f m)" % heavy_jump)
	_tap("toggle_profile")
	await _frames(EVENT_FRAMES)
	_check(_player.profile == _player.heavy_profile, "toggle_profile switches back to heavy")

	# --- Terrain: ramp, stairs ---
	# The gentle ramp rises toward +Z; face +Z by yawing the camera 180 degrees.
	_rig.look(Vector2(-PI, 0.0))
	await _seconds(SETTLE_SECONDS)
	var ramp_y := await _walk_and_get_peak_height(_marker("RampApproach"), RAMP_WALK_SECONDS, true)
	_check(ramp_y > 2.0, "player can walk up the gentle ramp (peak height %.2f m)" % ramp_y)
	# Face -Z again for the stairs.
	_rig.look(Vector2(PI, 0.0))
	await _seconds(SETTLE_SECONDS)
	var stairs_y := await _walk_and_get_peak_height(_marker("StairsApproach"), STAIRS_WALK_SECONDS, false)
	_check(stairs_y > 2.0, "heavy player walks up the 7 stairs without jumping (peak height %.2f m)" % stairs_y)
	# A wall must still block: walk into the tall box.
	_place_player(_marker("BlockingBoxApproach"))
	await _seconds(SETTLE_SECONDS)
	Input.action_press("move_forward")
	await _seconds(WALL_PUSH_SECONDS)
	_check(_player.global_position.y < 0.5, "tall box blocks the player (height %.2f m)" % _player.global_position.y)
	var blocking_box := _main.get_node("Level/BoxLarge") as Node3D
	_check(_player.global_position.z > blocking_box.global_position.z,
			"the player is stopped in front of the tall box (z %.2f, box centre z %.2f)"
			% [_player.global_position.z, blocking_box.global_position.z])
	_release_all()

	# --- Model facing ---
	var marker: Node3D = _player.get_node("Visual/FacingMarker")
	_check(marker.position.dot(Player.MODEL_FORWARD) > 0.0,
			"FacingMarker sits on the MODEL_FORWARD side of the model")

	# --- Camera ---
	_place_player(_marker("OpenAreaA"))
	await _seconds(CAMERA_SETTLE_SECONDS)
	_check(_rig.get_actual_distance() > _rig.get_desired_distance() - 0.1,
			"camera at full distance in open space (%.2f m)" % _rig.get_actual_distance())
	var yaw_before := _rig.rotation.y
	_rig.look(Vector2(100.0 * _rig.mouse_sensitivity, 0.0))
	_check(not is_equal_approx(_rig.rotation.y, yaw_before), "mouse look changes the camera yaw")
	_rig.look(Vector2(-100.0 * _rig.mouse_sensitivity, 0.0))
	_rig.look(Vector2(0.0, 1000.0))
	var arm: SpringArm3D = _rig.get_node("SpringArm3D")
	_check(arm.rotation.x >= deg_to_rad(_rig.min_pitch_degrees) - 0.001,
			"pitch is clamped to the minimum")
	_rig.look(Vector2(0.0, -1000.0))
	_check(arm.rotation.x <= deg_to_rad(_rig.max_pitch_degrees) + 0.001,
			"pitch is clamped to the maximum")

	var before := _rig.get_desired_distance()
	_tap_wheel(MOUSE_BUTTON_WHEEL_UP)
	await _frames(EVENT_FRAMES)
	_check(_rig.get_desired_distance() < before, "scroll wheel up zooms in")
	_tap_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	_tap_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(EVENT_FRAMES)
	_check(_rig.get_desired_distance() > before, "scroll wheel down zooms out")
	for i in ZOOM_STEPS_TO_LIMIT:
		_rig.zoom(-1.0)
	_check(is_equal_approx(_rig.get_desired_distance(), _rig.min_distance), "zoom is clamped to the minimum")
	for i in ZOOM_STEPS_TO_LIMIT:
		_rig.zoom(1.0)
	_check(is_equal_approx(_rig.get_desired_distance(), _rig.max_distance), "zoom is clamped to the maximum")
	_rig.zoom(-_rig.max_distance)
	_rig.zoom(5.0)

	# Camera collision: stand against the south boundary wall with the camera behind us.
	_rig.look(Vector2(0.0, -1000.0))
	_place_player(_marker("SouthWallCameraTest"))
	await _seconds(CAMERA_SETTLE_SECONDS)
	_check(_rig.get_actual_distance() < _rig.get_desired_distance() - 1.0,
			"camera is pulled in by a wall behind the player (%.2f of %.2f m)"
			% [_rig.get_actual_distance(), _rig.get_desired_distance()])

	# --- Step snap ---
	_check(is_equal_approx(_player.floor_snap_length, _player.max_step_height + Player.STEP_SNAP_PADDING),
			"floor_snap_length follows max_step_height (%.2f)" % _player.floor_snap_length)
	var authored_step := _player.max_step_height
	_player.max_step_height = 0.6
	_check(is_equal_approx(_player.floor_snap_length, 0.6 + Player.STEP_SNAP_PADDING),
			"changing max_step_height at runtime updates floor_snap_length")
	_player.max_step_height = authored_step

	# --- Respawn ---
	_place_player(Vector3(0, -30, 0))
	await _frames(EVENT_FRAMES)
	_check(_player.global_position.y > -1.0, "falling out of the world respawns the player")

	survivor_heavy_sprint = _player.heavy_profile.sprint_speed

	# --- Combat slice ---
	_test_health_component()
	_test_combat_invariants()
	_main.queue_free()
	await _frames(EVENT_FRAMES)
	await _test_battlefield()
	await _test_sprint_noise()
	await _test_gates()

	print("")
	print("%s: %d failure(s)" % ["FAILED" if _failures > 0 else "ALL CHECKS PASSED", _failures])
	quit(1 if _failures > 0 else 0)


## The HUD help and the README controls table are read from, or checked against, the Input Map.
func _test_hud_help() -> void:
	var hud: Hud = _main.get_node("Hud")
	var help := hud.build_help_text()
	_check((hud.get_node("%HelpLabel") as Label).text == help, "the HUD help label shows the generated help")
	var readme := FileAccess.get_file_as_string("res://README.md")
	var documented: Array[PackedStringArray] = [PackedStringArray(["Dodge", "dodge"])]
	for line: Array in Hud.help_lines:
		var actions := PackedStringArray(line.slice(1))
		if actions.is_empty():
			continue
		var keys := Hud.help_keys(actions)
		_check(help.contains("%s  %s" % [keys, line[0]]), "HUD help lists %s under %s" % [line[0], keys])
		documented.append(line)
	for line in documented:
		var keys := Hud.keys_text(PackedStringArray(line.slice(1)))
		_check(readme.contains("| `%s` |" % keys),
				"README controls table has a row for `%s` (%s); update it from the Input Map" % [keys, line[0]])

	var original_events := InputMap.action_get_events("jump")
	InputMap.action_erase_events("jump")
	var rebound := InputEventKey.new()
	rebound.physical_keycode = KEY_J
	InputMap.action_add_event("jump", rebound)
	_check(hud.build_help_text().contains("J  Jump"), "rebinding jump changes the HUD help")
	InputMap.action_erase_events("jump")
	for event in original_events:
		InputMap.action_add_event("jump", event)
	_check(hud.build_help_text() == help, "restoring the binding restores the HUD help")


func _tap_wheel(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)


# --- Combat slice helpers ---------------------------------------------------------

func _test_health_component() -> void:
	var health := Health.new()
	health.max_health = 50.0
	health.reset()
	var damaged: Array[float] = []
	var deaths: Array[int] = [0]
	health.damaged.connect(func(amount: float, _hit: HitData) -> void: damaged.append(amount))
	health.died.connect(func() -> void: deaths[0] += 1)
	_check(is_equal_approx(health.apply_damage(20.0), 20.0) and is_equal_approx(health.current, 30.0),
			"Health.apply_damage removes hit points")
	health.invulnerable = true
	_check(health.apply_damage(10.0) == 0.0 and is_equal_approx(health.current, 30.0),
			"Health ignores damage while invulnerable")
	health.invulnerable = false
	_check(is_equal_approx(health.apply_damage(100.0), 30.0) and health.is_dead() and deaths[0] == 1,
			"lethal damage is clamped and emits died once")
	_check(health.apply_damage(5.0) == 0.0 and deaths[0] == 1, "a dead Health takes no more damage")
	_check(damaged == [20.0, 30.0], "damaged fires only for hits that landed (%s)" % [damaged])
	health.revive(0.5)
	_check(not health.is_dead() and is_equal_approx(health.current, 25.0), "revive restores a fraction of max health")
	health.free()


func _test_combat_invariants() -> void:
	var director := Director.new()
	director.min_spawn_distance = director.max_spawn_distance + 10.0
	_check(director.max_spawn_distance >= director.min_spawn_distance,
			"raising min_spawn_distance past max_spawn_distance raises max_spawn_distance")
	director.max_spawn_distance = director.min_spawn_distance - 5.0
	_check(director.max_spawn_distance >= director.min_spawn_distance,
			"max_spawn_distance cannot be set below min_spawn_distance")
	director.free()
	var survivor_scene: PackedScene = load("res://scenes/survivor.tscn")
	var survivor := survivor_scene.instantiate() as Survivor
	survivor.iframe_duration = survivor.dodge_duration + 1.0
	_check(survivor.iframe_duration <= survivor.dodge_duration, "iframe_duration cannot exceed dodge_duration")
	survivor.dodge_duration = survivor.iframe_duration * 0.5
	_check(survivor.iframe_duration <= survivor.dodge_duration, "shortening dodge_duration shortens iframe_duration")
	survivor.free()
	var noisy := survivor_scene.instantiate() as Survivor
	var loudness_director := Director.new()
	var loudness := loudness_director.crescendo_loudness
	loudness_director.free()
	_check(noisy.sprint_noise_radius < loudness, "sprint footsteps stay below the crescendo loudness (%.0f < %.0f)" % [noisy.sprint_noise_radius, loudness])
	_check(noisy.sprint_noise_radius >= 10.0 and noisy.sprint_noise_radius <= 18.0, "sprint footsteps carry past the old 9 m but stay moderate (%.0f m, rebalanced from 26 m)" % noisy.sprint_noise_radius)
	noisy.free()


func _place_body(body: CharacterBody3D, pos: Vector3, yaw: float = 0.0) -> void:
	body.global_position = pos
	body.rotation.y = yaw
	body.velocity = Vector3.ZERO
	body.reset_physics_interpolation()


## Waits up to `max_seconds` for `condition` to become true. Returns whether it did.
func _wait_for(condition: Callable, max_seconds: float) -> bool:
	for i in _tick_count(max_seconds):
		if condition.call():
			return true
		await physics_frame
	return condition.call()


func _set_enabled(node: Node, enabled: bool) -> void:
	node.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED


func _test_battlefield() -> void:
	var scene: PackedScene = load("res://scenes/battlefield.tscn")
	_check(scene != null, "battlefield scene loads")
	var field := scene.instantiate()
	var director: Director = field.get_node("Director")
	director.active = false # Driven by hand below.
	root.add_child(field)
	await _seconds(LOAD_SECONDS)

	var survivor: Survivor = field.get_node("Survivor")
	var enemy: Enemy = field.get_node("Enemies/Enemy1")
	var brute: Enemy = field.get_node("Enemies/Brute1")
	var allies: Array[AllyFighter] = [field.get_node("Allies/Ally1"), field.get_node("Allies/Ally2")]
	var region: NavigationRegion3D = field.get_node("NavigationRegion3D")
	var hud: CombatHud = field.get_node("CombatHud")
	_check(region.navigation_mesh.get_polygon_count() > 0,
			"navmesh is baked (%d polygons)" % region.navigation_mesh.get_polygon_count())
	_check(survivor.is_on_floor() and survivor.state == Survivor.State.FREE, "survivor stands on the battlefield floor")
	_check(survivor.profile == survivor.heavy_profile, "survivor keeps the Player movement profiles")
	_check(field.get_node_or_null("CrescendoTrigger") is CrescendoTrigger and field.get_node_or_null("SafeRoom") is SafeRoom,
			"battlefield has a crescendo trigger and a safe room")

	for gate in get_nodes_in_group(Gate.GROUP):
		(gate as Gate).active = false # Gates have their own test below.

	# Isolate one enemy and the survivor.
	for ally in allies:
		_set_enabled(ally, false)
	_set_enabled(brute, false)

	# --- Enemy sees the survivor and chases on the navmesh ---
	var enemy_log: Array = []
	enemy.state_changed.connect(func(s: Enemy.State, _old: Enemy.State) -> void: enemy_log.append([s, Time.get_ticks_msec()]))
	_place_body(enemy, Vector3(0, 0.1, -14), PI) # Facing +Z, toward the survivor.
	_place_body(survivor, Vector3(0, 0.1, -3))
	var chased := await _wait_for(func() -> bool: return enemy.state == Enemy.State.CHASE, NOTICE_TIMEOUT_SECONDS)
	_check(chased, "enemy spots the survivor and reaches CHASE (state %s)" % enemy.get_state_name())
	_check(NavigationServer3D.map_get_iteration_id((enemy.get_node("NavigationAgent3D") as NavigationAgent3D).get_navigation_map()) > 0,
			"navigation map is active")
	var start_distance := enemy.global_position.distance_to(survivor.global_position)
	await _seconds(CHASE_OBSERVE_SECONDS)
	var chase_distance := enemy.global_position.distance_to(survivor.global_position)
	_check(chase_distance < start_distance - 1.0,
			"chasing enemy closes in (%.1f m -> %.1f m)" % [start_distance, chase_distance])

	# --- The telegraphed attack lands and staggers the survivor ---
	var survivor_states: Array = []
	survivor.state_changed.connect(func(s: Survivor.State, _old: Survivor.State) -> void: survivor_states.append(s))
	var full := survivor.health.max_health
	var hit := await _wait_for(func() -> bool: return survivor.health.current < full, ATTACK_TIMEOUT_SECONDS)
	_check(hit, "enemy strike damages the survivor (%.0f / %.0f)" % [survivor.health.current, full])
	_check(is_equal_approx(full - survivor.health.current, enemy.hitbox.damage),
			"one strike removes the hitbox damage (%.0f)" % (full - survivor.health.current))
	_check(Survivor.State.STAGGER in survivor_states or Survivor.State.KNOCKDOWN in survivor_states,
			"a hit staggers the survivor")
	var windup_ms := _state_duration_ms(enemy_log, Enemy.State.WINDUP, Enemy.State.STRIKE)
	_check(windup_ms >= enemy.windup_time * 1000.0 - 40.0,
			"attack is telegraphed by a %.0f ms windup before the strike" % windup_ms)
	_check(not survivor.hurtbox.take_hit(HitData.create(10.0, enemy)), "post-hit grace blocks an immediate second hit")

	# --- Dodge i-frames ---
	_set_enabled(enemy, false)
	await _wait_for(func() -> bool: return survivor.state == Survivor.State.FREE and not survivor.is_invulnerable(), RECOVERY_TIMEOUT_SECONDS)
	var before := survivor.health.current
	_check(survivor.dodge(Vector3.RIGHT), "survivor can dodge")
	_check(survivor.is_invulnerable(), "dodge grants invulnerability frames")
	_check(not survivor.hurtbox.take_hit(HitData.create(25.0, enemy, Vector3.FORWARD, 5.0))
			and is_equal_approx(survivor.health.current, before), "i-frames block damage")
	_check(not survivor.dodge(Vector3.LEFT), "cannot dodge again mid-dodge")
	await _wait_for(func() -> bool: return survivor.state == Survivor.State.FREE, ACTION_END_TIMEOUT_SECONDS)
	_check(not survivor.is_invulnerable(), "i-frames end after the dodge")
	_check(not survivor.can_dodge(), "dodge has a cooldown")
	_check(survivor.hurtbox.take_hit(HitData.create(5.0, enemy)) and survivor.health.current < before,
			"damage lands again after the i-frames")

	# A real strike during i-frames: dodge in place right before the windup ends.
	# Reset the enemy 6 m ahead of the survivor, facing it, so the check does not depend
	# on where the earlier fight happened to leave them.
	_place_body(enemy, survivor.global_position + Vector3(0, 0, -6))
	enemy.rotation.y = PI
	_set_enabled(enemy, true)
	await _wait_for(func() -> bool: return survivor.can_dodge() and not survivor.is_invulnerable(), RECOVERY_TIMEOUT_SECONDS)
	var speed := survivor.dodge_speed
	survivor.dodge_speed = 0.0
	var late := await _wait_for(func() -> bool: return enemy.get_windup_progress() > 0.85, ATTACK_TIMEOUT_SECONDS)
	before = survivor.health.current
	survivor.dodge(Vector3.RIGHT)
	await _wait_for(func() -> bool: return enemy.state == Enemy.State.RECOVER, ACTION_END_TIMEOUT_SECONDS)
	_check(late and enemy.state == Enemy.State.RECOVER and is_equal_approx(survivor.health.current, before),
			"a strike that lands during i-frames does no damage")
	survivor.dodge_speed = speed

	# --- Downed and revived by an ally ---
	_set_enabled(enemy, false)
	_place_body(enemy, Vector3(-15, 0.1, -50))
	await _wait_for(func() -> bool: return not survivor.is_invulnerable() and survivor.state == Survivor.State.FREE, RECOVERY_TIMEOUT_SECONDS)
	survivor.hurtbox.take_hit(HitData.create(1000.0, enemy))
	_check(survivor.is_downed(), "lethal damage downs the survivor")
	_check(hud.build_status_text().contains("DOWNED"), "HUD shows the downed state")
	_check(not survivor.dodge(Vector3.RIGHT), "a downed survivor cannot dodge")
	for ally in allies:
		_set_enabled(ally, true)
	var revived := await _wait_for(func() -> bool: return not survivor.is_downed(), ALLY_TIMEOUT_SECONDS)
	_check(revived, "an ally walks over and revives the downed survivor")
	_check(survivor.health.current > 0.0, "revived survivor has health (%.0f)" % survivor.health.current)

	# --- Allies shoot enemies; enough damage staggers and kills ---
	var basic := (load("res://scenes/enemy.tscn") as PackedScene).instantiate() as Enemy
	var brute_probe := (load("res://scenes/brute.tscn") as PackedScene).instantiate() as Enemy
	_check(basic.chase_speed >= survivor_heavy_sprint,
			"basic enemy chases at least as fast as the survivor sprints (%.1f vs %.1f m/s)"
			% [basic.chase_speed, survivor_heavy_sprint])
	_check(brute_probe.chase_speed < basic.chase_speed,
			"brute chases slower than the basic enemy (%.1f < %.1f m/s)" % [brute_probe.chase_speed, basic.chase_speed])
	_check(basic.sprint_chase_factor < 1.0 and basic.sprint_chase_factor >= 0.5,
			"chasers slow down against a sprinter, but not below half speed (factor %.2f)" % basic.sprint_chase_factor)
	_check(is_equal_approx(basic.chase_speed_against(null), basic.chase_speed), "no target (or a non-sprinting one) is chased at full chase_speed")
	_check(basic.chase_speed * basic.sprint_chase_factor < survivor_heavy_sprint,
			"a sprinter outruns a chaser (%.1f < %.1f m/s)" % [basic.chase_speed * basic.sprint_chase_factor, survivor_heavy_sprint])
	basic.free()
	brute_probe.free()
	var pair_dps := 0.0
	for ally in allies:
		pair_dps += ally.damage / ally.fire_interval
	_check(pair_dps > 19.0 and pair_dps < 23.0, "the two allies deal about 21 damage per second (%.1f)" % pair_dps)
	enemy_log.clear()
	_place_body(enemy, survivor.global_position + Vector3(0, 0, -12), PI)
	_set_enabled(enemy, true)
	var shot := await _wait_for(func() -> bool: return enemy.health.current < enemy.health.max_health, FIRST_SHOT_TIMEOUT_SECONDS)
	_check(shot, "allied fighters hit an enemy with hitscan fire")
	var killed := await _wait_for(func() -> bool: return enemy.is_dead(), ALLY_TIMEOUT_SECONDS)
	_check(killed, "allied fire kills the enemy")
	_check(enemy_log.any(func(e: Array) -> bool: return e[0] == Enemy.State.STAGGER),
			"enough damage in a short time staggers the enemy")

	# --- Director phases ---
	_place_body(survivor, Vector3(0, 0.1, 6))
	survivor.respawn()
	director.peak_duration = 1.0
	director.relax_duration = 0.5
	director.relax_exit_stress = 100.0
	director.build_up_spawn_interval = 0.2
	director.peak_spawn_interval = 0.2
	director.hide_spawns_from_camera = false
	director.max_alive = 50
	var phases: Array = []
	director.phase_changed.connect(func(p: Director.Phase, _old: Director.Phase) -> void: phases.append(p))
	var spawned: Array[Enemy] = []
	director.enemy_spawned.connect(func(e: Enemy) -> void: spawned.append(e))
	director.active = true
	_check(director.phase == Director.Phase.BUILD_UP, "director starts in BUILD_UP")
	director.add_stress(-100.0)
	director._spawn_timer = 0.0
	var trickle := await _wait_for(func() -> bool: return not spawned.is_empty(), SPAWN_TIMEOUT_SECONDS)
	_check(trickle, "director spawns enemies during BUILD_UP")
	director.add_stress(100.0)
	await _frames(EVENT_FRAMES)
	_check(director.phase == Director.Phase.PEAK, "high stress moves the director to PEAK")
	var relaxed := await _wait_for(func() -> bool: return director.phase == Director.Phase.RELAX, PHASE_TIMEOUT_SECONDS)
	_check(relaxed, "PEAK fades to RELAX after peak_duration")
	_check(not director.spawns_allowed() and director.spawn_enemy() == null, "no spawns while relaxing")
	director.stress = 0.0
	var rebuilt := await _wait_for(func() -> bool: return director.phase == Director.Phase.BUILD_UP, PHASE_TIMEOUT_SECONDS)
	_check(rebuilt, "RELAX returns to BUILD_UP")
	_check(phases.slice(0, 3) == [Director.Phase.PEAK, Director.Phase.RELAX, Director.Phase.BUILD_UP],
			"phase order is BUILD_UP -> PEAK -> RELAX -> BUILD_UP")
	var damage_stress := director.stress
	survivor.hurtbox.take_hit(HitData.create(10.0, enemy))
	_check(director.stress > damage_stress, "damage to the survivor raises stress")

	# --- Crescendo trigger forces a peak ---
	for e in spawned:
		if is_instance_valid(e):
			e.health.apply_damage(99999.0)
	spawned.clear()
	director.stress = 0.0
	director.crescendo_peak_duration = 30.0
	var trigger: CrescendoTrigger = field.get_node("CrescendoTrigger")
	var crescendos: Array[int] = [0]
	director.crescendo_started.connect(func(_origin: Vector3) -> void: crescendos[0] += 1)
	_place_body(survivor, _ground_under(trigger) + Vector3(0, 0, ALARM_TRIGGER_OFFSET))
	var fired := await _wait_for(func() -> bool: return trigger.has_fired(), REACT_TIMEOUT_SECONDS)
	_check(fired, "walking into the alarm sets off the crescendo trigger")
	_check(crescendos[0] == 1 and director.phase == Director.Phase.PEAK, "crescendo noise forces a PEAK")
	_check(spawned.size() >= 1, "crescendo sends a wave (%d enemies)" % spawned.size())
	_check(spawned.all(func(e: Enemy) -> bool: return e.state == Enemy.State.CHASE), "crescendo enemies hunt the survivor")
	_check(not trigger.trigger(), "a one-shot crescendo trigger fires only once")

	# --- Safe room pauses the director ---
	for e in get_nodes_in_group(Enemy.GROUP):
		(e as Enemy).health.apply_damage(99999.0)
	await _wait_for(func() -> bool: return survivor.state == Survivor.State.FREE, RECOVERY_TIMEOUT_SECONDS)
	var safe_room: SafeRoom = field.get_node("SafeRoom")
	_place_body(survivor, _ground_under(safe_room))
	var safe := await _wait_for(func() -> bool: return director.phase == Director.Phase.SAFE, REACT_TIMEOUT_SECONDS)
	_check(safe, "entering the safe room switches the director to SAFE")
	_check(director.spawn_enemy() == null, "no spawns while in the safe room")
	_check(hud.build_status_text().contains("Director: SAFE") and hud.build_status_text().contains("Stress"),
			"HUD shows director phase and stress")
	survivor.health.current = 50.0
	await _seconds(SHORT_PAUSE_SECONDS)
	_check(survivor.health.current > 50.0, "the safe room heals the survivor (%.1f)" % survivor.health.current)
	_place_body(survivor, _ground_under(safe_room) + Vector3(0, 0, SAFE_ROOM_EXIT_OFFSET))
	var left := await _wait_for(func() -> bool: return director.phase == Director.Phase.RELAX, REACT_TIMEOUT_SECONDS)
	_check(left, "leaving the safe room hands pacing back (RELAX)")

	field.queue_free()
	await _frames(EVENT_FRAMES)


## Milliseconds between the latest entry into `from_state` and the following entry into `to_state`.
func _state_duration_ms(entries: Array, from_state: int, to_state: int) -> float:
	for i in range(entries.size() - 1, 0, -1):
		if entries[i][0] == to_state and entries[i - 1][0] == from_state:
			var to_ms: int = entries[i][1]
			var from_ms: int = entries[i - 1][1]
			return float(to_ms - from_ms)
	return 0.0


## Sprinting is loud: it wakes things farther away and brings the next spawn sooner. Walking does neither.
func _test_sprint_noise() -> void:
	var field: Node = (load("res://scenes/battlefield.tscn") as PackedScene).instantiate()
	var director: Director = field.get_node("Director")
	director.active = false
	root.add_child(field)
	await _seconds(LOAD_SECONDS)
	var survivor: Survivor = field.get_node("Survivor")
	var enemy: Enemy = field.get_node("Enemies/Enemy1")
	for node: String in ["Enemies/Brute1", "Allies/Ally1", "Allies/Ally2"]:
		_set_enabled(field.get_node(node), false)
	for gate in get_nodes_in_group(Gate.GROUP):
		(gate as Gate).active = false

	# --- Director: only the survivor's own footsteps pull the spawn closer, and only in BUILD_UP ---
	director.active = true
	director.initial_delay = 600.0
	var origin := survivor.global_position
	var step := director.noise_spawn_pull
	_check(step > 0.0, "noise_spawn_pull is positive by default (%.2f s)" % step)
	director._spawn_timer = 100.0
	director.hear_noise(origin, survivor.sprint_noise_radius, survivor)
	_check(is_equal_approx(director._spawn_timer, 100.0 - step), "a sprint footstep pulls the next spawn closer by noise_spawn_pull")
	director._spawn_timer = 100.0
	director.hear_noise(origin, survivor.sprint_noise_radius, enemy)
	_check(is_equal_approx(director._spawn_timer, 100.0), "noise from anything but the survivor does not pull spawns")
	director._spawn_timer = 0.1
	director.hear_noise(origin, survivor.sprint_noise_radius, survivor)
	_check(director._spawn_timer == 0.0, "the pull never takes the spawn timer below zero")
	director._set_phase(Director.Phase.RELAX)
	director._spawn_timer = 100.0
	director.hear_noise(origin, survivor.sprint_noise_radius, survivor)
	_check(is_equal_approx(director._spawn_timer, 100.0), "no pull while the director is relaxing")
	director._set_phase(Director.Phase.PEAK)
	director._spawn_timer = 100.0
	director.hear_noise(origin, survivor.sprint_noise_radius, survivor)
	_check(is_equal_approx(director._spawn_timer, 100.0), "no pull during a peak (spawns already come fast)")
	director._set_phase(Director.Phase.BUILD_UP)

	# --- Real movement: sprinting pulls spawns closer than walking does ---
	director.build_up_spawn_interval = 600.0
	var drops: Array[float] = []
	for sprint: bool in [false, true]:
		_place_body(survivor, Vector3(6, 0.1, 8))
		director._spawn_timer = 100.0
		await _seconds(SETTLE_SECONDS)
		var before := director._spawn_timer
		Input.action_press("move_forward")
		if sprint:
			Input.action_press("sprint")
		await _seconds(NOISE_SAMPLE_SECONDS)
		_release_all()
		drops.append(before - director._spawn_timer)
	_check(drops[0] > 0.9 and drops[0] < 1.2, "walking only runs the spawn clock (%.2f s in 1 s)" % drops[0])
	_check(drops[1] > drops[0] + 0.4, "sprinting for 1 s pulls the next spawn closer (%.2f s vs %.2f s walking)" % [drops[1], drops[0]])
	director.active = false

	# --- Enemies: an enemy 18 m behind, facing away, hears a sprint but not a walk ---
	await _seconds(ENEMY_SETTLE_SECONDS)
	_set_enabled(enemy, true)
	for sprint: bool in [false, true]:
		_place_body(survivor, Vector3(6, 0.1, -16))
		_place_body(enemy, Vector3(6, 0.1, 2), PI) # Facing +Z, away from the survivor.
		enemy.state = Enemy.State.IDLE
		await _seconds(SETTLE_SECONDS)
		Input.action_press("move_forward")
		if sprint:
			Input.action_press("sprint")
		await _seconds(HEARING_SAMPLE_SECONDS)
		_release_all()
		var distance := enemy.global_position.distance_to(survivor.global_position)
		var heard := enemy.state == Enemy.State.INVESTIGATE or enemy.state == Enemy.State.CHASE
		if sprint:
			_check(heard and distance > 9.0, "sprinting is heard by an enemy %.0f m away (state %s)" % [distance, enemy.get_state_name()])
		else:
			_check(not heard, "walking is not heard by the same enemy (state %s)" % enemy.get_state_name())

	field.queue_free()
	await _frames(EVENT_FRAMES)


## True when the camera has a clear line to the chest of something standing at `position`
## (a simpler check than SightCheck, used to double-check it).
func _camera_sees(camera: Camera3D, position: Vector3) -> bool:
	var chest := position + Vector3.UP * 1.1
	if not camera.is_position_in_frustum(chest):
		return false
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, chest, Layers.WORLD)
	return camera.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _gate_enemies(gate_name: String) -> Array[Enemy]:
	var result: Array[Enemy] = []
	for node in get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy.has_meta(&"gate") and enemy.get_meta(&"gate") == gate_name and not enemy.is_queued_for_deletion():
			result.append(enemy)
	return result


## Ambush gates: dormant enemies load out of view, wait, and spring once.
func _test_gates() -> void:
	var field: Node = (load("res://scenes/battlefield.tscn") as PackedScene).instantiate()
	var director: Director = field.get_node("Director")
	director.active = false
	root.add_child(field)
	await _seconds(LOAD_SECONDS)
	var survivor: Survivor = field.get_node("Survivor")
	var hud: CombatHud = field.get_node("CombatHud")
	var gate1: Gate = field.get_node("Gates/Gate1")
	var gate2: Gate = field.get_node("Gates/Gate2")
	var gate3: Gate = field.get_node("Gates/Gate3")
	for node: String in ["Enemies/Enemy1", "Enemies/Brute1", "Allies/Ally1", "Allies/Ally2"]:
		_set_enabled(field.get_node(node), false)
	for gate: Gate in [gate1, gate2, gate3]:
		gate.active = false
		gate.armed = true
		gate.planned_count = 3
	director.initial_delay = 600.0
	director.build_up_spawn_interval = 1.0e9
	director.active = true
	director._spawn_timer = 1.0e9
	_check(get_nodes_in_group(Gate.GROUP).size() == 3, "the battlefield has three ambush gates")
	var safe_room_z := (field.get_node("SafeRoom") as Node3D).global_position.z
	var gates_before_safe_room := get_nodes_in_group(Gate.GROUP).filter(
			func(g: Node) -> bool: return (g as Node3D).global_position.z > safe_room_z and (g as Node3D).global_position.z < safe_room_z + GATE_BEFORE_SAFE_ROOM_RANGE)
	_check(not gates_before_safe_room.is_empty(), "one gate sits just before the safe room")

	# --- Invariants ---
	var probe := Gate.new()
	probe.strike_distance = 40.0
	_check(probe.load_distance >= probe.strike_distance + Gate.TRIGGER_GAP, "raising strike_distance raises load_distance")
	probe.load_distance = 10.0
	_check(probe.load_distance >= probe.strike_distance + Gate.TRIGGER_GAP, "load_distance cannot be set below the strike trigger")
	probe.unload_distance = 11.0
	_check(probe.unload_distance >= probe.load_distance + 1.0, "unload_distance stays beyond load_distance")
	probe.free()

	# --- Dormant enemy behaviour ---
	var scene: PackedScene = load("res://scenes/enemy.tscn")
	var sleeper := scene.instantiate() as Enemy
	field.add_child(sleeper)
	_place_body(sleeper, Vector3(-6, 0.1, 6))
	_place_body(survivor, Vector3(-6, 0.1, 4)) # 2 m in front of it, well inside its sensing range.
	sleeper.ambush_growl_interval = 0.5
	sleeper.ambush()
	var growls: Array[int] = [0]
	sleeper.growled.connect(func() -> void: growls[0] += 1)
	sleeper.hear_noise(sleeper.global_position, 60.0, survivor)
	await _seconds(DORMANT_OBSERVE_SECONDS)
	_check(sleeper.state == Enemy.State.AMBUSH, "a dormant enemy ignores noise and a survivor standing next to it")
	_check(growls[0] >= 1, "a dormant enemy growls now and then as a hint (%d)" % growls[0])
	sleeper.hurtbox.take_hit(HitData.create(5.0, survivor))
	var woke := await _wait_for(func() -> bool: return sleeper.state != Enemy.State.AMBUSH, REACT_TIMEOUT_SECONDS)
	_check(woke, "shooting a dormant enemy wakes it (state %s)" % sleeper.get_state_name())
	sleeper.queue_free()

	# --- Loading: out of view, far enough, only when approaching ---
	_place_body(survivor, Vector3(0, 0.1, -16))
	await _seconds(CAMERA_CATCH_UP_SECONDS) # Let the camera catch up.
	var camera := root.get_camera_3d()
	_check(camera != null, "the battlefield has an active camera")
	_check(gate1.hidden_closets().size() == 2, "both closets of a gate are hidden from the approach side")
	var visible_loads: Array = []
	gate1.loaded.connect(func(_count: int) -> void:
		for e in gate1.enemies:
			visible_loads.append([SightCheck.is_hidden(camera, e.global_position), not _camera_sees(camera, e.global_position),
					e.global_position.distance_to(survivor.global_position) >= gate1.min_load_distance]))
	gate1.active = true
	var loaded := await _wait_for(func() -> bool: return gate1.state == Gate.State.LOADED, GATE_LOAD_TIMEOUT_SECONDS)
	_check(loaded, "a gate loads when the survivor comes within its load distance (%.0f m)" % gate1.flat_distance())
	_check(gate1.enemies.size() == 2, "a gate loads the planned number of enemies, up to its closets (%d of 3)" % gate1.enemies.size())
	_check(not visible_loads.is_empty() and visible_loads.all(func(r: Array) -> bool: return r[0]),
			"dormant enemies are out of the camera's view when they load (multi-height check)")
	_check(visible_loads.all(func(r: Array) -> bool: return r[1]), "...and a plain line-of-sight check agrees")
	_check(visible_loads.all(func(r: Array) -> bool: return r[2]), "...and they load at least min_load_distance away")
	_check(gate1.enemies.all(func(e: Enemy) -> bool: return e.state == Enemy.State.AMBUSH), "loaded enemies are dormant")
	gate1.active = false
	_place_body(survivor, _approach(gate1, -BEYOND_GATE_LOOK_BACK)) # Beyond the gate, looking back at its closets.
	rig_face(field, PI)
	await _seconds(CAMERA_TURN_SECONDS)
	_check(gate1.hidden_closets().is_empty(), "closets the camera can see are never used")
	rig_face(field, 0.0)
	await _seconds(CAMERA_TURN_SECONDS)
	gate1.active = true

	# --- Nothing attacks before the strike trigger ---
	_place_body(survivor, Vector3(0, 0.1, -16))
	await _seconds(GATE_WATCH_SECONDS)
	_check(gate1.state == Gate.State.LOADED and gate1.enemies.all(func(e: Enemy) -> bool: return e.state == Enemy.State.AMBUSH),
			"enemies stay dormant while the survivor is far from the gate")
	_place_body(survivor, _approach(gate1, gate1.strike_distance + OUTSIDE_STRIKE_MARGIN))
	await _seconds(GATE_LOAD_WAIT_SECONDS)
	_check(gate1.state == Gate.State.LOADED and gate1.enemies.all(func(e: Enemy) -> bool: return e.state == Enemy.State.AMBUSH),
			"enemies stay dormant just outside the strike distance")
	_check(is_equal_approx(survivor.health.current, survivor.health.max_health), "the survivor is untouched before the strike")

	# --- The strike fires once, with readable windups ---
	var strikes: Array[int] = [0]
	gate1.struck.connect(func(_count: int) -> void: strikes[0] += 1)
	var ambushers: Array[Enemy] = gate1.enemies.duplicate()
	var logs: Dictionary[Enemy, Array] = {}
	for e in ambushers:
		logs[e] = []
		e.state_changed.connect(func(st: Enemy.State, _old: Enemy.State) -> void: logs[e].append([st, Time.get_ticks_msec()]))
	survivor.health.invulnerable = true
	_place_body(survivor, _approach(gate1, gate1.strike_distance - INSIDE_STRIKE_MARGIN))
	await _frames(EVENT_FRAMES)
	_check(strikes[0] == 1 and gate1.state == Gate.State.FIRED, "reaching the strike distance fires the gate once")
	var closest := 999.0
	for e in ambushers:
		closest = minf(closest, e.global_position.distance_to(survivor.global_position))
	_check(closest > ambushers[0].attack_range + 2.0, "no sprung enemy starts within striking range (%.1f m)" % closest)
	var chasing := await _wait_for(func() -> bool: return ambushers.any(func(e: Enemy) -> bool: return e.state == Enemy.State.CHASE), SPRING_TIMEOUT_SECONDS)
	_check(chasing, "sprung enemies chase after their short wake-up")
	var winding := await _wait_for(func() -> bool: return ambushers.any(func(e: Enemy) -> bool: return e.state == Enemy.State.WINDUP), ATTACK_TIMEOUT_SECONDS)
	_check(winding, "sprung enemies attack through the normal windup")
	await _wait_for(func() -> bool: return ambushers.any(func(e: Enemy) -> bool: return e.state == Enemy.State.STRIKE), STRIKE_TIMEOUT_SECONDS)
	var shortest := 99999.0
	_check(ambushers.any(func(e: Enemy) -> bool: return _state_duration_ms(logs[e], Enemy.State.WINDUP, Enemy.State.STRIKE) > 0.0), "a gate enemy completes a windup into a strike")
	for e in ambushers:
		var ms := _state_duration_ms(logs[e], Enemy.State.WINDUP, Enemy.State.STRIKE)
		if ms > 0.0:
			shortest = minf(shortest, ms)
	_check(shortest >= ambushers[0].windup_time * 1000.0 * 0.85, "every gate strike has the full readable windup (%.0f ms)" % shortest)
	_place_body(survivor, Vector3(0, 0.1, -10))
	await _seconds(SHORT_PAUSE_SECONDS)
	_place_body(survivor, _approach(gate1, gate1.strike_distance - INSIDE_STRIKE_MARGIN))
	await _seconds(GATE_REENTRY_SECONDS)
	_check(strikes[0] == 1 and gate1.state == Gate.State.FIRED, "a gate that has fired never fires again")
	_check(_gate_enemies("Gate1").size() == ambushers.size(), "a fired gate does not reload")
	survivor.health.invulnerable = false
	for node in get_nodes_in_group(Enemy.GROUP):
		(node as Enemy).health.apply_damage(99999.0)
	await _seconds(SHORT_PAUSE_SECONDS)
	# Gate seed 2 leaves Gate2 off, so this run always covers respawning with that gate disarmed.
	director.plan_gates(2)
	survivor.respawn()
	# Respawning replans the gates; this test drives every gate by hand and keeps director spawns off.
	for gate: Gate in [gate1, gate2, gate3]:
		gate.armed = true
		gate.planned_count = 3
	director._spawn_timer = 1.0e9

	# --- No gates while relaxing or in a safe room ---
	director._set_phase(Director.Phase.RELAX)
	director.stress = 0.0
	gate2.active = true
	_place_body(survivor, _approach(gate2, GATE_APPROACH_DISTANCE))
	await _seconds(GATE_LOAD_WAIT_SECONDS)
	_check(gate2.state == Gate.State.IDLE and gate2.enemies.is_empty(), "a gate does not load during RELAX")
	_check(director.request_gate_enemies(gate2) == 0, "the director sends no gate enemies during RELAX")
	director._set_phase(Director.Phase.BUILD_UP)
	director.enter_safe_room()
	gate3.active = true
	_place_body(survivor, _approach(gate3, GATE_APPROACH_DISTANCE))
	await _seconds(GATE_LOAD_WAIT_SECONDS)
	_check(director.phase == Director.Phase.SAFE and gate3.state == Gate.State.IDLE and gate3.enemies.is_empty(),
			"a gate does not load while the director is in a safe room")
	_check(director.request_gate_enemies(gate3) == 0, "the director sends no gate enemies in a safe room")
	director.exit_safe_room()
	director._set_phase(Director.Phase.BUILD_UP)
	var loaded_again := await _wait_for(func() -> bool: return gate3.state == Gate.State.LOADED, GATE_LOAD_TIMEOUT_SECONDS)
	_check(loaded_again, "the gate loads once pacing allows it again")
	# Loaded, then the pacing turns to RELAX before the strike: the gate stands down.
	var waiting: Array[Enemy] = gate3.enemies.duplicate()
	director._set_phase(Director.Phase.RELAX)
	_place_body(survivor, _approach(gate3, gate3.strike_distance - INSIDE_STRIKE_MARGIN))
	await _seconds(SETTLE_SECONDS)
	_check(gate3.state == Gate.State.STOOD_DOWN, "a loaded gate stands down if the director is relaxing at strike time")
	var still_alive := waiting.filter(func(e: Variant) -> bool: return is_instance_valid(e))
	_check(still_alive.all(func(e: Enemy) -> bool: return e.is_queued_for_deletion() or e.state == Enemy.State.AMBUSH),
			"standing down never springs the enemies")
	await _seconds(SETTLE_SECONDS)
	_check(waiting.all(func(e: Variant) -> bool: return not is_instance_valid(e)), "standing down removes the dormant enemies")

	# --- Backtracking unloads a loaded gate, and it can load again ---
	director._set_phase(Director.Phase.BUILD_UP)
	gate2.state = Gate.State.IDLE
	_place_body(survivor, _approach(gate2, GATE_APPROACH_DISTANCE))
	var loaded2 := await _wait_for(func() -> bool: return gate2.state == Gate.State.LOADED, GATE_LOAD_TIMEOUT_SECONDS)
	_check(loaded2, "gate 2 loads on approach")
	var sleepers: Array[Enemy] = gate2.enemies.duplicate()
	_place_body(survivor, _approach(gate2, gate2.unload_distance + BEYOND_UNLOAD_MARGIN))
	await _seconds(SETTLE_SECONDS)
	_check(gate2.state == Gate.State.IDLE, "backtracking far away resets a loaded gate")
	await _seconds(SETTLE_SECONDS)
	_check(sleepers.all(func(e: Variant) -> bool: return not is_instance_valid(e)), "dormant enemies are removed when the survivor backtracks")
	_place_body(survivor, _approach(gate2, GATE_APPROACH_DISTANCE))
	var reloaded := await _wait_for(func() -> bool: return gate2.state == Gate.State.LOADED, GATE_LOAD_TIMEOUT_SECONDS)
	_check(reloaded, "an unloaded gate loads again on the next approach")
	gate2._free_enemies()
	gate2.state = Gate.State.STOOD_DOWN

	# --- The director picks live gates from a seed ---
	director.min_live_gates = 1
	director.max_live_gates = 2
	director.gate_min_enemies = 1
	director.gate_max_enemies = 4
	var plans: Array[Array] = []
	for seed_value: int in [11, 11, 12, 13, 14, 15, 16, 17, 18]:
		var live := director.plan_gates(seed_value)
		var plan: Array = []
		for gate: Gate in [gate1, gate2, gate3]:
			plan.append([gate.armed, gate.planned_count])
		plans.append(plan)
		_check(live.size() >= 1 and live.size() <= 2, "seed %d makes %d gate(s) live (limits 1..2)" % [seed_value, live.size()])
	_check(plans[0] == plans[1], "the same seed gives the same live gates and strengths")
	var distinct := {}
	for plan: Array in plans:
		distinct[str(plan)] = true
	_check(distinct.size() > 1, "different seeds give different plans (%d distinct)" % distinct.size())
	_check(plans.all(func(plan: Array) -> bool: return plan.all(func(g: Array) -> bool: return g[1] >= 1 and g[1] <= 4)),
			"planned gate strengths stay within the limits")
	director.min_live_gates = 6
	_check(director.max_live_gates >= 6, "raising min_live_gates raises max_live_gates")
	_check(director.plan_gates(5).size() == 3, "more live gates than gates just makes them all live")

	# --- Stress and the alive limit scale a gate's strength ---
	gate1.armed = true
	gate1.planned_count = 4
	director._set_phase(Director.Phase.BUILD_UP)
	director.stress = 0.0
	director.max_alive = 50
	_check(director.request_gate_enemies(gate1) == 4, "a calm survivor faces the full planned gate strength")
	director.stress = 100.0
	_check(director.request_gate_enemies(gate1) == 2, "a stressed survivor faces a reduced gate strength")
	director.max_alive = 1
	_check(director.request_gate_enemies(gate1) <= 1, "the alive limit caps gate strength")
	gate1.armed = false
	director.max_alive = 50
	_check(director.request_gate_enemies(gate1) == 0, "a gate that is not live this run never sends enemies")

	# --- HUD ---
	# Respawning above reset Gate1, so give the HUD a fired gate to show again.
	gate1.state = Gate.State.FIRED
	var text := hud.build_status_text()
	_check(text.contains("Gates:") and text.contains("Gate1: FIRED") and text.contains("Gate2: skipped"),
			"the debug HUD lists the state of each gate")

	field.queue_free()
	await _frames(EVENT_FRAMES)


## A spot on the floor at a node's position (nodes such as triggers sit above the floor).
func _ground_under(node: Node3D) -> Vector3:
	var pos := node.global_position
	return Vector3(pos.x, 0.1, pos.z)


## A spot on the route `distance` metres before `gate`, on its centre line (gates face down -Z,
## so the approach side is +Z). Negative distances are beyond the gate.
func _approach(gate: Gate, distance: float) -> Vector3:
	return gate.global_position + Vector3(0, 0.1, distance)


## Turns the battlefield's camera rig to face `yaw` (0 faces down the route, PI faces back at the start).
func rig_face(field: Node, yaw: float) -> void:
	var rig: CameraRig = field.get_node("CameraRig")
	rig._yaw = yaw
	rig._apply_rotation()
