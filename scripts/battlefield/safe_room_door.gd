class_name SafeRoomDoor
extends Node3D
## The safe-room doorway barrier. A StaticBody3D child "Barrier" sits on the enemy-only
## safe_barrier physics layer (9), which only enemies collide with, so the survivor and
## allies walk through while enemies are stopped. The barrier blocks enemies in both
## states; OPEN / CLOSED only drives the visual and door_state_changed.
##
## An enemy already inside the room when the barrier matters gets a collision exception,
## so it can walk back out instead of being trapped.

enum DoorState { OPEN, CLOSED }

## Emitted whenever the door opens or closes.
signal door_state_changed(new_state: DoorState, old_state: DoorState)

## The room whose survivor_entered / survivor_exited drive the door state.
@export var safe_room: SafeRoom
## Seconds between checks for enemies inside the room.
@export_range(0.05, 2.0, 0.05) var inside_check_interval: float = 0.2

@onready var _barrier: StaticBody3D = $Barrier
@onready var _visual: Node3D = get_node_or_null("Visual")

var state: DoorState = DoorState.OPEN
var _check_left: float = 0.0
## Instance ids of enemies currently allowed through the barrier because they are inside the room.
var _passing_out: Array[int] = []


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


func _on_survivor_entered(_survivor: Survivor) -> void:
	_set_state(DoorState.CLOSED)


func _on_survivor_exited(_survivor: Survivor) -> void:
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


## True on the room side of the barrier plane, within the room's width. This reaches past the
## room box up to the barrier itself, so an enemy leaving keeps its exception until it is clear.
func _on_inside_side(point: Vector3) -> bool:
	if not safe_room.contains_point(Vector3(point.x, point.y, safe_room.global_position.z)):
		return false
	var barrier_z := _barrier.global_position.z
	var room_is_negative := safe_room.global_position.z < barrier_z
	return point.z < barrier_z if room_is_negative else point.z > barrier_z


func _update_exceptions() -> void:
	if safe_room == null:
		return
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy == null:
			continue
		var id := enemy.get_instance_id()
		var inside := _on_inside_side(enemy.global_position)
		if inside and not (id in _passing_out):
			_barrier.add_collision_exception_with(enemy)
			_passing_out.append(id)
		elif not inside and id in _passing_out:
			_barrier.remove_collision_exception_with(enemy)
			_passing_out.erase(id)
	for id: int in _passing_out.duplicate():
		if not is_instance_id_valid(id):
			_passing_out.erase(id)
