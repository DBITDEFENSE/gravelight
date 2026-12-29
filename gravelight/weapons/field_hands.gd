extends RefCounted
## Sculpted in the same grip frame as WeaponModels. Radii and centres below
## are art coordinates in millimetres. Draw the survivor's existing materials
## in batches. Only the palm-to-cuff transition bends with the wrist.

const SIDES := 16
var _batches := {}
var _materials := {}
var _side := 1.0
var _radius := 19.0
var _hand := false


func _batch(slot: String) -> SurfaceTool:
	var mat: Material = _materials[slot]
	if not _batches.has(mat):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(mat)
		if _hand:
			st.set_bones(PackedInt32Array([0, 1, 2, 0]))
			_bend(st, 0.0)
		_batches[mat] = st
	return _batches[mat]


func _bend(st: SurfaceTool, weight: float) -> void:
	st.set_weights(PackedFloat32Array([maxf(0, 1 - weight), 1 - absf(1 - weight), maxf(0, weight - 1), 0]))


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
		var bend := float(row[4]) if row.size() > 4 else 0.0
		var last := float(rows[j - 1][4]) if j > 0 and rows[j - 1].size() > 4 else 0.0
		if _hand:
			_bend(st, bend)
		for i: int in SIDES:
			var k := (i + 1) % SIDES
			if last != bend:
				var light := float(row[3])
				st.set_color(Color(light, light, light))
				_bend(st, last)
				st.add_vertex(prev[i] * 0.001)
				_bend(st, bend)
				st.add_vertex(ring[i] * 0.001)
				st.add_vertex(ring[k] * 0.001)
				_bend(st, last)
				st.add_vertex(prev[i] * 0.001)
				_bend(st, bend)
				st.add_vertex(ring[k] * 0.001)
				_bend(st, last)
				st.add_vertex(prev[k] * 0.001)
				_bend(st, bend)
			elif j > 0:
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
	_hand = true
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
		[heel.lerp(wrist, 0.33), 30, 15.8, 0.96],
		[heel.lerp(wrist, 0.51) + Vector3.DOWN * 2.2, 26.5, 17.1, 0.98, 0.10],
		[heel.lerp(wrist, 0.68) + Vector3.DOWN * 3.5, 24.7, 17.7, 0.96, 0.38],
		[heel.lerp(wrist, 0.84) + Vector3.DOWN * 2.4, 22.6, 18.2, 1.0, 0.84],
		[wrist + Vector3.FORWARD * 3, 21.5, 18.4, 0.98, 1.12],
		[wrist, 20.9, 18.6, 0.96, 1.35],
		[wrist + Vector3.BACK * 3, 20.1, 19.0, 0.93, 1.69],
		[wrist + Vector3.BACK * 6, 19.6, 19.3, 0.90, 2.0],
		[wrist + Vector3.BACK * 10, 19.6, 19.6, 0.83, 2.0],
		[wrist + Vector3.BACK * 13, 18.2, 18.2, 0.82, 2.0],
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


## Nest the end of the bending palm inside the binding. Keep the band seat circular
## so the watch can turn with the back of the hand independently of IK roll.
func _wrist(result: ArrayMesh, mat: StandardMaterial3D) -> void:
	var bare := mat.resource_name.to_lower().begins_with("skin")
	var hard := mat.metallic > 0.5
	# Height, radius, fold depth and occlusion. Art coordinates in mm.
	var rows := [
		[4.5, 16, 0.0, 0.71], [5, 18.8, 0.16, 0.75], [6, 20.1, 0.28, 0.87],
		[7, 19.8, 0.92, 0.98], [10, 20.3, 0.86, 1.0],
		[12, 20.1, 0.66, 0.9], [14, 20.8, 0.61, 1.0],
		[17, 21.8, 0.4, 0.98], [19, 21.5, 0.62, 0.84],
		[21, 22.45, 0.29, 0.97], [23, 22.7, 0.31, 1.0],
		[26, 22.15, 0.55, 0.88], [28, 22.7, 0.56, 0.98],
		[31, 22.8, 0.46, 1.0], [34, 22.45, 0.51, 0.90],
		[36, 23.0, 0.31, 0.96], [38.5, 23.1, 0.38, 1.0],
		[41, 22.8, 0.73, 0.87], [43, 23.7, 0.54, 0.94],
		[47, 24.1, 0.32, 0.75], [52, 24.2, 0, 0.63], [65, 23.7, 0, 0.62],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var prev := PackedVector3Array()
	for row: Array in rows:
		var ring := PackedVector3Array()
		for i: int in 40:
			var a := TAU * i / 40
			var y := float(row[0])
			var gather := float(row[2])
			var wave := sin(2 * a + y * 0.21) + 0.46 * sin(4 * a - y * 0.33)
			var r := float(row[1])
			if not hard:
				if bare and y >= 14.0:
					gather *= 0.15
					r = lerpf(20.7, 24.2, smoothstep(13.0, 45.0, y))
				r += gather * wave * (0.34 if bare else 0.87)
				y += gather * (1.25 * cos(a) + 0.58 * sin(3 * a))
			var oval := 0.48 * (1.0 - smoothstep(0.0, 20.0, y))
			ring.append(Vector3(cos(a) * r * (1.0 + 0.09 * oval), y, sin(a) * r * (1.0 - 0.08 * oval)))
		if not prev.is_empty():
			for i: int in 40:
				var k := (i + 1) % 40
				_quad(st, prev[i], prev[k], ring[k], ring[i], lerpf(1.0, row[3], 0.34) if bare else row[3])
		prev = ring
	# A rolled leather or knit binding follows the bend. Leave bare skin clear.
	if not bare:
		for edge: Array in [[8.0, 20.6, 1.05], [11.6, 20.4, 0.56]]:
			for i: int in 40:
				var a := TAU * i / 40
				var b := TAU * (i + 1) / 40
				for j: int in 8:
					var t := TAU * j / 8
					var u := TAU * (j + 1) / 8
					_quad(st, _binding(a, t, edge, hard), _binding(b, t, edge, hard),
							_binding(b, u, edge, hard), _binding(a, u, edge, hard), 0.53 if j >= 4 else 0.82)
	st.generate_normals()
	st.index()
	st.commit(result)


func _binding(a: float, t: float, edge: Array, hard: bool) -> Vector3:
	var y := float(edge[0])
	var r := float(edge[1]) + cos(t) * float(edge[2])
	if not hard:
		r += 0.77 * (sin(2 * a + y * 0.21) + 0.46 * sin(4 * a - y * 0.33))
		y += 1.06 * cos(a) + 0.49 * sin(3 * a)
	var oval := (1.0 - smoothstep(0.0, 20.0, y)) * 0.044
	return Vector3(cos(a) * r * (1.0 + oval), y + sin(t) * float(edge[2]), sin(a) * r * (1.0 - oval))


## A continuous cuff with a turned-in lip and a recessed seam. Some shipped
## GLBs mix cuff, sleeve and button triangles on one surface. Take their cloth
## and colours, then rebuild the silhouettes in the forearm's rest frame.
func _cuff(result: ArrayMesh, mat: Material, knit: bool, end: float) -> void:
	var rows := [[51, 21, 0.5], [47, 23.8, 0.60], [46, 26.4, 0.84],
			[46.5, 27.6, 1.0], [47.8, 28.0, 1.0], [48.8, 27.9, 0.92],
			[49.5, 27.35, 0.59], [50.3, 27.7, 0.82], [52, 28.3, 1.0],
			[end - 6, 29.6, 0.94], [end - 4, 29.3, 0.66], [end - 3, 30.1, 0.95],
			[end, 30.6, 0.98], [end + 3, 29.6, 0.74], [end + 5, 24, 0.56]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var prev := PackedVector3Array()
	const COUNT := 96
	for row: Array in rows:
		var ring := PackedVector3Array()
		for i: int in COUNT:
			var a := TAU * i / COUNT
			var tuck := 0.52 * cos(4 * a) if not knit else 0.57 * cos(32 * a)
			var r := float(row[1]) + tuck + 0.68 * sin(2 * a + row[0] * 0.09)
			var y := float(row[0]) + 1.24 * sin(a) + 0.62 * cos(3 * a)
			ring.append(Vector3(cos(a) * r, y, sin(a) * r))
		if not prev.is_empty():
			for i: int in COUNT:
				var k := (i + 1) % COUNT
				_quad(st, prev[i], prev[k], ring[k], ring[i], row[2])
		prev = ring
	st.generate_normals()
	st.index()
	st.commit(result)


func _button(result: ArrayMesh, mat: Material, height: float) -> void:
	_materials["button"] = mat
	var rows := []
	for row: Vector2 in [Vector2(27, 3.3), Vector2(30.5, 4.3), Vector2(31.6, 4.1),
			Vector2(32.0, 3.5), Vector2(32.0, 2.8), Vector2(31.6, 2.5)]:
		rows.append([Vector3(0, height, row.x), row.y, row.y, 0.94])
	_loft("button", rows, Vector3.UP)
	var st := _batch("button")
	st.generate_normals()
	st.index()
	st.commit(result)


## The upper arm is a unit tube stretched by IK. The lower sleeve has a
## fixed length and meets the cuff with a small overlap.
func sleeve(src: Mesh, unit: bool, character: StringName) -> Mesh:
	var result := ArrayMesh.new()
	var knit := character in [&"wren", &"peg", &"bolt"]
	var cuff_end := 72.0 if character in [&"wren", &"vendelin", &"deacon"] else (66.0 if knit else 62.0)
	for surface: int in src.get_surface_count():
		var mat := src.surface_get_material(surface)
		var arrays := src.surface_get_arrays(surface)
		var slot := mat.resource_name.to_lower().get_slice(".", 0) if mat != null else ""
		if not unit and slot in ["glove", "skin"] and mat is StandardMaterial3D:
			_wrist(result, mat)
			continue
		if not unit and slot == "cuff":
			_cuff(result, mat, knit, cuff_end)
			continue
		if not unit and slot == "button":
			_button(result, mat, cuff_end - 12)
			continue
		if slot != "sleeve":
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
		if not unit:
			low = (cuff_end - 3.5) * 0.001
			r0 = 0.0312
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
