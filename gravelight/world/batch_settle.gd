class_name BatchSettle
extends RefCounted
## T-609: the Crossroads map's merged meshes (StaticBatches) hold beams, panelling and boards laid flush with the wall
## behind them; two faces in one plane flash as the eye moves. data/gravelight/map00_flush.json lists those faces
## (tools/flicker/coplanar.py --settle writes it from what probe_flicker measured) and this stands each a millimetre
## or more proud of what it lies on. Match-local copies: the saved map is not altered, no collider moves.
## A row: [material, axis 0..2, side -1/1, where the plane is, how far it moves, x0, y0, z0, x1, y1, z1].

const FILE := "res://data/gravelight/map00_flush.json"
const NEAR: float = 0.0006


static func apply(root: Node3D) -> int:
	var holder: Node = root.get_node_or_null("StaticBatches")
	if holder == null or not FileAccess.file_exists(FILE):
		return 0
	var by_mat: Dictionary = {}
	for row: Array in GLData.load_json(FILE)["faces"]:
		if not by_mat.has(row[0]):
			by_mat[row[0]] = []
		(by_mat[row[0]] as Array).append([int(row[1]), float(row[2]), float(row[3]), float(row[4]),
			AABB(Vector3(row[5], row[6], row[7]), Vector3(row[8], row[9], row[10]) - Vector3(row[5], row[6], row[7])).grow(0.002)])
	var moved: int = 0
	for n: Node in holder.get_children():
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or not mi.visible or not mi.mesh is ArrayMesh or mi.mesh.get_surface_count() != 1 or not mi.transform.basis.is_equal_approx(Basis.IDENTITY):
			continue
		var mat: Material = mi.get_active_material(0)
		if mat == null or not by_mat.has(mat.resource_name):
			continue
		var box: AABB = mi.transform * mi.mesh.get_aabb()
		var rows: Array = (by_mat[mat.resource_name] as Array).filter(func(r: Array) -> bool: return box.intersects(r[4]))
		if rows.is_empty():
			continue
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var here: int = 0
		for i: int in v.size():
			var p: Vector3 = v[i] + mi.position
			for r: Array in rows:
				var axis: int = r[0]
				if nrm[i][axis] * float(r[1]) > 0.98 and absf(p[axis] - float(r[2])) < NEAR and (r[4] as AABB).has_point(p):
					var q: Vector3 = v[i]
					q[axis] += float(r[1]) * float(r[3])
					v[i] = q
					here += 1
					break
		if here == 0:
			continue
		moved += here
		arrays[Mesh.ARRAY_VERTEX] = v
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, (mi.mesh as ArrayMesh).surface_get_format(0) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		mesh.surface_set_material(0, mi.mesh.surface_get_material(0))
		mi.mesh = mesh
	return moved
