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
## The battlefield gates have two closets each.
const CLOSET_ENEMIES := 2
const EXPLICIT_GATE_SEED := 12345
const GOLDEN_FALLBACK_SEED_A := -6296865325387198061
const GOLDEN_FALLBACK_OTHER_A := 714065489151712576
const GOLDEN_FALLBACK_SEED_B_UNUSED := -3845796967764142713
const GOLDEN_INDEX_7_1 := 309689372594955804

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
	await _check_random_replay()
	await _check_mid_run_reseed()
	await _check_fallback_gates()
	await _check_explicit_gate_seed()
	await _check_golden_seeds()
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
	var all_loaded := true
	var repeats_same := true
	for result: Orders in [a, b, c]:
		if result.gates != 3 or result.orders.size() != result.gates:
			all_loaded = false
		for name: String in result.orders:
			var loads: Array = result.orders[name]
			if loads.size() != CLOSET_LOADS:
				all_loaded = false
			for l: Array in loads:
				if l.size() != CLOSET_ENEMIES or l.has("?"):
					all_loaded = false
	for name: String in a.orders:
		var loads: Array = a.orders[name]
		for l: Array in loads:
			if l != loads[0]:
				repeats_same = false
	_check(all_loaded, "every load of every gate filled its closets in all three runs (%d gates)" % a.gates)
	_check(a.orders == b.orders, "gate closet order is reproducible from spawn_seed %d (global seed changed, gate order reversed)" % SEED_A)
	# Each reload draws the next shuffle from the gate's generator, so reloads may differ; the
	# whole reload sequence is what must repeat (compared above).
	print("INFO: closet order identical across %d reloads of every gate: %s" % [CLOSET_LOADS, repeats_same])
	_check((a.gate_seed) == (b.gate_seed), "the gate plan seed is the same for the same spawn_seed (%d)" % a.gate_seed)
	# Different seeds may occasionally pick the same closet order; report, and require the plan seed to differ.
	_check((a.gate_seed) != (c.gate_seed), "different spawn seeds give different gate plan seeds (%d vs %d)" % [a.gate_seed, c.gate_seed])
	if a.orders == c.orders:
		print("INFO: spawn_seed %d and %d gave the same closet order (possible with few closets)" % [SEED_A, SEED_B])


func _prepare_gates(field: Node) -> void:
	var director := field.get_node("Director") as Director
	director.active = true
	for node in get_nodes_in_group(Gate.GROUP):
		var g := node as Gate
		if g != null and field.is_ancestor_of(g):
			g.hide_from_camera = false
			g.min_load_distance = 0.0
			g.set_physics_process(false)


## Gate plan and the current state of each gate's generator, without advancing it.
func _plan_state(field: Node) -> Array:
	var director := field.get_node("Director") as Director
	var out: Array = [director.last_gate_seed]
	for child in field.get_node("Gates").get_children():
		if child is Gate:
			var g := child as Gate
			out.append([String(g.name), g.armed, g.planned_count, g.rng.seed if g.rng != null else null, g.rng.state if g.rng != null else null])
	return out


## A gate outside the director's gates node, so the director does not plan it.
func _fallback_gate(field: Node, gate_name: String, with_director: bool = true) -> Gate:
	var source := field.get_node("Gates/Gate1") as Gate
	var director := field.get_node("Director") as Director
	var g := Gate.new()
	g.name = gate_name
	g.director = director if with_director else null
	g.survivor = source.survivor
	g.enemy_scene = source.enemy_scene
	g.enemy_count = CLOSET_ENEMIES
	g.hide_from_camera = false
	g.min_load_distance = 0.0
	var closets := Node3D.new()
	closets.name = "Closets"
	g.add_child(closets)
	for c in source.closets.get_children():
		var m := Marker3D.new()
		m.name = c.name
		closets.add_child(m)
	field.add_child(g)
	g.global_position = Vector3(0.0, 0.0, 200.0)
	for i in closets.get_child_count():
		(closets.get_child(i) as Node3D).position = Vector3(float(i) * 6.0, 0.0, 0.0)
	g.closets = closets
	g.enemy_container = director.enemy_container
	g.set_physics_process(false)
	return g


func _shuffle_labels(g: Gate) -> Array[String]:
	var points: Array[Node3D] = []
	for c in g.closets.get_children():
		points.append(c as Node3D)
	g._shuffle(points)
	var labels: Array[String] = []
	for point in points:
		labels.append(String(point.name))
	return labels


func _check_random_replay() -> void:
	var first: Field = await _field(0, GLOBAL_SEED_FIRST)
	var recorded := first.director.last_spawn_seed
	var plan := _plan_state(first.node)
	var fallback := _fallback_gate(first.node, "ExtraGate")
	_shuffle_labels(fallback)
	var fallback_seed: int = fallback.rng.seed
	var sequence := _sequence(first.director)
	await _drop(first.node)

	var replay: Field = await _field(recorded, GLOBAL_SEED_SECOND)
	var replay_plan := _plan_state(replay.node)
	var replay_fallback := _fallback_gate(replay.node, "ExtraGate")
	_shuffle_labels(replay_fallback)
	var replay_fallback_seed: int = replay_fallback.rng.seed
	var replay_sequence := _sequence(replay.director)
	_check(recorded != 0 and not sequence.has("none") and sequence == replay_sequence,
		"spawn_seed 0 run replays from its recorded last_spawn_seed: same spawns and brutes")
	_check(plan == replay_plan and fallback_seed == replay_fallback_seed,
		"spawn_seed 0 run replays from its recorded last_spawn_seed: same planned and fallback gates")
	await _drop(replay.node)

	# Force the extremely rare case where randomize() picks 0.
	var d := Director.new()
	root.add_child(d)
	d.rng.seed = 0
	d._record_random_seed()
	_check(d.last_spawn_seed != 0 and d.rng.seed == d.last_spawn_seed,
		"a random seed of 0 is stored and applied as a nonzero seed (%d)" % d.last_spawn_seed)
	d.rng.seed = -5
	d._record_random_seed()
	_check(d.last_spawn_seed == -5 and d.rng.seed == -5, "a nonzero random seed is kept as it is")
	await _drop(d)


func _load_all(field: Node) -> Array:
	var orders: Array = []
	for child in field.get_node("Gates").get_children():
		if child is Gate:
			var g := child as Gate
			g.armed = true
			orders.append(await _closet_order(g))
	return orders


func _check_mid_run_reseed() -> void:
	var reference: Field = await _field(SEED_B, GLOBAL_SEED_FIRST)
	var expected_plan := _plan_state(reference.node)
	_prepare_gates(reference.node)
	var expected_orders: Array = await _load_all(reference.node)
	var expected_fallback := _fallback_gate(reference.node, "ExtraGate")
	_shuffle_labels(expected_fallback)
	var expected_fallback_seed: int = expected_fallback.rng.seed
	var expected_sequence := _sequence(reference.director)
	await _drop(reference.node)

	var parts: Field = await _field(SEED_A, GLOBAL_SEED_SECOND)
	_prepare_gates(parts.node)
	var director := parts.director
	var gates := parts.node.get_node("Gates").get_children()
	for child in gates:
		(child as Gate).armed = true
	_sequence(director)

	var loaded_gate := gates[0] as Gate
	loaded_gate.planned_count = 1
	var loaded := loaded_gate.load_enemies()
	var dormant: Array = []
	dormant.append_array(loaded_gate.enemies)

	var fallback := _fallback_gate(parts.node, "ExtraGate")
	var fallback_loaded := fallback.load_enemies()
	dormant.append_array(fallback.enemies)
	var unused := _fallback_gate(parts.node, "UnusedGate")
	var standalone := _fallback_gate(parts.node, "StandaloneGate", false)
	_shuffle_labels(standalone)
	var standalone_rng := standalone.rng
	var standalone_state := standalone.rng.state

	var fired := gates[1] as Gate
	fired.state = Gate.State.FIRED
	var skipped := gates[2] as Gate
	skipped.state = Gate.State.STOOD_DOWN

	director.spawn_seed = SEED_B
	_check(_plan_state(parts.node) == expected_plan,
		"changing spawn_seed mid-run replans the gates and reseeds them as a fresh run with that seed")
	_check(fallback.rng != null and fallback.rng.seed == expected_fallback_seed,
		"changing spawn_seed mid-run reseeds an already shuffled unplanned gate")
	_check(standalone.rng == standalone_rng and standalone.rng.state == standalone_state,
		"changing spawn_seed leaves a gate without a director alone")
	await process_frame
	await process_frame
	var removed := loaded and fallback_loaded and dormant.size() >= 2
	for e: Variant in dormant:
		if is_instance_valid(e):
			removed = false
	_check(removed and loaded_gate.state == Gate.State.IDLE and fallback.state == Gate.State.IDLE,
		"changing spawn_seed unloads dormant enemies from loaded planned and unplanned gates")
	_check(fired.state == Gate.State.FIRED and skipped.state == Gate.State.STOOD_DOWN,
		"changing spawn_seed keeps fired and skipped gates finished")
	fired.state = Gate.State.IDLE
	skipped.state = Gate.State.IDLE
	var orders: Array = await _load_all(parts.node)
	_check(orders == expected_orders and not orders.has([]),
		"after a mid-run seed change every gate loads the same closets as a fresh run")
	_shuffle_labels(unused)
	var unused_seed: int = unused.rng.seed
	_check(unused_seed == GOLDEN_FALLBACK_SEED_B_UNUSED,
		"an unplanned gate first shuffled after a mid-run change uses the new seed")
	_check(_sequence(director) == expected_sequence,
		"mid-run seed change restarts the director's spawn sequence after deriving the gate plan")

	# An enemy woken by a hit before the seed changes stays in the fight.
	var wake_gate := gates[0] as Gate
	wake_gate.armed = true
	wake_gate.planned_count = 1
	var wake_loaded := wake_gate.load_enemies()
	var awake: Enemy = wake_gate.enemies[0] if wake_loaded and not wake_gate.enemies.is_empty() else null
	if awake != null:
		awake.state = Enemy.State.CHASE
	director.spawn_seed = SEED_A
	await process_frame
	await process_frame
	_check(awake != null and is_instance_valid(awake) and wake_gate.state == Gate.State.IDLE,
		"changing spawn_seed keeps an enemy that already woke up from a loaded gate")
	await _drop(parts.node)


func _check_fallback_gates() -> void:
	var seeds: Array = []
	var orders: Array = []
	for reverse: bool in [false, true]:
		var f: Field = await _field(SEED_A, GLOBAL_SEED_SECOND if reverse else GLOBAL_SEED_FIRST)
		_prepare_gates(f.node)
		var names: Array[String] = ["ExtraGate", "OtherGate"]
		if reverse:
			names.reverse()
		var made := {}
		for n in names:
			var g := _fallback_gate(f.node, n)
			var order := await _closet_order(g)
			made[n] = [order, g.rng.seed if g.rng != null else 0]
		orders.append([made["ExtraGate"][0], made["OtherGate"][0]])
		seeds.append([made["ExtraGate"][1], made["OtherGate"][1]])
		await _drop(f.node)

	var c: Field = await _field(SEED_B, GLOBAL_SEED_FIRST)
	var other := _fallback_gate(c.node, "ExtraGate")
	_shuffle_labels(other)
	var other_seed: int = other.rng.seed
	await _drop(c.node)

	var first: Array = orders[0]
	var first_a: Array = first[0]
	var first_b: Array = first[1]
	var second: Array = orders[1]
	var second_seeds: Array = seeds[1]
	var first_seeds: Array = seeds[0]
	_check(first_a.size() == CLOSET_ENEMIES and first_b.size() == CLOSET_ENEMIES and first == second and first_seeds == second_seeds,
		"unplanned gates repeat their closet order for the same spawn_seed in either load order")
	var s: Array = seeds[0]
	var sa: int = s[0]
	var sb: int = s[1]
	_check(sa != sb and sa != other_seed,
		"unplanned gate seeds differ by gate name and by spawn_seed")
	_check(s == [GOLDEN_FALLBACK_SEED_A, GOLDEN_FALLBACK_OTHER_A],
		"unplanned gate seeds match the golden values for their names")


func _explicit_field(spawn_seed: int) -> Field:
	var field: Node = BATTLEFIELD.instantiate()
	var director := field.get_node("Director") as Director
	director.spawn_seed = spawn_seed
	director.gate_seed = EXPLICIT_GATE_SEED
	root.add_child(field)
	await process_frame
	director.set_physics_process(false)
	var f := Field.new()
	f.node = field
	f.director = director
	return f


func _check_explicit_gate_seed() -> void:
	var a: Field = await _explicit_field(SEED_A)
	var plan_a := _plan_state(a.node)
	var reference := RandomNumberGenerator.new()
	reference.seed = SEED_A
	_check(a.director.last_gate_seed == EXPLICIT_GATE_SEED,
		"an explicit gate_seed wins over spawn_seed for the gate plan")
	_check(a.director.rng.state == reference.state,
		"an explicit gate_seed does not consume a draw from the director's rng")
	await _drop(a.node)

	var b: Field = await _explicit_field(SEED_B)
	var plan_b := _plan_state(b.node)
	var fallback_b := _fallback_gate(b.node, "ExtraGate")
	_shuffle_labels(fallback_b)
	_check(plan_a == plan_b, "the same explicit gate_seed gives the same gate plan and closet generators under different spawn seeds")
	var before_fallback := fallback_b.rng.seed
	_shuffle_labels(fallback_b)
	b.director.spawn_seed = SEED_A
	_check(_plan_state(b.node) == plan_a,
		"an explicit gate_seed still wins after a mid-run spawn_seed change")
	_check(fallback_b.rng.seed == GOLDEN_FALLBACK_SEED_A and before_fallback != GOLDEN_FALLBACK_SEED_A,
		"with an explicit gate_seed, unplanned gates still follow spawn_seed")
	var other_seed := 42
	var live_before := b.director.last_gate_seed
	b.director.plan_gates(other_seed)
	_check(live_before == EXPLICIT_GATE_SEED and b.director.last_gate_seed == other_seed,
		"an explicit seed passed to plan_gates wins too")
	await _drop(b.node)


# Golden values computed independently (Python arbitrary-precision integers masked to 64 bits).
# Index mixer: splitmix64 finalizer over base + (index + 1) * 0x9E3779B97F4A7C15.
# Name mixer: the same finalizer over base + FNV-1a 64 of the UTF-8 bytes.
func _check_golden_seeds() -> void:
	var indexed: Array[int] = [
		SeedMix.for_index(0, 0),
		SeedMix.for_index(0, 1),
		SeedMix.for_index(7, 0),
		SeedMix.for_index(7, 2),
		SeedMix.for_index(-1, 5),
		SeedMix.for_index(-9223372036854775807 - 1, 9223372036854775807),
	]
	var indexed_golden: Array[int] = []
	for value: String in ["e220a8397b1dcdaf", "6e789e6aa1b965f4", "63cbe1e459320dd7", "e6984080bab12a02", "d31dadbda438bb33", "0000000000000000"]:
		indexed_golden.append(_signed_hex(value))
	_check(indexed == indexed_golden, "index seed mixer matches golden values, including negative and overflowing inputs")
	var named: Array[int] = [
		SeedMix.for_name(7, ""),
		SeedMix.for_name(7, "Gate1"),
		SeedMix.for_name(7, "é"),
		SeedMix.for_name(-1, "casual"),
	]
	var named_golden: Array[int] = [1061589396743847150, -7485953148088642495, 682885443246415486, 8945813268261907935]
	_check(named == named_golden, "name seed mixer matches golden values, including empty and non-ASCII names")

	var f: Field = await _explicit_field(SEED_A)
	f.director.plan_gates(SEED_A)
	var gate_seeds: Array[int] = []
	for child in f.node.get_node("Gates").get_children():
		if child is Gate:
			gate_seeds.append((child as Gate).rng.seed)
	var expected_gates: Array[int] = [indexed_golden[2], GOLDEN_INDEX_7_1, indexed_golden[3]]
	_check(gate_seeds == expected_gates, "planned gates use the golden mixed seeds for plan seed 7")
	await _drop(f.node)


## Parses 16 hex digits as a signed 64-bit integer (Godot's parser rejects values above 2^63 - 1).
func _signed_hex(value: String) -> int:
	return (value.substr(0, 8).hex_to_int() << 32) | value.substr(8, 8).hex_to_int()


## B-T5: no global RNG calls in gameplay scripts. rng.randf() / rng.randomize() are instance calls
## and allowed; a bare randf(), randfn(), randi(), randomize() or seed(), pick_random() or .shuffle() is not.
func _check_no_global_rng() -> void:
	var pattern := RegEx.new()
	pattern.compile("(^|[^A-Za-z0-9_.])(randf|randfn|randi|randomize|seed)\\(|pick_random\\(|\\.shuffle\\(")
	var hits: Array[String] = []
	var files := _gd_files("res://scripts")
	for path in files:
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var line := lines[i]
			var code := line.get_slice("#", 0) if not line.strip_edges().begins_with("#") else ""
			if pattern.search(code) != null:
				hits.append("%s:%d: %s" % [path, i + 1, line.strip_edges()])
	var detects := true
	for call_text: String in ["randf()", "randfn()", "randi()", "randomize()", "seed(1)", "items.pick_random()", "items.shuffle()"]:
		detects = detects and pattern.search("var x = " + call_text) != null
	for call_text: String in ["rng.randf()", "rng.randfn()", "rng.randi()", "rng.randomize()", "rng.seed = 1", "director.seed_rng()"]:
		detects = detects and pattern.search(call_text) == null
	_check(detects, "B-T5: the scan flags bare global RNG calls and allows RandomNumberGenerator methods")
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
