extends GutTest
## Close-up geometry is a skin over the normal gameplay and animation contract.

func test_service_view_uses_the_same_articulation_as_world() -> void:
	for id: StringName in [&"m1911", &"m1911_up"]:
		var view := WeaponModels.build(id)
		var world := WeaponModels.build(id, false, &"", {}, true)
		var triangles := 0
		for part: String in ["Body", "Slide", "Mag", "Trigger", "Hammer"]:
			var path := NodePath(part + "/Mesh")
			var near_mesh := view.get_node(path) as MeshInstance3D
			var far_mesh := world.get_node(path) as MeshInstance3D
			assert_eq(near_mesh.transform, far_mesh.transform, part + " mesh frame")
			assert_eq((view.get_node(part) as Node3D).transform, (world.get_node(part) as Node3D).transform, part + " pivot")
			assert_ne(near_mesh.mesh, far_mesh.mesh)
			var mat := near_mesh.get_surface_override_material(0) as ShaderMaterial
			assert_true(mat.get_shader_parameter("service_finish"), part + " finish enabled")
			assert_not_null(near_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR])
			triangles += near_mesh.mesh.get_faces().size() / 3
		assert_between(triangles, 10000, 30000)
		for key: String in ["Muzzle", "FrontSight", "SightPoint", "LeftHand"]:
			var a := view.find_child(key, true, false) as Node3D
			var b := world.find_child(key, true, false) as Node3D
			assert_eq(a.transform, b.transform, key + " stays aligned")
		assert_eq(view.get_meta("grip_r"), world.get_meta("grip_r"))
		view.free()
		world.free()


func test_sculpted_sets_share_the_original_wrist_frame() -> void:
	for id: StringName in [&"dutch", &"deacon", &"peg", &"wren", &"bolt", &"vendelin"]:
		var cloth_tris := (Arms.forearm(id).get_faces().size() + 2 * Arms.sleeve(id).get_faces().size()) / 3
		for left: bool in [false, true]:
			for r: float in [0.014, 0.019, 0.027]:
				for pose: String in ["fist", "open" if left else "trigger"]:
					var m := Arms.hand(id, left, r, pose)
					assert_not_null(m, str(id))
					if m == null:
						continue
					assert_true(m.get_aabb().grow(0.001).has_point(Arms.hand_wrist(left, r)), str(id) + " " + pose)
					assert_not_null(m.surface_get_arrays(0)[Mesh.ARRAY_COLOR])
					assert_lt(cloth_tris + m.get_faces().size() / 3, 30001, "arm including glove and sleeves")
					assert_same(m, Arms.hand(id, left, r, pose), "cached for playback")
		var sleeve := Arms.sleeve(id)
		var arrays := sleeve.surface_get_arrays(0)
		assert_gt(arrays[Mesh.ARRAY_NORMAL][0].dot(arrays[Mesh.ARRAY_VERTEX][0] * Vector3(1, 0, 1)), 0.0, "outward sleeve")
		assert_almost_eq(sleeve.get_aabb().size.y, 1.0, 0.001)
		assert_almost_eq(Arms.forearm(id).get_aabb().end.y, 0.14, 0.001)


func test_belt_is_fitted_to_playable_uniforms() -> void:
	var spine := ZombieRig.bone_names().find("Spine")
	for id: String in ["dutch", "deacon", "peg", "wren"]:
		var m: ArrayMesh = PeopleBodies.mesh(id, false, "").get_meta("first_person_mesh")
		assert_eq(m.get_surface_count(), 2)
		var gear := m.surface_get_arrays(1)
		assert_eq(gear[Mesh.ARRAY_BONES][0], spine)
		assert_almost_eq(gear[Mesh.ARRAY_WEIGHTS][0], 1.0, 0.001)
		assert_gt(gear[Mesh.ARRAY_VERTEX].size(), 0)
		var classes := {}
		var params: PackedFloat32Array = gear[Mesh.ARRAY_CUSTOM0]
		for i: int in range(3, params.size(), 4):
			classes[int(params[i])] = true
		assert_true(classes.has_all([0, 3, 5]), "brass, leather and canvas")
		assert_lt(m.get_faces().size() / 3, 30000)


func test_cuffs_clear_the_watch_and_the_strap_fits_every_wrist() -> void:
	var cfg: Dictionary = GLData.table("gunfeel")["watch"]
	var watch := preload("res://gravelight/weapons/wristwatch.gd").new()
	add_child_autofree(watch)
	watch.build(cfg)
	var strap := (watch.get_node("Strap") as MeshInstance3D).mesh
	var low := float(cfg.y) + strap.get_aabb().position.y
	var high := float(cfg.y) + strap.get_aabb().end.y
	var inside := INF
	var outside := 0.0
	for p: Vector3 in strap.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		var r := Vector2(p.x, p.z).length()
		inside = minf(inside, r)
		outside = maxf(outside, r)
	assert_gt(inside, 0.0, "the leather band is hollow")
	var watch_tris := 0
	for part: MeshInstance3D in watch.find_children("*", "MeshInstance3D", true, false):
		watch_tris += part.mesh.get_faces().size() / 3
	for ch: StringName in [&"dutch", &"deacon", &"peg", &"wren", &"bolt", &"vendelin"]:
		var arm := Arms.forearm(ch)
		var contact := 0
		for si: int in arm.get_surface_count():
			var points: PackedVector3Array = arm.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			var start := INF
			for p: Vector3 in points:
				start = minf(start, p.y)
				if p.y >= low and p.y <= high:
					var r := Vector2(p.x, p.z).length()
					if r >= inside and r < outside:
						contact += 1
			if si == 0:
				assert_lt(start, 0.006, str(ch) + " binding overlaps the palm")
			else:
				assert_gt(start, high, str(ch) + " sleeve and cuff behind strap")
		assert_gte(contact, 64, str(ch) + " both edges of band supported")
		var tris := arm.get_faces().size() + 2 * Arms.sleeve(ch).get_faces().size() + Arms.hand(ch, true, 0.027).get_faces().size()
		assert_lte(tris / 3 + watch_tris, 30000, "arm including field watch")


func test_wrist_follows_the_forearm_without_moving_the_grip() -> void:
	var limit := deg_to_rad(float(GLData.table("gunfeel")["viewmodel_fit"]["wrist_bend_deg"]))
	for left: bool in [true, false]:
		var hand := WeaponModels.build_hand(left)
		add_child_autofree(hand)
		var mi := hand.get_node("Mesh") as MeshInstance3D
		mi.mesh = Arms.hand(&"dutch", left, 0.019, "fist" if left else "trigger")
		var anchor := WeaponModels.hand_wrist(left, 0.017)
		var pivot := WeaponModels.hand_wrist(left, 0.019)
		var grip := hand.transform
		var arrays := mi.mesh.surface_get_arrays(0)
		assert_not_null(arrays[Mesh.ARRAY_WEIGHTS])
		for dir: Vector3 in [Vector3.BACK, Vector3.DOWN, Vector3.FORWARD, Vector3(-0.3, -0.8, 0.12).normalized()]:
			var exit_dir := Arms.pose_wrist(hand, anchor, dir)
			var rig := mi.get_node(mi.skeleton) as Skeleton3D
			assert_eq(rig.get_bone_pose(0), Transform3D.IDENTITY)
			assert_eq(hand.transform, grip)
			assert_almost_eq((rig.get_bone_pose(2) * pivot).distance_to(anchor), 0.0, 0.00001)
			assert_almost_eq(rig.get_bone_pose(2).basis.z.dot(exit_dir), 1.0, 0.00001)
			assert_lte(Vector3.BACK.angle_to(exit_dir), limit + 0.00001)
