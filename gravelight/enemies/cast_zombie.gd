extends RefCounted
## A stable appearance key never consumes gameplay RNG. Only ordinary human
## kits share heads. A diver, a named boss or a specialist keeps its silhouette.
const CAST := preload("res://gravelight/world/people/cast_mesh.gd")
const PORTRAIT := preload("res://gravelight/world/people/portrait_mesh.gd")
const SPECIAL := ["screamer", "bordschuetze", "fuhrmann", "winder", "suited", "bellringer", "glasshide", "fire_zombie",
	"duesenlaeufer", "burrower", "canary", "backorder", "jumpjockey", "soviet_scout",
	"der_kielholer", "der_koloss", "kranfuehrer", "bordwart", "testpilot", "paul", "the_slender"]
const CIVIL := ["villager", "dockworker", "labstaff", "technician", "miner", "miner_b", "miner_c", "sailor"]
const MILITARY := ["soldier", "ganger", "paratrooper", "mp"]
const HEAD_SHIFT := 4
const HEAD_CHOICES := 3
static var _slices: Dictionary = {}
static var _pairs: Dictionary = {}


static func choose(kind: String, kit: String, female: bool, roll: int) -> Array:
	if kind in SPECIAL:
		return [kind, kind]
	if kind == "ganger" and kit == "miner" and GameState.map_id == &"map00_crossroads" and posmod(roll, 5) == 0:
		return ["winder", "winder"]
	if kind == "kielholer":
		return ["drowned", "drowned"]
	if kind == "kielholer_diver":
		return ["drowned_diver", "drowned_diver"]
	if kit == "villager" and female:
		return ["villager_f", "villager_f"]
	var torso := kit
	if kit == "soldier":
		torso = MILITARY[posmod(roll, MILITARY.size())]
	elif kit == "miner":
		torso = ["miner", "miner_b", "miner_c"][posmod(roll, 3)]
	var pool: Array = MILITARY if torso in MILITARY else CIVIL
	var head := torso
	if torso in pool:
		head = "nurse" if female else str(pool[posmod(pool.find(torso) + posmod(roll >> HEAD_SHIFT, HEAD_CHOICES), pool.size())])
	return [torso, head]


## Use the real appearance selector without rolling the match RNG. Each block
## of 16 rolls covers all uniforms and the rarer winder for one head offset.
## Only slice the surfaces the opening waves can use. Share a coat's rest-space
## deformation across heads, leaving complete ArrayMeshes lazy until a spawn.
static func warm_opening(variants: Dictionary) -> int:
	var before := _slices.size()
	var rows: Dictionary = GLData.table("anim")["kits"]
	for kit: String in variants:
		if not rows.has(kit) or float(variants[kit]) <= 0.0:
			continue
		var row: Dictionary = rows[kit]
		var share := float(row.get("female",0.0))
		var warmed: Dictionary = {}
		for female: bool in [false,true]:
			if (female and share <= 0.0) or (not female and share >= 1.0):
				continue
			for roll in (HEAD_CHOICES << HEAD_SHIFT):
				var pair := choose("ganger",kit,female,roll)
				if not warmed.has(pair[1] + "/face"):
					_slice(pair[1],true)
					warmed[pair[1] + "/face"] = true
				if warmed.has(pair[0]):
					continue
				warmed[pair[0]] = true
				var coat := _slice(pair[0],false)
				if coat.is_empty():
					continue
				var shapes: Dictionary = coat.get_or_add("shapes",{})
				for build: String in row.get("builds",["medium"]):
					if build != "medium" and not shapes.has(build):
						shapes[build] = _build_shape(coat.arrays,build)
	return _slices.size() - before


static func fit(kit: String, build: String, female: bool, kind: String, roll: int) -> ArrayMesh:
	var pair := choose(kind, kit, female, roll)
	var model := assemble(pair[0], pair[1], build)
	return model if model != null else ZombieBody.build_skinned(kit, build, female)


# Apply the build in rest space once per cache entry. Leave the head, shoes,
# hand grips and skeleton alone so clips, gear sockets and hitboxes still line up.
static func _build_shape(source: Array, build: String) -> Array:
	if build == "medium":
		return source
	var cfg: Dictionary = GLData.table("anim")["builds"].get(build, {})
	var width := float(cfg.get("w", 1.0)) - 1.0
	var shoulder := float(cfg.get("shoulder", 1.0)) - 1.0
	var out := source.duplicate()
	var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX].duplicate()
	var normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL].duplicate()
	var rest: PackedFloat32Array = source[Mesh.ARRAY_CUSTOM1].duplicate()
	for i: int in vertices.size():
		var p := vertices[i]
		var influence := smoothstep(0.48, 0.96, p.y) * (1.0 - smoothstep(1.39, 1.55, p.y))
		if influence <= 0.0:
			continue
		var x := lerpf(width * 0.75, shoulder, smoothstep(1.12, 1.36, p.y))
		var stretch := Vector3(1.0 + influence * x, 1.0, 1.0 + influence * width)
		p *= stretch
		vertices[i] = p
		normals[i] = (normals[i] / stretch).normalized()
		rest[i * 4] = p.x
		rest[i * 4 + 2] = p.z
		rest[i * 4 + 3] = ZombieBody.pack_rest_normal(normals[i])
	out[Mesh.ARRAY_VERTEX] = vertices
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_CUSTOM1] = rest
	return out


# T-629: the same painted head reads as another man when the jaw changes. Only the front of the lower face moves, in
# rest space: the skull, the eyes, the ears, the hat and the seam at the throat stay where they are.
static func _face_shape(source: Array, build: String) -> Array:
	var cfg: Dictionary = (GLData.table("anim")["builds"].get(build, {}) as Dictionary).get("face", {})
	if cfg.is_empty():
		return source
	var jaw := float(cfg.get("jaw", 1.0)) - 1.0
	var cheek := float(cfg.get("cheek", 1.0)) - 1.0
	var chin := float(cfg.get("chin_m", 0.0))
	var skew := float(cfg.get("skew_m", 0.0))
	var out := source.duplicate()
	var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX].duplicate()
	var rest: PackedFloat32Array = source[Mesh.ARRAY_CUSTOM1].duplicate()
	for i: int in vertices.size():
		var p := vertices[i]
		var k := smoothstep(1.55, 1.60, p.y) * (1.0 - smoothstep(1.665, 1.70, p.y)) * (1.0 - smoothstep(-0.02, 0.035, p.z))
		if k <= 0.0:
			continue
		var low := 1.0 - smoothstep(1.615, 1.66, p.y)
		p.x = p.x * (1.0 + k * lerpf(cheek, jaw, low)) + skew * k * low
		p.y -= chin * k * low
		vertices[i] = p
		rest[i * 4] = p.x
		rest[i * 4 + 1] = p.y
	out[Mesh.ARRAY_VERTEX] = vertices
	out[Mesh.ARRAY_CUSTOM1] = rest
	return out


static func assemble(torso: String, head: String, build: String = "medium") -> ArrayMesh:
	var key := torso + "/" + head + "/" + build
	if _pairs.has(key):
		return _pairs[key]
	var face := _slice(head, true)
	var cloth := _slice(torso, false)
	if face.is_empty() or cloth.is_empty():
		return null
	var m := ArrayMesh.new()
	var cuts: Array = []
	for surface: Dictionary in [face, cloth]:
		var i := m.get_surface_count()
		# Shared heads can have different edge errors. Pair levels by
		# reduction rank so a retained face never outlives its coat.
		var shared: Dictionary = {}
		var a: Array = face.lods.keys()
		var b: Array = cloth.lods.keys()
		a.sort()
		b.sort()
		for rank in mini(a.size(), b.size()):
			var error := maxf(float(a[rank]), float(b[rank]))
			shared[error] = face.lods[a[rank]] if i == 0 else cloth.lods[b[rank]]
		var arrays: Array = surface.arrays
		if i == 0 or build != "medium":
			var shapes: Dictionary = surface.get_or_add("shapes", {})
			if not shapes.has(build):
				shapes[build] = _face_shape(arrays, build) if i == 0 else _build_shape(arrays, build)
			arrays = shapes[build]
		# Body widths change positions, never weights. Share the lazy binding
		# cache across builds but always cut the actual displayed vertices.
		cuts.append([arrays, surface.get_or_add("cut_binding", {})])
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], shared, PORTRAIT.FLAGS)
		m.surface_set_material(i, surface.mat)
		m.surface_set_name(i, "skin" if i == 0 else "kit")
	m.set_meta("cast_cut_sources", cuts)
	m.set_meta("cast_id", torso)
	m.set_meta("cast_head", head)
	m.set_meta("cast_build", build)
	var count := mini(face.lods.size(), cloth.lods.size())
	m.set_meta("lod_counts", [count, count])
	_pairs[key] = m
	return m


## T-629: the close-up of a head, for the dead only (tools_src/blender/characters/cast/heads/build_heads.py), or null.
## `-- --zombie-look=oldheads` keeps the whole-body atlas, for an A/B.
static func head_texture(id: String) -> Texture2D:
	var path := "res://assets/ours/characters/cast/heads/head_%s.png" % id
	if "--zombie-look=oldheads" in OS.get_cmdline_user_args() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


static func _slice(id: String, face: bool) -> Dictionary:
	var key := id + ("/face" if face else "/kit")
	if _slices.has(key):
		return _slices[key]
	var src := CAST.parts(id)
	if src.is_empty():
		return {}
	var orig: Array = src.arrays
	var coords: PackedVector2Array = orig[Mesh.ARRAY_TEX_UV]
	var count := coords.size()
	var mask := PackedByteArray()
	mask.resize(count)
	for i in count:
		var u := coords[i]
		# The cap and ears travel with the portrait, while the throat belongs to the coat.
		var skull := (u.x < 0.64 and u.y < 0.319) or (u.x > 0.883 and u.y > 0.635 and u.y < 0.815)
		mask[i] = int(skull == face)
	var cut := PORTRAIT.Surface.new(count)
	var levels: Dictionary = src.lods
	for level: Variant in levels.keys() + [null]:
		var idx: PackedInt32Array = orig[Mesh.ARRAY_INDEX] if level == null else levels[level]
		for t in range(0, idx.size(), 3):
			var a := idx[t]
			var b := idx[t + 1]
			var c := idx[t + 2]
			if mask[a] + mask[b] + mask[c] >= 2:
				cut.add_triangle(a, b, c)
		if level != null:
			if not cut.indices.is_empty():
				cut.lods[level] = cut.indices
			cut.indices = []
	if cut.indices.is_empty():
		return {}
	var mat: ShaderMaterial
	if face:
		mat = ZombieBody.skin_material("glass" if id == "glasshide" else "base").duplicate() as ShaderMaterial
		mat.set_shader_parameter("albedo_tex", src.texture)
		mat.set_shader_parameter("use_maps", 1.0)
		var close := head_texture(id)
		if close != null:
			mat.set_shader_parameter("head_map", true)
			mat.set_shader_parameter("head_tex", close)
	else:
		mat = ZombieBody.kit_material(true).duplicate() as ShaderMaterial
		mat.set_shader_parameter("cast_tex", src.texture)
	mat.set_shader_parameter("cast_atlas", true)
	ZombieBody.bind_cast_pbr(mat, src, true)
	var arrays := _attributes(orig, cut, face, id in CIVIL or id in MILITARY)
	var result := {"arrays":arrays, "mat":mat, "lods":cut.lods}
	_slices[key] = result
	return result


static func _attributes(src: Array, cut: PORTRAIT.Surface, face: bool, dye: bool) -> Array:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var rest := PackedFloat32Array()
	var param := PackedFloat32Array()
	var colors := PackedColorArray()
	var tangents := PackedFloat32Array()
	var has_tangent: bool = src[Mesh.ARRAY_TANGENT] != null
	for i: int in cut.source:
		var p: Vector3 = src[Mesh.ARRAY_VERTEX][i]
		var normal: Vector3 = src[Mesh.ARRAY_NORMAL][i]
		v.append(p)
		n.append(normal)
		uv.append(src[Mesh.ARRAY_TEX_UV][i])
		for j in range(4 * i, 4 * i + 4):
			bones.append(src[Mesh.ARRAY_BONES][j])
			weights.append(src[Mesh.ARRAY_WEIGHTS][j])
			if has_tangent:
				tangents.append(src[Mesh.ARRAY_TANGENT][j])
		rest.append_array(PackedFloat32Array([p.x, p.y, p.z, ZombieBody.pack_rest_normal(normal)]))
		if face:
			var lip := 1.0 - smoothstep(0.01, 0.054, p.distance_to(Vector3(0, 1.65, -0.099)))
			colors.append(Color(1, 1, 1, lip))
		else:
			var cloth := dye and p.y > 0.2 and p.y < 1.49 and (absf(p.x) < 0.23 or p.y > 0.925)
			# Keep the texture class constant within a primitive. Interpolating
			# packed class bits produces narrow bands and undefined derivatives.
			var code := 9 if dye else 1
			param.append_array(PackedFloat32Array([0.76, 0, 0, code]))
			colors.append(Color(0.18, 0.18, 0.18, 0.45 if cloth else 0.0))
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_BONES] = bones
	out[Mesh.ARRAY_WEIGHTS] = weights
	if has_tangent:
		out[Mesh.ARRAY_TANGENT] = tangents
	if not face:
		out[Mesh.ARRAY_CUSTOM0] = param
	out[Mesh.ARRAY_CUSTOM1] = rest
	out[Mesh.ARRAY_INDEX] = cut.indices
	return out
