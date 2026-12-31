extends RefCounted
## Stable primitive collisions for the station and shaft assemblies. Only floor
## furniture is cut from the walk mesh. Overhead beams never block a route.
const DATA := "res://data/gravelight/station_square.json"
const GROUP := &"transit_footprints"

static func solid(parent: Node3D, centre: Vector3, size: Vector3, blocks_navigation: bool = true, aprons := Vector2.ZERO) -> void:
	var body := parent.get_node_or_null("Structure") as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = "Structure"
		parent.add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = centre
	body.add_child(shape)
	if blocks_navigation:
		shape.add_to_group(GROUP)
		shape.set_meta("aprons",aprons)


static func finish(root: MapRoot) -> void:
	var obstacles := root.get_tree().get_nodes_in_group(GROUP)
	if obstacles.is_empty():
		return
	var settings := GLData.load_json(DATA)
	var margin := float(settings.nav_margin_m)
	var regions := root.get_children()
	if root.has_node("FrontRoad/RoadNavigation"):   # (T-606: the Express crosses over the freight road on piers)
		regions.append(root.get_node("FrontRoad/RoadNavigation"))
	if root.has_node("Navigation") and not root.get_node("Navigation") is NavigationRegion3D:   # (T-619: the Moon base's furniture; T-627: every map's bank)
		regions.append_array(root.get_node("Navigation").get_children())
	if root.one_front:
		# (T-567: every mounted district's walk mesh, the harbour's included: the ropeway's platform stands on its quay)
		for mounted: Node in root.districts.values():
			var walk := mounted.get_node_or_null("Navigation")
			if walk != null:
				regions.append_array(walk.get_children())
	for region in regions:
		if not region is NavigationRegion3D or region.navigation_mesh == null:
			continue
		var mesh: NavigationMesh = region.navigation_mesh
		var verts := mesh.get_vertices()
		if verts.is_empty():
			continue
		var bounds := AABB(verts[0],Vector3.ZERO)
		for v in verts:
			bounds = bounds.expand(v)
		var polys := []
		var changed := false
		var blocks: Array[Rect2] = []
		for shape: CollisionShape3D in obstacles:
			if not root.is_ancestor_of(shape):
				continue
			var xf: Transform3D = region.global_transform.affine_inverse() * shape.global_transform
			var half := (shape.shape as BoxShape3D).size * 0.5
			# One continuous footprint for attached furniture. Avoid tiny
			# fragments between the counter and the edge of the baked yard.
			var pads: Vector2 = shape.get_meta("aprons")
			xf = xf.translated_local(Vector3(0,0,(pads.y-pads.x)*0.5))
			half.z += (pads.x+pads.y)*0.5
			var area := xf * AABB(-half,2.0*half)
			if not bounds.intersects(area.grow(margin)):
				continue
			if polys.is_empty():
				for i in mesh.get_polygon_count():
					polys.append(mesh.get_polygon(i))
			var footprint := PackedVector2Array()
			for sign_xz: Vector2 in [Vector2(1,1),Vector2(-1,1),Vector2(-1,-1),Vector2(1,-1)]:
				var pt := xf * Vector3(sign_xz.x*(half.x+margin),0,sign_xz.y*(half.z+margin))
				footprint.append(Vector2(pt.x,pt.z))
			var cut := FlakLine.cut_polys(verts,polys,footprint,area.position.y,settings.floor_band_m)
			if cut.cut > 0:
				verts = cut.verts
				polys = cut.polys
				changed = true
				if shape.has_meta("stage"):
					var world: AABB = shape.global_transform * AABB(-half,2.0*half)
					blocks.append(Rect2(world.position.x,world.position.z,world.size.x,world.size.z).grow(margin))
		if changed and not blocks.is_empty():
			var tidy := weld(region.global_transform,verts,polys,blocks,float(settings.weld_cell_m),float(settings.weld_near_m))
			verts = tidy.verts
			polys = tidy.polys
		if changed:
			# Match-local copy. Never alter the classic baked resource.
			var edited := mesh.duplicate() as NavigationMesh
			edited.clear_polygons()
			edited.set_vertices(verts)
			for poly in polys:
				edited.add_polygon(poly)
			region.navigation_mesh = edited


## T-567: a boarding stage's blocks have their sides on the navigation server's lattice, and a side that crosses a
## fan of thin baked polygons leaves points a few centimetres apart along it: slivers the server cannot tell apart
## ("more than 2 edges tried to occupy the same map rasterization space"). After the cuts, every point on a
## block's side goes to the nearest lattice point (it moves along the side, so the cut keeps its line), points
## nearer than `near` become one, and the polygons left without area are dropped.
## `blocks`: the cut rectangles in the world; `xf`: the region's transform.
static func weld(xf: Transform3D, verts: PackedVector3Array, polys: Array, blocks: Array[Rect2], cell: float, near: float) -> Dictionary:
	var back := xf.affine_inverse()
	var moved := verts.duplicate()
	for i in verts.size():
		var w := xf * verts[i]
		for r: Rect2 in blocks:
			var along_z := (absf(w.x-r.position.x) < 0.003 or absf(w.x-r.end.x) < 0.003) and w.z > r.position.y-0.003 and w.z < r.end.y+0.003
			var along_x := (absf(w.z-r.position.y) < 0.003 or absf(w.z-r.end.y) < 0.003) and w.x > r.position.x-0.003 and w.x < r.end.x+0.003
			if along_z or along_x:
				moved[i] = back * Vector3(snappedf(w.x,cell),w.y,snappedf(w.z,cell))
				break
	var cells := {}
	var kept := PackedVector3Array()
	var remap := PackedInt32Array()
	remap.resize(moved.size())
	for i in moved.size():
		var v := moved[i]
		var home := Vector3i(floori(v.x/near),floori(v.y/0.2),floori(v.z/near))
		var found := -1
		for dx in [-1,0,1]:
			for dz in [-1,0,1]:
				for id: int in cells.get(home+Vector3i(dx,0,dz),[]):
					if found < 0 and Vector2(kept[id].x-v.x,kept[id].z-v.z).length() < near and absf(kept[id].y-v.y) < 0.2:
						found = id
		if found < 0:
			found = kept.size()
			kept.append(v)
			if not cells.has(home):
				cells[home] = []
			(cells[home] as Array).append(found)
		remap[i] = found
	var out := []
	var flat := {}
	var seen := {}   # (T-606: two slivers can close up onto one and the same triangle)
	for poly: PackedInt32Array in polys:
		var ring := PackedInt32Array()
		for vi in poly:
			var id := remap[vi]
			if ring.is_empty() or ring[ring.size()-1] != id:
				ring.append(id)
		if ring.size() > 1 and ring[0] == ring[ring.size()-1]:
			ring.remove_at(ring.size()-1)
		if ring.size() < 3:
			continue
		var area := 0.0
		for k in range(1,ring.size()-1):
			area += (kept[ring[k]]-kept[ring[0]]).cross(kept[ring[k+1]]-kept[ring[0]]).length()*0.5
		if area > 0.0005:
			var same := Array(ring)
			same.sort()
			if not seen.has(same):
				seen[same] = true
				out.append(ring)
		else:
			for id in ring:
				flat[id] = true
	# T-603: a sliver that went flat was the join between its neighbours. Its points go into the long edge beside
	# them, or the two sides no longer share an edge and the way is shut.
	if not flat.is_empty():
		for n in out.size():
			out[n] = _with_points(kept,out[n],flat.keys())
	return {"verts": kept, "polys": out}


static func _with_points(verts: PackedVector3Array, ring: PackedInt32Array, points: Array) -> PackedInt32Array:
	var done := PackedInt32Array()
	for k in ring.size():
		var a := verts[ring[k]]
		var b := verts[ring[(k+1)%ring.size()]]
		done.append(ring[k])
		var on := []
		for id: int in points:
			if ring.has(id):
				continue
			var t := (verts[id]-a).dot(b-a)/maxf((b-a).length_squared(),0.000001)
			if t > 0.0 and t < 1.0 and a.lerp(b,t).distance_to(verts[id]) < 0.003:
				on.append([t,id])
		on.sort()
		for hit: Array in on:
			done.append(hit[1])
	return done
