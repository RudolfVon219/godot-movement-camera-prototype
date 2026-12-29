class_name Director
extends Node
## Pacing director in the style of an "AI Director": it watches how stressed the
## survivor is and decides when to send enemies and when to back off.
##
## Phases:
##   BUILD_UP  Enemies trickle in every build_up_spawn_interval. Stress rises
##             with damage taken and with enemies chasing nearby.
##   PEAK      Entered when stress reaches peak_threshold (or a crescendo noise
##             forces it). Spawns faster for peak_duration seconds.
##   RELAX     No spawns for at least relax_duration and until stress falls
##             below relax_exit_stress. Then back to BUILD_UP.
##   SAFE      The survivor is in a safe room: no spawns, stress drains fast.
##             Leaving the safe room starts a RELAX.
## Any noise at least crescendo_loudness wide (a car alarm, say) is a
## crescendo: an immediate wave of hunters and a long, forced PEAK.

signal phase_changed(new_phase: Phase, old_phase: Phase)
signal enemy_spawned(enemy: Enemy)
signal crescendo_started(origin: Vector3)
## Emitted after the survivor respawns and the encounter has been reset.
signal run_reset

enum Phase { BUILD_UP, PEAK, RELAX, SAFE }

## Goal-distance change above this in one sample is a respawn/teleport, not walking (m).
const GOAL_TELEPORT_DISTANCE: float = 5.0

## When false the director does nothing at all (no stress, no phases, no spawns).
@export var active: bool = true
## The survivor whose stress is tracked and who spawned enemies hunt.
@export var survivor: Survivor
## Marker3D children of this node are the candidate spawn points.
@export var spawn_points: Node3D
## Spawned enemies are added here (defaults to this node's parent).
@export var enemy_container: Node3D
@export var enemy_scene: PackedScene
## Optional heavier enemy, spawned with brute_chance.
@export var brute_scene: PackedScene
@export_range(0.0, 1.0, 0.01) var brute_chance: float = 0.15

@export_group("Stress")
## Stress added per hit point of damage the survivor takes.
@export_range(0.0, 10.0, 0.05) var stress_per_damage: float = 1.2
## Stress per second for each enemy chasing within proximity_radius.
@export_range(0.0, 100.0, 0.5) var proximity_stress_per_second: float = 5.0
@export_range(0.0, 100.0, 0.5) var proximity_radius: float = 10.0
## Stress lost per second while no enemy is chasing nearby.
@export_range(0.0, 100.0, 0.5) var stress_decay_per_second: float = 4.0
## Stress at which BUILD_UP turns into PEAK. Never above 100.
@export_range(1.0, 100.0, 1.0) var peak_threshold: float = 70.0

@export_group("Phases")
## Seconds after the level starts before the first spawn.
@export_range(0.0, 120.0, 0.5) var initial_delay: float = 6.0
@export_range(0.1, 120.0, 0.1) var build_up_spawn_interval: float = 5.0
@export_range(0.1, 120.0, 0.1) var peak_spawn_interval: float = 2.0
@export_range(0.1, 300.0, 0.5) var peak_duration: float = 8.0
## Minimum length of a RELAX phase (s).
@export_range(0.0, 300.0, 0.5) var relax_duration: float = 20.0
## RELAX ends only once stress is at or below this.
@export_range(0.0, 100.0, 1.0) var relax_exit_stress: float = 25.0
## No new spawns while this many enemies are alive.
@export_range(1, 100, 1) var max_alive: int = 8

@export_group("Spawning")
## Spawn points closer to the survivor than this are skipped (m).
## Raising it past max_spawn_distance raises max_spawn_distance too.
@export_range(0.0, 200.0, 0.5) var min_spawn_distance: float = 14.0:
	set(value):
		min_spawn_distance = value
		max_spawn_distance = maxf(max_spawn_distance, min_spawn_distance)
## Spawn points farther than this are skipped (m). Never below min_spawn_distance.
@export_range(1.0, 500.0, 0.5) var max_spawn_distance: float = 50.0:
	set(value):
		max_spawn_distance = maxf(value, min_spawn_distance)
## Skip spawn points with a living enemy closer than this, so spawns never overlap (m).
@export_range(0.0, 20.0, 0.1) var spawn_clearance: float = 2.5
## Skip spawn points the active camera can see.
@export var hide_spawns_from_camera: bool = true

@export_group("Crescendo")
## Noises at least this wide trigger a crescendo (m).
@export_range(1.0, 500.0, 1.0) var crescendo_loudness: float = 40.0
## Enemies spawned at once when a crescendo starts.
@export_range(0, 50, 1) var crescendo_wave_size: int = 5
## Length of the forced PEAK after a crescendo (s).
@export_range(0.5, 300.0, 0.5) var crescendo_peak_duration: float = 20.0

@export_group("Noise")
## Every sprint footstep the survivor makes during BUILD_UP pulls the next spawn this many
## seconds closer, so a loud runner brings the threat sooner. Walking never does (it is silent).
@export_range(0.0, 5.0, 0.05) var noise_spawn_pull: float = 0.3

@export_group("Gates")
## Gate children of this node are the ambush gates along the route (see Gate).
@export var gates: Node3D
## Seeds the choice of live gates and their strength. A nonzero value overrides spawn_seed.
## 0 derives the gate plan from spawn_seed (a draw from the director's rng).
@export var gate_seed: int = 0
## How many gates are live on a run (the rest stay quiet): a random number between these two.
@export_range(0, 12, 1) var min_live_gates: int = 2:
	set(value):
		min_live_gates = value
		max_live_gates = maxi(max_live_gates, min_live_gates)
@export_range(0, 12, 1) var max_live_gates: int = 3:
	set(value):
		max_live_gates = maxi(value, min_live_gates)
## Each live gate sends a random number of enemies between these two ...
@export_range(1, 8, 1) var gate_min_enemies: int = 1:
	set(value):
		gate_min_enemies = value
		gate_max_enemies = maxi(gate_max_enemies, gate_min_enemies)
@export_range(1, 8, 1) var gate_max_enemies: int = 2:
	set(value):
		gate_max_enemies = maxi(value, gate_min_enemies)
## ... scaled down when the survivor is already stressed: at stress 100 a gate sends this
## fraction of its planned enemies (never fewer than one).
@export_range(0.0, 1.0, 0.05) var gate_stress_scale: float = 0.5

@export_group("Adaptive difficulty")
## Adapt the pacing to how well the survivor is coping (see DifficultyTuning and PlayerPerformance).
## When off, difficulty stays at the baseline (level 0: the values above, unchanged). The project
## setting game/difficulty/adaptive, when present, sets the starting value.
@export var adaptive: bool = true:
	set(value):
		adaptive = value
		if not adaptive:
			difficulty_level = 0.0
## Where the survivor is heading (the level's safe room). Progress toward it is one of the
## performance signals; without it, progress is left out.
@export var goal: Node3D
## Bounds, rates and lever multipliers. A default DifficultyTuning is used when empty.
@export var difficulty_tuning: DifficultyTuning

@export_group("Randomness")
## Seeds every random choice the director and its gates make: spawn points, brute rolls, and
## (when gate_seed is 0) the gate plan and closet order. 0 picks a new random seed every run,
## so live play differs between runs. Tests and the playthrough bot set it for repeatable runs.
## Assigning it after _ready restarts the director's sequence and replans the gates; a nonzero
## gate_seed keeps its own plan.
@export var spawn_seed: int = 0:
	set(value):
		spawn_seed = value
		# Set before entering the tree, _ready seeds. Set later (a tuning flag), reseed now.
		if is_node_ready():
			seed_rng()
			_reset_gates_for_new_seed()

@export_group("Safe room")
## Stress lost per second inside a safe room.
@export_range(0.0, 200.0, 1.0) var safe_stress_decay_per_second: float = 20.0

var phase: Phase = Phase.BUILD_UP
## 0..100. How hard things are for the survivor right now.
var stress: float = 0.0

var _phase_time: float = 0.0
var _spawn_timer: float = 0.0
var _current_peak_duration: float = 0.0
var _safe_room_count: int = 0
## Seed used by the last plan_gates() call.
var last_gate_seed: int = 0
## Current difficulty level, -1 (easiest) .. 0 (baseline) .. +1 (hardest). Moves gradually.
var difficulty_level: float = 0.0
## Lowest and highest level reached so far (for tuning reports).
var difficulty_min: float = 0.0
var difficulty_max: float = 0.0
## The survivor performance estimate that drives difficulty_level.
var performance: PlayerPerformance
var _last_goal_distance: float = NAN
## The director's own random source. Gameplay never uses the global RNG, so seeding the
## global RNG elsewhere cannot change spawns, and spawn_seed alone fixes them.
var rng := RandomNumberGenerator.new()
## Seed the director's rng actually uses (spawn_seed, or the random one picked when it is 0).
var last_spawn_seed: int = 0

## An enemy that was in the level when the Director started, kept so it can be restored even
## after its corpse was removed.
class LevelEnemy:
	var id: int = 0
	var parent_id: int = 0
	var index: int = 0
	var name: StringName
	var scene_path: String = ""
	var spawn_transform: Transform3D
	var properties: Dictionary = {}
	var max_health: float = 0.0
	## Groups the enemy was in when it was recorded (Enemy.GROUP and NoiseBus.GROUP are rejoined in _ready).
	var groups: Array[StringName] = []
	var meta: Dictionary = {}
	var owner_id: int = 0


var _level_enemies: Array[LevelEnemy] = []
var _level_enemies_recorded: bool = false
## True while reset_after_bleed_out runs, so a listener it notifies cannot start a nested reset.
var _resetting: bool = false


func _ready() -> void:
	add_to_group(NoiseBus.GROUP)
	seed_rng()
	_spawn_timer = initial_delay
	_current_peak_duration = peak_duration
	if ProjectSettings.has_setting("game/difficulty/adaptive"):
		adaptive = ProjectSettings.get_setting("game/difficulty/adaptive")
	if difficulty_tuning == null:
		difficulty_tuning = DifficultyTuning.new()
	performance = PlayerPerformance.new(difficulty_tuning)
	if survivor != null:
		# survivor.health is set in the survivor's own ready step, which has not run yet when the
		# Director is saved before the Survivor.
		if survivor.is_node_ready():
			_connect_survivor()
		else:
			survivor.ready.connect(_connect_survivor, CONNECT_ONE_SHOT)
	if enemy_container == null:
		enemy_container = get_parent() as Node3D
	_schedule_level_enemy_snapshot()
	plan_gates()


func _connect_survivor() -> void:
	survivor.health.damaged.connect(_on_survivor_damaged)
	survivor.downed.connect(performance.note_down)
	survivor.dodged.connect(func(_direction: Vector3) -> void: performance.note_dodge())
	survivor.respawned.connect(reset_after_bleed_out)


## Level enemies join Enemy.GROUP in their own _ready, which runs after the Director's when the
## Director is saved before them. The scene root becomes ready after every node in the scene, so
## record them then; a Director added to a scene that is already ready records them on the next
## idle frame. Either way this runs before the first physics frame, so before any respawn or spawn.
func _schedule_level_enemy_snapshot() -> void:
	var scene_root: Node = owner if owner != null else get_parent()
	if scene_root != null and not scene_root.is_node_ready():
		scene_root.ready.connect(_record_level_enemies, CONNECT_ONE_SHOT)
	else:
		_record_level_enemies.call_deferred()


func _record_level_enemies() -> void:
	if _level_enemies_recorded or not is_inside_tree():
		return
	_level_enemies_recorded = true
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		_remember_level_enemy(node as Enemy)


func _physics_process(delta: float) -> void:
	if not active or survivor == null:
		return
	_phase_time += delta
	_update_stress(delta)
	_update_difficulty(delta)
	_update_phase()
	_update_spawning(delta)


# --- Public API ----------------------------------------------------------------

## (Re)seeds the director's rng from spawn_seed. 0 draws a fresh random seed.
func seed_rng() -> void:
	if spawn_seed != 0:
		last_spawn_seed = spawn_seed
		rng.seed = spawn_seed
	else:
		rng.randomize()
		_record_random_seed()


## Records the randomized seed. spawn_seed 0 means "pick a random seed", so a recorded seed of 0
## could not be replayed: remap it to 1 and apply that value to the generator as well.
func _record_random_seed() -> void:
	if rng.seed == 0:
		rng.seed = 1
	last_spawn_seed = rng.seed


## Replans every gate after spawn_seed changed mid-run. Dormant gate enemies are removed so the
## next load follows the new seed; enemies already awake and finished gates are left as they are.
func _reset_gates_for_new_seed() -> void:
	if gates != null:
		for child in gates.get_children():
			if child is Gate:
				(child as Gate).unload_for_reseed()
	plan_gates()
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(Gate.GROUP):
			var gate := node as Gate
			if gate != null and gate.director == self:
				gate.reseed_fallback()


## Starts the encounter over after the survivor respawns. Adaptive difficulty and the performance
## record are kept: going down is evidence of how the survivor is doing.
func reset_after_bleed_out() -> void:
	if not is_inside_tree() or _resetting:
		return
	_resetting = true
	_record_level_enemies()
	stress = 0.0
	_safe_room_count = 0
	if survivor != null and is_instance_valid(survivor):
		for node in get_tree().get_nodes_in_group(SafeRoom.GROUP):
			var room := node as SafeRoom
			if room.director == self and room.contains_point(survivor.global_position):
				_safe_room_count += 1
	_set_phase(Phase.SAFE if _safe_room_count > 0 else Phase.BUILD_UP)
	_phase_time = 0.0
	_spawn_timer = initial_delay
	_current_peak_duration = peak_duration
	_last_goal_distance = NAN

	var run_gates: Array[Gate] = []
	if gates != null:
		for child in gates.get_children():
			if child is Gate:
				run_gates.append(child as Gate)
	for node in get_tree().get_nodes_in_group(Gate.GROUP):
		var gate := node as Gate
		if gate != null and gate.director == self and not run_gates.has(gate):
			run_gates.append(gate)
	for gate in run_gates:
		gate.reset_for_run()

	var level_ids: Dictionary = {}
	for record in _level_enemies:
		level_ids[record.id] = true
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if not level_ids.has(enemy.get_instance_id()):
			enemy.remove_for_reset()

	for record in _level_enemies:
		var enemy: Enemy = null
		if is_instance_id_valid(record.id):
			enemy = instance_from_id(record.id) as Enemy
		if enemy != null and not enemy.is_queued_for_deletion() and enemy.is_inside_tree():
			enemy.reset_to_spawn()
		else:
			_recreate_level_enemy(record, enemy)

	# Keep this run's gate plan and its closet order, so resetting twice leaves the same state.
	if gates != null:
		plan_gates(last_gate_seed, true)
	run_reset.emit()
	_resetting = false


func _remember_level_enemy(enemy: Enemy) -> void:
	if enemy == null:
		return
	var record := LevelEnemy.new()
	record.id = enemy.get_instance_id()
	record.parent_id = enemy.get_parent().get_instance_id()
	record.index = enemy.get_index()
	record.name = enemy.name
	record.scene_path = enemy.scene_file_path
	record.spawn_transform = enemy.global_transform
	record.max_health = enemy.health.max_health
	for property in enemy.get_property_list():
		var usage: int = property["usage"]
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and (usage & PROPERTY_USAGE_EDITOR) != 0:
			var key: String = property["name"]
			record.properties[key] = enemy.get(key)
	for group in enemy.get_groups():
		record.groups.append(group)
	for key in enemy.get_meta_list():
		record.meta[key] = enemy.get_meta(key)
	if enemy.owner != null:
		record.owner_id = enemy.owner.get_instance_id()
	_level_enemies.append(record)


## Builds a level-placed enemy again from its scene after its corpse was removed.
func _recreate_level_enemy(record: LevelEnemy, old: Enemy) -> void:
	if record.scene_path == "":
		push_warning("Director: cannot restore level enemy %s: it was not saved as a scene instance." % record.name)
		return
	if not is_instance_id_valid(record.parent_id):
		push_warning("Director: cannot restore level enemy %s: its parent is gone." % record.name)
		return
	var parent := instance_from_id(record.parent_id) as Node
	var scene := load(record.scene_path) as PackedScene
	if parent == null or parent.is_queued_for_deletion():
		push_warning("Director: cannot restore level enemy %s: its parent is gone." % record.name)
		return
	if scene == null:
		push_warning("Director: cannot restore level enemy %s: %s did not load as a scene." % [record.name, record.scene_path])
		return
	var enemy := scene.instantiate() as Enemy
	if enemy == null:
		push_warning("Director: cannot restore level enemy %s: %s is not an enemy scene." % [record.name, record.scene_path])
		return
	for key: String in record.properties:
		var value: Variant = record.properties[key]
		if value is Object and not is_instance_valid(value):
			continue
		enemy.set(key, value)
	if old != null and old.get_parent() == parent:
		old.name = "RemovedEnemy%d" % old.get_instance_id()
		old.remove_from_group(Enemy.GROUP)
		old.remove_from_group(NoiseBus.GROUP)
	enemy.name = record.name
	var health := enemy.get_node_or_null("Health") as Health
	if health != null:
		health.max_health = record.max_health
	parent.add_child(enemy)
	parent.move_child(enemy, mini(record.index, parent.get_child_count() - 1))
	for group in record.groups:
		if not enemy.is_in_group(group):
			enemy.add_to_group(group)
	for key: StringName in record.meta:
		enemy.set_meta(key, record.meta[key])
	if record.owner_id != 0 and is_instance_id_valid(record.owner_id):
		var scene_owner := instance_from_id(record.owner_id) as Node
		if scene_owner != null and enemy != scene_owner and scene_owner.is_ancestor_of(enemy):
			enemy.owner = scene_owner
	enemy.set_spawn_transform(record.spawn_transform)
	record.id = enemy.get_instance_id()


func add_stress(amount: float) -> void:
	stress = clampf(stress + amount, 0.0, 100.0)


## Forces a PEAK and sends a wave of hunters, as if something loud went off at `origin`.
func trigger_crescendo(origin: Vector3) -> void:
	if not active or phase == Phase.SAFE:
		return
	_current_peak_duration = crescendo_peak_duration * _lever(difficulty_tuning.crescendo_peak_easy, difficulty_tuning.crescendo_peak_hard)
	_set_phase(Phase.PEAK)
	stress = maxf(stress, peak_threshold)
	crescendo_started.emit(origin)
	for i in crescendo_wave_size:
		spawn_enemy()
	_spawn_timer = peak_spawn_interval


## Noise listener hook: loud enough noises are crescendos; the survivor's own footsteps
## during BUILD_UP bring the next spawn closer (see noise_spawn_pull).
func hear_noise(origin: Vector3, radius: float, source: Node) -> void:
	if radius >= crescendo_loudness:
		trigger_crescendo(origin)
	elif active and source == survivor and phase == Phase.BUILD_UP:
		_spawn_timer = maxf(0.0, _spawn_timer - noise_spawn_pull)


func enter_safe_room() -> void:
	_safe_room_count += 1
	if _safe_room_count == 1:
		_set_phase(Phase.SAFE)


func exit_safe_room() -> void:
	_safe_room_count = maxi(0, _safe_room_count - 1)
	if _safe_room_count == 0 and phase == Phase.SAFE:
		_set_phase(Phase.RELAX)


func spawns_allowed() -> bool:
	return active and phase != Phase.SAFE and phase != Phase.RELAX and alive_enemy_count() < effective_max_alive()


## Spawns one enemy at a valid spawn point and sends it after the survivor.
## Returns null if spawning is not allowed or no spawn point qualifies.
func spawn_enemy() -> Enemy:
	if not spawns_allowed() or enemy_scene == null or survivor == null:
		return null
	var point := _pick_spawn_point()
	if point == null:
		return null
	var scene := enemy_scene
	if brute_scene != null and rng.randf() < clampf(brute_chance * _lever(difficulty_tuning.brute_chance_easy, difficulty_tuning.brute_chance_hard), 0.0, 1.0):
		scene = brute_scene
	var enemy := scene.instantiate() as Enemy
	enemy_container.add_child(enemy)
	enemy.global_position = point.global_position
	enemy.reset_physics_interpolation()
	if phase == Phase.PEAK:
		enemy.hunt(survivor)
	else:
		enemy.investigate(survivor.global_position)
	enemy_spawned.emit(enemy)
	return enemy


## Picks which gates are live on this run and how many enemies each plans to send, using a
## seeded RandomNumberGenerator: the same seed always gives the same plan. A seed of 0 derives
## the plan seed from spawn_seed (a draw from the director's rng), which is random only when
## spawn_seed is 0. Returns the live gates.
func plan_gates(seed_value: int = gate_seed, use_given_seed: bool = false) -> Array[Gate]:
	var live: Array[Gate] = []
	if gates == null:
		return live
	var all: Array[Gate] = []
	for child in gates.get_children():
		if child is Gate:
			all.append(child)
	var plan_rng := RandomNumberGenerator.new()
	# With no gate_seed, the plan seed comes from the director's own rng, so spawn_seed fixes it.
	# use_given_seed repeats the current plan even when that plan's derived seed happened to be 0.
	last_gate_seed = seed_value if seed_value != 0 or use_given_seed else rng.randi()
	plan_rng.seed = last_gate_seed
	var order: Array[int] = []
	for i in all.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := plan_rng.randi_range(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap
	var live_count := plan_rng.randi_range(mini(min_live_gates, all.size()), mini(max_live_gates, all.size()))
	var live_indices := order.slice(0, live_count)
	for i in all.size():
		var gate := all[i]
		gate.armed = live_indices.has(i)
		gate.planned_count = plan_rng.randi_range(gate_min_enemies, gate_max_enemies)
		if gate.armed:
			live.append(gate)
	for i in all.size():
		# Each gate shuffles its closets with its own generator, seeded from this plan, so the
		# closet order follows the seed and does not depend on which gate loads first.
		var closet_rng := RandomNumberGenerator.new()
		closet_rng.seed = SeedMix.for_index(last_gate_seed, i)
		all[i].set_planned_rng(closet_rng)
	return live


## Gates may load and strike only while the director is on, not relaxing and not in a safe room.
func gate_allowed() -> bool:
	return active and phase != Phase.RELAX and phase != Phase.SAFE


## Called by a Gate that wants to load: how many enemies it may send right now (0 = not now).
## Fewer when the survivor is stressed, and never more than the alive limit allows.
func request_gate_enemies(gate: Gate) -> int:
	if not gate.armed or not gate_allowed():
		return 0
	var scale := lerpf(1.0, gate_stress_scale, clampf(stress / 100.0, 0.0, 1.0))
	scale *= _lever(difficulty_tuning.gate_size_easy, difficulty_tuning.gate_size_hard)
	var count := maxi(1, roundi(gate.planned_count * scale))
	return clampi(count, 0, effective_max_alive() - alive_enemy_count())


## Most enemies allowed alive at once at the current difficulty (never below 1).
func effective_max_alive() -> int:
	if difficulty_tuning == null:
		return max_alive
	return maxi(1, roundi(max_alive * _lever(difficulty_tuning.max_alive_easy, difficulty_tuning.max_alive_hard)))


## Multiplier on the minimum RELAX length at the current difficulty level.
func relax_time_scale() -> float:
	return _lever(difficulty_tuning.relax_duration_easy, difficulty_tuning.relax_duration_hard)


## Multiplier for a lever at the current difficulty level (1.0 at level 0 or when adaptation is off).
func _lever(easy: float, hard: float) -> float:
	return DifficultyTuning.scale_at(difficulty_level, easy, hard)


func _spawn_interval(base: float) -> float:
	return base * _lever(difficulty_tuning.spawn_interval_easy, difficulty_tuning.spawn_interval_hard)


func alive_enemy_count() -> int:
	var count := 0
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		if not (node as Enemy).is_dead():
			count += 1
	return count


func get_phase_name() -> String:
	return Phase.keys()[phase]


## Seconds spent in the current phase.
func get_phase_time() -> float:
	return _phase_time


# --- Internals -----------------------------------------------------------------

func _on_survivor_damaged(amount: float, _hit: HitData) -> void:
	if active:
		performance.note_damage(amount)
		add_stress(amount * stress_per_damage)


func _update_stress(delta: float) -> void:
	if phase == Phase.SAFE:
		add_stress(-safe_stress_decay_per_second * delta)
		return
	var chasing := 0
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy.target == survivor and enemy.state != Enemy.State.DEAD \
				and enemy.global_position.distance_to(survivor.global_position) <= proximity_radius:
			chasing += 1
	if chasing > 0:
		add_stress(proximity_stress_per_second * chasing * delta)
	else:
		add_stress(-stress_decay_per_second * delta)


## Horizontal distance from the survivor to the goal. Only called when there is a goal.
func _goal_flat_distance() -> float:
	var to_goal := goal.global_position - survivor.global_position
	return Vector2(to_goal.x, to_goal.z).length()


func _update_difficulty(delta: float) -> void:
	if phase == Phase.SAFE:
		# Keep the goal distance current while the survivor moves inside the safe room, so the
		# first sample after leaving compares against the exit position instead of a stale one.
		# performance.step is not called here: safe-room time still does not change the estimate.
		if goal != null:
			_last_goal_distance = _goal_flat_distance()
		return
	var approach := NAN
	if goal != null:
		var d := _goal_flat_distance()
		if not is_nan(_last_goal_distance) and delta > 0.0:
			var closed := _last_goal_distance - d
			# Respawn, bleed-out and other teleports jump tens of metres in one frame.
			# Feeding that jump in as approach_speed tanks the progress estimate.
			if absf(closed) <= GOAL_TELEPORT_DISTANCE:
				approach = closed / delta
		_last_goal_distance = d
	performance.step(delta, survivor.health.current / maxf(1.0, survivor.health.max_health), approach)
	if not adaptive:
		survivor.breath_rate_scale = 1.0
		survivor.breath_cap_scale = 1.0
		survivor.bleed_out_scale = 1.0
		return
	var target := performance.target_level()
	var rate := difficulty_tuning.max_level_rise_rate if target > difficulty_level else difficulty_tuning.max_level_fall_rate
	difficulty_level = clampf(move_toward(difficulty_level, target, rate * delta),
			difficulty_tuning.min_level, difficulty_tuning.max_level)
	survivor.breath_rate_scale = _lever(difficulty_tuning.breath_rate_easy, difficulty_tuning.breath_rate_hard)
	survivor.breath_cap_scale = _lever(difficulty_tuning.breath_cap_easy, difficulty_tuning.breath_cap_hard)
	survivor.bleed_out_scale = _lever(difficulty_tuning.bleed_out_easy, difficulty_tuning.bleed_out_hard)
	difficulty_min = minf(difficulty_min, difficulty_level)
	difficulty_max = maxf(difficulty_max, difficulty_level)


func _update_phase() -> void:
	match phase:
		Phase.BUILD_UP:
			if stress >= peak_threshold:
				_current_peak_duration = peak_duration * _lever(difficulty_tuning.peak_duration_easy, difficulty_tuning.peak_duration_hard)
				_set_phase(Phase.PEAK)
		Phase.PEAK:
			if _phase_time >= _current_peak_duration:
				_set_phase(Phase.RELAX)
		Phase.RELAX:
			if _phase_time >= relax_duration * relax_time_scale() and stress <= relax_exit_stress:
				_set_phase(Phase.BUILD_UP)
		Phase.SAFE:
			pass


func _update_spawning(delta: float) -> void:
	if not spawns_allowed():
		return
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	_spawn_timer = _spawn_interval(peak_spawn_interval if phase == Phase.PEAK else build_up_spawn_interval)
	spawn_enemy()


func _set_phase(new_phase: Phase) -> void:
	if new_phase == phase:
		return
	var old := phase
	phase = new_phase
	_phase_time = 0.0
	if new_phase == Phase.PEAK:
		_spawn_timer = 0.0
	elif new_phase == Phase.BUILD_UP:
		_spawn_timer = _spawn_interval(build_up_spawn_interval)
	phase_changed.emit(new_phase, old)


func _pick_spawn_point() -> Node3D:
	if spawn_points == null:
		return null
	var camera := get_viewport().get_camera_3d() if hide_spawns_from_camera else null
	var candidates: Array[Node3D] = []
	for child in spawn_points.get_children():
		var point := child as Node3D
		if point == null:
			continue
		var d := point.global_position.distance_to(survivor.global_position)
		if d < min_spawn_distance or d > max_spawn_distance:
			continue
		if Enemy.any_alive_within(get_tree(), point.global_position, spawn_clearance):
			continue
		# Same three-height test the gates use: a single +1 m ray can miss a spawn
		# whose head is still in view over cover (see SightCheck).
		if camera != null and not SightCheck.is_hidden(camera, point.global_position):
			continue
		candidates.append(point)
	if candidates.is_empty():
		return null
	return candidates[rng.randi_range(0, candidates.size() - 1)]
