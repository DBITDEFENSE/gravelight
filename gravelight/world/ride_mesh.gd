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
