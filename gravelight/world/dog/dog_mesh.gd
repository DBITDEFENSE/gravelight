class_name DogMesh
extends RefCounted
## A dog's body as one skinned mesh built in code (our own work), on the horse's builder (HorseMesh._Builder): a
## shepherd of 0.63 m at the withers, the same dog long dead, and the three-headed Hoellenhund. Lofted sections, hair
## cards for the ruff, the breeches and the tail; every vertex is weighted to the bones DogRig poses.
## Model space: nose toward -Z, +X the dog's right, the ground at y 0.
##   look "shepherd": tan and grey with a black saddle and mask. "dead": the hide drawn tight, ribs through it, a bare
##   jaw, burning sockets. "hound": the dead dog black and burnt, with three heads, cracks of fire along the spine.

const FORE: Array = [Vector3(0.088, 0.51, -0.25), Vector3(0.092, 0.355, -0.165), Vector3(0.088, 0.165, -0.19), Vector3(0.088, 0.055, -0.185), Vector3(0.088, 0.03, -0.215), Vector3(0.088, 0.0, -0.225)]
const HIND: Array = [Vector3(0.08, 0.52, 0.29), Vector3(0.095, 0.355, 0.2), Vector3(0.09, 0.2, 0.385), Vector3(0.09, 0.055, 0.35), Vector3(0.09, 0.03, 0.315), Vector3(0.09, 0.0, 0.305)]
const BODY_PIVOT: Vector3 = Vector3(0, 0.48, -0.02)
const HIPS_PIVOT: Vector3 = Vector3(0, 0.52, 0.16)
const NECK: Array = [Vector3(0, 0.53, -0.27), Vector3(0, 0.625, -0.365), Vector3(0, 0.725, -0.435)]   # two neck joints and the skull's
const HEAD_AXIS: Vector3 = Vector3(0, -0.2588, -0.9659)
const HEAD_UP: Vector3 = Vector3(0, 0.9659, -0.2588)
const TAIL: Array = [Vector3(0, 0.555, 0.40), Vector3(0, 0.47, 0.475), Vector3(0, 0.36, 0.515), Vector3(0, 0.25, 0.545), Vector3(0, 0.17, 0.60)]
## [z, top, bottom, half width, narrowness over the spine]
const BARREL: Array = [[-0.355, 0.55, 0.43, 0.04, 0.0], [-0.325, 0.592, 0.365, 0.085, 0.1], [-0.25, 0.628, 0.315, 0.118, 0.3], [-0.16, 0.635, 0.295, 0.132, 0.36],
	[-0.05, 0.615, 0.297, 0.134, 0.26], [0.06, 0.606, 0.325, 0.126, 0.22], [0.16, 0.604, 0.372, 0.108, 0.2], [0.25, 0.607, 0.40, 0.106, 0.18],
	[0.34, 0.588, 0.42, 0.095, 0.15], [0.40, 0.555, 0.45, 0.066, 0.1], [0.43, 0.525, 0.48, 0.03, 0.0]]
## The heads' places on a hound with three: [sideways, back, yaw, lift] (the middle one is the plain dog's).
const HEADS3: Array = [[0.0, -0.02, 0.0, 0.06], [-0.13, 0.03, 0.62, -0.045], [0.13, 0.03, -0.62, -0.045]]

const FIRE: Color = Color(1.0, 0.36, 0.06)
const VIOLET: Color = Color(0.62, 0.26, 1.0)

static var _cache: Dictionary = {}
static var _mats: Dictionary = {}


static func heads(look: String) -> int:
	return 3 if look == "hound" else 1


## Head `h`'s place: from the plain dog's neck to its own.
static func head_xf(look: String, h: int) -> Transform3D:
	if heads(look) == 1:
		return Transform3D.IDENTITY
	var r: Array = HEADS3[h]
	var pivot: Vector3 = NECK[0]
	var b: Basis = Basis(Vector3.UP, float(r[2]))
	return Transform3D(b, pivot + Vector3(float(r[0]), float(r[3]), float(r[1])) - b * pivot)


static func bones(look: String) -> Array:
	var out: Array = [["Body", BODY_PIVOT], ["Hips", HIPS_PIVOT]]
	for h: int in heads(look):
		var x: Transform3D = head_xf(look, h)
		for i: int in 2:
			out.append(["Neck%d_%d" % [i + 1, h], x * (NECK[i] as Vector3)])
		out.append(["Head_%d" % h, x * (NECK[2] as Vector3)])
		out.append(["Jaw_%d" % h, x * head_point(0.055, 0.0, -0.035)])
		out.append(["EarL_%d" % h, x * head_point(-0.005, -0.045, 0.05)])
		out.append(["EarR_%d" % h, x * head_point(-0.005, 0.045, 0.05)])
	for i: int in 4:
		out.append(["Tail%d" % (i + 1), TAIL[i]])
	for leg: int in 4:
		var j: Array = leg_joints(leg)
		for s: int in 4:
			out.append(["%s_%s" % [HorseGait.LEG_NAMES[leg], "ABCD"[s]], j[s]])
	return out


static func leg_joints(leg: int) -> Array:
	var src: Array = HIND if leg == HorseGait.LH or leg == HorseGait.RH else FORE
	var sx: float = -1.0 if leg == HorseGait.LH or leg == HorseGait.LF else 1.0
	var out: Array = []
	for p: Vector3 in src:
		out.append(Vector3(p.x * sx, p.y, p.z))
	return out


## `s` metres from the skull's joint toward the nose, `side` to the right, `up` over the head's axis.
static func head_point(s: float, side: float, up: float) -> Vector3:
	return (NECK[2] as Vector3) + HEAD_AXIS * s + Vector3.RIGHT * side + HEAD_UP * up


static func mesh(look: String) -> ArrayMesh:
	if not _cache.has(look):
		_cache[look] = _B.new().make(look)
	return _cache[look]


## What the dog wears at an upgrade level (its own skinned mesh over the body): 1 a collar with a bell, 2 a stitched
## leather vest, 3 iron studs and a spiked collar, 4 the Nachtglas harness.
static func gear(level: int) -> ArrayMesh:
	var key: String = "gear%d" % level
	if not _cache.has(key):
		_cache[key] = _B.new().dress(level)
	return _cache[key]


static func material(surface: String, look: String) -> Material:
	var key: String = surface + "|" + look
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	m.metallic_specular = 0.25
	match surface:
		"coat":
			m.rim_enabled = true
			m.rim = 0.25 if look == "shepherd" else 0.08
			m.rim_tint = 0.6
		"hair":
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"wet":
			m.roughness = 0.25
			m.metallic_specular = 0.6
		"bone":
			m.roughness = 0.6
		"leather":
			m.roughness = 0.6
		"metal":
			m.metallic = 0.9
			m.roughness = 0.35
		"glow":
			var c: Color = FIRE if look == "hound" else VIOLET
			m.vertex_color_use_as_albedo = false
			m.albedo_color = Color.BLACK
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 7.0
	_mats[key] = m
	return m


class _B extends HorseMesh._Builder:
	var look: String = ""
	var hx: Transform3D = Transform3D.IDENTITY
	var hi: int = 0

	func _bones(l: String) -> void:
		look = l
		dead = l != "shepherd"
		rng.seed = 612
		var bl: Array = DogMesh.bones(l)
		for i: int in bl.size():
			bone_ix[bl[i][0]] = i

	func make(l: String) -> ArrayMesh:
		_bones(l)
		_trunk()
		for h: int in DogMesh.heads(l):
			hi = h
			hx = DogMesh.head_xf(l, h)
			_dog_neck()
			_dog_head()
		for leg: int in 4:
			_dog_leg(leg)
		_dog_tail()
		if dead:
			_dead_marks()
		return _done()

	func _done() -> ArrayMesh:
		var out: ArrayMesh = ArrayMesh.new()
		for name: String in order:
			var s: HorseMesh._Surf = surfs[name]
			if s.idx.is_empty():
				continue
			var arr: Array = []
			arr.resize(Mesh.ARRAY_MAX)
			var ns: PackedVector3Array = s.n
			for i: int in ns.size():
				ns[i] = ns[i].normalized() if ns[i].length_squared() > 1e-14 else Vector3.UP
			arr[Mesh.ARRAY_VERTEX] = s.v
			arr[Mesh.ARRAY_NORMAL] = ns
			arr[Mesh.ARRAY_COLOR] = s.c
			arr[Mesh.ARRAY_BONES] = s.b
			arr[Mesh.ARRAY_WEIGHTS] = s.w
			arr[Mesh.ARRAY_INDEX] = s.idx
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.surface_set_name(out.get_surface_count() - 1, name)
			out.surface_set_material(out.get_surface_count() - 1, DogMesh.material(name, look))
		return out

	## A coat ring: the colour is asked at each vertex's own place.
	func cr(c: Vector3, u: Vector3, v: Vector3, ru: float, rv: float, k: float, w: Array) -> Dictionary:
		var r: Dictionary = ring(c, u, v, ru, rv, k, w, null)
		r["col"] = func(th: float) -> Color: return fur(ring_point(r, th))
		return r

	## The coat at a rest place: the saddle, the tan flanks and legs, the dark mask; or the dead dog's hide.
	func fur(p: Vector3) -> Color:
		var h: float = sin(p.x * 91.0 + p.y * 67.0 + p.z * 83.0) * 0.5 + sin(p.x * 37.0 - p.z * 41.0 + p.y * 53.0) * 0.5
		if look == "hound":
			var ash: Color = Color(0.055, 0.045, 0.045).lerp(Color(0.16, 0.11, 0.09), clampf(0.35 + h * 0.4, 0.0, 1.0))
			return ash
		if dead:
			var hide: Color = Color(0.23, 0.19, 0.165).lerp(Color(0.09, 0.075, 0.07), clampf(0.45 + h * 0.5, 0.0, 1.0))
			if sin(p.z * 23.0 + p.y * 9.0) + sin(p.x * 31.0 + p.z * 11.0) > 1.15:
				hide = hide.lerp(Color(0.26, 0.055, 0.05), 0.75)   # raw places
			return hide
		var tan: Color = Color(0.46, 0.29, 0.15)
		var black: Color = Color(0.045, 0.038, 0.035)
		var saddle: float = smoothstep(0.455, 0.53, p.y + 0.02 * h) * smoothstep(-0.40, -0.30, p.z)
		var c: Color = tan.lerp(Color(0.62, 0.47, 0.31), smoothstep(0.42, 0.30, p.y))
		c = c.lerp(black, saddle * 0.93)
		return Color(c.r * (1.0 + 0.1 * h), c.g * (1.0 + 0.1 * h), c.b * (1.0 + 0.1 * h))

	func hp(s: float, side: float, up: float) -> Vector3:
		return hx * DogMesh.head_point(s, side, up)

	func _trunk() -> void:
		var rings: Array = []
		var n: int = DogMesh.BARREL.size()
		var steps: int = 3
		for i: int in (n - 1) * steps + 1:
			var f: float = float(i) / float(steps)
			var a: int = mini(int(f), n - 2)
			var q: Array = []
			for e: int in 5:
				var g: Callable = func(ix: int) -> float: return float(DogMesh.BARREL[clampi(ix, 0, n - 1)][e])
				q.append(cubic_interpolate(g.call(a), g.call(a + 1), g.call(a - 1), g.call(a + 2), f - float(a)))
			var top: float = q[1]
			var bot: float = q[2]
			var wd: float = q[3]
			if dead:
				bot += 0.055 * smoothstep(0.0, 0.18, float(q[0])) * smoothstep(0.42, 0.25, float(q[0]))   # the tucked belly
				wd *= 0.86 + 0.055 * (sin(float(q[0]) * 95.0) if float(q[0]) > -0.24 and float(q[0]) < 0.1 else 0.0)
			var hip: float = smoothstep(0.08, 0.26, float(q[0]))
			rings.append(cr(Vector3(0, (top + bot) * 0.5, q[0]), Vector3.RIGHT, Vector3.UP, maxf(0.012, wd), maxf(0.012, (top - bot) * 0.5), clampf(q[4], 0.0, 0.6), ["Body", 1.0 - hip, "Hips", hip]))
		loft("coat", rings, 20)
		if not dead:
			for i: int in 46:   # the ruff and the breeches
				var chest: bool = i < 30
				var a2: float = rng.randf_range(-1.2, 1.2)
				var base: Vector3 = Vector3(sin(a2) * 0.095, 0.44 + 0.1 * rng.randf(), -0.31 + 0.05 * absf(a2)) if chest else Vector3((0.07 if i % 2 == 0 else -0.07), rng.randf_range(0.36, 0.5), 0.38)
				var w: Array = ["Body", 1.0] if chest else ["Hips", 1.0]
				var d: Vector3 = Vector3(sin(a2) * 0.25, -0.9, -0.25).normalized() * 0.075 if chest else Vector3(0, -0.8, 0.5).normalized() * 0.07
				card("hair", [[base, Vector3(0.012, 0, 0), w], [base + d * 0.6 + Vector3(0, 0, -0.012 if chest else 0.012), Vector3(0.009, 0, 0), w], [base + d, Vector3(0.001, 0, 0), w]], fur(base).lightened(0.05), fur(base).lightened(0.18))

	func _dog_neck() -> void:
		var n1: String = "Neck1_%d" % hi
		var n2: String = "Neck2_%d" % hi
		var hd: String = "Head_%d" % hi
		var thin: float = 0.78 if dead else 1.0
		var st: Array = [[Vector3(0, 0.50, -0.20), 0.115, 0.125, ["Body", 1.0]], [Vector3(0, 0.545, -0.285), 0.1, 0.108, ["Body", 0.5, n1, 0.5]],
			[Vector3(0, 0.60, -0.345), 0.092, 0.103, [n1, 0.8, n2, 0.2]], [Vector3(0, 0.655, -0.39), 0.084, 0.094, [n1, 0.2, n2, 0.8]], [Vector3(0, 0.705, -0.425), 0.075, 0.082, [n2, 0.6, hd, 0.4]], [Vector3(0, 0.735, -0.45), 0.055, 0.056, [hd, 1.0]]]
		var rings: Array = []
		for i: int in st.size():
			var a: Vector3 = st[maxi(0, i - 1)][0]
			var b: Vector3 = st[mini(st.size() - 1, i + 1)][0]
			var d: Vector3 = (b - a).normalized()
			var up: Vector3 = (Vector3.UP - d * d.y).normalized()
			var bas: Basis = hx.basis if i > 0 or DogMesh.heads(look) > 1 else Basis.IDENTITY
			var c: Vector3 = hx * (st[i][0] as Vector3) if i > 0 or DogMesh.heads(look) > 1 else st[i][0]
			rings.append(cr(c, bas * Vector3.RIGHT, bas * up, float(st[i][1]) * (thin if i > 1 else 1.0), float(st[i][2]) * (thin if i > 1 else 1.0), 0.15, st[i][3]))
		loft("coat", rings, 18)
		if not dead:
			for i: int in 70:
				var f: float = rng.randf_range(1.2, 4.6)
				var ri: Dictionary = rings[int(f)]
				var th: float = rng.randf_range(0.0, TAU)
				var b0: Vector3 = ring_point(ri, th).lerp(ring_point(rings[mini(int(f) + 1, 5)], th), f - floorf(f))
				var o: Vector3 = (b0 - (ri["c"] as Vector3)).normalized()
				var dn: Vector3 = (o * 0.38 + Vector3(0, -0.75, 0.55)).normalized() * 0.055
				var sd: Vector3 = o.cross(dn).normalized() * 0.0115
				var cc: Color = fur(b0)
				card("hair", [[b0 - o * 0.004, sd, ri["w"]], [b0 + dn * 0.6, sd * 0.8, ri["w"]], [b0 + dn, sd * 0.1, ri["w"]]], cc, cc.lightened(0.1))

	func _dog_head() -> void:
		var hd: Array = ["Head_%d" % hi, 1.0]
		var jw: Array = ["Jaw_%d" % hi, 1.0]
		var u: Vector3 = hx.basis * Vector3.RIGHT
		var v: Vector3 = hx.basis * DogMesh.HEAD_UP
		var mask: Color = Color(0.05, 0.042, 0.04) if look == "shepherd" else fur(Vector3(0.1, 0.7, -0.6))
		# [along, height, half width, half height]
		var st: Array = [[-0.05, 0.0, 0.035, 0.035], [-0.03, 0.01, 0.062, 0.058], [0.01, 0.015, 0.071, 0.063], [0.05, 0.012, 0.066, 0.058], [0.085, 0.0, 0.052, 0.045],
			[0.105, -0.010, 0.041, 0.036], [0.14, -0.013, 0.036, 0.031], [0.175, -0.014, 0.032, 0.028], [0.20, -0.013, 0.026, 0.023], [0.212, -0.011, 0.013, 0.013]]
		if dead:
			for r: Array in st:
				r[2] = float(r[2]) * 0.92
		var rings: Array = []
		for r: Array in st:
			var c: Vector3 = hp(r[0], 0.0, r[1])
			var dark: float = smoothstep(0.045, 0.13, float(r[0]))
			var rr: Dictionary = ring(c, u, v, r[2], r[3], 0.12, hd, null)
			rr["col"] = func(th: float) -> Color:
				var base: Color = (Color(0.42, 0.27, 0.15) if look == "shepherd" else fur(ring_point(rr, th)))
				return base.lerp(mask, clampf(dark + (0.35 if cos(th) > 0.5 else 0.0), 0.0, 1.0))
			rings.append(rr)
		loft("coat", rings, 16)
		# the lower jaw
		var jr: Array = []
		for r: Array in [[0.045, -0.046, 0.041, 0.016], [0.085, -0.047, 0.036, 0.0155], [0.13, -0.046, 0.029, 0.014], [0.165, -0.044, 0.023, 0.012], [0.188, -0.041, 0.012, 0.007]]:
			jr.append(ring(hp(r[0], 0.0, r[1]), u, v, r[2], r[3], 0.0, jw, mask if not dead else Color(0.6, 0.54, 0.44)))
		loft("coat" if not dead else "bone", jr, 12)
		if not dead:
			var tr: Array = []
			for r: Array in [[0.065, -0.033, 0.023, 0.005], [0.12, -0.031, 0.021, 0.005], [0.175, -0.031, 0.015, 0.0045], [0.192, -0.034, 0.007, 0.002]]:
				tr.append(ring(hp(r[0], 0.0, r[1]), u, v, r[2], r[3], 0.0, jw, Color(0.62, 0.22, 0.22)))
			loft("wet", tr, 8)
		blob("wet", hp(0.214, 0.0, 0.002), Vector3(0.0155, 0.0125, 0.012), Color(0.02, 0.018, 0.018), hd, 8, hx.basis)
		for sx: float in [-1.0, 1.0]:
			if dead:
				blob("glow", hp(0.083, 0.041 * sx, 0.022), Vector3(0.0105, 0.0105, 0.0105), DogMesh.FIRE if look == "hound" else DogMesh.VIOLET, hd, 8, hx.basis)
			else:
				blob("wet", hp(0.082, 0.0425 * sx, 0.021), Vector3(0.0105, 0.0105, 0.0105), Color(0.09, 0.045, 0.02), hd, 8, hx.basis)
			# the teeth: canines above and below, a row behind
			var big: float = 1.55 if dead else 0.8
			for tt: Array in [[0.19, 0.0175, -0.031, 0.017, hd, -1.0], [0.172, 0.0225, -0.033, 0.008, hd, -1.0], [0.153, 0.0255, -0.034, 0.009, hd, -1.0], [0.133, 0.028, -0.036, 0.01, hd, -1.0],
					[0.179, 0.014, -0.036, 0.015, jw, 1.0], [0.158, 0.019, -0.036, 0.008, jw, 1.0], [0.137, 0.022, -0.036, 0.008, jw, 1.0]]:
				var rt: Vector3 = hp(tt[0], float(tt[1]) * sx, tt[2])
				var tip: Vector3 = hp(float(tt[0]) - 0.004, float(tt[1]) * sx, float(tt[2]) + float(tt[3]) * float(tt[5]) * big)
				tube("bone", [rt, rt.lerp(tip, 0.6), tip], 0.0034, Color(0.85, 0.8, 0.68), [tt[4]], 5)
			# the ears: upright, open to the front, one torn on the dead
			var ear: Array = ["EarL_%d" % hi if sx < 0.0 else "EarR_%d" % hi, 1.0]
			var tall: float = 0.105 if not (dead and sx > 0.0) else 0.055
			var e0: Vector3 = hp(-0.012, 0.045 * sx, 0.045)
			var out_v: Vector3 = (hx.basis * Vector3(0.22 * sx, 1.0, 0.1)).normalized()
			var er: Array = []
			for k: int in 5:
				var f: float = float(k) / 4.0
				er.append(ring(e0 + out_v * tall * f, u, hx.basis * Vector3(0, 0.1, 1).normalized(), 0.029 * (1.0 - f * f) + 0.002, 0.009 * (1.0 - f) + 0.002, 0.0, ear, fur(Vector3(0.0, 0.6, -0.2)) if look == "shepherd" else mask))
			loft("coat", er, 10)
			if not dead:
				card("hair", [[e0 + out_v * 0.012 + hx.basis * Vector3(0, 0, -0.0105), u * 0.017, ear], [e0 + out_v * 0.05 + hx.basis * Vector3(0, 0, -0.0095), u * 0.012, ear], [e0 + out_v * 0.085 + hx.basis * Vector3(0, 0, -0.005), u * 0.002, ear]], Color(0.42, 0.27, 0.21), Color(0.3, 0.2, 0.15))
		if not dead:
			for i: int in 26:   # the cheeks' and the neck's ruff
				var a: float = rng.randf_range(-2.4, 2.4)
				var b: Vector3 = hp(-0.035, sin(a) * 0.062, cos(a) * 0.055)
				var d2: Vector3 = hx.basis * Vector3(sin(a) * 0.45, cos(a) * 0.2 - 0.35, 0.75).normalized() * 0.05
				var side: Vector3 = hx.basis * Vector3(cos(a), -sin(a), 0).normalized() * 0.011
				card("hair", [[b, side, hd], [b + d2 * 0.6, side * 0.8, hd], [b + d2, side * 0.1, hd]], fur(b), fur(b).lightened(0.12))

	func _dog_leg(leg: int) -> void:
		var j: Array = DogMesh.leg_joints(leg)
		var nm: String = HorseGait.LEG_NAMES[leg]
		var hind: bool = leg == HorseGait.LH or leg == HorseGait.RH
		var root: String = "Hips" if hind else "Body"
		var a: Array = [nm + "_A", 1.0]
		var b: Array = [nm + "_B", 1.0]
		var c: Array = [nm + "_C", 1.0]
		var d: Array = [nm + "_D", 1.0]
		var m: float = 0.76 if dead else 1.0
		var ab: Array = [nm + "_A", 0.5, nm + "_B", 0.5]
		var bc: Array = [nm + "_B", 0.5, nm + "_C", 0.5]
		var cd: Array = [nm + "_C", 0.4, nm + "_D", 0.6]
		var p: Array
		if hind:
			p = [[j[0], 0.05, 0.088, [root, 0.6, nm + "_A", 0.4]], [(j[0] as Vector3).lerp(j[1], 0.5), 0.05 * m, 0.082 * m, a], [j[1], 0.038 * m, 0.056 * m, ab],
				[(j[1] as Vector3).lerp(j[2], 0.5), 0.025 * m, 0.035 * m, b], [j[2], 0.0185, 0.0235, bc], [(j[2] as Vector3).lerp(j[3], 0.5), 0.015, 0.0175, c], [j[3], 0.018, 0.0195, cd]]
		else:
			p = [[j[0], 0.044, 0.075, [root, 0.6, nm + "_A", 0.4]], [(j[0] as Vector3).lerp(j[1], 0.5), 0.043 * m, 0.062 * m, a], [j[1], 0.031 * m, 0.04 * m, ab],
				[(j[1] as Vector3).lerp(j[2], 0.5), 0.0225 * m, 0.027 * m, b], [j[2], 0.0185, 0.0205, bc], [(j[2] as Vector3).lerp(j[3], 0.5), 0.016, 0.0175, c], [j[3], 0.0185, 0.0205, cd]]
		var rings: Array = []
		for i: int in p.size():
			var q0: Vector3 = p[maxi(0, i - 1)][0]
			var q1: Vector3 = p[mini(p.size() - 1, i + 1)][0]
			var dir: Vector3 = (q1 - q0).normalized()
			var u: Vector3 = (Vector3.RIGHT - dir * dir.x).normalized()
			rings.append(cr(p[i][0], u, dir.cross(u).normalized(), p[i][1], p[i][2], 0.0, p[i][3]))
		var g0: Vector3 = j[5]
		rings.append(cr(g0 + Vector3(0, 0.03, 0.022), Vector3.RIGHT, Vector3.BACK, 0.021, 0.026, 0.0, d))
		loft("coat", rings, 12)
		# the paw: a pad and four toes with nails
		var g: Vector3 = j[5]
		var pad: Color = fur(g + Vector3(0, 0.05, 0)) if look != "shepherd" else Color(0.55, 0.38, 0.23)
		blob("coat", g + Vector3(0, 0.024, 0.018), Vector3(0.0275, 0.0245, 0.043), pad, d, 10)
		for k: int in 4:
			var tx: float = (float(k) - 1.5) * 0.0138
			var tz: float = -0.021 - (0.007 if k == 1 or k == 2 else 0.0)
			blob("coat", g + Vector3(tx, 0.0155, tz), Vector3(0.0105, 0.0155, 0.022), pad, d, 8)
			var nail: Vector3 = g + Vector3(tx, 0.012, tz - 0.014)
			tube("bone", [nail, nail + Vector3(0, -0.004, -0.009), nail + Vector3(0, -0.01, -0.013 if not dead else -0.021)], 0.0027, Color(0.12, 0.1, 0.09), [d], 5)

	func _dog_tail() -> void:
		var rings: Array = []
		var rr: Array = [0.026, 0.024, 0.021, 0.016, 0.006] if not dead else [0.018, 0.012, 0.010, 0.008, 0.004]
		for i: int in 5:
			var w: Array = ["Hips", 0.5, "Tail1", 0.5] if i == 0 else (["Tail%d" % i, 0.5, "Tail%d" % mini(4, i + 1), 0.5])
			var d: Vector3 = ((DogMesh.TAIL[mini(4, i + 1)] as Vector3) - (DogMesh.TAIL[maxi(0, i - 1)] as Vector3)).normalized()
			rings.append(cr(DogMesh.TAIL[i], Vector3.RIGHT, d.cross(Vector3.RIGHT).normalized(), rr[i], rr[i], 0.0, w))
		loft("coat", rings, 10)
		for i: int in (64 if not dead else 9):
			var f: float = rng.randf_range(0.1, 3.95)
			var k: int = int(f)
			var at: Vector3 = (DogMesh.TAIL[k] as Vector3).lerp(DogMesh.TAIL[k + 1], f - float(k))
			var w2: Array = ["Tail%d" % (k + 1), 1.0]
			var a: float = rng.randf_range(0.0, TAU)
			var d3: Vector3 = (((DogMesh.TAIL[k + 1] as Vector3) - (DogMesh.TAIL[k] as Vector3)).normalized() + Vector3(cos(a), 0, sin(a)) * 0.5).normalized() * 0.075
			var sd: Vector3 = Vector3(-sin(a), 0, cos(a)) * 0.012
			var col: Color = Color(0.07, 0.055, 0.045) if (look == "shepherd" and rng.randf() < 0.6) or dead else Color(0.42, 0.28, 0.16)
			card("hair", [[at, sd, w2], [at + d3 * 0.6, sd * 0.8, w2], [at + d3, sd * 0.1, w2]], col, col.lightened(0.12))

	## Ribs through the hide, the spine's knuckles, and what burns inside.
	func _dead_marks() -> void:
		var glow: Color = DogMesh.FIRE if look == "hound" else DogMesh.VIOLET
		var bone: Color = Color(0.7, 0.64, 0.52) if look != "hound" else Color(0.32, 0.26, 0.22)
		for i: int in 7:
			var z: float = -0.20 + float(i) * 0.042
			for sx: float in [-1.0, 1.0]:
				var pts: Array = []
				for k: int in 6:
					var a: float = lerpf(0.5, 2.2, float(k) / 5.0)
					pts.append(Vector3(sin(a) * 0.118 * sx, 0.462 + cos(a) * 0.15, z + 0.03 * float(k) / 5.0))
				tube("bone", pts, 0.0062, bone, [["Body", 1.0]], 6)
				if i < 6 and (look == "hound" or i % 2 == 0):
					var gp: Array = []
					for k: int in 4:
						var a2: float = lerpf(0.9, 1.8, float(k) / 3.0)
						gp.append(Vector3(sin(a2) * 0.114 * sx, 0.462 + cos(a2) * 0.146, z + 0.021 + 0.022 * float(k) / 3.0))
					tube("glow", gp, 0.005, glow, [["Body", 1.0]], 5)
		for i: int in 15:
			var z2: float = -0.27 + float(i) * 0.044
			var y: float = 0.63 - 0.028 * smoothstep(-0.2, 0.1, z2) - 0.03 * smoothstep(0.28, 0.4, z2)
			var h: float = smoothstep(0.08, 0.26, z2)
			var w: Array = ["Body", 1.0 - h, "Hips", h]
			if look == "hound":
				tube("bone", [Vector3(0, y - 0.01, z2), Vector3(0, y + 0.03, z2 + 0.012), Vector3(0, y + 0.062, z2 + 0.034)], 0.009, Color(0.12, 0.1, 0.09), [w], 6)
				if i < 14:
					blob("glow", Vector3(0, y + 0.001, z2 + 0.022), Vector3(0.007, 0.006, 0.016), glow, w, 6)
			else:
				blob("bone", Vector3(0, y, z2), Vector3(0.0085, 0.0085, 0.011), bone, w, 6)

	func dress(level: int) -> ArrayMesh:
		_bones("shepherd")
		look = "gear"
		var n1: Array = ["Neck1_0", 0.7, "Neck2_0", 0.3]
		var c: Vector3 = Vector3(0, 0.62, -0.362)
		var d: Vector3 = Vector3(0, 0.70, -0.71).normalized()
		var v: Vector3 = (Vector3.UP - d * d.y).normalized()
		var red: Color = Color(0.45, 0.06, 0.05)
		var hide: Color = Color(0.27, 0.15, 0.075)
		loft("leather", [ring(c - d * 0.014, Vector3.RIGHT, v, 0.099, 0.111, 0.1, n1, red), ring(c + d * 0.014, Vector3.RIGHT, v, 0.096, 0.108, 0.1, n1, red)], 20, [], [false, false])
		blob("metal", c - v * 0.122, Vector3(0.014, 0.016, 0.014), Color(0.78, 0.6, 0.26), n1, 8)
		if level >= 2:
			var rings: Array = []
			for i: int in 9:
				var z: float = lerpf(-0.255, 0.10, float(i) / 8.0)
				var k: float = 0.0
				while k < 10.0 and float(DogMesh.BARREL[int(k) + 1][0]) < z:
					k += 1.0
				var a: Array = DogMesh.BARREL[int(k)]
				var b: Array = DogMesh.BARREL[int(k) + 1]
				var f: float = (z - float(a[0])) / (float(b[0]) - float(a[0]))
				var top: float = lerpf(a[1], b[1], f)
				var bot: float = lerpf(a[2], b[2], f)
				var hp2: float = smoothstep(0.08, 0.26, z)
				rings.append(ring(Vector3(0, (top + bot) * 0.5, z), Vector3.RIGHT, Vector3.UP, lerpf(a[3], b[3], f) + 0.011, (top - bot) * 0.5 + 0.011, lerpf(a[4], b[4], f) * 0.8, ["Body", 1.0 - hp2, "Hips", hp2], hide if i != 0 and i != 8 else hide.darkened(0.4)))
			loft("leather", rings, 20, [-0.3, 0.3])
			for st: Array in [[-0.12, 0.463, 0.180, 0.150], [0.03, 0.466, 0.156, 0.143]]:
				loft("leather", [ring(Vector3(0, st[1], float(st[0]) - 0.011), Vector3.RIGHT, Vector3.UP, st[3], st[2], 0.3, ["Body", 1.0], hide.darkened(0.45)), ring(Vector3(0, st[1], float(st[0]) + 0.011), Vector3.RIGHT, Vector3.UP, st[3], st[2], 0.3, ["Body", 1.0], hide.darkened(0.45))], 20, [], [false, false])
		if level >= 3:
			for i: int in 9:
				var a4: float = TAU * float(i) / 9.0
				var o: Vector3 = Vector3.RIGHT * sin(a4) * 0.098 + v * cos(a4) * 0.109
				tube("metal", [c + o, c + o * 1.2, c + o * 1.42], 0.0075, Color(0.6, 0.6, 0.62), [n1], 6)
			for sx: float in [-1.0, 1.0]:
				for i: int in 8:
					var z4: float = -0.21 + 0.036 * float(i)
					for y4: float in [0.55, 0.47]:
						blob("metal", Vector3((0.127 if y4 < 0.5 else 0.108) * sx, y4, z4), Vector3(0.008, 0.009, 0.009), Color(0.66, 0.64, 0.6), ["Body", 1.0], 6)
		if level >= 4:
			for sx: float in [-1.0, 1.0]:
				tube("metal", [Vector3(0.052 * sx, 0.648, -0.17), Vector3(0.056 * sx, 0.644, -0.06), Vector3(0.052 * sx, 0.636, 0.05)], 0.021, Color(0.42, 0.4, 0.38), [["Body", 1.0]], 10)
				tube("glow", [Vector3(0.052 * sx, 0.654, -0.145), Vector3(0.056 * sx, 0.65, -0.06), Vector3(0.052 * sx, 0.642, 0.025)], 0.0212, DogMesh.VIOLET, [["Body", 1.0]], 10)
		return _done()
