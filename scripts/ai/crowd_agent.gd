class_name CrowdAgent
extends RefCounted
## RVO crowd-avoidance plumbing for one NavigationAgent3D, shared by Enemy and AllyFighter.
##
## Tick contract: the owner computes its desired horizontal velocity in _physics_process,
## calls submit(), and skips move_and_slide() there. NavigationAgent3D.velocity_computed
## fires later in the same physics tick; the owner then applies the safe velocity and
## calls move_and_slide() exactly once. The avoidance radius is left as authored on the
## agent (per body: normal enemy 0.6 m, brute 0.9 m, ally 0.4 m).

## Ferrus-proven "rvo_tuned" preset.
const NEIGHBOR_DISTANCE: float = 6.0
const MAX_NEIGHBORS: int = 24
const TIME_HORIZON_AGENTS: float = 2.0
## 0.0 keeps agents from stalling at obstacle outlines (doorway proof).
const TIME_HORIZON_OBSTACLES: float = 0.0

## Emitted with the avoidance-adjusted velocity, in the same physics tick as submit().
signal safe_velocity_ready(safe_velocity: Vector3)

var _agent: NavigationAgent3D
## True between submit() and its velocity_computed callback.
var _pending: bool = false
## Horizontal velocity of the last submit(), used by the owner if the callback never arrives.
var _pending_velocity: Vector3 = Vector3.ZERO


## Turns avoidance on for `agent` and applies the tuned preset. `max_speed` must be at
## least the fastest horizontal speed the owner submits, or avoidance would clamp it.
func setup(agent: NavigationAgent3D, max_speed: float) -> void:
	_agent = agent
	_agent.neighbor_distance = NEIGHBOR_DISTANCE
	_agent.max_neighbors = MAX_NEIGHBORS
	_agent.time_horizon_agents = TIME_HORIZON_AGENTS
	_agent.time_horizon_obstacles = TIME_HORIZON_OBSTACLES
	_agent.max_speed = max_speed
	_agent.avoidance_enabled = true
	_agent.velocity_computed.connect(_on_velocity_computed)


## True when this tick's movement should go through avoidance.
func is_active() -> bool:
	return _agent != null and _agent.avoidance_enabled


## Enables or disables avoidance (AMBUSH, DEAD, ally DOWNED move on the direct path).
func set_enabled(on: bool) -> void:
	if _agent != null and _agent.avoidance_enabled != on:
		_agent.avoidance_enabled = on
	if not on:
		# A disabled agent gets no callback; the owner moves on the direct path instead.
		_pending = false


## Hands the desired velocity to avoidance. The safe velocity arrives via safe_velocity_ready.
func submit(desired: Vector3) -> void:
	_pending = true
	_pending_velocity = Vector3(desired.x, 0.0, desired.z)
	_agent.set_velocity(_pending_velocity)


## True if a submitted velocity has not been answered yet (the callback did not fire).
## Drops a movement request that has not been applied yet (the body was moved back to its start).
func clear_pending() -> void:
	_pending = false
	_pending_velocity = Vector3.ZERO


func is_pending() -> bool:
	return _pending


## Returns the last submitted horizontal velocity and clears the pending flag. The owner calls
## this at the start of the next physics tick when is_pending() is still true, meaning the
## velocity_computed callback never arrived, so that tick's move_and_slide() still happens.
func take_pending() -> Vector3:
	_pending = false
	return _pending_velocity


func _on_velocity_computed(safe_velocity: Vector3) -> void:
	if not _pending:
		return
	_pending = false
	safe_velocity_ready.emit(safe_velocity)
