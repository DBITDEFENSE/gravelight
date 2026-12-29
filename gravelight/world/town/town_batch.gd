class_name TownBatch
extends RefCounted
## T-606: the town drawn in few pieces. Every building and every group of dressing was baked a mesh a material for
## itself; this joins what stands still in one CELL and wears the same material, so the square is one draw a material
## and cell, and ShadowProxies (HOLDERS) then draws the cells' shadows from merged depth meshes as it does the map's.
## What moves or is somebody's (horses, Bruno, a shelf's bell, a label) is left as it is. The empty groups the bakes
## leave behind are freed.

const CELL: float = 30.0
const HOLDER: String = "Batches"


static func gather(town: Node3D) -> Dictionary:
	var out: Dictionary = {"meshes": 0, "batches": 0, "empties": 0}
	var holder: Node3D = Node3D.new()
	holder.name = HOLDER
	town.add_child(holder)
	var inv: Transform3D = town.global_transform.affine_inverse()
	var tools: Dictionary = {}   # key -> [SurfaceTool, material, cast_shadow]
	var done: Array[MeshInstance3D] = []
	for n: Node in _still(town, holder):
		var mi: MeshInstance3D = n as MeshInstance3D
		if not _plain(mi):
			continue
		var xf: Transform3D = inv * mi.global_transform
		var c: Vector3 = xf * mi.mesh.get_aabb().get_center()
		var key: String = "%d|%d|%d|%d|%d" % [mi.material_override.get_instance_id(), floori(c.x / CELL), floori(c.z / CELL), mi.cast_shadow, (mi.mesh as ArrayMesh).surface_get_format(0)]
		if not tools.has(key):
			var st: SurfaceTool = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = [st, mi.material_override, mi.cast_shadow]
		(tools[key][0] as SurfaceTool).append_from(mi.mesh, 0, xf)
		done.append(mi)
	for mi: MeshInstance3D in done:
		mi.get_parent().remove_child(mi)
		mi.free()
	for key: String in tools:
		var b: MeshInstance3D = MeshInstance3D.new()
		b.mesh = (tools[key][0] as SurfaceTool).commit()
		b.material_override = tools[key][1]
		b.cast_shadow = tools[key][2]
		holder.add_child(b)
	out["meshes"] = done.size()
	out["batches"] = tools.size()
	out["empties"] = _sweep(town, town)
	return out


## The mesh nodes under nothing scripted (a script's meshes are its own to move).
static func _still(at: Node, holder: Node) -> Array[Node]:
	var out: Array[Node] = []
	for c: Node in at.get_children():
		if c == holder or c.get_script() != null or c is Skeleton3D:
			continue
		if c is MeshInstance3D:
			out.append(c)
		out.append_array(_still(c, holder))
	return out


static func _plain(mi: MeshInstance3D) -> bool:
	if mi.material_override == null or mi.skin != null or not mi.is_visible_in_tree() or mi.get_child_count() > 0 or not mi.get_groups().is_empty():
		return false
	if mi.visibility_range_end > 0.0 or mi.visibility_range_begin > 0.0 or mi.layers != 1 or mi.transparency > 0.0:
		return false
	var m: ArrayMesh = mi.mesh as ArrayMesh
	return m != null and m.get_surface_count() == 1 and m.surface_get_primitive_type(0) == Mesh.PRIMITIVE_TRIANGLES \
			and m.surface_get_array_index_len(0) > 0 and mi.global_basis.determinant() > 0.0


## Frees plain Node3Ds that hold nothing any more, from the leaves up.
static func _sweep(at: Node, town: Node) -> int:
	var n: int = 0
	for c: Node in at.get_children():
		if c.get_script() != null:
			continue
		n += _sweep(c, town)
		if c.get_class() == "Node3D" and c.get_child_count() == 0 and c.get_groups().is_empty() and not String(c.name).begins_with("Plot_"):
			at.remove_child(c)
			c.free()
			n += 1
	return n
