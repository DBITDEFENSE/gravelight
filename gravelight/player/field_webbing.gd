extends RefCounted
## Fit a three-dimensional belt over the painted strap on each local coat.
## The four portraits share the same two waist rings and spine weights
## (tools_src/blender/characters/winder/build.py), but not the same girth.
const HIDE := Color(0.085, 0.046, 0.024)
const WEB := Color(0.145, 0.111, 0.066)
const BRASS := Color(0.34, 0.23, 0.103)
const EDGE := Color(0.205, 0.155, 0.087)
var _waist := Vector2.ZERO
var _st := SurfaceTool.new()


func _fit(a: float, y: float, depth: float) -> Vector3:
	var x := sin(a)
	var z := cos(a)
	return Vector3((_waist.x + depth) * signf(x) * pow(absf(x), 0.84), y,
			0.002 - (_waist.y + depth) * signf(z) * pow(absf(z), 0.88))


## Curved leather panels with rolled edges. All heights are in rest space.
func _panel(angle: float, half: float, bottom: float, top: float, back: float, front: float, tint: Color) -> void:
	var steps := maxi(2, ceili(half * 20))
	var bevel := minf(0.0025, minf((front - back) * 0.26, (top - bottom) * 0.25))
	var profile := [Vector2(bottom, back), Vector2(bottom, front - bevel),
			Vector2(bottom + bevel, front), Vector2(top - bevel, front),
			Vector2(top, front - bevel), Vector2(top, back)]
	# Vertex alpha is a temporary material tag consumed by add_to.
	var tag := 1.0 if tint == BRASS else (0.5 if tint == WEB else 0.0)
	var previous := PackedVector3Array()
	for i: int in steps + 1:
		var ring := PackedVector3Array()
		for p: Vector2 in profile:
			var y := p.x
			var depth := p.y
			if half < PI and (i == 0 or i == steps):
				y += bevel if y < (bottom + top) * 0.5 else -bevel
				depth = maxf(back, depth - bevel)
			ring.append(_fit(angle + half * (2.0 * i / steps - 1.0), y, depth))
		if i > 0:
			for j: int in ring.size():
				var k := (j + 1) % ring.size()
				var light := float([0.48, 0.82, 1.0, 1.23, 0.89, 0.45][j])
				_st.set_color(Color(tint * light, tag))
				for v: Vector3 in [previous[j], ring[j], ring[k], previous[j], ring[k], previous[k]]:
					_st.add_vertex(v)
		if half < PI and (i == 0 or i == steps):
			_st.set_color(Color(tint * 0.7, tag))
			for j: int in range(1, ring.size() - 1):
				_st.add_vertex(ring[0])
				_st.add_vertex(ring[j if i == 0 else j + 1])
				_st.add_vertex(ring[j + 1 if i == 0 else j])
		previous = ring


func _snap(a: float) -> void:
	var centre := _fit(a, 1.102, 0.061)
	var up := Vector3.UP * 0.0056
	var right := (_fit(a + 0.01, 1.102, 0.061) - centre).normalized() * 0.0056
	var out := up.cross(right).normalized()
	for i: int in 16:
		var r := TAU * i / 16
		var t := TAU * (i + 1) / 16
		var x := up * cos(r) + right * sin(r)
		var y := up * cos(t) + right * sin(t)
		_st.set_color(Color(BRASS, 1.0))
		for v: Vector3 in [centre + out * 0.001, centre + y, centre + x]:
			_st.add_vertex(v)
		_st.set_color(Color(BRASS * 0.65, 1.0))
		var base := centre - out * 0.004
		for v: Vector3 in [centre + x, centre + y, base + y * 1.2, centre + x, base + y * 1.2, base + x * 1.2]:
			_st.add_vertex(v)


func add_to(body: ArrayMesh, vertices: PackedVector3Array, flags: int) -> void:
	for p: Vector3 in vertices:
		if p.y >= 1.128 and p.y <= 1.1695:
			_waist.x = maxf(_waist.x, absf(p.x))
			_waist.y = maxf(_waist.y, absf(p.z - 0.002))
	var spine := ZombieRig.bone_names().find("Spine")
	if _waist.x < 0.10 or _waist.y < 0.07 or spine < 0:
		return
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st.set_bones(PackedInt32Array([spine, 0, 0, 0]))
	_st.set_weights(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
	_panel(0, PI, 1.127, 1.171, -0.008, 0.006, HIDE)
	_panel(0, PI, 1.132, 1.166, 0.005, 0.008, WEB)
	# Buckle, brass frame, tongue, belt keepers.
	_panel(0, 0.138, 1.129, 1.169, 0.007, 0.012, BRASS)
	_panel(0, 0.112, 1.134, 1.164, 0.011, 0.013, HIDE)
	_panel(0, 0.083, 1.147, 1.151, 0.012, 0.016, BRASS)
	for side: float in [-1.0, 1.0]:
		_panel(side * 0.22, 0.047, 1.124, 1.174, 0.003, 0.013, EDGE)
		var a := side * 0.67
		_panel(a, 0.285, 1.064, 1.155, 0.001, 0.049, WEB)
		_panel(a, 0.298, 1.113, 1.164, 0.006, 0.054, HIDE)
		_panel(a, 0.297, 1.117, 1.165, 0.008, 0.055, WEB)
		_panel(a, 0.063, 1.088, 1.161, 0.048, 0.058, HIDE)
		_snap(a)
		for offset: float in [-0.252, 0.252]:
			_panel(a + offset, 0.009, 1.070, 1.116, 0.047, 0.051, EDGE)
			_panel(a + offset, 0.009, 1.120, 1.159, 0.054, 0.056, EDGE)
		_panel(a, 0.291, 1.115, 1.119, 0.051, 0.056, EDGE)
		_panel(a, 0.288, 1.159, 1.167, 0.049, 0.056, EDGE)
	_st.generate_normals()
	_st.index()
	var arrays := _st.commit_to_arrays()
	var params := PackedFloat32Array()
	var rest := PackedFloat32Array()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in points.size():
		var p := points[i]
		var tag: float = arrays[Mesh.ARRAY_COLOR][i].a
		var metal := tag > 0.75
		# The cloth shader's triplanar detail classes are 5 canvas and 3 leather.
		var detail := 0.0 if metal else (5.0 if tag > 0.25 else 3.0)
		params.append_array([0.37 if metal else 0.81, 0.83 if metal else 0.0, 0.0, detail])
		rest.append_array([p.x, p.y, p.z, ZombieBody.pack_rest_normal(arrays[Mesh.ARRAY_NORMAL][i])])
	arrays[Mesh.ARRAY_CUSTOM0] = params
	arrays[Mesh.ARRAY_CUSTOM1] = rest
	body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	body.surface_set_name(1, "webbing")
