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
