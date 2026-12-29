extends SceneTree
## Milestone B2 checks: the director and its gates draw from their own seeded RNGs, never the
## global RNG. Same spawn_seed gives the same spawn-point and brute sequence and the same gate
## closet order; changing the global seed does not change them; different seeds differ.
## Run: godot --headless --path . --script res://tests/seeded_rng_test.gd

const BATTLEFIELD := preload("res://scenes/battlefield.tscn")

## Spawns recorded per director (B-T4 asks for 20).
const SPAWNS := 20
const SEED_A := 7
const SEED_B := 8
## Global seeds set before each director is created.
const GLOBAL_SEED_FIRST := 1
const GLOBAL_SEED_SECOND := 99
const GLOBAL_SEED_THIRD := 4242
## Brute chance held at the middle so a 20-spawn sequence mixes brutes and normal enemies.
const MIXED_BRUTE_CHANCE := 0.5
## Survivor stands on the route centre line at Spawn4's z, where several spawn points are in range.
const SURVIVOR_MARKER := "SpawnPoints/Spawn4"
## Loads of one gate compared for closet order.
const CLOSET_LOADS := 3

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _run() -> void:
	await _check_spawn_sequences()
	await _check_closet_order()
	_check_no_global_rng()
	if _failures == 0:
		print("ALL CHECKS PASSED")
	else:
		print("CHECKS FAILED: %d" % _failures)
	quit(0 if _failures == 0 else 1)


## A battlefield whose director is seeded before it enters the tree, with automatic spawning off
## so only the spawns this test asks for draw from the rng.
class Field:
	var node: Node
	var director: Director


func _field(spawn_seed: int, global_seed: int) -> Field:
	seed(global_seed)
	var field: Node = BATTLEFIELD.instantiate()
	var director := field.get_node("Director") as Director
	director.spawn_seed = spawn_seed
	root.add_child(field)
	await process_frame
	director.set_physics_process(false)
	director.hide_spawns_from_camera = false
	director.max_alive = 1000
	director.brute_chance = MIXED_BRUTE_CHANCE
	director.adaptive = false
	director.difficulty_level = 0.0
	var survivor := field.get_node("Survivor") as Survivor
	var marker := field.get_node(SURVIVOR_MARKER) as Node3D
	survivor.global_position = Vector3(0.0, marker.global_position.y, marker.global_position.z)
	survivor.reset_physics_interpolation()
	var f := Field.new()
	f.node = field
	f.director = director
	return f


func _drop(field: Node) -> void:
	field.queue_free()
	await process_frame


## SPAWNS director spawns, each recorded as "spawn point|kind". Spawned enemies are freed at once
## so the clearance check never removes a candidate.
func _sequence(director: Director) -> Array[String]:
	var out: Array[String] = []
	for i in SPAWNS:
		var before := director.enemy_container.get_child_count()
		var e := director.spawn_enemy()
		if e == null:
			out.append("none")
			continue
		var kind := "brute" if e.scene_file_path == director.brute_scene.resource_path else "enemy"
		var point := "?"
		var best := INF
		for child in director.spawn_points.get_children():
			var m := child as Node3D
			if m == null:
				continue
			var d := m.global_position.distance_to(e.global_position)
			if d < best:
				best = d
				point = String(m.name)
		out.append("%s|%s" % [point, kind])
		e.free()
	return out


func _points_used(seq: Array[String]) -> Dictionary:
	var used := {}
	for s in seq:
		used[s.get_slice("|", 0)] = true
	return used


func _kinds_used(seq: Array[String]) -> Dictionary:
	var used := {}
	for s in seq:
		used[s.get_slice("|", 1)] = true
	return used


func _check_spawn_sequences() -> void:
	var parts: Field = await _field(SEED_A, GLOBAL_SEED_FIRST)
	var first := _sequence(parts.director)
	var first_gate_seed: int = (parts.director).last_gate_seed
	var first_last_spawn_seed: int = (parts.director).last_spawn_seed
	await _drop(parts.node)

	parts = await _field(SEED_A, GLOBAL_SEED_SECOND)
	var second := _sequence(parts.director)
	var second_gate_seed: int = (parts.director).last_gate_seed
	await _drop(parts.node)

	parts = await _field(SEED_B, GLOBAL_SEED_THIRD)
	var other := _sequence(parts.director)
	await _drop(parts.node)

	# Same spawn_seed, spawn_seed 0 left alone: a fresh random seed each run.
	seed(GLOBAL_SEED_FIRST)
	var field: Node = BATTLEFIELD.instantiate()
	root.add_child(field)
	await process_frame
	var random_director := field.get_node("Director") as Director
	var random_seed := random_director.last_spawn_seed
	await _drop(field)

	print("seed %d sequence: %s" % [SEED_A, ", ".join(first)])
	print("seed %d sequence (global seed changed): %s" % [SEED_A, ", ".join(second)])
	print("seed %d sequence: %s" % [SEED_B, ", ".join(other)])
	_check(not first.has("none") and first.size() == SPAWNS, "%d spawns recorded for spawn_seed %d" % [first.size(), SEED_A])
	_check(_points_used(first).size() >= 2, "the sequence uses more than one spawn point (%d)" % _points_used(first).size())
	_check(_kinds_used(first).size() == 2, "the sequence mixes brutes and normal enemies")
	_check(first == second, "B-T4: two directors with spawn_seed %d give the same spawn-point and brute sequence over %d spawns, even with the global seed changed (%d vs %d)" % [SEED_A, SPAWNS, GLOBAL_SEED_FIRST, GLOBAL_SEED_SECOND])
	_check(first_gate_seed == second_gate_seed, "the gate plan seed follows spawn_seed too (%d vs %d)" % [first_gate_seed, second_gate_seed])
	_check(first_last_spawn_seed == SEED_A, "last_spawn_seed reports the seed in use (%d)" % first_last_spawn_seed)
	_check(first != other, "B-T4: spawn_seed %d and %d give different sequences" % [SEED_A, SEED_B])
	_check(random_seed != 0, "spawn_seed 0 picks a random seed for live play (last_spawn_seed %d)" % random_seed)

	# Changing the global seed after the director exists must not change its later draws.
	parts = await _field(SEED_A, GLOBAL_SEED_FIRST)
	var director: Director = parts.director
	var half_a := _sequence(director)
	seed(GLOBAL_SEED_THIRD)
	var half_b := _sequence(director)
	await _drop(parts.node)
	parts = await _field(SEED_A, GLOBAL_SEED_FIRST)
	var reference: Array[String] = []
	reference.append_array(_sequence(parts.director))
	reference.append_array(_sequence(parts.director))
	await _drop(parts.node)
	var joined: Array[String] = []
	joined.append_array(half_a)
	joined.append_array(half_b)
	_check(joined == reference, "changing the global seed between draws does not change the director's sequence")


## Closet order a gate picks: load it, record which closet each dormant enemy stands in, unload.
func _closet_order(gate: Gate) -> Array[String]:
	gate.state = Gate.State.IDLE
	gate.armed = true
	gate.planned_count = 8
	var loaded := gate.load_enemies()
	var order: Array[String] = []
	if not loaded:
		return order
	for e in gate.enemies:
		var best := INF
		var closet := "?"
		for c in gate.closets.get_children():
			var m := c as Node3D
			var d := m.global_position.distance_to(e.global_position)
			if d < best:
				best = d
				closet = String(m.name)
		order.append(closet)
	gate.unload()
	# unload() frees the dormant enemies at the end of the frame; wait so they no longer block closets.
	await process_frame
	await process_frame
	return order


class Orders:
	var orders: Dictionary
	var gate_seed: int
	var gates: int


func _gate_orders(spawn_seed: int, global_seed: int, reverse: bool) -> Orders:
	var parts: Field = await _field(spawn_seed, global_seed)
	var field: Node = parts.node
	var director: Director = parts.director
	director.active = true
	var gates: Array[Gate] = []
	for g in field.get_node("Gates").get_children():
		if g is Gate:
			gates.append(g)
			(g as Gate).hide_from_camera = false
			(g as Gate).min_load_distance = 0.0
			(g as Gate).set_physics_process(false)
	# Put the survivor far from every gate so closet distance checks pass for all closets.
	var orders := {}
	var indices: Array[int] = []
	for i in gates.size():
		indices.append(i)
	if reverse:
		indices.reverse()
	for i in indices:
		var loads: Array = []
		for k in CLOSET_LOADS:
			loads.append(await _closet_order(gates[i]))
		orders[String(gates[i].name)] = loads
	var result := Orders.new()
	result.orders = orders
	result.gate_seed = director.last_gate_seed
	result.gates = gates.size()
	await _drop(field)
	return result


func _check_closet_order() -> void:
	var a: Orders = await _gate_orders(SEED_A, GLOBAL_SEED_FIRST, false)
	var b: Orders = await _gate_orders(SEED_A, GLOBAL_SEED_SECOND, true)
	var c: Orders = await _gate_orders(SEED_B, GLOBAL_SEED_FIRST, false)
	print("closet orders seed %d: %s" % [SEED_A, str(a.orders)])
	print("closet orders seed %d (global seed changed, gates reversed): %s" % [SEED_A, str(b.orders)])
	print("closet orders seed %d: %s" % [SEED_B, str(c.orders)])
	var any_loaded := false
	var repeats_same := true
	for name: String in a.orders:
		var loads: Array = a.orders[name]
		for l: Array in loads:
			if not l.is_empty():
				any_loaded = true
			if l != loads[0]:
				repeats_same = false
	_check((a.gates) >= 2 and any_loaded, "gates loaded their closets (%d gates)" % a.gates)
	_check(a.orders == b.orders, "gate closet order is reproducible from spawn_seed %d (global seed changed, gate order reversed)" % SEED_A)
	# Each reload draws the next shuffle from the gate's generator, so reloads may differ; the
	# whole reload sequence is what must repeat (compared above).
	print("INFO: closet order identical across %d reloads of every gate: %s" % [CLOSET_LOADS, repeats_same])
	_check((a.gate_seed) == (b.gate_seed), "the gate plan seed is the same for the same spawn_seed (%d)" % a.gate_seed)
	# Different seeds may occasionally pick the same closet order; report, and require the plan seed to differ.
	_check((a.gate_seed) != (c.gate_seed), "different spawn seeds give different gate plan seeds (%d vs %d)" % [a.gate_seed, c.gate_seed])
	if a.orders == c.orders:
		print("INFO: spawn_seed %d and %d gave the same closet order (possible with few closets)" % [SEED_A, SEED_B])


## B-T5: no global RNG calls in gameplay scripts. rng.randf() / rng.randi() are instance calls and
## allowed; a bare randf()/randi(), pick_random() or .shuffle() is not.
func _check_no_global_rng() -> void:
	var pattern := RegEx.new()
	pattern.compile("(^|[^A-Za-z0-9_.])(randf|randi)\\(|pick_random\\(|\\.shuffle\\(")
	var hits: Array[String] = []
	var files := _gd_files("res://scripts")
	for path in files:
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var line := lines[i]
			var code := line.get_slice("#", 0) if not line.strip_edges().begins_with("#") else ""
			if pattern.search(code) != null:
				hits.append("%s:%d: %s" % [path, i + 1, line.strip_edges()])
	_check(files.size() > 0 and hits.is_empty(), "B-T5: no global RNG use in %d gameplay scripts%s" % [files.size(), "" if hits.is_empty() else ": " + "; ".join(hits)])


func _gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for d in dir.get_directories():
		out.append_array(_gd_files(dir_path.path_join(d)))
	return out
