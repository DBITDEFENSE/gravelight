extends RefCounted
## Sculpted in the same grip frame as WeaponModels. Radii and centres below
## are art coordinates in millimetres. Draw the survivor's existing materials
## in batches. No new skeleton, per-frame deformation or additional lights.

const SIDES := 16
var _batches := {}
var _materials := {}
var _side := 1.0
var _radius := 19.0


func _batch(slot: String) -> SurfaceTool:
	var mat: Material = _materials[slot]
	if not _batches.has(mat):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(mat)
		_batches[mat] = st
	return _batches[mat]


func _finish() -> ArrayMesh:
	var result := ArrayMesh.new()
	for st: SurfaceTool in _batches.values():
		st.generate_normals()
		st.index()
		st.commit(result)
	return result


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, shade: float) -> void:
	st.set_color(Color(shade, shade, shade))
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v * 0.001)


## Closed, tapered sections. The axial direction follows the joint bisector.
## Each section is centre, half width, depth, and the value in the fold.
func _loft(slot: String, rows: Array, axis: Vector3, cut: int = -1, square: float = 1.0) -> void:
	var prev := PackedVector3Array()
	for j: int in rows.size():
		var row: Array = rows[j]
		var centre: Vector3 = row[0]
		var a: Vector3 = rows[maxi(0, j - 1)][0]
		var b: Vector3 = rows[mini(rows.size() - 1, j + 1)][0]
		var t := (b - a).normalized()
		var u := axis.slide(t).normalized()
		var v := t.cross(u)
		var ring := PackedVector3Array()
		for i: int in SIDES:
			var angle := TAU * i / SIDES
			var x := cos(angle)
			var y := sin(angle)
			ring.append(centre + u * row[1] * signf(x) * pow(absf(x), square) + v * row[2] * signf(y) * pow(absf(y), square))
		var st := _batch("skin" if cut >= 0 and j >= cut else slot)
		for i: int in SIDES:
			var k := (i + 1) % SIDES
			if j > 0:
				_quad(st, prev[i], ring[i], ring[k], prev[k], row[3])
			if j == 0 or j == rows.size() - 1:
				st.set_color(Color.WHITE)
				st.add_vertex(centre * 0.001)
				st.add_vertex(ring[i if j == 0 else k] * 0.001)
				st.add_vertex(ring[k if j == 0 else i] * 0.001)
		prev = ring


func _arc(angle: float, y: float, offset: float) -> Vector3:
	return Vector3(_side * cos(angle) * (_radius + offset), y, sin(angle) * (_radius + offset))


func _digit(points: Array, width: float, fingerless: bool) -> void:
	# Bury the start cap inside the palm, tapering into the knuckle.
	var root: Vector3 = points[0]
	var back := (root - (points[1] as Vector3)).normalized()
	var rows := [
		[root + back * 8.0, width * 0.46, width * 0.48, 0.87],
		[root + back * 4.0, width * 0.83, width * 0.93, 0.98],
	]
	# Rounded pads, a compressed valley and a raised knuckle on each bend.
	for j: int in 3:
		var a: Vector3 = points[j]
		var b: Vector3 = points[j + 1]
		var w := width * (1.0 - j * 0.075)
		rows.append([a, w, w * 1.09, 0.95])
		rows.append([a.lerp(b, 0.18), w * 0.96, w, 0.81])
		rows.append([a.lerp(b, 0.59), w * 0.97, w, 1.0])
		if j < 2:
			rows.append([a.lerp(b, 0.81), w * 0.89, w * 0.94, 0.68])
			rows.append([a.lerp(b, 0.91), w, w * 1.1, 0.95])
	var tip: Vector3 = points[3]
	var along := (tip - (points[2] as Vector3)).normalized()
	rows.append([tip, width * 0.78, width * 0.79, 0.97])
	rows.append([tip + along * width * 0.42, width * 0.61, width * 0.65, 1.0])
	rows.append([tip + along * width * 0.66, width * 0.31, width * 0.35, 0.96])
	_loft("glove", rows, Vector3.UP, 12 if fingerless else -1, 0.84)


func hand(src: Mesh, left: bool, radius: float, pose: String) -> Mesh:
	for i: int in src.get_surface_count():
		var mat := src.surface_get_material(i)
		if mat != null:
			_materials[mat.resource_name.to_lower().get_slice(".", 0)] = mat
	var bare := not _materials.has("glove")
	if bare and not _materials.has("skin"):
		return src
	if bare:
		_materials["glove"] = _materials.skin
	if not _materials.has("palm"):
		_materials["palm"] = _materials.glove
	var fingerless := not bare and _materials.has("skin")
	_side = -1.0 if left else 1.0
	_radius = radius * 1000.0
	var wrist := WeaponModels.hand_wrist(left, radius) * 1000.0
	var knuckle := 0.61 - 30.0 / (_radius + 11.0)
	var heel := _arc(0.91, -9, 14)
	_loft("glove", [
		[_arc(knuckle + 0.03, 0, 10), 30, 4, 0.80],
		[_arc(knuckle + 0.19, 0, 10.7), 37, 8, 0.94],
		[_arc(knuckle + 0.40, 0, 11.4), 39, 10.8, 1.0],
		[_arc(0.35, -1, 11), 39, 11, 1.0],
		[_arc(0.61, -4, 12), 39, 12, 1.0],
		[heel, 35, 14, 0.96],
		[heel.lerp(wrist, 0.41), 29, 16, 0.94],
		[heel.lerp(wrist, 0.75), 24, 17, 0.83],
		[wrist, 20, 18, 0.76],
		[wrist + Vector3.BACK * 7, 17, 15, 0.8],
	], Vector3.UP, -1, 0.74)
	for f: int in 4:
		var y := float([29, 9.5, -9.5, -27.5][f])
		var width := float([9.0, 9.4, 8.9, 7.9][f])
		var factor := float([1.0, 1.055, 0.98, 0.81][f])
		var start := _arc(knuckle + 0.13, y, 10.5)
		var points := [start]
		if pose == "trigger" and f == 0:
			points.append(Vector3(_radius + 5, 48, -21))
			points.append(Vector3(_radius - 1, 59, -35))
			points.append(Vector3(5, 61, -42))
		else:
			for distance: float in [22.5, 43.5, 59.0]:
				var curl := distance * factor / (_radius + width)
				var p := _arc(knuckle - curl, y - 0.067 * distance, width + 2)
				if pose == "open":
					p = p.lerp(start + Vector3.FORWARD * distance, 0.47)
				points.append(p)
		_digit(points, width, fingerless)
		# Three raised stitched darts across the back of the glove.
		if f < 3 and not bare and float((_materials.glove as StandardMaterial3D).metallic) < 0.5:
			var seam := []
			for i: int in 9:
				var t := i / 8.0
				var h := lerpf(y - 10, (y - 10) * 0.62 - 6, t)
				var p := _arc(lerpf(knuckle + 0.22, 0.72, t), h, 20.6 + 3.0 * t)
				var w := 1.28 * sin(PI * t) + 0.27
				seam.append([p, w, w, 0.61])
			_loft("glove", seam, Vector3.UP)
	# An upright, two-handed hold needs the support thumb down the outside
	# of the firing hand. Do not wrap both thumbs through the same space.
	if left and pose == "fist" and radius > 0.024:
		var base := _arc(0.76, 25, 8)
		_loft("palm", [[heel - Vector3(_side * 5, 0, 3), 8, 7, 0.8], [_arc(0.82, 8, 9), 13, 11, 0.96],
				[base, 11, 11, 0.97]], Vector3.RIGHT)
		_digit([base, Vector3(-30, 35, 9), Vector3(-29, 42, -10), Vector3(-24, 44, -26)], 10.5, fingerless)
		return _finish()
	var web := _arc(1.46, 27, 10)
	_loft("palm", [[heel, 15, 12, 0.83], [_arc(1.12, 8, 12), 16, 15, 0.98],
			[web, 11, 11.5, 1.0]], Vector3.UP)
	_digit([web, _arc(1.99, 36, 11), _arc(2.64, 40, 10), _arc(3.25, 42, 9)], 10.5, fingerless)
	return _finish()


## The original cuff and buttons are kept. Only the straight jacket tube
## becomes gathered fabric. The upper arm is a unit tube stretched by IK.
func sleeve(src: Mesh, unit: bool) -> Mesh:
	var result := ArrayMesh.new()
	for surface: int in src.get_surface_count():
		var mat := src.surface_get_material(surface)
		var arrays := src.surface_get_arrays(surface)
		if mat == null or not mat.resource_name.to_lower().begins_with("sleeve"):
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			result.surface_set_material(surface, mat)
			continue
		var low := INF
		var high := -INF
		var r0 := 0.0
		var r1 := 0.0
		for p: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			var r := Vector2(p.x, p.z).length()
			if p.y < low:
				low = p.y
				r0 = 0.0
			if p.y > high:
				high = p.y
				r1 = 0.0
			if is_equal_approx(p.y, low):
				r0 = maxf(r0, r)
			if is_equal_approx(p.y, high):
				r1 = maxf(r1, r)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(mat)
		var prev := PackedVector3Array()
		for j: int in 33:
			var t := j / 32.0
			var ring := PackedVector3Array()
			for i: int in 32:
				var a := TAU * i / 32
				var wave := t * (32.0 if unit else 21.0) + sin(a * 2.0 + t * 6.0) * 1.65
				var tuck := pow(0.5 + 0.5 * cos(wave), 3.0)
				var shape := sin(PI * t) * (0.13 - 0.126 * tuck + 0.057 * sin(3.0 * a + wave * 0.34))
				var r := lerpf(r0, r1, t) * (1.0 + shape)
				ring.append(Vector3(cos(a) * r, lerpf(low, high, t), sin(a) * r) * 1000.0)
			if j > 0:
				for i: int in 32:
					var k := (i + 1) % 32
					_quad(st, prev[i], prev[k], ring[k], ring[i], 0.72 if i == 8 or i == 24 else 1.0)
			prev = ring
		# Return each hem inside the tube to meet a narrower cuff at a bend.
		for top: bool in [false, true]:
			var r := (r1 if top else r0) * 1000
			var lip := Vector3.UP * (high if top else low) * 1000
			var fold := lip + Vector3.UP * (-1 if top else 1) * minf(r * 0.18, (high - low) * 50)
			for i: int in 32:
				var a := TAU * i / 32
				var b := TAU * (i + 1) / 32
				var u := Vector3(cos(a), 0, sin(a)) * r
				var v := Vector3(cos(b), 0, sin(b)) * r
				if top:
					_quad(st, lip + u, lip + v, fold + v * 0.78, fold + u * 0.78, 0.65)
				else:
					_quad(st, lip + v, lip + u, fold + u * 0.78, fold + v * 0.78, 0.65)
		st.generate_normals()
		st.index()
		st.commit(result)
	return result
