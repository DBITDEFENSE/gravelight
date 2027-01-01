extends GutTest

const CAST := preload("res://gravelight/enemies/cast_zombie.gd")
# Frozen e9dc80cfd measurements, independent of the live builder.
const ORIGINAL := [
	["head", &"head", Vector3(0.24, 0.27, 0.25), Vector3(0, 0.11, -0.01)],
	["neck", &"neck", Vector3(0.12, 0.11, 0.12), Vector3(0, 0.05, 0)],
	["chest", &"torso", Vector3(0.44, 0.34, 0.26), Vector3(0, 0.15, 0)],
	["abdomen", &"torso", Vector3(0.36, 0.26, 0.24), Vector3(0, 0.1, 0)],
	["sh_l", &"arms", Vector3(0.13, 0.32, 0.13), Vector3(0, -0.15, 0)],
	["sh_r", &"arms", Vector3(0.13, 0.32, 0.13), Vector3(0, -0.15, 0)],
	["el_l", &"arms", Vector3(0.11, 0.42, 0.11), Vector3(0, -0.2, -0.01)],
	["el_r", &"arms", Vector3(0.11, 0.42, 0.11), Vector3(0, -0.2, -0.01)],
	["thigh_l", &"legs", Vector3(0.17, 0.46, 0.17), Vector3(0, -0.22, 0)],
	["thigh_r", &"legs", Vector3(0.17, 0.46, 0.17), Vector3(0, -0.22, 0)],
	["shin_l", &"legs", Vector3(0.14, 0.52, 0.17), Vector3(0, -0.25, -0.02)],
	["shin_r", &"legs", Vector3(0.14, 0.52, 0.17), Vector3(0, -0.25, -0.02)],
]


func test_opening_warmup_covers_reachable_surfaces_without_allocating_every_pair() -> void:
	var previous := GameState.map_id
	GameState.map_id = &"map00_crossroads"
	var weights := ZombieDirector.variant_table().duplicate()
	var variants := ZombieDirector.opening_variants()
	assert_eq(ZombieDirector.variant_table(), weights)
	var pairs := CAST._pairs.size()
	CAST.warm_opening(variants)
	assert_eq(CAST._pairs.size(),pairs)
	assert_eq(CAST.warm_opening(variants),0,"second load reuses the same slices")
	var slices := CAST._slices.size()
	for sample: Array in [["villager",false,32,"heavy"],["villager",true,1,"thin"],
			["soldier",false,18,"heavy"],["labstaff",true,0,"thin"],["miner",false,5,"heavy"],
			["soviet_tunic",false,1,"thin"],["soviet_burial",false,1,"thin"],["soviet",false,1,"heavy"]]:
		var pair := CAST.choose("ganger",sample[0],sample[1],sample[2])
		assert_true(CAST._slices.has(pair[1]+"/face"),pair[1])
		var coat: Dictionary = CAST._slices.get(pair[0]+"/kit",{})
		assert_true(coat.get("shapes",{}).has(sample[3]),pair[0])
		var mesh := CAST.fit(sample[0],sample[3],sample[1],"ganger",sample[2])
		assert_true(mesh != null and mesh.get_meta("cast_id","") == pair[0])
	assert_eq(CAST._slices.size(),slices,"no cold cuts on first spawn")
	GameState.map_id = previous


func test_spawned_hitboxes_within_five_percent_of_original() -> void:
	var z := Zombie.new()
	add_child_autofree(z)
	var sp := ZombieSpawn.new()
	sp.kind = &"ground"
	add_child_autofree(sp)
	z.activate({"enemy_id":"ganger", "tier":"run", "variant":"miner", "health":300}, sp, null)
	assert_true(z._body.mesh.has_meta("cast_id"))
	assert_gte(z._hitboxes.size(), ORIGINAL.size())
	for i in ORIGINAL.size():
		var old: Array = ORIGINAL[i]
		var hb: Hitbox = z._hitboxes[i]
		var orig: Vector3 = old[2]
		var offset: Vector3 = old[3]
		var size := ((hb.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
		assert_eq(hb.limb, old[1])
		assert_eq(hb.bone, ZombieRig.legacy_name(old[0]))
		for axis in 3:
			assert_lte(absf(size[axis] - orig[axis]), 0.05 * orig[axis])
			assert_lte(absf(hb.position[axis] - offset[axis]), 0.05 * absf(offset[axis]) + 0.000001)


func test_head_swaps_keep_materials_lods_and_cut_geometry() -> void:
	var a := CAST.assemble("miner", "dockworker")
	var b := CAST.assemble("miner", "villager")
	assert_not_null(a)
	if a == null or b == null:
		return
	assert_same(a.surface_get_material(1), b.surface_get_material(1))
	assert_ne(a.surface_get_material(0), b.surface_get_material(0))
	assert_same(a, CAST.assemble("miner", "dockworker"))
	if DisplayServer.get_name() == "headless":
		var face: Array = RenderingServer.mesh_get_surface(a.get_rid(), 0).lods
		var coat: Array = RenderingServer.mesh_get_surface(a.get_rid(), 1).lods
		assert_eq(face.size(), coat.size())
		for n in face.size():
			assert_eq(face[n].edge_length, coat[n].edge_length)
	for n: int in a.get_meta("lod_counts"):
		assert_gte(n, 3)
	for bone: String in ["Head", "RightLowerArm", "LeftLowerLeg"]:
		var piece := ZombieBody._cut_piece(a, bone)
		assert_not_null(piece, bone)
		if piece != null:
			assert_gt(piece.get_surface_count(), 0)


func test_fitted_cuts_match_readback_for_each_build_and_partial_cuts() -> void:
	for build in ["thin", "medium", "heavy"]:
		var live := CAST.assemble("miner", "dockworker", build)
		var slices: Array = live.get_meta("cast_cut_sources", [])
		assert_eq(slices.size(), 2)
		if slices.size() != 2:
			return
		var plain := live.duplicate() as ArrayMesh
		plain.remove_meta("cast_cut_sources")
		for bone in ["Head", "RightUpperArm", "LeftUpperLeg"]:
			var omitted := PackedStringArray(["Jaw"]) if bone == "Head" else PackedStringArray()
			var piece := ZombieBody._cut_piece(live, bone, omitted)
			var ref := ZombieBody._cut_piece(plain, bone, omitted)
			assert_gt(piece.get_surface_count(), 0)
			assert_eq(piece.get_surface_count(), ref.get_surface_count())
			for i in mini(piece.get_surface_count(), ref.get_surface_count()):
				var a := piece.surface_get_arrays(i)
				var b := ref.surface_get_arrays(i)
				assert_eq(a[Mesh.ARRAY_VERTEX], b[Mesh.ARRAY_VERTEX], build + "/" + bone)
				assert_eq(a[Mesh.ARRAY_INDEX], b[Mesh.ARRAY_INDEX])
		for slice: Array in slices:
			assert_true(slice[1].has("bones"))


func test_baked_indices_and_weights_match_the_headless_import() -> void:
	if DisplayServer.get_name() != "headless":
		pass_test("Readback is confined to the offline bake")
		return
	for id: String in ["dutch", "winder", "soldier", "foreman"]:
		var expected := CAST.CAST._read(id)
		var actual := CAST.CAST.parts(id)
		assert_eq(actual["lods"], expected["lods"], id)
		for column in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV]:
			assert_eq(actual["arrays"][column], expected["arrays"][column], id)


func test_specials_and_all_base_kits_have_portraits() -> void:
	var kits: Dictionary = GLData.load_json("res://data/gravelight/anim.json")["kits"]
	for id: String in CAST.SPECIAL + kits.keys() + CAST.MILITARY + CAST.CIVIL + ["villager_f", "foreman"]:
		if id.begins_with("_"):
			continue
		var m := CAST.assemble(id, id)
		assert_not_null(m, id)
		if m != null:
			assert_eq(m.get_surface_count(), 2)
			for n: int in m.get_meta("lod_counts"):
				assert_gte(n, 3, id)


func test_appearance_is_repeatable_and_varies() -> void:
	var heads := {}
	var kits := {}
	for i in 64:
		var pair := CAST.choose("ganger", "soldier", false, i)
		assert_eq(pair, CAST.choose("ganger", "soldier", false, i))
		kits[pair[0]] = true
		heads[pair[1]] = true
	assert_gte(heads.size(), 3)
	assert_gte(kits.size(), 3)


func test_round_sweep_distinguishes_rest_t_pose_and_bent_elbows() -> void:
	var probe := preload("res://tools/audit/pass_bench.gd").new()
	autofree(probe)
	var sk := ZombieRig.build_skeleton()
	autofree(sk)
	assert_eq(probe._pose_candidate(sk), "Both arms in bind pose")
	sk.set_bone_pose_rotation(sk.find_bone("LeftUpperArm"), Quaternion(Vector3.BACK, -PI / 2.0))
	sk.set_bone_pose_rotation(sk.find_bone("RightUpperArm"), Quaternion(Vector3.BACK, PI / 2.0))
	assert_eq(probe._pose_candidate(sk), "T-pose")
	sk.set_bone_pose_rotation(sk.find_bone("LeftLowerArm"), Quaternion(Vector3.UP, PI / 2.0) * Quaternion(Vector3.RIGHT, 0.8))
	assert_eq(probe._pose_candidate(sk), "")


func test_fitted_builds_change_torso_without_rescaling_the_rig() -> void:
	var slim := CAST.assemble("soldier", "soldier", "thin")
	var heavy := CAST.assemble("soldier", "soldier", "heavy")
	var a: Array = slim.surface_get_arrays(1)
	var b: Array = heavy.surface_get_arrays(1)
	assert_eq(a[Mesh.ARRAY_BONES], b[Mesh.ARRAY_BONES])
	assert_eq(a[Mesh.ARRAY_WEIGHTS], b[Mesh.ARRAY_WEIGHTS])
	# T-629: a build has its own jaw (anim.json builds.<build>.face). Everything from the cheekbones up, where the eyes,
	# the hat and the headshot are, stays put, and the jaw of the thinnest and the heaviest are within 1.6 cm.
	var face_a: PackedVector3Array = slim.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var face_b: PackedVector3Array = heavy.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_eq(face_a.size(), face_b.size())
	var skull := 0.0
	var jaw := 0.0
	for i in face_a.size():
		var d := face_a[i].distance_to(face_b[i])
		if face_a[i].y > 1.701:
			skull = maxf(skull, d)
		else:
			jaw = maxf(jaw, d)
	assert_eq(skull, 0.0, "the skull is the same on every build")
	assert_between(jaw, 0.002, 0.016, "only the jaw differs")
	var waist := 0
	for i: int in a[Mesh.ARRAY_VERTEX].size():
		var p: Vector3 = a[Mesh.ARRAY_VERTEX][i]
		var q: Vector3 = b[Mesh.ARRAY_VERTEX][i]
		if absf(p.y - 1.08) < 0.15 and absf(q.x) > absf(p.x) + 0.01:
			waist += 1
	assert_gt(waist, 20)
	assert_same(heavy, CAST.assemble("soldier", "soldier", "heavy"))
