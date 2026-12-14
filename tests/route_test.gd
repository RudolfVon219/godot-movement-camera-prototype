extends SceneTree
## Headless checks for the route-following helpers the playthrough bot uses to skip waypoints it has
## already passed (tests/route_follow.gd). Run: godot --headless --path . --script res://tests/route_test.gd

const RouteFollow := preload("res://tests/route_follow.gd")

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


## The test this replaced: past the waypoint along the leg to the next path point only.
func _past_by_next_leg(path: PackedVector3Array, i: int, pos: Vector3) -> bool:
	var leg := path[i + 1] - path[i]
	var past := pos - path[i]
	return Vector2(leg.x, leg.z).dot(Vector2(past.x, past.z)) > 0.0


func _path(points: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p: Vector2 in points:
		out.append(Vector3(p.x, 0.5, p.y))
	return out


func _run() -> void:
	# A navmesh path around Gate 1 (walk, seed 1): points 22 and 23 are 5 cm apart. The survivor was
	# dodged to (5.9, -50.6), well past them along the route, but off to the +x side of that short leg.
	var gate := _path([Vector2(-0.15, -44.08), Vector2(0.0, -44.5), Vector2(-0.52, -44.76), Vector2(-2.06, -45.53),
			Vector2(-2.11, -45.55), Vector2(-2.5, -45.75), Vector2(-5.0, -46.25), Vector2(-5.5, -46.75),
			Vector2(-5.5, -48.75), Vector2(-5.35, -49.37), Vector2(-4.3, -53.84), Vector2(-3.4, -57.63),
			Vector2(-3.31, -58.0), Vector2(-3.04, -59.17), Vector2(-2.96, -59.48), Vector2(-2.75, -60.37),
			Vector2(-0.69, -69.08), Vector2(-0.35, -70.5)])
	var dodged := Vector3(5.9, 0.5, -50.6)
	_check(not _past_by_next_leg(gate, 3, dodged), "the old next-leg test misses it: the 5 cm leg says not passed")
	_check(RouteFollow.is_past(gate, 3, dodged), "the route-direction test sees waypoint 3 as passed")
	var next_i := RouteFollow.skip_passed(gate, 3, dodged)
	_check(next_i >= 9, "the bot skips on to point %d, not back to point 3" % next_i)

	# Before a waypoint along the route: not passed, so the bot keeps going to it.
	var before := Vector3(-1.0, 0.5, -41.0)
	_check(RouteFollow.skip_passed(gate, 0, before) == 0, "a survivor short of the first waypoint does not skip it")
	_check(not RouteFollow.is_past(gate, 3, Vector3(-1.0, 0.5, -44.0)), "...nor one just before waypoint 3")

	# Straight route: ordinary waypoint skipping still works.
	var straight := _path([Vector2(0, 0), Vector2(0, -2), Vector2(0, -4), Vector2(0, -6), Vector2(0, -8)])
	_check(RouteFollow.skip_passed(straight, 0, Vector3(0.2, 0.5, -4.5)) == 3, "on a straight route it skips the points it is past (stops at the one still ahead)")
	_check(RouteFollow.skip_passed(straight, 0, Vector3(0.2, 0.5, 0.5)) == 0, "...and keeps the first point while it is short of it")
	_check(RouteFollow.skip_passed(straight, 0, Vector3(0, 0.5, -50.0)) == straight.size() - 1, "it never skips the last point")

	# The route direction ignores near-duplicate points and is zero at the end of the path.
	var dir := RouteFollow.direction(gate, 3)
	_check(dir.dot(Vector3(0, 0, -1)) > 0.8 and is_equal_approx(dir.length(), 1.0), "the route direction at the Gate 1 dogleg runs south (%s)" % dir)
	_check(RouteFollow.direction(straight, straight.size() - 1) == Vector3.ZERO, "the route direction is zero at the last point")
	_check(RouteFollow.direction(straight, 0).is_equal_approx(Vector3(0, 0, -1)), "the route direction on a straight route is the route")

	# Stray targets: dropped once the survivor has been carried past them along the route.
	var target := Vector3(-3.0, 0.5, -5.0)
	_check(RouteFollow.is_past_point(straight, 0, target, Vector3(0, 0.5, -9.0)), "a survivor carried 4 m past a stray target has passed it")
	_check(not RouteFollow.is_past_point(straight, 0, target, Vector3(0, 0.5, -5.5)), "...but not one only 0.5 m past it")
	_check(not RouteFollow.is_past_point(straight, 0, target, Vector3(-2.0, 0.5, -2.0)), "...nor one still short of it")

	# Dodge side across the route: toward the route line, and no preference on it.
	_check(RouteFollow.toward_route(straight, 1, Vector3(4.0, 0.5, -3.0)).is_equal_approx(Vector3(-1, 0, 0)), "a survivor 4 m east of the route is pointed west, back to it")
	_check(RouteFollow.toward_route(straight, 1, Vector3(-4.0, 0.5, -3.0)).is_equal_approx(Vector3(1, 0, 0)), "...and one 4 m west of it east")
	_check(RouteFollow.toward_route(straight, 1, Vector3(0.5, 0.5, -3.0)) == Vector3.ZERO, "a survivor within a metre of the route has no preferred side")
	_check(RouteFollow.toward_route(straight, straight.size() - 1, Vector3(4.0, 0.5, -9.0)) == Vector3.ZERO, "there is no route direction at the last point")

	print("ALL CHECKS PASSED: 0 failure(s)" if _failures == 0 else "CHECKS FAILED: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
