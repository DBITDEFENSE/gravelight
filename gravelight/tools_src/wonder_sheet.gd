extends Node3D
## Blueprint sheets of the wonder weapons (T-646): each one from the left, the right, above, the front and the back at
## one scale on white, without hands, as the reference their new models are made from.
##   Godot --path . --position -4000,-4000 --audio-driver Dummy res://gravelight/tools_src/wonder_sheet.tscn -- --out=<folder>
##     [--only=ashlight,undertow] [--hide=Mag,Glow] (parts left out) [--up] (the Crucible version) [--solid] (glass, fluid and light left out: the game keeps its own)
const IDS: Array[StringName] = [&"ashlight", &"totenglocke", &"elmsfeuer", &"lodestone", &"undertow", &"moon_sickle", &"suncatcher"]
const SIZE: Vector2i = Vector2i(3840, 2160)
## name: [camera direction from the gun, up, centre on the sheet (shares of it)]
const VIEWS: Array = [["left", Vector3(-1, 0, 0), Vector3.UP, Vector2(0.25, 0.27)], ["right", Vector3(1, 0, 0), Vector3.UP, Vector2(0.75, 0.27)],
	["top", Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector2(0.25, 0.77)], ["front", Vector3(0, 0, -1), Vector3.UP, Vector2(0.625, 0.77)], ["back", Vector3(0, 0, 1), Vector3.UP, Vector2(0.875, 0.77)]]
var _out: String = "user://wonder_sheet"
var _only: PackedStringArray = []
var _hide: PackedStringArray = []
var _up: bool = false
var _solid: bool = false


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.substr(6)
		elif a.begins_with("--only="): _only = a.substr(7).split(",")
		elif a.begins_with("--hide="): _hide = a.substr(7).split(",")
		elif a == "--up": _up = true
		elif a == "--solid": _solid = true
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _run() -> void:
	var vp: SubViewport = SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.WHITE
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.95, 0.97, 1.0)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	vp.add_child(we)
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.01
	cam.far = 6.0
	vp.add_child(cam)
	for s: Array in [[Vector3(-35, 30, 0), 1.3], [Vector3(-30, -140, 0), 0.9], [Vector3(40, 60, 0), 0.4]]:
		var l: DirectionalLight3D = DirectionalLight3D.new()
		l.rotation_degrees = s[0]
		l.light_energy = float(s[1])
		cam.add_child(l)
	var notes: Dictionary = {}
	for id: StringName in IDS:
		if not _only.is_empty() and not _only.has(String(id)):
			continue
		var gun: Node3D = WeaponModels.build(id, _up)
		vp.add_child(gun)
		for p: String in _hide:
			var n: Node3D = gun.find_child(p, true, false) as Node3D
			if n != null:
				n.visible = false
		if _solid:
			_strip(gun)
		await get_tree().process_frame
		var box: AABB = _bounds(gun)
		# metres a pixel: the longest side takes 0.47 of the sheet's width
		var mpp: float = maxf(box.size.z / (SIZE.x * 0.47), maxf(box.size.y / (SIZE.y * 0.46), maxf(box.size.x / (SIZE.x * 0.235), box.size.x / (SIZE.y * 0.42))))
		var sheet: Image = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
		sheet.fill(Color.WHITE)
		for v: Array in VIEWS:
			var dir: Vector3 = v[1]
			var w: float = box.size.z if absf(dir.z) < 0.5 else box.size.x
			var h: float = box.size.x if absf(dir.y) > 0.5 else box.size.y
			var px: Vector2i = Vector2i(ceili(w / mpp) + 24, ceili(h / mpp) + 24)
			vp.size = px
			cam.size = px.y * mpp
			cam.global_position = box.get_center() + dir * 2.5
			cam.look_at(box.get_center(), v[2])
			for i: int in 4:
				await RenderingServer.frame_post_draw
			var img: Image = vp.get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			var at: Vector2i = Vector2i(Vector2(SIZE) * (v[3] as Vector2)) - px / 2
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, px), at)
			notes["%s/%s" % [id, v[0]]] = [at.x, at.y, px.x, px.y, mpp]
		sheet.save_png(_out.path_join("%s.png" % id))
		notes[String(id)] = {"min": [box.position.x, box.position.y, box.position.z], "max": [box.end.x, box.end.y, box.end.z]}
		print("[wonder_sheet] ", id, " ", box)
		gun.free()
	var f: FileAccess = FileAccess.open(_out.path_join("sheets.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(notes, " "))
	f.close()
	get_tree().quit()


func _bounds(root: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## Surfaces of glass, fluid or light become nothing.
func _strip(root: Node3D) -> void:
	var gone: ShaderMaterial = ShaderMaterial.new()
	gone.shader = Shader.new()
	gone.shader.code = "shader_type spatial; render_mode unshaded; void fragment(){ discard; }"
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null:
			continue
		if mi.material_override != null:
			if _lit(mi.material_override):
				mi.visible = false
			continue
		var all: bool = true
		for i: int in mi.mesh.get_surface_count():
			if _lit(mi.get_active_material(i)):
				mi.set_surface_override_material(i, gone)
			else:
				all = false
		if all:
			mi.visible = false


func _lit(m: Material) -> bool:
	if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		var f: String = (m as ShaderMaterial).shader.resource_path.get_file()
		return f.contains("glass") or f.contains("glow") or f.contains("fluid")
	var b: BaseMaterial3D = m as BaseMaterial3D
	return b != null and (b.emission_enabled or b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)
