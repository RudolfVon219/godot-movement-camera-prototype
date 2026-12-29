class_name SafeRoom
extends Area3D
## A zone where the Director stops spawning and stress drains, and where
## survivors slowly heal. Leaving it hands pacing back to the Director.

signal survivor_entered(survivor: Survivor)
signal survivor_exited(survivor: Survivor)

@export var director: Director
## Hit points per second restored to survivors inside (not while downed).
@export_range(0.0, 100.0, 0.5) var heal_per_second: float = 4.0

## Group every safe room joins, so enemies can ask whether a survivor is inside one.
const GROUP: StringName = &"safe_rooms"

var _inside: Array[Survivor] = []
## Seconds after a target's centre leaves this room during which enemies still treat it as inside,
## so stepping in and out at the edge cannot be punished instantly.
const EXIT_GRACE: float = 0.75
## Targets whose centre was inside on the previous check.
var _was_inside: Dictionary = {}
## Target instance id -> seconds of grace left.
var _grace_left: Dictionary = {}


func _ready() -> void:
	monitorable = false
	add_to_group(GROUP)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	_update_exit_grace(delta)
	for survivor in _inside:
		if not survivor.is_downed():
			survivor.health.heal(heal_per_second * delta)


func contains(survivor: Survivor) -> bool:
	return survivor in _inside


## True when a world point is inside this room's box (used to let enemies already inside leave).
## True when `body` is inside this room, or left it less than EXIT_GRACE seconds ago.
func shelters(body: Node3D) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	return contains_point(body.global_position) or _grace_left.has(body.get_instance_id())


func _update_exit_grace(delta: float) -> void:
	var seen: Dictionary = {}
	for group: StringName in [Survivor.GROUP, AllyFighter.GROUP]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var body := node as Node3D
			if body == null:
				continue
			var id := body.get_instance_id()
			seen[id] = true
			var inside := contains_point(body.global_position)
			if inside:
				_grace_left.erase(id)
			elif _was_inside.get(id, false):
				_grace_left[id] = EXIT_GRACE
			elif _grace_left.has(id):
				var left: float = _grace_left[id] - delta
				if left <= 0.0:
					_grace_left.erase(id)
				else:
					_grace_left[id] = left
			_was_inside[id] = inside
	for id: int in _was_inside.keys():
		if not seen.has(id):
			_was_inside.erase(id)
			_grace_left.erase(id)


func contains_point(point: Vector3) -> bool:
	var shape_node := get_node_or_null("Shape") as CollisionShape3D
	if shape_node == null:
		return false
	var box := shape_node.shape as BoxShape3D
	if box == null:
		return false
	var local := shape_node.global_transform.affine_inverse() * point
	var half := box.size * 0.5
	return absf(local.x) <= half.x and absf(local.z) <= half.z


func _on_body_entered(body: Node3D) -> void:
	var survivor := body as Survivor
	if survivor == null or survivor in _inside:
		return
	_inside.append(survivor)
	if director != null:
		director.enter_safe_room()
	survivor_entered.emit(survivor)


func _on_body_exited(body: Node3D) -> void:
	var survivor := body as Survivor
	if survivor == null or not (survivor in _inside):
		return
	_inside.erase(survivor)
	if director != null:
		director.exit_safe_room()
	survivor_exited.emit(survivor)
