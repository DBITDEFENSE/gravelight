extends Node
## The code-built wonder weapons as plain triangles (T-646), so that Blender can lay a new model over them: one JSON per
## gun, each surface with its part (the group it hangs in), its kind (glass / glow / solid) and its vertices, normals and
## triangles in the game frame.   Godot ... res://gravelight/tools_src/wonder_dump.tscn -- --out=<folder> [--only=a,b]
const IDS: Array[String] = ["moon_sickle", "suncatcher"]


func _ready() -> void:
	var out: String = "user://wonder_dump"
	var only: PackedStringArray = PackedStringArray(IDS)
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
		elif a.begins_with("--only="): only = a.substr(7).split(",")
	DirAccess.make_dir_recursive_absolute(out)
	var wm: WeaponModels = WeaponModels.new()
	var kinds: Dictionary = {}
	for k: String in ["glass", "glow_ice", "glow_gold", "mirror", "glow_violet"]:
		var mt: Material = wm.base_mat(k)
		if mt != null:
			kinds[mt] = k
	for id: String in only:
		var gun: Node3D = WeaponModels.build_greybox(StringName(id), false, &"", {})
		add_child(gun)
		var surfaces: Array = []
		for c: Node in gun.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = c as MeshInstance3D
			if mi.mesh == null:
				continue
			var part: Node = mi
			while part.get_parent() != gun:
				part = part.get_parent()
			var xf: Transform3D = gun.global_transform.affine_inverse() * mi.global_transform
			var nb: Basis = xf.basis.inverse().transposed()
			for si: int in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(si)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				var ix: Variant = arr[Mesh.ARRAY_INDEX]
				var vs: Array = []
				var ns: Array = []
				for i: int in v.size():
					var p: Vector3 = xf * v[i]
					var q: Vector3 = (nb * n[i]).normalized() if i < n.size() else Vector3.UP
					vs.append([p.x, p.y, p.z])
					ns.append([q.x, q.y, q.z])
				var mat: Material = mi.get_active_material(si)
				var col: Color = (mat as StandardMaterial3D).albedo_color if mat is StandardMaterial3D else Color.WHITE
				surfaces.append({"part": "Body" if part == mi else String(part.name), "kind": str(kinds.get(mat, "solid")), "color": [col.r, col.g, col.b],
					"v": vs, "n": ns, "i": Array(ix) if ix != null and (ix as PackedInt32Array).size() > 0 else range(v.size())})
		var pivots: Dictionary = {}
		for g: Node in gun.get_children():
			if g is Node3D:
				var t: Transform3D = (g as Node3D).transform
				pivots[String(g.name)] = [t.origin.x, t.origin.y, t.origin.z]
		var f: FileAccess = FileAccess.open(out.path_join(id + ".json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"id": id, "surfaces": surfaces, "pivots": pivots}))
		f.close()
		print("[dump] %s: %d surfaces, %s" % [id, surfaces.size(), pivots])
	get_tree().quit()
