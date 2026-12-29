class_name SafeRoomDoor
extends Node3D
## The safe-room doorway barrier. A StaticBody3D child "Barrier" sits on the enemy-only
## safe_barrier physics layer (9), which only enemies collide with, so the survivor and
## allies walk through while enemies are stopped. The barrier blocks enemies in both
## states; OPEN / CLOSED only drives the visual and door_state_changed.
##
## An enemy already on the room side of the barrier gets a collision exception, so it can
## walk back out instead of being trapped. The exception is removed once the enemy's whole
## body is clear of the barrier, and when the enemy dies or leaves the tree.

enum DoorState { OPEN, CLOSED }

## Emitted whenever the door opens or closes.
signal door_state_changed(new_state: DoorState, old_state: DoorState)

## The room whose survivor_entered / survivor_exited drive the door state.
@export var safe_room: SafeRoom
## Seconds between checks for enemies on the room side.
@export_range(0.05, 2.0, 0.05) var inside_check_interval: float = 0.2
## Extra clearance (m) past the barrier's outer face before an exception is removed.
@export_range(0.0, 2.0, 0.05) var clear_margin: float = 0.1

@onready var _barrier: StaticBody3D = $Barrier
@onready var _visual: Node3D = get_node_or_null("Visual")

var state: DoorState = DoorState.OPEN
var _check_left: float = 0.0
## Enemies currently allowed through the barrier because they are on the room side.
var _passing_out: Array[Enemy] = []


func _ready() -> void:
	add_to_group(&"safe_room_doors")
	if safe_room != null:
		safe_room.survivor_entered.connect(_on_survivor_entered)
		safe_room.survivor_exited.connect(_on_survivor_exited)
	_apply_visual()


func _physics_process(delta: float) -> void:
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = inside_check_interval
	_update_exceptions()


func is_closed() -> bool:
	return state == DoorState.CLOSED


## World point just outside the doorway that enemies hold at or leave toward.
func hold_position() -> Vector3:
	var marker := get_node_or_null("HoldPoint") as Marker3D
	if marker != null:
		return marker.global_position
	return global_position


## True while `enemy` is allowed through this barrier.
func lets_through(enemy: Enemy) -> bool:
	return enemy in _passing_out


func _on_survivor_entered(_survivor: Survivor) -> void:
	_set_state(DoorState.CLOSED)


func _on_survivor_exited(_survivor: Survivor) -> void:
	# Bodies leaving because the scene is being freed are not real exits.
	if not is_inside_tree():
		return
	if safe_room != null and not _any_survivor_inside():
		_set_state(DoorState.OPEN)


func _any_survivor_inside() -> bool:
	for node in get_tree().get_nodes_in_group(Survivor.GROUP):
		var survivor := node as Survivor
		if survivor != null and safe_room.contains(survivor):
			return true
	return false


func _set_state(new_state: DoorState) -> void:
	if new_state == state:
		return
	var old := state
	state = new_state
	_apply_visual()
	door_state_changed.emit(new_state, old)


func _apply_visual() -> void:
	if _visual != null:
		_visual.visible = state == DoorState.CLOSED


func _room_shape() -> CollisionShape3D:
	if safe_room == null:
		return null
	return safe_room.get_node_or_null("Shape") as CollisionShape3D


## Signed distance (m) from the barrier plane along the room shape's local z, positive on the
## room side. Measured in the room's local space so rotated rooms work.
func _room_side_distance(point: Vector3) -> float:
	var shape := _room_shape()
	var local_point := shape.to_local(point)
	var local_barrier := shape.to_local(_barrier.global_position)
	var local_room := shape.to_local(safe_room.global_position)
	var room_sign := signf(local_room.z - local_barrier.z)
	if room_sign == 0.0:
		room_sign = -1.0
	return (local_point.z - local_barrier.z) * room_sign


## True when `point` is on the room side of the barrier plane, within the room's width.
func _on_inside_side(point: Vector3) -> bool:
	var shape := _room_shape()
	var box := shape.shape as BoxShape3D if shape != null else null
	if box == null:
		return false
	if absf(shape.to_local(point).x) > box.size.x * 0.5:
		return false
	return _room_side_distance(point) > 0.0


func _barrier_half_thickness() -> float:
	var shape := _barrier.get_node_or_null("Shape") as CollisionShape3D
	var box := shape.shape as BoxShape3D if shape != null else null
	return box.size.z * 0.5 if box != null else 0.2


static func _body_radius(enemy: Enemy) -> float:
	var collision := enemy.get_node_or_null("Collision") as CollisionShape3D
	var capsule := collision.shape as CapsuleShape3D if collision != null else null
	return capsule.radius if capsule != null else 0.6


## True once the enemy's whole body is past the barrier's outer face.
func _fully_outside(enemy: Enemy) -> bool:
	return _room_side_distance(enemy.global_position) < -(_barrier_half_thickness() + _body_radius(enemy) + clear_margin)


func _allow(enemy: Enemy) -> void:
	_barrier.add_collision_exception_with(enemy)
	_passing_out.append(enemy)
	enemy.tree_exiting.connect(_on_enemy_gone.bind(enemy), CONNECT_ONE_SHOT)
	var health := enemy.get_node_or_null("Health") as Health
	if health != null and not health.died.is_connected(_on_enemy_died.bind(enemy)):
		health.died.connect(_on_enemy_died.bind(enemy))


func _disallow(enemy: Enemy) -> void:
	_passing_out.erase(enemy)
	if is_instance_valid(enemy):
		_barrier.remove_collision_exception_with(enemy)
		if enemy.tree_exiting.is_connected(_on_enemy_gone.bind(enemy)):
			enemy.tree_exiting.disconnect(_on_enemy_gone.bind(enemy))


func _on_enemy_gone(enemy: Enemy) -> void:
	if enemy in _passing_out:
		_disallow(enemy)


func _on_enemy_died(enemy: Enemy) -> void:
	if enemy in _passing_out:
		_disallow(enemy)


func _update_exceptions() -> void:
	if _room_shape() == null:
		return
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy == null or enemy.state == Enemy.State.DEAD:
			continue
		if _on_inside_side(enemy.global_position) and not (enemy in _passing_out):
			_allow(enemy)
	for enemy: Enemy in _passing_out.duplicate():
		if not is_instance_valid(enemy):
			_passing_out.erase(enemy)
		elif _fully_outside(enemy):
			_disallow(enemy)
