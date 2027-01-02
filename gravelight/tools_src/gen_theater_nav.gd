extends SceneTree
## Bakes the Hollow Theater's walk mesh (T-639) from the model's collision parts, the chairs and everything for sale:
##     godot --headless --path . -s res://gravelight/tools_src/gen_theater_nav.gd
## Same cells and agent as the map's own bake. The mesh is cut at every door (HollowTheater joins it with a link that
## opens with the door) and only what can be walked to from a spawn or a door is kept.
const DATA := "res://data/gravelight/theater.json"
const Seats := preload("res://gravelight/world/theater/theater_seats.gd")
const MODEL := "res://assets/ours/world/theater_house/model.glb"
const OUT := "res://gravelight/world/theater/theater_nav.res"
## what stands on the floor: (width, height, depth, how far its middle is behind its origin)
const STANDS := {"perks": [1.1, 2.0, 1.2, 0.0], "ammo": [1.3, 0.8, 0.7, 0.0], "crates": [1.6, 1.0, 1.0, 0.0], "bench": [1.6, 1.0, 0.8, -0.36], "crucible": [2.2, 2.4, 1.8, 0.0]}


func _v(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _box(src: NavigationMeshSourceGeometryData3D, c: Transform3D, size: Vector3) -> void:
	var b: BoxMesh = BoxMesh.new()
	b.size = size
	src.add_faces(b.get_faces(), c)


func _init() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var doc: GLTFDocument = GLTFDocument.new()
	var st: GLTFState = GLTFState.new()
	doc.append_from_file(ProjectSettings.globalize_path(MODEL), st)
	var house: Node = doc.generate_scene(st)
	var src: NavigationMeshSourceGeometryData3D = NavigationMeshSourceGeometryData3D.new()
	var parts: int = 0
	for n: Node in house.find_children("Col_*", "", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh if n is MeshInstance3D else (n as ImporterMeshInstance3D).mesh.get_mesh()
		src.add_faces(mesh.get_faces(), (n as Node3D).transform)
		parts += 1
	for b: Dictionary in cfg["seats"]["blocks"]:
		if not bool(b.get("crushed", false)):
			src.add_faces(Seats.faces(b, float(cfg["seats"]["step"]), float(cfg["seats"]["skirt"])), Transform3D.IDENTITY)
	for d: Dictionary in cfg["doors"]:
		var s: Vector3 = _v(d["size"])
		_box(src, Transform3D(Basis(Vector3.UP, deg_to_rad(float(d["yaw"]))), _v(d["pos"]) + Vector3(0, s.y * 0.5, 0)), Vector3(s.x + 0.4, s.y, 0.3))
	for k: String in STANDS:
		var v: Variant = cfg["stock"][k]
		for row: Dictionary in (v if v is Array else [v]):
			var z: Array = STANDS[k]
			var b2: Basis = Basis(Vector3.UP, deg_to_rad(float(row.get("yaw", 0.0))))
			_box(src, Transform3D(b2, _v(row["pos"]) + Vector3(0, float(z[1]) * 0.5, 0) + b2 * Vector3(0, 0, float(z[3]))), Vector3(z[0], z[1], z[2]))
	var lever: Dictionary = cfg["power"]["lever"]
	_box(src, Transform3D(Basis(Vector3.UP, deg_to_rad(float(lever["yaw"]))), _v(lever["pos"]) + Vector3(0, 0.9, 0.1)), Vector3(0.9, 1.8, 0.4))
	for l: Dictionary in cfg["quest"]["lines"]:
		_box(src, Transform3D(Basis(Vector3.UP, deg_to_rad(float(l["yaw"]))), _v(l["pos"]) + Vector3(0, 0.5, 0)), Vector3(0.7, 1.0, 0.3))
	var nm: NavigationMesh = NavigationMesh.new()
	nm.agent_radius = 0.5
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 44.0
	nm.cell_size = 0.25
	nm.cell_height = 0.1    # (finer than the map's: the floors slope and lie at odd heights; set back to the map's below)
	nm.region_min_size = 4.0
	nm.edge_max_error = 1.1
	nm.detail_sample_distance = 3.0
	nm.detail_sample_max_error = 0.5
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	var verts: PackedVector3Array = nm.get_vertices()
	var total: int = nm.get_polygon_count()
	# islands: polygons that share an edge belong together
	var edge: Dictionary = {}
	var island: PackedInt32Array = []
	island.resize(total)
	for i: int in total:
		island[i] = i
	var find: Callable = func(a: int) -> int:
		while island[a] != a:
			island[a] = island[island[a]]
			a = island[a]
		return a
	for i2: int in total:
		var p: PackedInt32Array = nm.get_polygon(i2)
		for j: int in p.size():
			var e: Vector2i = Vector2i(mini(p[j], p[(j + 1) % p.size()]), maxi(p[j], p[(j + 1) % p.size()]))
			if edge.has(e):
				island[find.call(i2)] = find.call(edge[e])
			else:
				edge[e] = i2
	var seeds: Array = []
	for s2: Dictionary in cfg["spawns"]:
		seeds.append([_v(s2["pos"]), str(s2["name"])])
	for d2: Dictionary in cfg["doors"]:
		var out: Vector3 = Vector3(sin(deg_to_rad(float(d2["yaw"]))), 0, cos(deg_to_rad(float(d2["yaw"])))) * float(cfg.get("link_half_m", 0.95))
		var w: Array = d2.get("way", [])
		seeds.append([_v(d2["pos"]) - out if w.is_empty() else _v(w[0]), str(d2["id"]) + " -"])
		seeds.append([_v(d2["pos"]) + out if w.is_empty() else _v(w[1]), str(d2["id"]) + " +"])
	var keep: Dictionary = {}
	for sd: Array in seeds:
		var best: float = INF
		var who: int = -1
		for i3: int in total:
			var pg: PackedInt32Array = nm.get_polygon(i3)
			for t: int in range(1, pg.size() - 1):
				var c: Vector3 = _closest(sd[0], verts[pg[0]], verts[pg[t]], verts[pg[t + 1]])
				var dd: float = c.distance_to(sd[0])
				if dd < best:
					best = dd
					who = i3
		print("[nav] %-22s %.2f m from the mesh, island %d%s" % [sd[1], best, find.call(who), "   <-- FAR" if best > 0.6 else ""])
		if best < 1.2:
			keep[find.call(who)] = true
	var polys: Array = []
	var area: Dictionary = {}
	for i4: int in total:
		var r: int = find.call(i4)
		if keep.has(r):
			polys.append(nm.get_polygon(i4))
			area[r] = int(area.get(r, 0)) + 1
	nm.clear_polygons()
	nm.cell_height = 0.25
	for p2: PackedInt32Array in polys:
		nm.add_polygon(p2)
	print("[nav] %d solids, %d polygons baked, %d kept in %s" % [parts, total, polys.size(), str(area)])
	# a picture of it, for the eye
	var im: Image = Image.create(1500, 2300, false, Image.FORMAT_RGB8)
	im.fill(Color(0.1, 0.1, 0.1))
	for p3: PackedInt32Array in polys:
		var ring: PackedVector2Array = []
		var y: float = 0.0
		for v2: int in p3:
			ring.append(Vector2((verts[v2].x + 34.0) * 20.0, (verts[v2].z + 66.0) * 20.0))
			y += verts[v2].y / p3.size()
		var col: Color = Color(0.25, 0.45, 0.9) if y < -15.5 else (Color(0.95, 0.7, 0.2) if y > -11.0 else Color(0.35, 0.75, 0.4))
		var bb: Rect2 = Rect2(ring[0], Vector2.ZERO)
		for q: Vector2 in ring:
			bb = bb.expand(q)
		for yy: int in range(int(bb.position.y), int(bb.end.y) + 1):
			for xx: int in range(int(bb.position.x), int(bb.end.x) + 1):
				if xx >= 0 and yy >= 0 and xx < 1500 and yy < 2300 and Geometry2D.is_point_in_polygon(Vector2(xx, yy), ring):
					im.set_pixel(xx, yy, col.lerp(im.get_pixel(xx, yy), 0.35 if im.get_pixel(xx, yy).get_luminance() > 0.2 else 0.0))
	im.save_png("res://build/theater/nav.png")
	house.free()
	ResourceSaver.save(nm, OUT, ResourceSaver.FLAG_COMPRESS)
	quit()


static func _closest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() > 1e-9:
		n = n.normalized()
		var q: Vector3 = p - n * (p - a).dot(n)
		if (b - a).cross(q - a).dot(n) >= 0 and (c - b).cross(q - b).dot(n) >= 0 and (a - c).cross(q - c).dot(n) >= 0:
			return q
	var best: Vector3 = Geometry3D.get_closest_point_to_segment(p, a, b)
	for s: Array in [[b, c], [c, a]]:
		var q2: Vector3 = Geometry3D.get_closest_point_to_segment(p, s[0], s[1])
		if q2.distance_squared_to(p) < best.distance_squared_to(p):
			best = q2
	return best
