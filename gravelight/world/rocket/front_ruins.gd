extends RefCounted
## A mounted district never shares mutated collision, render or walking resources
## with its standalone scene. Replay the same cut from the desk's impact history.
const Damage := preload("res://gravelight/world/rocket/surface_damage.gd")
const FILE := "res://data/gravelight/front_ruins.json"

static func vec(row: Array) -> Vector3:
	return Vector3(row[0], row[1], row[2])


static func alternate(mesh: NavigationMesh, row: Dictionary, cfg: Dictionary) -> NavigationMesh:
	var p := vec(row.fall)
	var size := vec(row.size)
	var radius := Vector2(size.x, size.z).length() * 0.5 + float(cfg.nav_margin_m)
	var ring := FlakLine.nav_hole(Vector2(p.x, p.z), radius, int(cfg.nav_sides))
	var polys: Array = []
	var vertices := mesh.get_vertices()
	var low := vec(row.low)
	var high := vec(row.high)
	var footprint := Rect2(low.x, low.z, high.x-low.x, high.z-low.z)
	for i in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(i)
		var roof := true
		for idx in polygon:
			var v := vertices[idx]
			if v.y < float(row.roof_y) or not footprint.has_point(Vector2(v.x, v.z)):
				roof = false
				break
		if not roof:
			polys.append(polygon)
	var cut := FlakLine.cut_polys(mesh.get_vertices(), polys, ring, p.y, float(cfg.nav_y_tol_m))
	if int(cut.cut) == 0:
		return null
	var copy := mesh.duplicate() as NavigationMesh
	copy.clear_polygons()
	copy.set_vertices(cut.verts)
	for poly: PackedInt32Array in cut.polys:
		copy.add_polygon(poly)
	return copy


static func apply(map: MapRoot, where: Dictionary, hit: Vector3) -> void:
	if not map.one_front or where.root == map:
		return
	var mount: Node3D = where.root
	if mount.has_node("FallenRoof"):
		return
	var cfg := GLData.load_json(FILE)
	var row: Dictionary = cfg.sites.get(String(where.id), {})
	if row.is_empty():
		return
	var lo := vec(row.low)
	var hi := vec(row.high)
	var site := mount.to_local(hit)
	if not Rect2(lo.x, lo.z, hi.x-lo.x, hi.z-lo.z).has_point(Vector2(site.x, site.z)):
		return
	var region := mount.get_node("Navigation/" + str(row.region)) as NavigationRegion3D
	var replacement := alternate(region.navigation_mesh, row, cfg)
	if replacement == null:
		push_error("No walking polygons under " + str(row.name))
		return
	region.navigation_mesh = replacement
	for name: String in row.shell:
		var body := mount.get_node("Geometry/" + name) as StaticBody3D
		for child in body.get_children():
			if child is CollisionShape3D and child.shape is BoxShape3D:
				var size: Vector3 = child.shape.size
				var floor_y: float = body.position.y + child.position.y - size.y * 0.5
				if floor_y >= lo.y:
					child.disabled = true
				else:
					size.y = lo.y - floor_y
					child.shape = BoxShape3D.new()
					child.shape.size = size
					child.position.y = floor_y + size.y * 0.5 - body.position.y
	# A detached batch keeps its mesh, but loses its world transform. Use
	# the transform of the holder it will return to when a player arrives.
	var hole := mount.global_transform * AABB(lo, hi - lo)
	var stream := map.get_node_or_null("FrontStream")
	if stream != null:
		stream.cut_detached(mount, hole)
	for path in ["StaticBatches", "Dressing"]:
		var holder := mount.get_node_or_null(path)
		if holder:
			for mi: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
				cut_batch(mi, mi.global_transform, hole)
	var rubble := StaticBody3D.new()
	rubble.name = "FallenRoof"
	mount.add_child(rubble)
	var block := CollisionShape3D.new()
	var dims := vec(row.size)
	block.shape = BoxShape3D.new()
	block.shape.size = dims
	block.position = vec(row.fall) + Vector3.UP * dims.y * 0.5
	rubble.add_child(block)
	Props.obox(rubble, block.position, dims, "rock_dark")
	for beam: Array in row.joists:
		Props.strut(rubble, vec(beam), vec(beam.slice(3)), 0.19, "char")


static func cut_batch(mi: MeshInstance3D, xf: Transform3D, hole: AABB) -> void:
	if not mi.mesh is ArrayMesh or not hole.intersects(xf * mi.get_aabb()):
		return
	var result := ArrayMesh.new()
	var changed := false
	for i in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(i)
		var primitive := (mi.mesh as ArrayMesh).surface_get_primitive_type(i)
		if primitive == Mesh.PRIMITIVE_TRIANGLES and Damage.cut_triangles(arrays, xf, hole):
			changed = true
			if arrays[Mesh.ARRAY_INDEX].is_empty():
				continue
		var index := result.get_surface_count()
		result.add_surface_from_arrays(primitive, arrays)
		result.surface_set_material(index, mi.mesh.surface_get_material(i))
	if changed:
		mi.mesh = result
