extends GutTest

const CATALOG := preload("res://tools/cast_catalog.gd")
const GALLERY := preload("res://tools/winder_gallery.tscn")


func _data(table: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/gravelight/%s.json" % table))


func test_roster_coverage() -> void:
	var catalog := CATALOG.new()
	assert_eq(catalog.ids.size(), 94)
	assert_eq(catalog.categories.size(), catalog.ids.size(), "unique keys")
	for key: String in _data("art/people")["people"]:
		assert_true(catalog.ids.has(key), key)
		assert_eq(catalog.living[key], not key.begins_with("cousin_"), key)
	for table: String in ["map00_survivors", "map01_survivors", "map02_survivors"]:
		for entry: Dictionary in _data(table)["survivors"]:
			assert_true(catalog.living.get(entry.id, false), entry.id)
	for key: String in _data("people_extra")["people"]:
		assert_true(catalog.living.get(CATALOG.EXTRA_IDS.get(key, key), false), key)
	for key: String in _data("squads")["kits"]:
		assert_eq(catalog.living.get(key), key != "airship_crew", key)
	for key: String in _data("anim")["kits"]:
		if not key.begins_with("_"):
			assert_eq(catalog.living.get(key), false, key)
	for key: String in _data("enemies")["enemies"]:
		if key != "shield_cell":  # Energy orb.
			assert_eq(catalog.living.get(CATALOG.ENEMY_IDS.get(key, key)), false, key)
	for table: String in ["cousins", "horse", "koloss", "map01", "map02", "map03", "map04"]:
		for boss: Dictionary in _data("bosses/" + table)["bosses"].values():
			var key: String = boss.boss_id
			assert_true(catalog.ids.has("fuhrmann" if key == "totenross_fuhrmann" else key), key)


func test_all_exports_and_motion_banks() -> void:
	var catalog := CATALOG.new()
	var checked := 0
	for key in catalog.ids:
		if key == "winder" or key in CATALOG.CREATURES:
			continue
		var actor := catalog.make_actor(key)
		assert_not_null(actor, key)
		if not actor:
			continue
		add_child(actor)
		var sk: Skeleton3D = actor.get("skeleton")
		var body: MeshInstance3D = actor.find_children("*", "MeshInstance3D", true, false)[0]
		assert_eq(body.get_node(body.skeleton), sk, key)
		assert_eq(sk.get_bone_count(), ZombieRig.bone_names().size(), key)
		assert_eq(body.skin.get_bind_count(), sk.get_bone_count(), key)
		for i in body.skin.get_bind_count():
			var joint := body.skin.get_bind_name(i)
			var rest := sk.get_bone_global_rest(sk.find_bone(joint))
			assert_true(rest.is_equal_approx(ZombieRig.rest_global(joint)), key + "/" + joint)
			assert_true((rest * body.skin.get_bind_pose(i)).is_equal_approx(Transform3D.IDENTITY), key)
		assert_eq(body.mesh.get_surface_count(), 1, key)
		var mat := body.mesh.surface_get_material(0) as StandardMaterial3D
		assert_eq(mat.albedo_texture.get_size(), Vector2(1024, 1024), key)
		var arrays := body.mesh.surface_get_arrays(0)
		assert_lte(arrays[Mesh.ARRAY_INDEX].size(), 11500 * 3, key)
		assert_eq(arrays[Mesh.ARRAY_TEX_UV].size(), arrays[Mesh.ARRAY_VERTEX].size(), key)
		var player: AnimationPlayer = actor.get("player")
		assert_eq(player.has_animation("stand"), catalog.living[key], key)
		assert_eq(player.has_animation("shamble_a"), not catalog.living[key], key)
		var clips := ["walk", "stand", "look_around"] if catalog.living[key] else ["shamble_a"]
		for clip: String in clips:
			player.play(clip)
			player.seek(0.0, true)
			player.advance(0.0)
			var hand := sk.find_bone("LeftHand")
			var start := sk.get_bone_global_pose(hand)
			player.seek(player.current_animation_length * 0.24, true)
			player.advance(0.0)
			var pose := sk.get_bone_global_pose(hand)
			assert_true(pose.is_finite() and not start.is_equal_approx(pose), key + "/" + clip)
			assert_true(sk.get_bone_global_pose(sk.find_bone("Root")).origin.is_zero_approx(), key)
		checked += 1
		actor.free()
	assert_eq(checked, 88)


func test_gallery_crosses_motion_banks_and_wraps() -> void:
	var gallery := GALLERY.instantiate()
	add_child_autofree(gallery)
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = KEY_E
	gallery._input(event)
	assert_eq(gallery.actor.name, &"dutch")
	assert_eq(gallery.player.current_animation, "stand")
	event.keycode = KEY_R
	gallery._input(event)
	assert_false(gallery.player.is_playing())
	gallery._select(gallery.catalog.ids.find("soldier"))
	var sk: Skeleton3D = gallery.actor.skeleton
	assert_true(gallery.inspecting)
	for bone in sk.get_bone_count():
		assert_true(sk.get_bone_global_pose(bone).is_equal_approx(sk.get_bone_global_rest(bone)))
	gallery._input(event)
	assert_true(gallery.player.is_playing())
	event.keycode = KEY_E
	for key: String in ["jakub","foreman","totenross","noriker","nachtmahr"]:
		gallery._select(gallery.catalog.ids.find(key))
		assert_true(gallery.player.is_playing(), key)
		assert_eq(gallery.actor.name, StringName(key))
		for clip: String in gallery.clips:
			gallery.player.play(clip)
			gallery.player.advance(0.14)
			assert_true(gallery.player.is_playing(), key + "/" + clip)
		if key == "nachtmahr":
			assert_gt(absf(WorldArt.part(gallery.actor, "WingL").rotation.z), 0.01)
		elif key in CATALOG.CREATURES:
			gallery.actor._process(0.1)
			assert_gt((gallery.actor.dog if gallery.actor.dog else gallery.actor.horse).speed, 0.0)
	gallery._input(event)
	assert_eq(gallery.current, 0)
	event.keycode = KEY_Q
	gallery._input(event)
	assert_eq(gallery.actor.name, &"nachtmahr")
