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


func _ready() -> void:
	monitorable = false
	add_to_group(GROUP)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	for survivor in _inside:
		if not survivor.is_downed():
			survivor.health.heal(heal_per_second * delta)


func contains(survivor: Survivor) -> bool:
	return survivor in _inside


## True when a world point is inside this room's box (used to let enemies already inside leave).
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
