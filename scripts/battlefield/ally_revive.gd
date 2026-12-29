class_name AllyRevive
extends Node
## Lets the survivor revive a downed ally by pressing and holding the interact action nearby.
##
## One owner for the player-driven revive, so Survivor movement code stays untouched. A revive
## starts only on a fresh press of interact (is_action_just_pressed), while the survivor is FREE and
## a downed ally is within radius (flat distance); the closest such ally is picked, and the target
## stays locked until the revive ends. Progress advances while interact stays held and the
## survivor stays in range. A press made out of range, while not FREE, or that already started or
## was cancelled is used up: keeping interact held never starts a revive later (walking into range,
## after a respawn, or after a completed or cancelled revive); the player must release and press again.
## It is cancelled, and progress resets, on release, leaving
## range, the survivor being hit, dodging, leaving the FREE state (stagger, knockdown, downed), a respawn, or
## the ally getting up on its own. Allies still get up on their own after recover_time.

signal revive_started(ally: AllyFighter)
signal revive_cancelled(ally: AllyFighter)
signal revive_completed(ally: AllyFighter)

enum ReviveState { IDLE, REVIVING }

const ACTION: StringName = &"interact"

@export var survivor: Survivor
## Flat distance (m) within which a downed ally can be revived.
@export_range(0.1, 10.0, 0.1) var radius: float = 1.8
## Seconds interact must be held in range to revive the ally.
@export_range(0.1, 30.0, 0.1) var hold_time: float = 3.0

var state: ReviveState = ReviveState.IDLE
## The ally being revived, while REVIVING.
var target: AllyFighter

var _elapsed: float = 0.0
## Set by signals between ticks (a hit, a dodge, a respawn) and consumed on the next tick.
var _interrupted: bool = false
## The last press of interact already seen. A press starts at most one revive.
var _press_seen: bool = false


func _ready() -> void:
	if survivor == null:
		survivor = get_tree().get_first_node_in_group(Survivor.GROUP) as Survivor
	if survivor != null:
		survivor.hurtbox.hit_received.connect(_on_survivor_hit)
		survivor.dodged.connect(_on_survivor_dodged)
		survivor.respawn_starting.connect(_on_survivor_respawn_starting)


func _physics_process(delta: float) -> void:
	var interrupted := _interrupted
	_interrupted = false
	if state == ReviveState.REVIVING:
		if interrupted or not _can_continue():
			_cancel()
			return
		_advance(delta)
		return
	var fresh := _take_fresh_press()
	if interrupted or not fresh or not _held() or not _survivor_free():
		return
	var ally := closest_revivable_ally()
	if ally == null:
		return
	target = ally
	_elapsed = 0.0
	state = ReviveState.REVIVING
	revive_started.emit(ally)
	_report_progress()
	_advance(delta)


## 0..1 progress of the revive in progress (0 while idle).
func get_progress() -> float:
	if state != ReviveState.REVIVING:
		return 0.0
	return clampf(_elapsed / hold_time, 0.0, 1.0)


func is_reviving() -> bool:
	return state == ReviveState.REVIVING


## True when a revive could start now: the survivor is FREE and a downed ally is in range.
func prompt_available() -> bool:
	return state == ReviveState.IDLE and _survivor_free() and closest_revivable_ally() != null


## The closest downed ally within radius (flat distance), or null.
func closest_revivable_ally() -> AllyFighter:
	if survivor == null:
		return null
	var best: AllyFighter
	var best_distance := radius
	for node in get_tree().get_nodes_in_group(AllyFighter.GROUP):
		var ally := node as AllyFighter
		if ally == null or not ally.can_be_revived() or ally.is_queued_for_deletion():
			continue
		var d := _flat_distance(ally)
		if d <= best_distance and (best == null or d < best_distance):
			best = ally
			best_distance = d
	return best


func _advance(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= hold_time:
		_complete()
	else:
		_report_progress()


func _can_continue() -> bool:
	if not _held() or not _survivor_free():
		return false
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if not target.can_be_revived():
		return false
	return _flat_distance(target) <= radius


func _complete() -> void:
	var ally := target
	state = ReviveState.IDLE
	target = null
	_elapsed = 0.0
	ally.revive_now()
	ally.revive_progress_changed.emit(1.0)
	revive_completed.emit(ally)


## Ends the revive in progress, if any. revive_cancelled always fires; the ally is null when it
## was freed.
func _cancel() -> void:
	if state != ReviveState.REVIVING:
		return
	var ally := target
	state = ReviveState.IDLE
	target = null
	_elapsed = 0.0
	if ally == null or not is_instance_valid(ally):
		ally = null
	else:
		ally.revive_progress_changed.emit(0.0)
	revive_cancelled.emit(ally)


## A hit, a dodge or a respawn cancels at once, so progress and the HUD clear before the next tick.
func _interrupt() -> void:
	_interrupted = true
	_cancel()


func _report_progress() -> void:
	if target != null and is_instance_valid(target):
		target.revive_progress_changed.emit(get_progress())


func _held() -> bool:
	return InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION)


## True once for each new press of interact. Every press is recorded, even when no revive can
## start, so a press made out of range or while not FREE cannot start a revive later.
func _take_fresh_press() -> bool:
	if not InputMap.has_action(ACTION):
		return false
	var just := Input.is_action_just_pressed(ACTION)
	var fresh := just and not _press_seen
	_press_seen = just
	return fresh


func _survivor_free() -> bool:
	return survivor != null and is_instance_valid(survivor) and survivor.state == Survivor.State.FREE


func _flat_distance(ally: AllyFighter) -> float:
	var offset := ally.global_position - survivor.global_position
	return Vector2(offset.x, offset.z).length()


func _on_survivor_hit(_hit: HitData, _applied: float) -> void:
	_interrupt()


func _on_survivor_dodged(_direction: Vector3) -> void:
	_interrupt()


func _on_survivor_respawn_starting() -> void:
	_interrupt()
