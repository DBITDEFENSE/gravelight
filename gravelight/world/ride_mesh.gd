extends RefCounted
## One mesh for a thing that travels (a ropeway car). The map's finishes take their texture from where a surface
## stands in the world, so on anything that moves the texture slides across it. A RideMesh gives every face its own
## UVs in metres and one surface per finish, and its materials read those UVs, so the wood and the iron ride with
## the car. Timber is laid along the longer side of each face (the grain follows the board).
## Finishes are the Mats keys the generators use; a key the CC0 library covers gets the library's textures.

static var _mats: Dictionary = {}

var _tools: Dictionary = {}


## The finish for a moving object: the library's set on the mesh's own UVs (no floor grime, no height-based frost:
## both are measured in world metres and would crawl up a car as it climbs), or the plain Mats material with its
## texture held in the object's frame.
static func mat(key: String, more: Dictionary = {}) -> Material:
	var id := key if more.is_empty() else key + JSON.stringify(more)
	if _mats.has(id):
		return _mats[id]
	var m: Material = null
	var lib := MaterialLibrary.generator_key(key)
	if lib != "" and MaterialLibrary.for_generator(key) != null:
		var over := {"triplanar": false, "grime": 0.0, "frost": 0.0}
		over.merge(more, true)
		m = MaterialLibrary.build(lib, over)
	if m == null:
		m = Mats.get_mat(key)
		var plain := m as StandardMaterial3D
		if plain != null and plain.uv1_triplanar:
			plain = plain.duplicate() as StandardMaterial3D
			plain.uv1_world_triplanar = false
			m = plain
	_mats[id] = m
	return m


func _tool(key: String) -> SurfaceTool:
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
	return _tools[key]


## A box by its centre and size, turned by `rot`.
func box(center: Vector3, size: Vector3, key: String, rot: Basis = Basis.IDENTITY) -> void:
	var st := _tool(key)
	var h := size * 0.5
	# a different stretch of the texture for every piece, so two boards side by side are two boards
	var shift := Vector2(fposmod(center.x * 7.31 + center.z * 3.17, 1.0), fposmod(center.y * 5.13 + center.z * 1.71, 1.0)) * 2.0
	for axis in 3:
		var a := (axis + 1) % 3
		var b := (axis + 2) % 3
		if size[a] < size[b]:   # U runs along the longer side of the face
			var swap := a
			a = b
			b = swap
		for dir: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = dir
			var ua := Vector3.ZERO
			ua[a] = 1.0
			var vb := Vector3.ZERO
			vb[b] = 1.0
			if n.cross(ua).dot(vb) > 0.0:   # keep the corners clockwise seen from outside (Godot's front face)
				vb = -vb
			var corners: Array[Vector3] = [n * h[axis] - ua * h[a] - vb * h[b], n * h[axis] + ua * h[a] - vb * h[b],
				n * h[axis] + ua * h[a] + vb * h[b], n * h[axis] - ua * h[a] + vb * h[b]]
			var uvs: Array[Vector2] = [Vector2(0, size[b]), Vector2(size[a], size[b]), Vector2(size[a], 0), Vector2(0, 0)]
			for i: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(rot * n)
				st.set_uv(uvs[i] + shift)
				st.add_vertex(center + rot * corners[i])


## A box between two points: `height` up (or toward +X when the run is vertical), `depth` across.
func span(a: Vector3, b: Vector3, height: float, depth: float, key: String) -> void:
	var x := (b - a).normalized()
	var z := x.cross(Vector3.UP if absf(x.y) < 0.99 else Vector3.RIGHT).normalized()
	box((a + b) * 0.5, Vector3(a.distance_to(b), height, depth), key, Basis(x, z.cross(x), z))


## A round bar or tube between two points.
func tube(a: Vector3, b: Vector3, radius: float, key: String, sides: int = 8) -> void:
	var st := _tool(key)
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.99 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	var length := a.distance_to(b)
	var around := TAU * radius
	for i in sides:
		var t0 := TAU * i / sides
		var t1 := TAU * (i + 1) / sides
		var n0 := x * cos(t0) + z * sin(t0)
		var n1 := x * cos(t1) + z * sin(t1)
		var quad := [[a + n0 * radius, n0, Vector2(0, around * i / sides)], [b + n0 * radius, n0, Vector2(length, around * i / sides)],
			[b + n1 * radius, n1, Vector2(length, around * (i + 1) / sides)], [a + n1 * radius, n1, Vector2(0, around * (i + 1) / sides)]]
		for k: int in [0, 2, 1, 0, 3, 2]:
			st.set_normal(quad[k][1])
			st.set_uv(quad[k][2])
			st.add_vertex(quad[k][0])
		# the two ends
		for cap: Array in [[a, -y, n1, n0], [b, y, n0, n1]]:
			var at: Vector3 = cap[0]
			for p: Array in [[at, Vector2(0.5, 0.5)], [at + (cap[2] as Vector3) * radius, Vector2(0.5, 0.5) + Vector2((cap[2] as Vector3).dot(x), (cap[2] as Vector3).dot(z)) * radius],
					[at + (cap[3] as Vector3) * radius, Vector2(0.5, 0.5) + Vector2((cap[3] as Vector3).dot(x), (cap[3] as Vector3).dot(z)) * radius]]:
				st.set_normal(cap[1])
				st.set_uv(p[1])
				st.add_vertex(p[0])


## T-588: a skin over `rings`: every ring an Array of Vector3 with the same count, the rings in order along the
## body, each joined to the next by quads. Laid as a body's section from its -Z side over the top to its +Z side and
## lofted toward +X, the skin is seen from outside; `inside` turns it to be seen from within (a lining). `closed`:
## a ring's last point joins its first. The skin is smooth (for a hard edge, end one loft and begin the next).
## UVs in metres: U along the body, V round the ring.
func loft(rings: Array, key: String, closed: bool = false, inside: bool = false) -> void:
	var st := _tool(key)
	var count := (rings[0] as Array).size()
	var last := count if closed else count - 1
	var along: Array[float] = [0.0]   # how far along the body each ring lies
	for i in range(1, rings.size()):
		var step := 0.0
		for j in count:
			step += (rings[i][j] as Vector3).distance_to(rings[i - 1][j])
		along.append(along[i - 1] + step / count)
	var normals: Array = []
	var girth: Array = []   # how far round its ring each point lies (one more than the points: a closed ring's seam)
	for i in rings.size():
		var ring: Array = rings[i]
		var ns: Array[Vector3] = []
		var vs: Array[float] = [0.0]
		for j in count:
			var ja := posmod(j - 1, count) if closed else maxi(0, j - 1)
			var jb := posmod(j + 1, count) if closed else mini(count - 1, j + 1)
			var before: Array = rings[maxi(0, i - 1)]
			var after: Array = rings[mini(rings.size() - 1, i + 1)]
			var n := ((ring[jb] as Vector3) - (ring[ja] as Vector3)).cross((after[j] as Vector3) - (before[j] as Vector3))
			n = n.normalized() if n.length_squared() > 0.0000000001 else Vector3.UP   # literal-ok: an epsilon (points that meet), not a tunable
			ns.append(-n if inside else n)
			vs.append(vs[j] + (ring[(j + 1) % count] as Vector3).distance_to(ring[j]))
		normals.append(ns)
		girth.append(vs)
	var order: Array = [0, 1, 2, 0, 2, 3] if inside else [0, 2, 1, 0, 3, 2]   # (clockwise seen from the side it faces)
	for i in rings.size() - 1:
		for j in last:
			var k := (j + 1) % count
			var corners: Array = [[i, j, j], [i, k, j + 1], [i + 1, k, j + 1], [i + 1, j, j]]   # ring, point, its place round the ring
			for c: int in order:
				var at: Array = corners[c]
				st.set_normal(normals[at[0]][at[1]])
				st.set_uv(Vector2(along[at[0]], girth[at[0]][at[2]]))
				st.add_vertex(rings[at[0]][at[1]])


## T-588: a flat cap: the points of `ring` (in a loft's order), each pair joined to `center`; seen from the side
## `normal` points to.
func fan(center: Vector3, ring: Array, key: String, normal: Vector3) -> void:
	var st := _tool(key)
	var u := normal.cross(Vector3.UP if absf(normal.y) < 0.99 else Vector3.RIGHT).normalized()
	var v := normal.cross(u)
	for j in ring.size() - 1:
		var a: Vector3 = ring[j]
		var b: Vector3 = ring[j + 1]
		if (a - center).cross(b - center).dot(normal) > 0.0:   # clockwise seen from where `normal` points
			var swap := a
			a = b
			b = swap
		for p: Vector3 in [center, a, b]:
			st.set_normal(normal)
			st.set_uv(Vector2(p.dot(u), p.dot(v)))
			st.add_vertex(p)


## The mesh: one surface per finish, tangents for the normal maps.
func mesh(more: Dictionary = {}) -> ArrayMesh:
	var out := ArrayMesh.new()
	for key: String in _tools:
		var st: SurfaceTool = _tools[key]
		st.index()
		st.generate_tangents()
		st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, mat(key, more.get(key, {})))
	return out


## The mesh as a node under `parent`, drawn out to `distance` metres.
func emit(parent: Node3D, distance: float, more: Dictionary = {}) -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.name = "Body"
	view.mesh = mesh(more)
	view.visibility_range_end = distance
	view.visibility_range_end_margin = 3.0
	parent.add_child(view)
	return view
