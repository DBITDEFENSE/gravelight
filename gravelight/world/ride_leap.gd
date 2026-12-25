extends RefCounted
## The coach is a batched visual mesh without a body. Keep the whole capsule
## outside the car's side plane as well as sweeping the actual world solids.
static func path(c: Dictionary, start: Vector3, end: Vector3, side: int, radius: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if abs(side) != 1 or absf(end.x) > c.end_m or start.distance_to(end) > c.max_leap_m:
		return out
	var wall := float(c.side_m) + radius
	if start.z * side < wall or not is_equal_approx(end.z * side, wall + float(c.skin_m)):
		return out
	for i in int(c.segments) + 1:
		var u := float(i) / float(c.segments)
		var p := start.lerp(end,u)
		p.y += float(c.apex_m) * 4.0 * u * (1.0 - u)
		out.append(p)
	return out

static func clear(actor: Zombie, a: Vector3, b: Vector3) -> bool:
	var space := actor.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = actor._collision.shape
	query.collision_mask = Zombie.LAYER_WORLD | Zombie.LAYER_DOOR
	query.exclude = [actor.get_rid()]
	query.transform = Transform3D(Basis.IDENTITY,a + actor._collision.position)
	if not space.intersect_shape(query,1).is_empty():
		return false
	query.motion = b - a
	if not query.motion.is_zero_approx() and space.cast_motion(query)[0] < 1.0:
		return false
	query.motion = Vector3.ZERO
	query.transform = Transform3D(Basis.IDENTITY,b + actor._collision.position)
	return space.intersect_shape(query,1).is_empty()

static func checked(actor: Zombie, car: Node3D, c: Dictionary, start: Vector3, end: Vector3, side: int) -> PackedVector3Array:
	var radius: float = actor._collision.shape.radius
	var pts := path(c, start, end, side, radius)
	for i in range(1,pts.size()):
		if not clear(actor,car.to_global(pts[i-1]),car.to_global(pts[i])):
			return []
	return pts

static func sample(pts: PackedVector3Array, u: float) -> Vector3:
	var t := clampf(u,0.0,1.0) * (pts.size()-1)
	return pts[floori(t)].lerp(pts[ceili(t)],t-floorf(t))
