extends RefCounted
## Adapt a fitted cast GLB for a speaking character. Split the SAME index stream at every
## distance, including triangles across a seam. Skin and clothing therefore meet at all LODs.
## Faces use the Winder skull rings in metres and the original FaceDriver's shape order.

const CAST := preload("res://gravelight/world/people/cast_mesh.gd")
const FLAGS: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)


class Surface:
	var remap: PackedInt32Array = []
	var source: PackedInt32Array = []
	var indices: PackedInt32Array = []
	var lods: Dictionary = {}

	func _init(count: int) -> void:
		remap.resize(count)
		remap.fill(-1)

	func add_triangle(a: int, b: int, c: int) -> void:
		for k: int in 3:
			var i: int = a if k == 0 else (b if k == 1 else c)
			if remap[i] < 0:
				remap[i] = source.size()
				source.append(i)
			indices.append(remap[i])


static func build(id: String, risen: bool, outfit: String, soldier: bool = false) -> ArrayMesh:
	var portrait: Dictionary = CAST.parts(id)
	if portrait.is_empty() or portrait.get("texture") == null:
		return null
	var a: Array = portrait["arrays"]
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var skin: Surface = Surface.new(v.size())
	var kit: Surface = Surface.new(v.size())
	var group: PackedByteArray = []
	group.resize(v.size())
	for i: int in v.size():
		# The fitted atlas reserves its upper left for the skull. The eyes and brows
		# belong to the kit shader for the same eye emission channel used by risen people.
		var head: bool = _skull(uv[i])
		var eyes: bool = head and v[i].y > 1.693 and v[i].z < -0.028
		var throat: bool = uv[i].x > 0.64 and uv[i].y > 0.635 and uv[i].y < 0.738
		group[i] = int((head and not eyes) or throat)
	var levels: Dictionary = portrait["lods"]
	for level: Variant in levels.keys() + [null]:
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if level == null else levels[level]
		for t: int in range(0, idx.size(), 3):
			var x: int = idx[t]
			var y: int = idx[t + 1]
			var z: int = idx[t + 2]
			var dest: Surface = skin if group[x] + group[y] + group[z] >= 2 else kit
			dest.add_triangle(x, y, z)
		if level != null:
			# A very coarse importer level can collapse every triangle in
			# the face. Stop both surfaces at the last complete silhouette.
			if not skin.indices.is_empty() and not kit.indices.is_empty():
				skin.lods[level] = skin.indices
				kit.lods[level] = kit.indices
			skin.indices = []
			kit.indices = []
	if skin.indices.is_empty() or kit.indices.is_empty():
		return null
	var shapes: PackedStringArray = PeopleBodies.shape_names()
	var m: ArrayMesh = ArrayMesh.new()
	m.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for shape: String in shapes:
		m.add_blend_shape(shape)
	var colors: Dictionary = {}
	for key: String in OutfitLook.look_of(outfit):
		colors[key] = PeopleBodies.look_of(id, key, false, outfit)
	# Keep the default uniform's painted folds and strapwork under the same
	# sleeve and glove dyes the first-person meshes use.
	if not risen and PeopleBodies.row(id).get("group") == "squad":
		for key: String in ["cloth", "glove"]:
			if not colors.has(key) and (PeopleBodies.row(id).get("palette", {}) as Dictionary).has(key):
				var tint := PeopleBodies.look_of(id, key)
				tint[0] = Color(tint[0], 0.38)
				colors[key] = tint
	var face: ShaderMaterial = PeopleBodies.skin_material(id, risen).duplicate() as ShaderMaterial
	face.set_shader_parameter("albedo_tex", portrait["texture"])
	face.set_shader_parameter("cast_atlas", true)
	face.set_shader_parameter("use_maps", 1.0)
	ZombieBody.bind_cast_pbr(face, portrait, risen)
	if PeopleBodies.row(id).get("look") == "porcelain":
		face.set_shader_parameter("surface_detail", 0.12)
	var fabric: ShaderMaterial = ZombieBody.kit_material().duplicate() as ShaderMaterial
	fabric.set_shader_parameter("cast_tex", portrait["texture"])
	fabric.set_shader_parameter("cast_atlas", true)
	ZombieBody.bind_fabric_pbr(fabric)
	ZombieBody.bind_cast_pbr(fabric, portrait, risen)
	_add_surface(m, skin, a, true, colors, risen, soldier)
	var playable: bool = not risen and not soldier and (PeopleBodies.row(id).get("group") == "squad" or id in ["bolt", "vendelin"])
	_add_surface(m, kit, a, false, colors, risen, soldier, playable)
	m.surface_set_name(0, "skin")
	m.surface_set_name(1, "kit")
	m.surface_set_material(0, face)
	if risen:
		# Pieces cut from a risen person inherit materials directly from the ArrayMesh.
		m.surface_set_material(1, fabric)
	else:
		m.surface_set_material(1, ZombieBody.kit_material())
		m.set_meta("cast_fabric", fabric)
	m.set_meta("lod_counts", [skin.lods.size(), kit.lods.size()])
	m.set_meta("person", id)
	m.set_meta("cast_id", id)
	m.set_meta("outfit", outfit if outfit != "" else OutfitLook.DEFAULT)
	return m


static func _skull(uv: Vector2) -> bool:
	return uv.x < 0.64 and uv.y < 0.319


## Source rectangles from tools_src/blender/characters/winder/build.py. The glove
## includes the separate finger islands. Preserve the painted straps outside a dye.
static func _part(uv: Vector2, p: Vector3, colors: Dictionary) -> String:
	if _skull(uv):
		return "eye"
	if uv.x > 0.64:
		if uv.y > 0.82:
			return "helmet" if colors.has("helmet") else ("knit" if colors.has("knit") else "hat")
		if uv.y > 0.635:
			return "hair"
		if p.y < 0.91:
			return "glove"
		if p.x < 0.0 and p.y > 1.22 and p.y < 1.36:
			return "armband" if colors.has("armband") else "accent"
		return "cloth"
	if uv.y > 0.64:
		return "leather" if p.y < 0.3 else "cloth2"
	if absf(p.y - 1.06) < 0.045:
		return "leather"
	if p.y > 1.395 and absf(p.x) < 0.065:
		return "knit" if colors.has("knit") else "white"
	if p.z < -0.04 and absf(p.x) > 0.085 and p.y > 1.14 and p.y < 1.34:
		return "canvas" if colors.has("canvas") else "patch"
	if p.y > 1.375 and colors.has("cloth3"):
		return "cloth3"
	if p.z < -0.04 and absf(p.x) < 0.025 and colors.has("metal"):
		return "metal"
	return "cloth"


static func _add_surface(m: ArrayMesh, surf: Surface, src: Array, skin: bool, colors: Dictionary, risen: bool, soldier: bool, playable: bool = false) -> void:
	var p0: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var n0: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var uv0: PackedVector2Array = src[Mesh.ARRAY_TEX_UV]
	var b0: PackedInt32Array = src[Mesh.ARRAY_BONES]
	var w0: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
	var t0: PackedFloat32Array = src[Mesh.ARRAY_TANGENT] if src[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var v: PackedVector3Array = []
	var n: PackedVector3Array = []
	var uv: PackedVector2Array = []
	var bones: PackedInt32Array = []
	var weights: PackedFloat32Array = []
	var tan: PackedFloat32Array = []
	var col: PackedColorArray = []
	var params: PackedFloat32Array = []
	var rest: PackedFloat32Array = []
	for i: int in surf.source:
		var p: Vector3 = p0[i]
		var u: Vector2 = uv0[i]
		v.append(p)
		n.append(n0[i])
		uv.append(u)
		bones.append_array(b0.slice(i * 4, i * 4 + 4))
		weights.append_array(w0.slice(i * 4, i * 4 + 4))
		if not t0.is_empty():
			tan.append_array(t0.slice(i * 4, i * 4 + 4))
		rest.append_array(PackedFloat32Array([p.x, p.y, p.z, ZombieBody.pack_rest_normal(n0[i])]))
		if skin:
			var lip: float = 1.0 - smoothstep(0.012, 0.046, p.distance_to(Vector3(0, 1.65, -0.099)))
			col.append(Color(1, 1, 1, lip))
			continue
		var key: String = _part(u, p, colors)
		var detail: int = int(PeopleBodies.DETAIL.get(key, 0))
		var dye: Color = Color(1, 1, 1, 0)
		var rough: float = 0.74
		var metal: float = 0.0
		var glow: float = 0.0
		if colors.has(key):
			var lk: Array = colors[key]
			dye = lk[0]
			rough = float(lk[1])
			metal = float(lk[2])
		elif soldier and key in ["cloth", "cloth2", "accent"]:
			var slot: int = 1 if key == "cloth" else (2 if key == "cloth2" else 3)
			detail += 8 * slot
			dye = Color(0.18, 0.18, 0.18, 0.45)
		elif key == "eye" and risen and p.z < -0.05:
			var orbit: Vector2 = Vector2(absf(p.x) - 0.034, p.y - 1.724)
			if orbit.length() < 0.029:
				dye = Color(0.62, 0.28, 0.95, 0)
				glow = 1.4
		elif key == "eye" and p.z < -0.05:
			# This island also contains the brow and forehead. Restrict the
			# corneal glint to a small ellipse around each iris.
			var delta := Vector2(absf(p.x) - 0.034, (p.y - 1.724) * 1.7)
			rough = lerpf(0.15, 0.55, smoothstep(0.007, 0.021, delta.length()))
		col.append(dye)
		params.append_array(PackedFloat32Array([rough, metal, glow, float(detail)]))
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	if not tan.is_empty():
		a[Mesh.ARRAY_TANGENT] = tan
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_BONES] = bones
	a[Mesh.ARRAY_WEIGHTS] = weights
	a[Mesh.ARRAY_COLOR] = col
	if not skin:
		a[Mesh.ARRAY_CUSTOM0] = params
	a[Mesh.ARRAY_CUSTOM1] = rest
	a[Mesh.ARRAY_INDEX] = surf.indices
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, _expressions(v, n, uv, tan), surf.lods, FLAGS)
	if playable:
		var body := _first_person(a)
		if body != null:
			m.set_meta("first_person_mesh", body)


## Keep the torso, trousers and boots on the very same joint indices as the
## shadow rig. Filter the CPU-side kit before releasing it. The camera never
## needs the face shapes or reduced-distance index buffers on its own body.
static func _first_person(kit: Array) -> ArrayMesh:
	var v: PackedVector3Array = kit[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = kit[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = kit[Mesh.ARRAY_INDEX]
	var cut := Surface.new(v.size())
	var keep := PackedByteArray()
	keep.resize(v.size())
	for i: int in v.size():
		# Fitted atlas islands. Sleeves, palms, fingers and neck live to the
		# right of the coat and legs. Leave clearance above the chest ring.
		keep[i] = int(uv[i].x < 0.64 and uv[i].y >= 0.319 and v[i].y <= 1.455)
	for t: int in range(0, indices.size(), 3):
		var x := indices[t]
		var y := indices[t + 1]
		var z := indices[t + 2]
		if keep[x] and keep[y] and keep[z]:
			cut.add_triangle(x, y, z)
	if cut.indices.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	for slot: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR,
			Mesh.ARRAY_TANGENT, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1]:
		if kit[slot] == null:
			continue
		var src: Variant = kit[slot]
		var dst: Variant = src.slice(0, 0)
		var stride: int = src.size() / v.size()
		dst.resize(cut.source.size() * stride)
		for i: int in cut.source.size():
			for j: int in stride:
				dst[i * stride + j] = src[cut.source[i] * stride + j]
		arrays[slot] = dst
	arrays[Mesh.ARRAY_INDEX] = cut.indices
	var body := ArrayMesh.new()
	body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, FLAGS)
	body.surface_set_name(0, "kit")
	preload("res://gravelight/player/field_webbing.gd").new().add_to(body, arrays[Mesh.ARRAY_VERTEX], FLAGS)
	return body


## Change just the face, never the hat, neck or jaw attachment. Contiguous iris rows
## fold into the lid crease on blink. The lower lip and chin move as one for speech.
static func _expressions(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, tan: PackedFloat32Array) -> Array[Array]:
	var blink: PackedVector3Array = v.duplicate()
	var jaw: PackedVector3Array = v.duplicate()
	var fear: PackedVector3Array = v.duplicate()
	var focus: PackedVector3Array = v.duplicate()
	var pain: PackedVector3Array = v.duplicate()
	var smile: PackedVector3Array = v.duplicate()
	for i: int in v.size():
		var p: Vector3 = v[i]
		if (not uv.is_empty() and not _skull(uv[i])) or p.z > -0.04 or p.y > 1.775 or p.y < 1.57:
			continue
		var x: float = absf(p.x)
		var eye: float = 1.0 - smoothstep(0.013, 0.026, absf(x - 0.033))
		var brow: float = eye * (1.0 - smoothstep(0.005, 0.021, absf(p.y - 1.743)))
		var lid: float = eye * (1.0 - smoothstep(0.012, 0.02, absf(p.y - 1.724)))
		var mouth: float = (1.0 - smoothstep(0.009, 0.026, absf(p.y - 1.649))) * (1.0 - smoothstep(0.009, 0.024, absf(x - 0.024)))
		var chin: float = (1.0 - smoothstep(1.645, 1.653, p.y)) * (1.0 - smoothstep(0.023, 0.052, x)) * smoothstep(1.57, 1.615, p.y)
		blink[i] = p + Vector3(0, (1.722 - p.y) * 0.97, -0.0015) * lid
		jaw[i] = p + Vector3(0, -0.019, 0.003) * chin
		fear[i] = p + Vector3(0, 0.009 * brow - 0.003 * chin, 0)
		focus[i] = p + Vector3(-signf(p.x) * 0.002, -0.005, -0.001) * brow
		pain[i] = p + Vector3(0, -0.004 * (brow + mouth) + 0.004 * lid, -0.001 * mouth)
		smile[i] = p + Vector3(signf(p.x) * 0.004, 0.006, 0.001) * mouth
	var out: Array[Array] = []
	for pos: PackedVector3Array in [blink, jaw, fear, focus, pain, smile]:
		var shape: Array = []
		shape.resize(Mesh.ARRAY_MAX)
		shape[Mesh.ARRAY_VERTEX] = pos
		shape[Mesh.ARRAY_NORMAL] = n
		if not tan.is_empty():
			shape[Mesh.ARRAY_TANGENT] = tan
		out.append(shape)
	return out


## LAZARUS stand-ins have bespoke layered costumes. Keep the original material and
## skinning arrays. Reuse one animated mesh for all appearances of the same look.
static func costumed(original: ArrayMesh) -> ArrayMesh:
	if original == null or original.get_blend_shape_count() > 0:
		return original
	if original.has_meta("costumed_face"):
		return original.get_meta("costumed_face")
	var m: ArrayMesh = ArrayMesh.new()
	m.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for shape: String in PeopleBodies.shape_names():
		m.add_blend_shape(shape)
	var counts: Array = []
	for i: int in original.get_surface_count():
		var a: Array = original.surface_get_arrays(i)
		var tangent: PackedFloat32Array = a[Mesh.ARRAY_TANGENT] if a[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
		var bs: Array[Array] = _expressions(a[Mesh.ARRAY_VERTEX], a[Mesh.ARRAY_NORMAL], PackedVector2Array(), tangent)
		var levels: Dictionary = {}
		var bones: PackedInt32Array = ZombieBody.dominant_bones(a)
		for scale: float in [0.018, 0.042, 0.085]:
			var indices: PackedInt32Array = _cluster(a[Mesh.ARRAY_VERTEX], bones, a[Mesh.ARRAY_INDEX], scale)
			if not indices.is_empty():
				levels[scale * 0.5] = indices
		counts.append(levels.size())
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, bs, levels, FLAGS)
		m.surface_set_name(i, original.surface_get_name(i))
		m.surface_set_material(i, original.surface_get_material(i))
	m.set_meta("lod_counts", counts)
	original.set_meta("costumed_face", m)
	return m


## Coarsen the merged wardrobe without welding a hand to a hip. Each cell retains a
## vertex of its own dominant bone, including its UV, bind weights and expression deltas.
static func _cluster(vertices: PackedVector3Array, bones: PackedInt32Array, indices: PackedInt32Array, size: float) -> PackedInt32Array:
	var chosen: Dictionary = {}
	var remap: PackedInt32Array = []
	for i: int in vertices.size():
		var p: Vector3 = (vertices[i] / size).round()
		var cell: Vector4i = Vector4i(int(p.x), int(p.y), int(p.z), bones[i])
		if not chosen.has(cell):
			chosen[cell] = i
		remap.append(int(chosen[cell]))
	var out: PackedInt32Array = []
	for t: int in range(0, indices.size(), 3):
		var a: int = remap[indices[t]]
		var b: int = remap[indices[t + 1]]
		var c: int = remap[indices[t + 2]]
		if a != b and a != c and b != c:
			out.append(a)
			out.append(b)
			out.append(c)
	return out
