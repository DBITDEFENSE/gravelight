class_name RideGangway
extends Skeleton3D
## T-593 (the owner's brief of 27 December: "Connecting carriages / Articulated moving gangways"): the bellows
## between two cars of a set that turn about the bogie they share. One pleated sleeve, skinned to three bones: the
## end wall of the car it hangs on (A), its middle (M) and the next car's end wall (B). Its frame is the wall it
## hangs on: +X toward the next car, Y up, the rail under the wall's middle at the origin.
##   the bend    every time the stock is stood, `pose` gives B the next car's wall as it lies against this one and
##               M the middle of the way: the pleats open on the outside of a curve and close on the inside, and
##               follow a change of gradient the same way. Nothing is set while the two cars keep their places
##               against one another (straight track).
##   the rails   under way `ride` lifts the middle as the bogie under it runs over a rail joint (the joints the
##               rider's view knocks at and the train's sound knocks at: RideFeel.rattle, RideSound) and slides
##               it from side to side as the cars sway. A function of the metres run, so it is the same at every
##               frame rate and on every machine, and it is nothing at a stand.
## The sleeve is drawn from both sides: a rider looks into the one between the coaches, everyone else at its
## outside. The numbers are the service's "stock" "collar" (data/gravelight/front_express.json).
## `weights`, `rings`, `lift`, `skinned` and `room` are pure (test_ride_gangway; probe_express_motion reads `room`
## on every tick of a run).

const Ride := preload("res://gravelight/world/ride_mesh.gd")
const A := 0
const M := 1
const B := 2
## Two poses nearer than this are the same one: metres (squared), and the cosine of the angle between two axes.
const SAME_M2 := 0.00000004
const SAME_COS := 0.9999995

var spec: Dictionary
## Metres between the two end walls on straight track.
var gap := 0.0
## The next car, and its end wall in its own frame with +X into that car (this node's own frame `gap` further on,
## while the track is straight).
var far: Node3D
var far_wall := Transform3D.IDENTITY
## Where along the train the bogie under it is (as Train.axles counts: metres from the train's middle).
var along := 0.0
## Metres between rail joints (the feel's, so the view, the sound and the gangway knock together).
var joint_m := 12.5
## Its section where it meets a wall (every part's crest, in Y and Z): what `room` is asked about.
var outline := PackedVector3Array()
var _rel := Transform3D.IDENTITY   # B as last posed (the next car's wall in this frame)
var _mid := Basis.IDENTITY         # M's turn as last posed
var _off := Vector3.ZERO           # M's own move in its frame (the rails)


## The three bones' shares of a point `t` of the way from wall to wall (0..1): x for A, y for M, z for B. Pure.
static func weights(t: float) -> Vector3:
	t = clampf(t, 0.0, 1.0)
	return Vector3(1.0 - 2.0 * t, 2.0 * t, 0.0) if t <= 0.5 else Vector3(0.0, 2.0 - 2.0 * t, 2.0 * t - 1.0)


## A pleated sleeve as rings from one wall (x = 0) to the other (x = `gap_m`). `crest` and `fold` are its section
## at a pleat's crest and in its fold (the same number of points, in Y and Z: their x is not read); the rings take
## them in turn, a crest at each wall. A flat part gives the same section twice. Pure.
static func rings(crest: PackedVector3Array, fold: PackedVector3Array, gap_m: float, pleats: int) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var n := maxi(1, pleats) * 2
	for k in n + 1:
		var ring := PackedVector3Array()
		for p: Vector3 in (crest if k % 2 == 0 else fold):
			ring.append(Vector3(gap_m * float(k) / float(n), p.y, p.z))
		out.append(ring)
	return out


## Where a point `at` of the sleeve (in its frame at rest) is once B lies at `rel` and M at `mid`: what the skin
## does with it. Pure.
static func skinned(at: Vector3, gap_m: float, mid: Transform3D, rel: Transform3D) -> Vector3:
	var w := weights(at.x / gap_m)
	return at * w.x + (mid * (at - Vector3(gap_m * 0.5, 0.0, 0.0))) * w.y + (rel * (at - Vector3(gap_m, 0.0, 0.0))) * w.z


## The middle of a sleeve whose bogie is `s` metres past a rail joint (any metres run: a joint comes every
## `joint`) at `v` m/s: x = metres up, y = metres to the side. Nothing at a stand, all of it from full_mps. Pure.
static func lift(s: float, v: float, joint: float, c: Dictionary) -> Vector2:
	var k := clampf(v / maxf(0.1, float(c.full_mps)), 0.0, 1.0)
	if k <= 0.0:
		return Vector2.ZERO
	var d := fposmod(s, maxf(0.1, joint))
	var up := float(c.up_m) * exp(-d / float(c.fade_m)) * sin(TAU * d / float(c.wave_m))
	var waves: Array = c.sway_waves_m
	var side := float(c.side_m) * (0.7 * sin(TAU * s / float(waves[0])) + 0.3 * sin(TAU * s / float(waves[1]) + 1.3))
	return Vector2(up, side) * k


## The room left between the two walls where they are nearest, once B lies at `rel`: how far the next car's wall
## stands off the wall the sleeve hangs on, at the least over the points of `section` (in Y and Z), in metres
## along the sleeve's +X. On straight track it is the gap; in a bend the inside closes and the outside opens.
## Under nothing, the two cars' ends have passed through one another there. Pure.
static func room(section: PackedVector3Array, rel: Transform3D) -> float:
	var least := INF
	for p: Vector3 in section:
		least = minf(least, (rel * Vector3(0.0, p.y, p.z)).x)
	return least


## Hangs a gangway on `near` at `wall` (in `near`'s frame: +X out of the car toward `next`), to the wall
## `next_wall` of the car `next` (in that car's frame: +X into that car). `parts`: what it is made of, each
## {crest, fold, finish} (see `rings`); the parts of one finish are one surface. `gap_m`: metres from wall to wall
## on straight track; `bogie`: where along the train the bogie under it is; `draw_m`: how far off it is still
## drawn. It throws a shadow as the cars do (the fixed bellows it replaces were part of their meshes): the set's
## shadow is whole, and the sun stays off the floor of the one riders walk through.
static func hang(near: Node3D, wall: Transform3D, next: Node3D, next_wall: Transform3D, parts: Array, collar: Dictionary,
		gap_m: float, bogie: float, joint: float, draw_m: float) -> RideGangway:
	var g := RideGangway.new()
	g.name = "Gangway"
	g.spec = collar
	g.gap = gap_m
	g.far = next
	g.far_wall = next_wall
	g.along = bogie
	g.joint_m = joint
	near.add_child(g)
	g.transform = wall
	for bone: String in ["a", "m", "b"]:
		g.add_bone(bone)
	var skin := Skin.new()
	for i in 3:
		var at := Vector3(gap_m * 0.5 * i, 0.0, 0.0)
		g.set_bone_rest(i, Transform3D(Basis.IDENTITY, at))
		skin.add_bind(i, Transform3D(Basis.IDENTITY, -at))
	g.reset_bone_poses()
	g._rel = Transform3D(Basis.IDENTITY, Vector3(gap_m, 0.0, 0.0))
	var tools := {}   # a finish -> the SurfaceTool of everything in it
	for part: Dictionary in parts:
		var key := str(part.finish)
		if not tools.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = st
		_loft(tools[key], rings(part.crest, part.fold, gap_m, int(collar.pleats)), gap_m)
		g.outline.append_array(part.crest)
	var mesh := ArrayMesh.new()
	for key: String in tools:
		var st: SurfaceTool = tools[key]
		st.index()
		st.generate_tangents()
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, Ride.mat(key))
	var view := MeshInstance3D.new()
	view.name = "Sleeve"
	view.mesh = mesh
	view.skin = skin
	view.visibility_range_end = draw_m
	view.visibility_range_end_margin = 3.0
	g.add_child(view)
	view.skeleton = NodePath("..")
	return g


## The skin over `sleeve` (see `rings`): a face between every two neighbours of every two rings, seen from both
## sides, each point with its bones' shares by how far along it is.
static func _loft(st: SurfaceTool, sleeve: Array[PackedVector3Array], gap_m: float) -> void:
	var girth := PackedFloat32Array([0.0])   # how far round the section each point lies (the first ring's)
	for j in range(1, sleeve[0].size()):
		girth.append(girth[j - 1] + sleeve[0][j].distance_to(sleeve[0][j - 1]))
	for i in sleeve.size() - 1:
		for j in sleeve[i].size() - 1:
			var corners: Array[Vector3] = [sleeve[i][j], sleeve[i][j + 1], sleeve[i + 1][j + 1], sleeve[i + 1][j]]
			var uvs: Array[Vector2] = [Vector2(corners[0].x, girth[j]), Vector2(corners[1].x, girth[j + 1]),
				Vector2(corners[2].x, girth[j + 1]), Vector2(corners[3].x, girth[j])]
			# (a face of three points is seen from the side they run clockwise from: the engine's front face)
			var n := (corners[2] - corners[0]).cross(corners[1] - corners[0])
			if n.length_squared() < 0.000000000001:
				continue
			n = n.normalized()
			for side: int in 2:
				for c: int in ([0, 1, 2, 0, 2, 3] if side == 0 else [0, 2, 1, 0, 3, 2]):
					var w := weights(corners[c].x / gap_m)
					st.set_normal(n if side == 0 else -n)
					st.set_uv(uvs[c])
					st.set_bones(PackedInt32Array([A, M, B, A]))
					st.set_weights(PackedFloat32Array([w.x, w.y, w.z, 0.0]))
					st.add_vertex(corners[c])


## The next car's wall as it lies against this one now: B takes it, M the middle of the way. True when it moved.
func pose() -> bool:
	var near := get_parent() as Node3D
	if near == null or far == null:
		return false
	var rel := (near.transform * transform).affine_inverse() * (far.transform * far_wall)
	if rel.origin.distance_squared_to(_rel.origin) < SAME_M2 and rel.basis.x.dot(_rel.basis.x) > SAME_COS and rel.basis.y.dot(_rel.basis.y) > SAME_COS:
		return false
	_rel = rel
	var turn := rel.basis.orthonormalized()
	_mid = Basis.IDENTITY.slerp(turn, 0.5)
	set_bone_pose_position(B, rel.origin)
	set_bone_pose_rotation(B, turn.get_rotation_quaternion())
	set_bone_pose_rotation(M, _mid.get_rotation_quaternion())
	set_bone_pose_position(M, rel.origin * 0.5 + _mid * _off)
	return true


## Under way: the middle over the rails, its bogie `s` metres past a rail joint, at `v` m/s (see `lift`).
func ride(s: float, v: float) -> void:
	var off := lift(s, v, joint_m, spec.ride)
	var now := Vector3(0.0, off.x, off.y)
	if now.is_equal_approx(_off):
		return
	_off = now
	set_bone_pose_position(M, _rel.origin * 0.5 + _mid * _off)


## Where M stands now, in the sleeve's frame (the tools and the tests read it).
func middle() -> Transform3D:
	return Transform3D(_mid, _rel.origin * 0.5 + _mid * _off)


## Where B stands now, in the sleeve's frame.
func end() -> Transform3D:
	return _rel
