class_name RocketHunt
extends RefCounted
## T-611 (the owner, 30 December: "Allow the player to shoot down v2 with rocket launcher"): a rocket out of a player's
## launcher against a rocket in the sky. Whatever may be shot down so is in GROUP and answers launcher_axis() ([base,
## tip] in the world, [] while it cannot be hit) and launcher_struck(player id, where). The shot runs faster when it is
## fired at one, bends a little toward where it will be and goes off beside it: a body 14 m long that is still
## gathering speed cannot be led by hand with a tube that throws at 38 m/s. Numbers: v2_intercept.json "launcher".

const GROUP: StringName = &"launcher_prey"


static func cfg() -> Dictionary:
	return V2Schedule.sec("launcher")


## The prey nearest the line of fire within the cone and the reach, or null.
static func pick(tree: SceneTree, from: Vector3, dir: Vector3) -> Node3D:
	var c: Dictionary = cfg()
	var best: Node3D = null
	var best_a: float = deg_to_rad(float(c.get("cone_deg", 14.0)))
	for n: Node in tree.get_nodes_in_group(GROUP):
		var axis: Array = n.call(&"launcher_axis")
		if axis.is_empty():
			continue
		var to: Vector3 = ((axis[0] as Vector3) + (axis[1] as Vector3)) * 0.5 - from
		if to.length() > float(c.get("reach_m", 420.0)):
			continue
		var a: float = dir.angle_to(to)
		if a < best_a:
			best_a = a
			best = n as Node3D
	return best


## The velocity a shot flies on with after `delta` s: turned toward where the prey will be (pure).
static func steer(at: Vector3, vel: Vector3, prey_at: Vector3, prey_vel: Vector3, turn_deg_s: float, delta: float) -> Vector3:
	var speed: float = vel.length()
	if speed < 0.01:
		return vel
	var eta: float = at.distance_to(prey_at) / speed
	var want: Vector3 = (prey_at + prey_vel * minf(eta, 2.5) - at).normalized()
	var dir: Vector3 = vel / speed
	var a: float = dir.angle_to(want)
	if a < 0.0001:
		return vel
	return dir.slerp(want, minf(1.0, deg_to_rad(turn_deg_s) * delta / a)) * speed


## Where the shot's step from..to passes within the fuse of [base, tip], or Vector3.INF (pure).
static func touch(from: Vector3, to: Vector3, axis: Array, fuse_m: float) -> Vector3:
	if axis.is_empty():
		return Vector3.INF
	var pair: PackedVector3Array = Geometry3D.get_closest_points_between_segments(from, to, axis[0], axis[1])
	return pair[0] if pair[0].distance_to(pair[1]) <= fuse_m else Vector3.INF
