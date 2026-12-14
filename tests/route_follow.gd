extends RefCounted
## Route-following helpers for the playthrough bot (tests/playthrough.gd).
##
## Navmesh paths have points only centimetres apart, and the leg to the next point can point any way
## (a path through a gap doglegs). So "which way does the route run here" is measured over a longer
## span of the path, not over one leg.

## Path length (m) over which the route direction is measured.
const SPAN := 8.0
## A point counts as passed only when the survivor is this many metres beyond it (is_past_point).
const PAST_MARGIN := 1.0
## Closer than this to the route line (m), toward_route has no preferred side.
const LATERAL_DEADBAND := 1.0


## Unit direction (XZ plane) the route runs from path point i: toward the first later point that is at
## least span metres further along the path, or the last point. Zero at the end of the path.
static func direction(path: PackedVector3Array, i: int, span: float = SPAN) -> Vector3:
	if i < 0 or i >= path.size():
		return Vector3.ZERO
	var run := 0.0
	var j := i
	while j < path.size() - 1 and run < span:
		run += path[j].distance_to(path[j + 1])
		j += 1
	var d := Vector3(path[j].x - path[i].x, 0.0, path[j].z - path[i].z)
	return d.normalized() if d.length() > 0.01 else Vector3.ZERO


## True when pos is beyond path point i along the route direction there.
static func is_past(path: PackedVector3Array, i: int, pos: Vector3, span: float = SPAN) -> bool:
	var past := Vector3(pos.x - path[i].x, 0.0, pos.z - path[i].z)
	return direction(path, i, span).dot(past) > 0.0


## The first path point from i on that pos has not passed yet (never the last point or later).
static func skip_passed(path: PackedVector3Array, i: int, pos: Vector3, span: float = SPAN) -> int:
	while i < path.size() - 1 and is_past(path, i, pos, span):
		i += 1
	return i


## True when pos is more than margin metres past point along the route direction at path point i.
## The bot uses it to drop a stray target a dodge or knockback has carried it past.
static func is_past_point(path: PackedVector3Array, i: int, point: Vector3, pos: Vector3, margin: float = PAST_MARGIN, span: float = SPAN) -> bool:
	var off := Vector3(pos.x - point.x, 0.0, pos.z - point.z)
	return direction(path, i, span).dot(off) > margin


## Unit direction (XZ plane) from pos toward the line the route runs along at path point i, or zero when
## pos is within min_off metres of that line (or at the end of the path).
static func toward_route(path: PackedVector3Array, i: int, pos: Vector3, min_off: float = LATERAL_DEADBAND, span: float = SPAN) -> Vector3:
	var route := direction(path, i, span)
	if route == Vector3.ZERO:
		return Vector3.ZERO
	var off := Vector3(pos.x - path[i].x, 0.0, pos.z - path[i].z)
	var lateral := off - route * off.dot(route)
	return -lateral.normalized() if lateral.length() > min_off else Vector3.ZERO
