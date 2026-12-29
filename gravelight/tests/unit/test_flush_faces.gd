extends GutTest
## T-609: two materials in one plane flash as the eye moves. Props.settle and DetailBatch keep them apart, and
## BatchSettle moves the listed faces of the Crossroads map.

const Batch := preload("res://gravelight/world/detail_batch.gd")


func _span(mi: MeshInstance3D) -> AABB:
	return mi.transform * AABB(Vector3.ONE * -0.5, Vector3.ONE)


func test_a_beam_flush_with_its_wall_is_stood_proud() -> void:
	var g: Node3D = autofree(Node3D.new())
	var wall: MeshInstance3D = Props.block(g, Vector3.ZERO, Vector3(3, 3, 0.26), "stucco")
	var beam: MeshInstance3D = Props.block(g, Vector3(1, 0.5, -0.05), Vector3(1.2, 2.5, 0.26), "beam")
	assert_eq(Props.settle(g), 1, "one face: the inner one")
	assert_almost_eq(_span(beam).end.z, 0.26 + Props.LIFT, 0.0001)
	assert_almost_eq(_span(beam).position.z, -0.05, 0.0001, "its other faces stay")
	assert_almost_eq(_span(wall).end.z, 0.26, 0.0001, "the bigger of the two stays")
	assert_eq(Props.settle(g), 0, "settled")


func test_a_quarter_turned_group_is_settled_in_its_own_frame() -> void:
	var g: Node3D = autofree(Node3D.new())
	Props.block(g, Vector3.ZERO, Vector3(0.26, 3, 3), "stucco")
	var turned: Node3D = Props.group(g, "Turned", Vector3(0.26, 0, 1.5), 90.0)
	var beam: MeshInstance3D = Props.block(turned, Vector3(-0.1, 0.5, -0.1), Vector3(0.1, 2.5, 0.0), "beam")
	assert_eq(Props.settle(g), 1)
	assert_almost_eq((turned.transform * _span(beam)).end.x, 0.26 + Props.LIFT, 0.0001)


func test_the_same_material_and_faces_apart_are_left_alone() -> void:
	var g: Node3D = autofree(Node3D.new())
	Props.block(g, Vector3.ZERO, Vector3(3, 3, 0.26), "stucco")
	Props.block(g, Vector3(1, 0, -0.05), Vector3(2, 2, 0.26), "stucco")
	Props.block(g, Vector3(4, 0, -0.05), Vector3(5, 2, 0.26), "beam")   # beside it, not on it
	assert_eq(Props.settle(g), 0)


func test_a_detail_batch_grows_a_box_about_its_middle() -> void:   # (a headless MultiMesh keeps no transforms)
	var turn: Basis = Basis(Vector3.UP, 0.7)
	var t: Transform3D = Batch.grown(Transform3D(turn.scaled_local(Vector3(2, 0.1, 1)), Vector3(4, 5, 6)), Batch.PROUD * 2.0)
	assert_almost_eq(t.basis.x.length(), 2.0 + Batch.PROUD * 2.0, 0.0001)
	assert_almost_eq(t.basis.y.length(), 0.1 + Batch.PROUD * 2.0, 0.0001)
	assert_eq(t.origin, Vector3(4, 5, 6))
	assert_true(t.basis.orthonormalized().is_equal_approx(turn), "it is not turned")


func test_the_list_for_the_crossroads_is_sound() -> void:
	var rows: Array = GLData.load_json(BatchSettle.FILE)["faces"]
	assert_gt(rows.size(), 50)
	for r: Array in rows:
		assert_eq(r.size(), 11)
		assert_between(float(r[4]), 0.001, 0.02, "a hair, never a step")


func test_listed_faces_move_and_nothing_else() -> void:
	var row: Array = GLData.load_json(BatchSettle.FILE)["faces"][0]
	var root: Node3D = add_child_autofree(Node3D.new())
	var holder: Node3D = Node3D.new()
	holder.name = "StaticBatches"
	root.add_child(holder)
	var lo: Vector3 = Vector3(row[5], row[6], row[7])
	var hi: Vector3 = Vector3(row[8], row[9], row[10])
	hi[int(row[1])] -= float(row[2]) * 0.1   # a board 10 cm thick with that face
	var box: AABB = AABB(lo, Vector3.ZERO).expand(hi)
	var bm: BoxMesh = BoxMesh.new()
	bm.size = box.size
	var arrays: Array = bm.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in v.size():
		v[i] += box.get_center()
	arrays[Mesh.ARRAY_VERTEX] = v
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.resource_name = str(row[0])
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	holder.add_child(mi)
	assert_eq(BatchSettle.apply(root), 4, "the four corners of one face")
	assert_almost_eq(mi.mesh.get_aabb().size[int(row[1])], 0.1 + float(row[4]), 0.0005)
