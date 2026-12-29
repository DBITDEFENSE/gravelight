class_name MemCensus
extends RefCounted
## T-595 (the owner's performance brief of 27 December: "Profile my application and identify ... memory ...
## bottlenecks"): what a running match holds, found by walking it. From the tree's root it visits every node, every
## resource a node's properties or script variables hold and what those hold in turn (a mesh's materials, a
## material's textures), the nodes kept outside the tree in variables (the pools), and the static variables of every
## loaded script, each object once. What it can price, it prices: a texture from what the rendering device says it
## is (size, mip levels, format), a mesh from its surfaces' vertex and index counts, a sound from its data, a
## collision shape from its points, an animation from its keys, the raw arrays and the nested lists a script keeps.
## The engine does not tell a script what an object takes, so these are estimates from sizes; the engine's own
## totals are printed first to hold them against. It reads and frees nothing.
## Used by perf_marks (`-- --mem`) and probe_load (`-- --mem`); prints "[mem] ..." lines.

const TOP_GROUPS: int = 14
const TOP_ROWS: int = 24
const LIST_CAP: int = 400000   # a list longer than this is counted, not entered
const KEY_BYTES: float = 32.0   # an animation key (time, transition, a vector or a quaternion)
const VARIANT_BYTES: float = 24.0   # one element of an Array
const ENTRY_BYTES: float = 96.0   # one entry of a Dictionary (two variants and the table's share)

## Classes whose data is priced by hand (or only counted) and never read through their property list: reading
## those properties copies the data back (a mesh's `_surfaces`, a layered texture's `_images`, a scene's `_bundled`).
const NO_WALK: PackedStringArray = ["script", "owner", "multiplayer", "_surfaces", "_images", "_bundled", "image", "images", "packet_sequence",
	"buffer", "map_data", "_blend_shape_names"]

static var _seen: Dictionary = {}
static var _kinds: Dictionary = {}   # kind -> {"bytes": float, "n": int, "by": {group: [bytes, n]}, "rows": [[bytes, text]]}
static var _props: Dictionary = {}   # "<class>|<script>" -> PackedStringArray of the properties worth reading
static var _classes: Dictionary = {}   # class -> count (nodes)
static var _res_classes: Dictionary = {}   # class -> count (resources)
static var _other: Dictionary = {}   # class -> count (anything else)
static var _rd: RenderingDevice = null
static var _counts: Dictionary = {}
static var _shaders: Dictionary = {}   # a shader file's RID id -> how many shader materials draw with it
static var _mats: Dictionary = {}   # material class -> count
static var _tex_stored: Dictionary = {}   # "<format>, <mipmaps or not>, <where from>" -> [count, bytes]
static var _tex_plain: Array = [0, 0.0, 0.0]   # textures from files that are not compressed: count, bytes, bytes at 4:1 with mipmaps


## Walks and prints. `root` is the tree's root (the autoloads are under it).
static func report(root: Node) -> void:
	var t0: int = Time.get_ticks_msec()
	var mb: float = 1.0 / 1048576.0
	_seen = {}
	_kinds = {}
	_classes = {}
	_res_classes = {}
	_other = {}
	_shaders = {}
	_mats = {}
	_tex_stored = {}
	_tex_plain = [0, 0.0, 0.0]
	_counts = {"nodes": 0, "loose": 0, "resources": 0, "scripts": 0, "lists": 0}
	_rd = RenderingServer.get_rendering_device()
	print("[mem] engine: static %.0f MB (peak %.0f MB), objects %d, resources %d, nodes %d, orphan nodes %d" % [
		Performance.get_monitor(Performance.MEMORY_STATIC) * mb, Performance.get_monitor(Performance.MEMORY_STATIC_MAX) * mb,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])
	print("[mem] renderer: video %.0f MB, of it textures %.0f MB and buffers %.0f MB" % [
		float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) * mb,
		float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)) * mb,
		float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)) * mb])
	var stack: Array = [[root, "", 0]]
	for c: Dictionary in ProjectSettings.get_global_class_list():
		var path: String = str(c.get("path", ""))
		if path != "" and ResourceLoader.has_cached(path) and _ours(path):
			stack.append([ResourceLoader.load(path), "", -1])
	while not stack.is_empty():
		var e: Array = stack.pop_back()
		_visit(e[0] as Object, str(e[1]), int(e[2]), stack)
	print("[mem] walked in %.1f s: %d nodes in the tree, %d kept outside it, %d resources, %d scripts' statics" % [
		(Time.get_ticks_msec() - t0) / 1000.0, int(_counts["nodes"]), int(_counts["loose"]), int(_counts["resources"]), int(_counts["scripts"])])
	var order: Array = []
	for k: String in _kinds:
		order.append([float(_kinds[k]["bytes"]), k])
	order.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	var parts: PackedStringArray = []
	for o: Array in order:
		parts.append("%s %.0f MB in %d" % [str(o[1]), float(o[0]) * mb, int(_kinds[o[1]]["n"])])
	print("[mem] priced (estimates): " + "; ".join(parts))
	for o: Array in order:
		var kind: Dictionary = _kinds[o[1]]
		if float(kind["bytes"]) < 4.0 * 1048576.0:
			continue
		var groups: Array = []
		for g: String in kind["by"]:
			groups.append([float(kind["by"][g][0]), "%s %.0f MB in %d" % [g, float(kind["by"][g][0]) * mb, int(kind["by"][g][1])]])
		groups.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
		print("[mem] %s, %.0f MB, by where it comes from:" % [str(o[1]), float(kind["bytes"]) * mb])
		for i: int in mini(TOP_GROUPS, groups.size()):
			print("[mem]     " + str(groups[i][1]))
		var rows: Array = kind["rows"]
		rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
		print("[mem]   the largest:")
		for i: int in mini(TOP_ROWS, rows.size()):
			print("[mem]     %.1f MB %s" % [float(rows[i][0]) * mb, str(rows[i][1])])
	if not _tex_stored.is_empty():
		var stored: Array = []
		for k: String in _tex_stored:
			stored.append([float(_tex_stored[k][1]), "%d as %s" % [int(_tex_stored[k][0]), k]])
		stored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
		print("[mem] textures by how they are stored:")
		for s: Array in stored:
			print("[mem]     %.0f MB in %s" % [float(s[0]) * mb, str(s[1])])
		print("[mem] textures from files, 256 x 256 and up, that are not compressed: %d, %.0f MB. At one byte a pixel with mipmaps (how the models' own textures are stored) they would take about %.0f MB" % [
			int(_tex_plain[0]), float(_tex_plain[1]) * mb, float(_tex_plain[2]) * mb])
	# (the engine's own materials share generated shaders by their settings, which scripts cannot read: how many
	# compiled shaders a match needs is counted from the shader cache instead, tools/shader_seed)
	var mparts: PackedStringArray = []
	for k: String in _mats:
		mparts.append("%s %d" % [k, int(_mats[k])])
	print("[mem] materials: %s; the shader materials use %d different shader files" % [", ".join(mparts), _shaders.size()])
	_print_counts("nodes by class", _classes, 22)
	_print_counts("resources by class", _res_classes, 30)
	_print_counts("other objects by class", _other, 10)
	_seen = {}
	_kinds = {}
	_props = {}


static func _print_counts(what: String, counts: Dictionary, top: int) -> void:
	var rows: Array = []
	for k: String in counts:
		rows.append([int(counts[k]), k])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	var parts: PackedStringArray = []
	for i: int in mini(top, rows.size()):
		parts.append("%s %d" % [str(rows[i][1]), int(rows[i][0])])
	print("[mem] %s: %s" % [what, ", ".join(parts)])


static func _ours(path: String) -> bool:
	# the game's own scripts (the test framework's statics have getters that load things)
	return path != "" and not path.begins_with("res://addons/") and not path.contains("/tests/")


static func _add(kind: String, group: String, bytes: float, text: String) -> void:
	if not _kinds.has(kind):
		_kinds[kind] = {"bytes": 0.0, "n": 0, "by": {}, "rows": []}
	var k: Dictionary = _kinds[kind]
	k["bytes"] = float(k["bytes"]) + bytes
	k["n"] = int(k["n"]) + 1
	var by: Dictionary = k["by"]
	if not by.has(group):
		by[group] = [0.0, 0]
	by[group][0] = float(by[group][0]) + bytes
	by[group][1] = int(by[group][1]) + 1
	if bytes >= 262144.0:
		(k["rows"] as Array).append([bytes, text])


## Where a resource comes from: its file's folder (three levels), or who holds it when it was made in code.
static func _group(res: Resource, via: String) -> String:
	var path: String = res.resource_path
	if path.begins_with("res://"):
		var parts: PackedStringArray = path.substr(6).get_slice("::", 0).split("/")
		if parts.size() <= 1:
			return "(project root)"
		return "/".join(parts.slice(0, mini(3, parts.size() - 1)))
	return "made in code, held by " + (via if via != "" else "?")


static func _name(res: Resource, via: String) -> String:
	return res.resource_path if res.resource_path != "" else "(made in code, held by %s)" % (via if via != "" else "?")


static func _visit(o: Object, via: String, depth: int, stack: Array) -> void:
	if o == null or not is_instance_valid(o):
		return
	var id: int = o.get_instance_id()
	if _seen.has(id):
		return
	_seen[id] = true
	if o is Node:
		_node(o as Node, via, depth, stack)
	elif o is Script:
		_script(o as Script, stack)
	elif o is Resource:
		_counts["resources"] = int(_counts["resources"]) + 1
		_res_classes[o.get_class()] = int(_res_classes.get(o.get_class(), 0)) + 1
		_resource(o as Resource, via, stack)
	else:
		_other[o.get_class()] = int(_other.get(o.get_class(), 0)) + 1
		if o.get_script() != null and not (o is WeakRef):
			_script_vars(o, via, stack)


static func _node(n: Node, via: String, depth: int, stack: Array) -> void:
	var here: String = via
	if depth < 0:   # a node found in a variable: it is in the tree (it comes by the tree's own walk too) or kept outside it
		if n.is_inside_tree():
			_seen.erase(n.get_instance_id())
			return
		_counts["loose"] = int(_counts["loose"]) + 1
		here = via if via.ends_with(" (outside the tree)") else via + " (outside the tree)"
	else:
		_counts["nodes"] = int(_counts["nodes"]) + 1
		if depth >= 1 and depth <= 3:
			here = (via + "/" if via != "" else "") + str(n.name)
	_classes[n.get_class()] = int(_classes.get(n.get_class(), 0)) + 1
	for c: Node in n.get_children(true):
		stack.append([c, here, depth + 1 if depth >= 0 else -2])
	var s: Script = n.get_script() as Script
	if s != null:
		stack.append([s, "", -1])
	if n is AnimationMixer:
		var am: AnimationMixer = n as AnimationMixer
		for lib: StringName in am.get_animation_library_list():
			_into(am.get_animation_library(lib), here, stack, 0)
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		for i: int in mi.get_surface_override_material_count():
			_into(mi.get_surface_override_material(i), here, stack, 0)
	elif n is GPUParticles3D:
		var gp: GPUParticles3D = n as GPUParticles3D
		for i: int in gp.draw_passes:
			_into(gp.get_draw_pass_mesh(i), here, stack, 0)
	for p: String in _worth(n):
		_into(n.get(p), here, stack, 0)


static func _script(s: Script, stack: Array) -> void:
	if not (s is GDScript) or not _ours(s.resource_path):
		return
	_counts["scripts"] = int(_counts["scripts"]) + 1
	var via: String = "static of " + s.resource_path.get_file()
	for p: Dictionary in s.get_property_list():
		if int(p.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		_into(s.get(str(p.get("name", ""))), via, stack, 0)
	var base: Script = s.get_base_script()
	if base != null:
		stack.append([base, "", -1])


## The script variables of an object that is neither a node nor a resource (a plain data holder).
static func _script_vars(o: Object, via: String, stack: Array) -> void:
	var s: Script = o.get_script() as Script
	if s == null or not _ours(s.resource_path):
		return
	stack.append([s, "", -1])
	var here: String = via if via != "" else s.resource_path.get_file()
	for p: Dictionary in s.get_script_property_list():
		if int(p.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		_into(o.get(str(p.get("name", ""))), here, stack, 0)


## The properties of `o` that can hold an object, a list or a raw array: found once per class and script.
static func _worth(o: Object) -> PackedStringArray:
	var s: Script = o.get_script() as Script
	var key: String = o.get_class() + "|" + (s.resource_path if s != null else "")
	if o is ShaderMaterial:   # its parameters are properties of their own
		key = ""
	if key != "" and _props.has(key):
		return _props[key]
	var out: PackedStringArray = []
	var ours: bool = s == null or _ours(s.resource_path)
	for p: Dictionary in o.get_property_list():
		var t: int = int(p.get("type", TYPE_NIL))
		var usage: int = int(p.get("usage", 0))
		var is_var: bool = usage & PROPERTY_USAGE_SCRIPT_VARIABLE != 0
		if is_var and not ours:
			continue
		if not (t == TYPE_OBJECT or t == TYPE_ARRAY or t == TYPE_DICTIONARY or (t >= TYPE_PACKED_BYTE_ARRAY and is_var) or (t == TYPE_NIL and is_var)):
			continue
		var pname: String = str(p.get("name", ""))
		if pname in NO_WALK and not is_var:
			continue
		out.append(pname)
	if key != "":
		_props[key] = out
	return out


## A value found in a property or a variable: objects go on the stack, lists are entered, raw arrays are priced.
static func _into(v: Variant, via: String, stack: Array, depth: int) -> void:
	match typeof(v):
		TYPE_OBJECT:
			if is_instance_valid(v) and not _seen.has((v as Object).get_instance_id()):
				stack.append([v, via, -1])
		TYPE_ARRAY:
			var a: Array = v
			if a.is_empty():
				return
			_add("lists and tables in script variables", via, a.size() * VARIANT_BYTES, "a list of %d, held by %s" % [a.size(), via])
			if depth < 8 and a.size() <= LIST_CAP:
				for e: Variant in a:
					var te: int = typeof(e)
					if te == TYPE_OBJECT or te == TYPE_ARRAY or te == TYPE_DICTIONARY or te >= TYPE_PACKED_BYTE_ARRAY or te == TYPE_STRING:
						_into(e, via, stack, depth + 1)
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.is_empty():
				return
			_add("lists and tables in script variables", via, d.size() * ENTRY_BYTES, "a table of %d, held by %s" % [d.size(), via])
			if depth < 8 and d.size() <= LIST_CAP:
				for k: Variant in d:
					var tk: int = typeof(k)
					if tk == TYPE_OBJECT or tk == TYPE_STRING:
						_into(k, via, stack, depth + 1)
					var e: Variant = d[k]
					var te: int = typeof(e)
					if te == TYPE_OBJECT or te == TYPE_ARRAY or te == TYPE_DICTIONARY or te >= TYPE_PACKED_BYTE_ARRAY or te == TYPE_STRING:
						_into(e, via, stack, depth + 1)
		TYPE_STRING:
			var n: int = (v as String).length()
			if n >= 64:
				_add("lists and tables in script variables", via, n * 4.0, "a text of %d characters, held by %s" % [n, via])
		TYPE_PACKED_BYTE_ARRAY:
			_raw(via, (v as PackedByteArray).size(), 1.0)
		TYPE_PACKED_INT32_ARRAY:
			_raw(via, (v as PackedInt32Array).size(), 4.0)
		TYPE_PACKED_INT64_ARRAY:
			_raw(via, (v as PackedInt64Array).size(), 8.0)
		TYPE_PACKED_FLOAT32_ARRAY:
			_raw(via, (v as PackedFloat32Array).size(), 4.0)
		TYPE_PACKED_FLOAT64_ARRAY:
			_raw(via, (v as PackedFloat64Array).size(), 8.0)
		TYPE_PACKED_STRING_ARRAY:
			_raw(via, (v as PackedStringArray).size(), 24.0)
		TYPE_PACKED_VECTOR2_ARRAY:
			_raw(via, (v as PackedVector2Array).size(), 8.0)
		TYPE_PACKED_VECTOR3_ARRAY:
			_raw(via, (v as PackedVector3Array).size(), 12.0)
		TYPE_PACKED_COLOR_ARRAY:
			_raw(via, (v as PackedColorArray).size(), 16.0)
		TYPE_PACKED_VECTOR4_ARRAY:
			_raw(via, (v as PackedVector4Array).size(), 16.0)


static func _raw(via: String, count: int, each: float) -> void:
	if count > 0:
		_add("raw arrays in script variables", via, count * each, "%d x %d bytes, held by %s" % [count, int(each), via])


static func _resource(r: Resource, via: String, stack: Array) -> void:
	if r is Texture:
		_texture(r as Texture, via, stack)
	elif r is Mesh:
		_mesh(r as Mesh, via, stack)
	elif r is MultiMesh:
		var mm: MultiMesh = r as MultiMesh
		var each: float = (48.0 if mm.transform_format == MultiMesh.TRANSFORM_3D else 32.0) + (16.0 if mm.use_colors else 0.0) + (16.0 if mm.use_custom_data else 0.0)
		_add("multimesh buffers (video memory)", _group(r, via), mm.instance_count * each, "%d items, %s" % [mm.instance_count, _name(r, via)])
		_into(mm.mesh, via, stack, 0)
	elif r is AudioStreamWAV:
		var wav: AudioStreamWAV = r as AudioStreamWAV
		_add("sound", _group(r, via), float(wav.data.size()), "WAV %.1f s, %s" % [wav.get_length(), _name(r, via)])
	elif r is AudioStreamMP3:
		_add("sound", _group(r, via), float((r as AudioStreamMP3).data.size()), "MP3 %.1f s, %s" % [(r as AudioStreamMP3).get_length(), _name(r, via)])
	elif r is AudioStreamOggVorbis:
		var size: float = 0.0
		if r.resource_path.begins_with("res://") and FileAccess.file_exists(r.resource_path):
			var f: FileAccess = FileAccess.open(r.resource_path, FileAccess.READ)
			if f != null:
				size = float(f.get_length())
		_add("sound", _group(r, via), size, "Ogg %.1f s (the file's size), %s" % [(r as AudioStreamOggVorbis).get_length(), _name(r, via)])
	elif r is ConcavePolygonShape3D:
		var faces: int = (r as ConcavePolygonShape3D).get_faces().size()
		_add("collision shapes", _group(r, via), faces * 12.0 * 2.0, "%d triangles (its corners, and as much again for the physics engine's tree), %s" % [floori(faces / 3.0), _name(r, via)])
	elif r is ConvexPolygonShape3D:
		_add("collision shapes", _group(r, via), (r as ConvexPolygonShape3D).points.size() * 12.0 * 3.0, "")
	elif r is HeightMapShape3D:
		_add("collision shapes", _group(r, via), (r as HeightMapShape3D).map_data.size() * 4.0 * 2.0, "height map %d x %d, %s" % [(r as HeightMapShape3D).map_width, (r as HeightMapShape3D).map_depth, _name(r, via)])
	elif r is Shape3D:
		_add("collision shapes", _group(r, via), 256.0, "")
	elif r is NavigationMesh:
		var nm: NavigationMesh = r as NavigationMesh
		var verts: int = nm.get_vertices().size()
		_add("navigation meshes", _group(r, via), verts * 12.0 + nm.get_polygon_count() * 40.0, "%d vertices, %d polygons, %s" % [verts, nm.get_polygon_count(), _name(r, via)])
	elif r is Animation:
		var an: Animation = r as Animation
		var keys: int = 0
		for i: int in an.get_track_count():
			keys += an.track_get_key_count(i)
		_add("animations", _group(r, via), keys * KEY_BYTES + an.get_track_count() * 200.0, "%d tracks, %d keys, %s" % [an.get_track_count(), keys, _name(r, via)])
	elif r is Image:
		var im: Image = r as Image
		_add("images kept in main memory", _group(r, via), float(im.get_data().size()), "%d x %d, %s" % [im.get_width(), im.get_height(), _name(r, via)])
	elif r is FontFile:
		_add("fonts", _group(r, via), float((r as FontFile).data.size()), _name(r, via))
	elif r is PackedScene or r is Shader or r is VideoStream:
		pass   # counted by class
	else:
		if r is Material:
			_mats[r.get_class()] = int(_mats.get(r.get_class(), 0)) + 1
			if r is ShaderMaterial and (r as ShaderMaterial).shader != null:
				var sid: int = (r as ShaderMaterial).shader.get_rid().get_id()
				_shaders[sid] = int(_shaders.get(sid, 0)) + 1
		var s: Script = r.get_script() as Script
		if s != null:
			stack.append([s, "", -1])
		for p: String in _worth(r):
			_into(r.get(p), via, stack, 0)


static func _texture(t: Texture, via: String, stack: Array) -> void:
	if t is AtlasTexture:
		_into((t as AtlasTexture).atlas, via, stack, 0)
		return
	var w: int = 0
	var h: int = 0
	var layers: int = 1
	var mips: int = 1
	var bpp: float = 4.0
	var fname: String = "?"
	var got: bool = false
	var rid: RID = t.get_rid()
	if _rd != null and rid.is_valid():
		var rdt: RID = RenderingServer.texture_get_rd_texture(rid)
		if rdt.is_valid() and _rd.texture_is_valid(rdt):
			var f: RDTextureFormat = _rd.texture_get_format(rdt)
			w = int(f.width)
			h = int(f.height)
			layers = maxi(1, int(f.depth)) * maxi(1, int(f.array_layers))
			mips = maxi(1, int(f.mipmaps))
			var pf: Array = _rd_format(f.format)
			bpp = float(pf[0])
			fname = str(pf[1])
			got = true
	if not got:
		fname = "format not known without a rendering device"
		if t is Texture2D:
			w = (t as Texture2D).get_width()
			h = (t as Texture2D).get_height()
		elif t is TextureLayered:
			w = (t as TextureLayered).get_width()
			h = (t as TextureLayered).get_height()
			layers = (t as TextureLayered).get_layers()
		elif t is Texture3D:
			w = (t as Texture3D).get_width()
			h = (t as Texture3D).get_height()
			layers = (t as Texture3D).get_depth()
	var bytes: float = 0.0
	var mw: int = w
	var mh: int = h
	for i: int in mips:
		bytes += maxf(float(mw * mh) * bpp, 16.0 if bpp <= 1.0 else bpp)
		mw = maxi(1, mw >> 1)
		mh = maxi(1, mh >> 1)
	bytes *= float(layers)
	var kind: String = "textures (video memory)"
	if t is ViewportTexture:
		kind = "viewports' pictures (video memory)"
	elif got:
		var origin: String = "made in code"
		if t.resource_path.contains("::"):
			origin = "inside a model's or scene's file"
		elif t.resource_path != "":
			origin = "an imported file"
		var key: String = "%s, %s, %s" % [fname, "mipmaps" if mips > 1 else "no mipmaps", origin]
		var row: Array = _tex_stored.get(key, [0, 0.0])
		row[0] = int(row[0]) + 1
		row[1] = float(row[1]) + bytes
		_tex_stored[key] = row
		if fname.ends_with("(not compressed)") and t.resource_path != "" and w * h >= 65536:
			_tex_plain[0] = int(_tex_plain[0]) + 1
			_tex_plain[1] = float(_tex_plain[1]) + bytes
			_tex_plain[2] = float(_tex_plain[2]) + float(w * h * layers) * 4.0 / 3.0
	_add(kind, _group(t, via), bytes, "%d x %d%s, %s, %s, %s, %s" % [w, h, (" x %d" % layers) if layers > 1 else "", ("%d mip levels" % mips) if mips > 1 else ("no mipmaps" if got else "mipmaps not known"), fname, t.get_class(), _name(t, via)])


## [bytes per pixel, short name] of a rendering device format.
static func _rd_format(f: int) -> Array:
	match f:
		RenderingDevice.DATA_FORMAT_R8_UNORM, RenderingDevice.DATA_FORMAT_R8_SRGB:
			return [1.0, "R8"]
		RenderingDevice.DATA_FORMAT_R8G8_UNORM:
			return [2.0, "RG8"]
		RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM, RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB, RenderingDevice.DATA_FORMAT_B8G8R8A8_UNORM, RenderingDevice.DATA_FORMAT_B8G8R8A8_SRGB:
			return [4.0, "RGBA8 (not compressed)"]
		RenderingDevice.DATA_FORMAT_R16_SFLOAT, RenderingDevice.DATA_FORMAT_R16_UNORM:
			return [2.0, "R16"]
		RenderingDevice.DATA_FORMAT_R16G16_SFLOAT, RenderingDevice.DATA_FORMAT_R16G16_UNORM:
			return [4.0, "RG16"]
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, RenderingDevice.DATA_FORMAT_R16G16B16A16_UNORM:
			return [8.0, "RGBA16 (not compressed)"]
		RenderingDevice.DATA_FORMAT_R32_SFLOAT:
			return [4.0, "R32F"]
		RenderingDevice.DATA_FORMAT_R32G32_SFLOAT:
			return [8.0, "RG32F"]
		RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT:
			return [16.0, "RGBA32F (not compressed)"]
		RenderingDevice.DATA_FORMAT_E5B9G9R9_UFLOAT_PACK32, RenderingDevice.DATA_FORMAT_B10G11R11_UFLOAT_PACK32, RenderingDevice.DATA_FORMAT_A2B10G10R10_UNORM_PACK32:
			return [4.0, "HDR 32 bit"]
		RenderingDevice.DATA_FORMAT_BC1_RGB_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC1_RGB_SRGB_BLOCK, RenderingDevice.DATA_FORMAT_BC1_RGBA_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC1_RGBA_SRGB_BLOCK:
			return [0.5, "BC1"]
		RenderingDevice.DATA_FORMAT_BC2_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC2_SRGB_BLOCK, RenderingDevice.DATA_FORMAT_BC3_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC3_SRGB_BLOCK:
			return [1.0, "BC3"]
		RenderingDevice.DATA_FORMAT_BC4_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC4_SNORM_BLOCK:
			return [0.5, "BC4"]
		RenderingDevice.DATA_FORMAT_BC5_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC5_SNORM_BLOCK:
			return [1.0, "BC5"]
		RenderingDevice.DATA_FORMAT_BC6H_UFLOAT_BLOCK, RenderingDevice.DATA_FORMAT_BC6H_SFLOAT_BLOCK:
			return [1.0, "BC6H"]
		RenderingDevice.DATA_FORMAT_BC7_UNORM_BLOCK, RenderingDevice.DATA_FORMAT_BC7_SRGB_BLOCK:
			return [1.0, "BC7"]
		RenderingDevice.DATA_FORMAT_D32_SFLOAT, RenderingDevice.DATA_FORMAT_D24_UNORM_S8_UINT, RenderingDevice.DATA_FORMAT_D32_SFLOAT_S8_UINT, RenderingDevice.DATA_FORMAT_X8_D24_UNORM_PACK32:
			return [4.0, "depth"]
		RenderingDevice.DATA_FORMAT_D16_UNORM:
			return [2.0, "depth 16"]
	return [4.0, "format %d" % f]


static func _mesh(m: Mesh, via: String, stack: Array) -> void:
	var bytes: float = 0.0
	var verts: int = 0
	var indices: int = 0
	var surfaces: int = m.get_surface_count()
	for i: int in surfaces:
		_into(m.surface_get_material(i), via, stack, 0)
		if m is ArrayMesh:
			var am: ArrayMesh = m as ArrayMesh
			var v: int = am.surface_get_array_len(i)
			var ix: int = am.surface_get_array_index_len(i)
			var fmt: int = am.surface_get_format(i)
			var packed: bool = fmt & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES != 0
			var each: float = 8.0 if packed else 12.0
			if fmt & Mesh.ARRAY_FORMAT_NORMAL != 0:
				each += 4.0
			if fmt & Mesh.ARRAY_FORMAT_TANGENT != 0:
				each += 0.0 if packed else 4.0
			if fmt & Mesh.ARRAY_FORMAT_COLOR != 0:
				each += 4.0
			if fmt & Mesh.ARRAY_FORMAT_TEX_UV != 0:
				each += 4.0 if packed else 8.0
			if fmt & Mesh.ARRAY_FORMAT_TEX_UV2 != 0:
				each += 4.0 if packed else 8.0
			if fmt & Mesh.ARRAY_FORMAT_BONES != 0:
				each += 16.0
			bytes += v * each + ix * (2.0 if v <= 65536 else 4.0)
			verts += v
			indices += ix
	if m is PrimitiveMesh:
		_into((m as PrimitiveMesh).material, via, stack, 0)
	_add("meshes (video memory)", _group(m, via), bytes, "%d vertices, %d indices in %d surfaces, %s, %s" % [verts, indices, surfaces, m.get_class(), _name(m, via)])
