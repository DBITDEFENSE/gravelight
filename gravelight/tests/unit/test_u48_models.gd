extends GutTest

const SOCKETS := ["SightPoint","FrontSight","Muzzle","LeftHand"]


func test_all_render_pairs_and_rig_anchors() -> void:
	var saved: bool = bool(GLSettings.values.get("greybox_guns",false))
	GLSettings.values.greybox_guns = false
	var db: Dictionary = GLData.table("weapons").weapons
	var built: Array = GLData.load_json("res://data/gravelight/weapons/models.json").get("greybox", [])   # (T-624: the Moon's three are made in code)
	assert_eq(db.size() - built.size(),43)   # (T-628: eight more; T-646: the Moon Sickle and the Suncatcher)
	for id: String in db:
		if built.has(id):
			var made := WeaponModels.build(StringName(id))
			for socket in SOCKETS:
				assert_not_null(made.find_child(socket,true,false),id+" "+socket)
			made.free()
			continue
		var entry := WeaponGLB.entry(StringName(id))
		# The guns restored to their original models have no separate world mesh: the world view reuses the model.
		for world in [false,true]:
			var path: String = str(entry.get("world_glb", entry.glb)) if world else str(entry.glb)
			assert_true(ResourceLoader.exists(path),path)
			if not ResourceLoader.exists(path):
				continue
			var root := (load(path) as PackedScene).instantiate()
			var count := 0
			for name: String in entry.parts.values():
				assert_not_null(root.find_child(name,true,false),id+" "+name)
			for part: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
				if part.mesh:
					for s in part.mesh.get_surface_count():
						var arrays := part.mesh.surface_get_arrays(s)
						var n: int = arrays[Mesh.ARRAY_INDEX].size() if arrays[Mesh.ARRAY_INDEX] != null else arrays[Mesh.ARRAY_VERTEX].size()
						count += n/3
			assert_gt(count,0,path)
			if world and entry.has("world_glb"):
				assert_lte(count,6000,path)
				assert_eq(count,int(entry.world_tris),path)
			root.free()
			var gun := WeaponModels.build(StringName(id),false,&"",{},world)
			for socket in SOCKETS:
				var marker := gun.find_child(socket,true,false) as Node3D
				assert_not_null(marker,id+" "+socket)
				if marker:
					assert_true(marker.position.is_finite())
			gun.free()
	GLSettings.values.greybox_guns = saved


func test_every_accepted_slot_on_the_new_meshes() -> void:
	var saved: bool = bool(GLSettings.values.get("greybox_guns",false))
	GLSettings.values.greybox_guns = false
	for id: String in GLData.table("weapons").weapons:
		var base := StringName(id)
		if not WeaponKit.accepts(base):
			continue
		var weapon := WeaponInstance.create(base)
		for slot: String in WeaponKit.slot_order(base):
			var options := WeaponKit.options(base,slot)
			if not options.is_empty():
				WeaponKit.install(weapon,slot,str(options[0]))
		var gun := WeaponModels.build(base,false,&"",WeaponKitModels.look_of(weapon))
		for socket in SOCKETS:
			assert_not_null(gun.find_child(socket,true,false),id+" fitted "+socket)
		gun.free()
	GLSettings.values.greybox_guns = saved
