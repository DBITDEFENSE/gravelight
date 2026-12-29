extends "res://gravelight/tools_src/film_town.gd"
## T-609: what flickers in the town. Writes to .smoke_logs/flicker:
##   tris.bin / tris.json   every still triangle drawn round the town (tools/flicker/coplanar.py finds the ones that share a plane)
##   toggles.txt            whatever switches itself on and off while the eye walks through
##   <view>_NN.jpg          a view held but for a hair's sway (tools/flicker/shimmer.py finds the pixels that flash)
## In a window, never headless:
##   godot --fixed-fps 60 --resolution 1920x1080 --audio-driver Dummy --path . res://gravelight/tools_src/probe_flicker.tscn -- --front [--only=tris,walk,views]

const OUT := "res://.smoke_logs/flicker/"
const BOX := AABB(Vector3(-46, -1, 14), Vector3(106, 24, 136))

var _was: Dictionary = {}
var _flips: Dictionary = {}


func _go() -> void:
	tag = "flicker"
	Engine.max_fps = 0   # (a window off the screen waits on the display otherwise)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(90)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	_town = _map.get_node("InnTown") as InnTown
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_tree().root.canvas_cull_mask = FILM_LAYER
	_put_marks_away()
	RoundManager.stop()
	_dir.kill_all()
	var w: Weather = Weather.of(_map)
	if w != null:
		w.hold("clear")
	_eye = Camera3D.new()
	_eye.fov = 75.0
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	_map.add_child(_eye)
	var vp: Viewport = get_viewport()
	print("[flicker] taa %s msaa %s fxaa %s scale %s mode %s occlusion %s" % [vp.use_taa, vp.msaa_3d, vp.screen_space_aa, vp.scaling_3d_scale, vp.scaling_3d_mode, vp.use_occlusion_culling])
	var only: String = _arg("only", "tris,views,occl,walk")
	if "tris" in only:
		_dump()
	if "views" in only:
		await _views()
	if "occl" in only:
		await _occlusion()
	if "walk" in only:
		await _walk_through()
	_finish()


func _dump() -> void:
	var f: FileAccess = FileAccess.open(OUT + "tris.bin", FileAccess.WRITE)
	var rows: Array = []
	var at: int = 0
	for n: Node in _map.find_children("*", "GeometryInstance3D", true, false):
		var g: GeometryInstance3D = n as GeometryInstance3D
		if not g.is_visible_in_tree() or g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or _p.is_ancestor_of(g):
			continue
		var mesh: Mesh = null
		var xfs: Array[Transform3D] = []
		if g is MeshInstance3D and (g as MeshInstance3D).skin == null:
			mesh = (g as MeshInstance3D).mesh
			xfs = [g.global_transform]
		elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
			mesh = (g as MultiMeshInstance3D).multimesh.mesh
			for i: int in (g as MultiMeshInstance3D).multimesh.instance_count:
				xfs.append(g.global_transform * (g as MultiMeshInstance3D).multimesh.get_instance_transform(i))
		if mesh == null:
			continue
		for xf: Transform3D in xfs:
			if not BOX.intersects(xf * mesh.get_aabb()):
				continue
			for s: int in mesh.get_surface_count():
				if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var a: Array = mesh.surface_get_arrays(s)
				var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
				var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				var flat: PackedFloat32Array = PackedFloat32Array()
				var count: int = ix.size() if not ix.is_empty() else v.size()
				for k: int in range(0, count - 2, 3):
					var p0: Vector3 = xf * v[ix[k] if not ix.is_empty() else k]
					var p1: Vector3 = xf * v[ix[k + 1] if not ix.is_empty() else k + 1]
					var p2: Vector3 = xf * v[ix[k + 2] if not ix.is_empty() else k + 2]
					if not (BOX.has_point(p0) or BOX.has_point(p1) or BOX.has_point(p2) or BOX.intersects(AABB(p0, Vector3.ZERO).expand(p1).expand(p2))):
						continue
					flat.append_array([p0.x, p0.y, p0.z, p1.x, p1.y, p1.z, p2.x, p2.y, p2.z])
				if flat.is_empty():
					continue
				f.store_buffer(flat.to_byte_array())
				var m: Material = g.material_override
				if m == null and g is MeshInstance3D:
					m = (g as MeshInstance3D).get_active_material(s)
				elif m == null:
					m = mesh.surface_get_material(s)
				rows.append([at, flat.size() / 9, str(_map.get_path_to(g)), "%s|%s" % [m.resource_name if m != null else "-", m.get_instance_id() if m != null else 0], g.visibility_range_begin, g.visibility_range_end])
				at += flat.size() / 9
	f.close()
	var j: FileAccess = FileAccess.open(OUT + "tris.json", FileAccess.WRITE)
	j.store_string(JSON.stringify(rows))
	j.close()
	print("[flicker] %d triangles in %d pieces" % [at, rows.size()])


## The player walks a round of the town; every drawn thing that turns on or off is counted, by who it is.
func _walk_through() -> void:
	var path: Array[Vector3] = [Vector3(18, 1.7, 46), Vector3(18, 1.7, 62), Vector3(14, 1.7, 94.0), Vector3(14, 1.7, 114.0), Vector3(-8, 1.7, 114.0), Vector3(-10.7, 1.7, 96.0), Vector3(-10.7, 1.7, 66), Vector3(14, 1.7, 68), Vector3(22, 1.7, 102.0), Vector3(20, 1.7, 116.0), Vector3(16, 1.7, 96.0), Vector3(18, 1.7, 46)]
	var things: Array[Node] = _map.find_children("*", "VisualInstance3D", true, false).filter(func(n: Node) -> bool:
		return (n is Light3D and not n is DirectionalLight3D and BOX.has_point((n as Node3D).global_position)) or (n is GeometryInstance3D and BOX.intersects((n as VisualInstance3D).global_transform * (n as VisualInstance3D).get_aabb())))
	print("[flicker] walk: %d things" % things.size())
	var t: int = 0
	for i: int in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var n: int = ceili(a.distance_to(b) / 4.5 * 30.0)
		for k: int in n:
			var at: Vector3 = a.lerp(b, float(k) / float(n))
			_p.global_position = at - Vector3.UP * 1.6
			_p.velocity = Vector3.ZERO
			_eye.global_position = at
			_eye.look_at(at + (b - a).normalized().rotated(Vector3.UP, 1.1 * sin(float(t) * 0.02)))
			_eye.make_current()
			await get_tree().process_frame
			_note(things, t)
			t += 1
	var rows: Array = []
	for id: String in _flips:
		if (_flips[id] as Array).size() >= 3:
			rows.append([(_flips[id] as Array).size(), id, (_flips[id] as Array).slice(0, 12)])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	var f: FileAccess = FileAccess.open(OUT + "toggles.txt", FileAccess.WRITE)
	for r: Array in rows:
		f.store_line("%d  %s  %s" % [r[0], r[1], str(r[2])])
	f.close()
	print("[flicker] walk: %d frames, %d things flipped 3 times or more" % [t, rows.size()])


func _note(things: Array[Node], t: int) -> void:
	for n: Node in things:
		if not is_instance_valid(n) or not n.is_inside_tree():
			continue
		var v: VisualInstance3D = n as VisualInstance3D
		var s: int = int(v.is_visible_in_tree())
		if v is Light3D:
			s += 2 * int((v as Light3D).shadow_enabled) + 4 * int((v as Light3D).light_energy < 0.02)
		else:
			s += 8 * int((v as GeometryInstance3D).cast_shadow)
		var id: int = v.get_instance_id()
		if _was.get(id, s) != s:
			var key: String = str(_map.get_path_to(v))
			if not _flips.has(key):
				_flips[key] = []
			(_flips[key] as Array).append("%d:%d" % [t, s])
		_was[id] = s


## The same frame with and without occlusion culling: whatever differs was culled though it can be seen.
func _occlusion() -> void:
	var vp: Viewport = get_viewport()
	var ow: Node = _map.get_node_or_null("OcclusionWalls")
	var had: bool = vp.use_occlusion_culling
	var taa: bool = vp.use_taa
	if ow != null:
		ow.set_process(false)
	vp.use_taa = false
	var n: int = 0
	var spots: Array[Vector3] = [Vector3(18, 1.7, 46), Vector3(18, 1.7, 60), Vector3(14, 1.7, 70), Vector3(14, 1.7, 100.0), Vector3(14, 1.7, 114.0), Vector3(-8, 1.7, 113.0), Vector3(-10.7, 1.7, 96.0), Vector3(-10.7, 1.7, 66), Vector3(26, 1.7, 70), Vector3(27, 1.7, 95.0), Vector3(27, 1.7, 107.0), Vector3(-2, 1.7, 102.0), Vector3(32, 1.7, 27), Vector3(-4, 1.7, 56)]
	for at: Vector3 in spots:
		_p.global_position = at - Vector3.UP * 1.6
		_p.velocity = Vector3.ZERO
		for q: int in 4:
			await _up(at, at + Vector3(0, 0.06, 1).rotated(Vector3.UP, TAU * float(q) / 4.0 + 0.3))
			get_tree().paused = true
			var shots: Array[Image] = []
			for on: bool in [true, false, false]:
				vp.use_occlusion_culling = on
				for i: int in 3:
					await RenderingServer.frame_post_draw
				shots.append(vp.get_texture().get_image())
			get_tree().paused = false
			var gone: int = _differ(shots[0], shots[1])
			var still: int = _differ(shots[1], shots[2])
			if gone > still * 2 + 40:
				n += 1
				print("[flicker] occlusion hides something seen from %s turn %d: %d (%d)" % [at, q, gone, still])
				shots[0].save_jpg(OUT + "occ_%02d_on.jpg" % n)
				shots[1].save_jpg(OUT + "occ_%02d_off.jpg" % n)
	vp.use_occlusion_culling = had
	vp.use_taa = taa
	if ow != null:
		ow.set_process(true)
	print("[flicker] occlusion: %d of %d views lose something" % [n, spots.size() * 4])


## How many of every ninth pixel differ by more than a shade.
static func _differ(a: Image, b: Image) -> int:
	var n: int = 0
	for y: int in range(0, a.get_height(), 6):
		for x: int in range(0, a.get_width(), 6):
			var c: Color = a.get_pixel(x, y)
			var d: Color = b.get_pixel(x, y)
			if absf(c.r - d.r) + absf(c.g - d.g) + absf(c.b - d.b) > 0.09:
				n += 1
	return n


## Views held but for a hair's sway: what is still shows still, what fights flashes.
func _views() -> void:
	var views: Dictionary = {
		"yard": [Vector3(18.0, 1.7, 50.0), Vector3(15.0, 2.4, 106.0)], "gate": [Vector3(14.5, 1.7, 66.0), Vector3(9.0, 3.0, 106.0)], "square": [Vector3(20.4, 1.7, 113.0), Vector3(6.0, 2.6, 96.0)],
		"hall": [Vector3(9.0, 1.7, 108.0), Vector3(-2.5, 3.6, 102.0)], "shops": [Vector3(17.0, 1.7, 101.0), Vector3(28.0, 2.6, 101.0)], "station": [Vector3(15.0, 1.7, 110.0), Vector3(14.0, 4.0, 126.0)],
		"west": [Vector3(-10.7, 1.7, 74.0), Vector3(-12.6, 3.0, 116.0)], "back": [Vector3(14.0, 1.7, 116.0), Vector3(16.0, 3.0, 50.0)], "barn": [Vector3(20.0, 1.7, 40.0), Vector3(38.0, 3.5, 26.0)],
		"bank": [Vector3(20.0, 1.7, 52.0), Vector3(4.0, 3.0, 50.0)], "store_in": [Vector3(26.0, 1.7, 94.5), Vector3(31.0, 1.6, 95.5)]}
	for v: String in views:
		var a: Vector3 = views[v][0]
		var look: Vector3 = views[v][1]
		_p.global_position = a - Vector3.UP * 1.6
		_p.velocity = Vector3.ZERO
		await _up(a, look)
		await _frames(30)
		for i: int in 24:
			_eye.global_position = a + Vector3(0.0009 * float(i % 3), 0.0007 * float(i % 2), 0.0011 * float(i % 5))
			_eye.reset_physics_interpolation()
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg(OUT + "%s_%02d.jpg" % [v, i], 0.98)
	print("[flicker] views done")
