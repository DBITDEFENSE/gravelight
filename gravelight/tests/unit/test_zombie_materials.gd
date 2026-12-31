extends GutTest

func test_clothing_detail_is_zombie_only_and_survives_dismemberment() -> void:
	var zombie: ArrayMesh = ZombieBody.build_skinned("soldier", "medium", false)
	var living: ArrayMesh = ZombieBody.build_living("soldier", "medium", false)
	var zombie_kit: ShaderMaterial = zombie.surface_get_material(1)
	var living_kit: ShaderMaterial = living.surface_get_material(1)
	assert_eq(zombie.get_surface_count(), 2, "detail adds no draw surface")
	assert_ne(zombie_kit, living_kit, "people keep a separate existing material")
	assert_true(bool(zombie_kit.get_shader_parameter("zombie_pbr")))
	assert_false(bool(living_kit.get_shader_parameter("zombie_pbr")))
	for texture: String in ["fabric_normal", "fabric_orm", "leather_normal", "leather_orm", "steel_albedo", "steel_normal", "steel_orm"]:
		assert_true(zombie_kit.get_shader_parameter(texture) is Texture2D, texture + " loads the licensed map")
	var arm: ArrayMesh = ZombieBody.piece_mesh("soldier", "medium", false, "LeftUpperArm")
	var matched: bool = false
	for surface: int in arm.get_surface_count():
		if arm.surface_get_material(surface) == zombie_kit: matched = true
	assert_true(matched, "a severed sleeve keeps its body's material")


func test_helmets_keep_the_rig_and_use_the_shared_steel_maps() -> void:
	for kind in ["helmet", "ssh40", "lunar_helmet"]:
		var spec := ZombieBody.zombie_gear_mesh(kind)
		var m: ArrayMesh = spec[1]
		assert_eq(spec[0], "Head")
		assert_eq(m.get_surface_count(), 1)
		assert_same(m.surface_get_material(0), ZombieBody.kit_material(true))
		assert_same(m, ZombieBody.zombie_gear_mesh(kind)[1])
		var custom: PackedFloat32Array = m.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
		var surface_classes: Array[int] = []
		for i in range(3, custom.size(), 4):
			var cls := int(custom[i]) % 8
			if not surface_classes.has(cls):
				surface_classes.append(cls)
		assert_has(surface_classes, 6, kind + " projects steel in rest space")
		assert_has(surface_classes, 4 if kind == "lunar_helmet" else 3, "rubber seal or leather straps")


func test_pressure_helmet_and_crack_follow_the_pooled_life() -> void:
	var z := Zombie.new()
	add_child_autofree(z)
	var sp := ZombieSpawn.new()
	sp.kind = &"ground"
	add_child_autofree(sp)
	z.activate({"enemy_id": "suited", "tier": "walk", "variant": "soldier", "health": 1000}, sp, null)
	var helmet: Mesh = ZombieBody.zombie_gear_mesh("lunar_helmet", z._female)[1]
	var worn := 0
	for g: MeshInstance3D in z._gear:
		if g.visible and g.get_parent() == z.bone_attachment("Head"):
			worn += 1
			assert_same(g.mesh, helmet)
	assert_eq(worn, 1, "the pressure shell replaces other headwear")
	z.take_damage(1.0, &"head", &"mp40", 0, &"bullet")
	assert_true(z._kind_nodes["visor_crack"].visible)
	z.deactivate()
	z.activate({"enemy_id": "ganger", "tier": "walk", "variant": "soldier", "health": 1000}, sp, null)
	assert_false(z._kind_nodes["visor_crack"].visible)
	for g: MeshInstance3D in z._gear:
		assert_false(g.visible and g.mesh == helmet, "no pressure gear on the next walker")
