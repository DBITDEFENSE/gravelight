extends GutTest
## T-587: NavIslands takes the navmesh patch out of a tall bake-only box. Totenhafen's beached cutter has one under
## its hull; the fitted hull lets a body in under the stern, and a squad bot that stepped there stood on a patch that
## joins nothing (21 stuck episodes in one bot-mode match of the joined map's harbour start).
##
## The first tests use a hand-made mesh shaped like the cutter's bake: the quay round the box, the patch inside it,
## the patch on its lid. The last ones read the real scene.

const SCENE: String = "res://gravelight/maps/map02_totenhafen/map02.tscn"
const BOX_AT: Vector3 = Vector3(25.5, 1.3, 5.0)   # the cutter's bake box: x 21-30, y 0-2.6, z 2-8
const BOX_SIZE: Vector3 = Vector3(9.0, 2.6, 6.0)


## Quay (polygons 0-1, west of the box), the patch inside the box (2-3) and the patch on its lid (4-5).
func _mesh() -> NavigationMesh:
	var m := NavigationMesh.new()
	m.agent_height = 1.75   # the maps' own (a new NavigationMesh says 1.5)
	m.vertices = PackedVector3Array([
		Vector3(14.0, 0.5, 1.5), Vector3(20.75, 0.5, 1.5), Vector3(20.75, 0.5, 8.75), Vector3(14.0, 0.5, 8.75),
		Vector3(21.75, 0.5, 2.75), Vector3(29.5, 0.5, 2.75), Vector3(29.5, 0.5, 7.5), Vector3(21.75, 0.5, 7.5),
		Vector3(21.5, 3.0, 2.5), Vector3(29.5, 3.0, 2.5), Vector3(29.5, 3.0, 7.5), Vector3(21.5, 3.0, 7.5),
	])
	for poly: Array in [[0, 1, 2], [0, 2, 3], [4, 5, 6], [4, 6, 7], [8, 9, 10], [8, 10, 11]]:
		m.add_polygon(PackedInt32Array(poly))
	return m


func _to_box(at: Vector3 = BOX_AT) -> Transform3D:
	return Transform3D(Basis.IDENTITY, at).affine_inverse()


## root / District (moved to `origin`) / Geometry / Cutter (bake-only box) and Navigation / Nav (the mesh).
func _world(origin: Vector3, box_size: Vector3 = BOX_SIZE, mesh: NavigationMesh = null) -> Dictionary:
	var root := Node3D.new()
	var district := Node3D.new()
	district.name = "District"
	district.position = origin
	root.add_child(district)
	var geo := Node3D.new()
	geo.name = "Geometry"
	district.add_child(geo)
	var body := StaticBody3D.new()
	body.name = "Cutter"
	body.position = Vector3(BOX_AT.x, box_size.y * 0.5, BOX_AT.z)
	body.add_to_group(&"bake_only", true)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	cs.shape = shape
	body.add_child(cs)
	geo.add_child(body)
	var nav := Node3D.new()
	nav.name = "Navigation"
	district.add_child(nav)
	var region := NavigationRegion3D.new()
	region.name = "Nav"
	region.navigation_mesh = mesh if mesh != null else _mesh()
	nav.add_child(region)
	return {"root": root, "body": body, "region": region}


func test_inside_is_the_patch_under_the_lid_and_nothing_else() -> void:
	var idx := NavIslands.inside(_mesh(), _to_box(), BOX_SIZE)
	assert_eq(Array(idx), [2, 3], "the two triangles on the floor inside the box; the quay and the lid stay")
	assert_eq(NavIslands.inside(_mesh(), _to_box(BOX_AT + Vector3(40, 0, 0)), BOX_SIZE).size(), 0, "a box somewhere else holds nothing")
	assert_eq(NavIslands.inside(null, _to_box(), BOX_SIZE).size(), 0, "no mesh, nothing")


func test_a_patch_joined_to_the_quay_is_not_isolated() -> void:
	var m := _mesh()
	assert_true(NavIslands.isolated(m, PackedInt32Array([2, 3])), "the patch shares no corner with the quay or the lid")
	# a walkway from the quay onto the patch: its own vertex entries, the same places (the server joins by place)
	var verts := m.vertices
	verts.append_array(PackedVector3Array([Vector3(20.75, 0.5, 2.75), Vector3(21.75, 0.5, 2.75), Vector3(21.75, 0.5, 7.5)]))
	m.vertices = verts
	m.add_polygon(PackedInt32Array([12, 13, 14]))
	assert_false(NavIslands.isolated(m, PackedInt32Array([2, 3])), "a polygon outside touches two of its corners")


func test_without_drops_the_polygons_and_leaves_the_source() -> void:
	var m := _mesh()
	var cut := NavIslands.without(m, PackedInt32Array([2, 3]))
	assert_eq(cut.get_polygon_count(), 4)
	assert_eq(m.get_polygon_count(), 6, "the baked resource is shared by every instance of the scene: untouched")
	assert_eq(Array(cut.get_polygon(2)), [8, 9, 10], "the lid's polygons moved up, the vertices kept their numbers")
	assert_eq(NavIslands.inside(cut, _to_box(), BOX_SIZE).size(), 0)


func test_strip_cuts_the_patch_in_a_district_moved_off_the_origin() -> void:
	# (the joined map mounts Totenhafen at 24, 0, -250; neither node is in the tree here)
	var w := _world(Vector3(24.0, 0.0, -250.0))
	var region: NavigationRegion3D = w.region
	var baked := region.navigation_mesh
	assert_eq(NavIslands.strip(w.root, [w.body]), 2, "two polygons gone")
	assert_ne(region.navigation_mesh, baked, "the region carries a pruned copy")
	assert_eq(baked.get_polygon_count(), 6)
	assert_eq(region.navigation_mesh.get_polygon_count(), 4)
	assert_eq(NavIslands.strip(w.root, [w.body]), 0, "a second pass finds nothing")
	(w.root as Node).free()


func test_strip_leaves_what_it_must() -> void:
	# a box no taller than the agent: the bake cannot stand an agent inside it, so whatever is there is real
	var low := _world(Vector3.ZERO, Vector3(9.0, 1.6, 6.0))
	assert_eq(NavIslands.strip(low.root, [low.body]), 0, "1.6 m (NAV_SOLID_H) is under agent_height")
	(low.root as Node).free()
	# a tilted box is a ramp or a brace
	var tilted := _world(Vector3.ZERO)
	(tilted.body as Node3D).rotation.x = deg_to_rad(20.0)
	assert_eq(NavIslands.strip(tilted.root, [tilted.body]), 0)
	(tilted.root as Node).free()
	# a patch joined to the quay
	var m := _mesh()
	var verts := m.vertices
	verts.append_array(PackedVector3Array([Vector3(20.75, 0.5, 2.75), Vector3(21.75, 0.5, 2.75), Vector3(21.75, 0.5, 7.5)]))
	m.vertices = verts
	m.add_polygon(PackedInt32Array([12, 13, 14]))
	var joined := _world(Vector3.ZERO, BOX_SIZE, m)
	assert_eq(NavIslands.strip(joined.root, [joined.body]), 0, "a walkway into the box is no patch")
	(joined.root as Node).free()
	# a body of another map, and a list with something that is no body
	var mine := _world(Vector3.ZERO)
	var other := _world(Vector3.ZERO)
	assert_eq(NavIslands.strip(mine.root, [other.body, mine.root, null]), 0)
	assert_eq((mine.region as NavigationRegion3D).navigation_mesh.get_polygon_count(), 6)
	(mine.root as Node).free()
	(other.root as Node).free()


func test_strip_follows_a_box_turned_about_the_vertical() -> void:
	# the box and the mesh turned a quarter together: the patch is still inside
	var w := _world(Vector3.ZERO)
	var district := (w.root as Node).get_node("District") as Node3D
	district.rotation.y = deg_to_rad(90.0)
	assert_eq(NavIslands.strip(w.root, [w.body]), 2)
	(w.root as Node).free()


## The real scene: the cutter's box holds exactly one patch of the quay's mesh, it joins nothing, and a strip of the
## whole map leaves no polygon inside any tall bake-only box.
func test_totenhafen_has_no_patch_inside_a_bake_only_box() -> void:
	var map := (load(SCENE) as PackedScene).instantiate() as Node3D
	var bodies: Array = []
	for b: Node in map.find_children("*", "StaticBody3D", true, false):
		if b.is_in_group(&"bake_only"):
			bodies.append(b)
	assert_gt(bodies.size(), 0, "Totenhafen has its bake-only boxes (T-180)")
	var cutter := map.get_node_or_null("Geometry/Cutter") as StaticBody3D
	var quay := map.get_node_or_null("Navigation/Nav_A_QUAY_0") as NavigationRegion3D
	if quay == null:
		for r: Node in map.find_children("Nav_A_QUAY_0", "NavigationRegion3D", true, false):
			quay = r as NavigationRegion3D
	assert_not_null(cutter, "the cutter's bake box")
	assert_not_null(quay, "the quay's navmesh region")
	if cutter == null or quay == null:
		map.free()
		return
	var size: Vector3 = ((cutter.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
	var to_box := NavIslands.xf_in(map, cutter.get_child(0) as Node3D).affine_inverse() * NavIslands.xf_in(map, quay)
	var baked := quay.navigation_mesh
	var patch := NavIslands.inside(baked, to_box, size)
	assert_eq(patch.size(), 2, "the bake left one quad on the quay's floor inside the cutter's box")
	assert_true(NavIslands.isolated(baked, patch), "and it joins nothing")
	var before: int = baked.get_polygon_count()
	var gone: int = NavIslands.strip(map, bodies)
	assert_true(gone >= 2, "the strip takes it and any other tall bake-only box's (%d polygons gone)" % gone)
	assert_eq(quay.navigation_mesh.get_polygon_count(), before - 2, "the quay lost that quad and nothing else")
	assert_eq(NavIslands.inside(quay.navigation_mesh, to_box, size).size(), 0)
	assert_eq(baked.get_polygon_count(), before, "the scene's own resource is as it was baked")
	# nothing is left inside any of them
	var left: int = 0
	for r: Node in map.find_children("*", "NavigationRegion3D", true, false):
		var region := r as NavigationRegion3D
		if region.navigation_mesh == null:
			continue
		for b: Node in bodies:
			for c: Node in b.get_children():
				var cs := c as CollisionShape3D
				if cs == null or not (cs.shape is BoxShape3D):
					continue
				var bsize: Vector3 = (cs.shape as BoxShape3D).size
				if bsize.y <= region.navigation_mesh.agent_height:
					continue
				var xf := NavIslands.xf_in(map, cs)
				if xf.basis.y.normalized().dot(Vector3.UP) < NavIslands.UPRIGHT_DOT:
					continue
				left += NavIslands.inside(region.navigation_mesh, xf.affine_inverse() * NavIslands.xf_in(map, region), bsize).size()
	assert_eq(left, 0, "no navmesh inside a tall bake-only box after the strip")
	assert_eq(NavIslands.strip(map, bodies), 0, "and a second pass finds nothing")
	map.free()
