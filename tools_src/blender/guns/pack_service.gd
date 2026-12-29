extends SceneTree
## Convert the Blender export to one self-contained, compressed Godot scene.
## See service_pistol.py for the invocation and the source model credits.

func _init() -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var path := OS.get_cmdline_user_args()[0]
	if doc.append_from_file(path, state) != OK:
		quit(1)
		return
	var root := doc.generate_scene(state)
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.roughness = 0.43
	steel.metallic = 0.82
	var total := 0
	for part in ["Body", "Slide", "Mag", "Hammer", "Trigger"]:
		var node := root.find_child(part, true, false) as MeshInstance3D
		if node == null or node.mesh.get_surface_count() != 1 or node.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] == null:
			printerr("Missing colour mesh for ", part)
			root.free()
			quit(1)
			return
		node.mesh.surface_set_material(0, steel)
		total += node.mesh.get_faces().size() / 3
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err == OK and total > 0 and total <= 30000:
		print("Service mesh triangles ", total)
		quit(ResourceSaver.save(packed, "res://assets/third_party/opengameart/tt-m1911/service.scn", ResourceSaver.FLAG_COMPRESS))
	else:
		quit(1)
