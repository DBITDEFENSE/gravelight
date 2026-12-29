extends RefCounted
## Static dressing. A batch shares one unit mesh per shape and one draw per finish.
## The caller chooses the bounds (a run of fence, a cabin, a stand of trees).
var boxes: Dictionary = {}
var logs: Dictionary = {}
## T-609: each finish's boxes are this much bigger all round than the last one's, so two laid flush never share a plane
## (they flashed as the eye moved).
const PROUD: float = 0.0015


func box(p: Vector3, size: Vector3, finish: String, rot: Basis = Basis.IDENTITY) -> void:
	boxes.get_or_add(finish, []).append(Transform3D(rot.scaled_local(size), p))


func span(a: Vector3, b: Vector3, height: float, depth: float, finish: String) -> void:
	var x := (b - a).normalized()
	var z := x.cross(Vector3.UP if absf(x.y) < 0.99 else Vector3.RIGHT).normalized()
	box((a + b) * 0.5, Vector3(a.distance_to(b), height, depth), finish, Basis(x, z.cross(x), z))


func pole(a: Vector3, b: Vector3, diameter: float, finish: String) -> void:
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.99 else Vector3.RIGHT).normalized()
	var basis := Basis(x * diameter, b - a, x.cross(y) * diameter)
	logs.get_or_add(finish, []).append(Transform3D(basis, (a + b) * 0.5))


static func grown(t: Transform3D, more: float) -> Transform3D:
	for c: int in 3:
		t.basis[c] += t.basis[c].normalized() * more
	return t


func emit(parent: Node3D, distance: float) -> void:
	for round_shape: bool in [false, true]:
		var batch := logs if round_shape else boxes
		for key: String in batch:
			var items: Array = batch[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = Props.unit_hex() if round_shape else Props.unit_box()
			mm.instance_count = items.size()
			var more: float = 0.0 if round_shape else PROUD * 2.0 * float(batch.keys().find(key))
			for i in items.size():
				mm.set_instance_transform(i, grown(items[i], more))
			var view := MultiMeshInstance3D.new()
			view.name = ("Rounds_" if round_shape else "Boards_") + key
			view.multimesh = mm
			view.material_override = Mats.get_mat(key)
			view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			view.visibility_range_end = distance
			view.visibility_range_end_margin = 3.0
			parent.add_child(view)
