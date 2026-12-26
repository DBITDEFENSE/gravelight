extends RefCounted
## The people of a far battle: the game's own cast at one of its imported detail levels, skinned once on the CPU to a
## handful of fixed poses, so a crowd is a few MultiMeshes with no skeletons and no animation players.
## An attacker's poses are four moments of a zombie run clip. A defender's are built here: a rifleman standing to
## fire, and four moments of a run with the rifle carried across the chest.
## Vertex colour alpha says how a vertex is shaded (front_battles_figure.gdshader): 1 takes the cast's colour atlas,
## 0 takes the vertex colour alone (the rifle, which has no texture).
const CAST := preload("res://gravelight/world/people/cast_mesh.gd")
const WOOD := Color(0.11, 0.065, 0.04, 0.0)
const GUNMETAL := Color(0.035, 0.035, 0.04, 0.0)

static var _sets: Dictionary = {}


## {"frames": Array[ArrayMesh] (the run cycle), "hold": ArrayMesh or null (a defender's firing stance),
## "texture": Texture2D, "muzzle": Vector3 (the rifle's muzzle in the firing stance, figure space)}; {} when the
## cast is missing. `role` is "attack" or "defend"; `tris` the detail level asked for.
static func figure(cast_id: String, role: String, clip: String, tris: int) -> Dictionary:
	var key := "%s|%s|%s|%d" % [cast_id, role, clip, tris]
	if _sets.has(key):
		return _sets[key]
	var out: Dictionary = {}
	var src: Dictionary = CAST.parts(cast_id)
	if not src.is_empty():
		var indices := _level(src, tris)
		var frames: Array[ArrayMesh] = []
		for k in 4:
			if role == "defend":
				var run := _soldier_run(float(k) / 4.0)
				frames.append(_skin(src, indices, run, _rifle(run, false)))
			else:
				frames.append(_skin(src, indices, _clip_pose(clip, float(k) / 4.0), []))
		out = {"frames": frames, "hold": null, "texture": src.texture, "muzzle": Vector3(0, 1.4, -0.95)}
		if role == "defend":
			var aim := _soldier_aim()
			var gun := _rifle(aim, true)
			out.hold = _skin(src, indices, aim, gun)
			if not gun.is_empty():
				out.muzzle = (gun[gun.size() - 1] as Dictionary).tip
	_sets[key] = out
	return out


## The imported detail level nearest the triangle count asked for.
static func _level(src: Dictionary, tris: int) -> PackedInt32Array:
	var best: PackedInt32Array = src.arrays[Mesh.ARRAY_INDEX]
	var gap := absi(best.size() / 3 - tris)
	for edge: Variant in (src.lods as Dictionary):
		var idx: PackedInt32Array = src.lods[edge]
		if absi(idx.size() / 3 - tris) < gap:
			gap = absi(idx.size() / 3 - tris)
			best = idx
	return best


static func _rest() -> Dictionary:
	var pose: Dictionary = {}
	for bone: String in ZombieRig.bone_names():
		pose[bone] = Transform3D(Basis.IDENTITY, ZombieRig.rest_offset(bone))
	return pose


static func _turn(pose: Dictionary, bone: String, degrees: Vector3) -> void:
	var xf: Transform3D = pose[bone]
	xf.basis = Basis.from_euler(degrees * (PI / 180.0))
	pose[bone] = xf


## One moment (0..1 through the loop) of a clip from the zombies' own library, without its travel.
static func _clip_pose(clip: String, at: float) -> Dictionary:
	var pose := _rest()
	var lib := ZombieClips.library()
	if not lib.has_animation(clip):
		return pose
	var anim := lib.get_animation(clip)
	var t := anim.length * at
	for track in anim.get_track_count():
		var path := anim.track_get_path(track)
		if path.get_subname_count() != 1:
			continue
		var bone := str(path.get_subname(0))
		if not pose.has(bone) or bone == "Root":
			continue
		var xf: Transform3D = pose[bone]
		match anim.track_get_type(track):
			Animation.TYPE_ROTATION_3D:
				xf.basis = Basis(anim.rotation_track_interpolate(track, t))
			Animation.TYPE_POSITION_3D:
				xf.origin = anim.position_track_interpolate(track, t)
		pose[bone] = xf
	return pose


## A rifleman standing to fire, facing the rig's forward (-Z): the left foot leads, the right hand at the small of
## the butt by his chin, the left arm out under the fore-end.
static func _soldier_aim() -> Dictionary:
	var pose := _rest()
	_turn(pose, "LeftUpperLeg", Vector3(24, 0, 0))
	_turn(pose, "LeftLowerLeg", Vector3(-22, 0, 0))
	_turn(pose, "RightUpperLeg", Vector3(-14, 0, 0))
	_turn(pose, "RightLowerLeg", Vector3(-8, 0, 0))
	_turn(pose, "Spine", Vector3(-4, 0, 0))
	_turn(pose, "Chest", Vector3(-6, 0, 0))
	_turn(pose, "Head", Vector3(6, 0, -6))
	_turn(pose, "RightUpperArm", Vector3(22, 0, 10))
	_turn(pose, "RightLowerArm", Vector3(120, 0, 0))
	_turn(pose, "LeftUpperArm", Vector3(80, -22, 0))
	_turn(pose, "LeftLowerArm", Vector3(8, 0, 0))
	return pose


## One moment (0..1) of a run with the rifle at the port.
static func _soldier_run(at: float) -> Dictionary:
	var pose := _rest()
	var s := sin(TAU * at)
	var c := cos(TAU * at)
	_turn(pose, "LeftUpperLeg", Vector3(40.0 * s + 8.0, 0, 0))
	_turn(pose, "RightUpperLeg", Vector3(-40.0 * s + 8.0, 0, 0))
	_turn(pose, "LeftLowerLeg", Vector3(-(24.0 + 46.0 * maxf(0.0, -c)), 0, 0))
	_turn(pose, "RightLowerLeg", Vector3(-(24.0 + 46.0 * maxf(0.0, c)), 0, 0))
	_turn(pose, "LeftFoot", Vector3(10.0 * s, 0, 0))
	_turn(pose, "RightFoot", Vector3(-10.0 * s, 0, 0))
	_turn(pose, "Spine", Vector3(-9, 6.0 * s, 0))
	_turn(pose, "Chest", Vector3(-9, 8.0 * s, 0))
	_turn(pose, "Head", Vector3(8, 0, 0))
	_turn(pose, "RightUpperArm", Vector3(14.0 - 6.0 * s, 0, 12))
	_turn(pose, "RightLowerArm", Vector3(82, -20, 0))
	_turn(pose, "LeftUpperArm", Vector3(42.0 + 6.0 * s, 0, 34))
	_turn(pose, "LeftLowerArm", Vector3(58, 0, 0))
	return pose


static func _globals(pose: Dictionary) -> Dictionary:
	var world: Dictionary = {}
	for bone: String in ZombieRig.bone_names():
		var parent := ZombieRig.parent_of(bone)
		world[bone] = (world[parent] as Transform3D) * (pose[bone] as Transform3D) if parent != "" else pose[bone]
	return world


## The rifle a pose carries, as boxes: [{"from", "to", "wide", "tall", "color"}], and the last row's "tip" is the
## muzzle. `shouldered` lays it from the right shoulder out through the left hand; otherwise it lies from the right
## hand through the left, across the chest.
static func _rifle(pose: Dictionary, shouldered: bool) -> Array:
	var world := _globals(pose)
	var right: Vector3 = (world["RightHand"] as Transform3D) * Vector3(0, -0.08, 0)
	var left: Vector3 = (world["LeftHand"] as Transform3D) * Vector3(0, -0.08, 0)
	var butt := right
	if shouldered:
		butt = (world["RightUpperArm"] as Transform3D).origin + Vector3(-0.07, -0.05, -0.03)
	var along := left - butt
	if along.length() < 0.05:
		return []
	along = along.normalized()
	if not shouldered:
		butt = right - along * 0.3
	var wrist := butt + along * 0.34
	var fore := butt + along * 0.9
	var tip := butt + along * 1.12
	return [
		{"from": butt, "to": wrist, "wide": 0.04, "tall": 0.085, "color": WOOD},
		{"from": wrist, "to": fore, "wide": 0.036, "tall": 0.05, "color": WOOD},
		{"from": wrist - along * 0.05 + Vector3.UP * 0.026, "to": tip, "wide": 0.02, "tall": 0.02, "color": GUNMETAL, "tip": tip},
	]


## The cast skinned to a pose: only the vertices this detail level uses, the feet on y = 0, plus the rifle's boxes.
static func _skin(src: Dictionary, indices: PackedInt32Array, pose: Dictionary, boxes: Array) -> ArrayMesh:
	var arrays: Array = src.arrays
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = PackedFloat32Array(arrays[Mesh.ARRAY_WEIGHTS])
	var world := _globals(pose)
	var skin: Array[Transform3D] = []
	for bone: String in ZombieRig.bone_names():
		skin.append((world[bone] as Transform3D) * ZombieRig.rest_global(bone).affine_inverse())
	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	var out_uv := PackedVector2Array()
	var out_c := PackedColorArray()
	var out_i := PackedInt32Array()
	var seen: Dictionary = {}
	var floor_y := INF
	for idx: int in indices:
		if not seen.has(idx):
			seen[idx] = out_v.size()
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			for k in 4:
				var w := weights[idx * 4 + k]
				if w <= 0.0:
					continue
				var m := skin[bones[idx * 4 + k]]
				p += (m * verts[idx]) * w
				n += (m.basis * normals[idx]) * w
			out_v.append(p)
			out_n.append(n.normalized() if n.length_squared() > 0.000001 else Vector3.UP)
			out_uv.append(uvs[idx])
			out_c.append(Color.WHITE)
			floor_y = minf(floor_y, p.y)
		out_i.append(seen[idx])
	for row: Dictionary in boxes:
		_box(out_v, out_n, out_uv, out_c, out_i, row)
	if floor_y == INF:
		floor_y = 0.0
	for i in out_v.size():
		out_v[i].y -= floor_y
	for row: Dictionary in boxes:
		if row.has("tip"):
			row.tip = (row.tip as Vector3) - Vector3(0, floor_y, 0)
	var made: Array = []
	made.resize(Mesh.ARRAY_MAX)
	made[Mesh.ARRAY_VERTEX] = out_v
	made[Mesh.ARRAY_NORMAL] = out_n
	made[Mesh.ARRAY_TEX_UV] = out_uv
	made[Mesh.ARRAY_COLOR] = out_c
	made[Mesh.ARRAY_INDEX] = out_i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made)
	return mesh


## A box from `from` to `to`, `wide` across and `tall` high, in one flat colour.
static func _box(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, c: PackedColorArray,
		idx: PackedInt32Array, row: Dictionary) -> void:
	var a: Vector3 = row.from
	var b: Vector3 = row.to
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized() * float(row.wide) * 0.5
	var up := side.cross(along).normalized() * float(row.tall) * 0.5
	var corners: Array[Vector3] = [a - side - up, a + side - up, a + side + up, a - side + up,
		b - side - up, b + side - up, b + side + up, b - side + up]
	var middle := (a + b) * 0.5
	for face: Array in [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [2, 3, 7, 6], [1, 2, 6, 5], [3, 0, 4, 7]]:
		var base := v.size()
		var centre: Vector3 = (corners[face[0]] + corners[face[1]] + corners[face[2]] + corners[face[3]]) * 0.25
		var outward := (centre - middle).normalized()
		# Godot's front faces wind clockwise: the cross product of a front triangle points into the surface.
		var inward := (corners[face[1]] - corners[face[0]]).cross(corners[face[2]] - corners[face[0]]).dot(outward) < 0.0
		for corner: int in face:
			v.append(corners[corner])
			n.append(outward)
			uv.append(Vector2.ZERO)
			c.append(row.color)
		for t: int in ([0, 1, 2, 0, 2, 3] if inward else [0, 2, 1, 0, 3, 2]):
			idx.append(base + t)
