extends Node
## Pictures of the Hollow Theater in the running game (T-639 on), window off the screen:
##   Godot --path . --position -4000,-4000 --audio-driver Dummy res://gravelight/tools_src/shots_theater.tscn -- --out=<folder>
##     [--only=lobby,stage] [--dark] (the house board not thrown) [--plan] (two cut plans from above instead) [--preset=high] [--hud] [--front] (on One Front)
## name: [eye, looks at, fov], the house's frame.
const VIEWS := {
	"01_tally_door": [Vector3(44.5, -8.4, 18.2), Vector3(36, -8.7, 18), 72],
	"02_tunnel_a": [Vector3(35.9, -8.3, 20.5), Vector3(30, -10.0, 26.4), 78],
	"03_tunnel_steps": [Vector3(32.0, -8.4, 26), Vector3(18, -16.6, 26), 74],
	"04_catacombs": [Vector3(14.6, -16.3, 27.6), Vector3(-6, -16.6, 19), 80],
	"05_trap_room": [Vector3(-3.4, -16.3, 27.2), Vector3(-10.5, -16.9, 18), 76],
	"06_furnace_chairs": [Vector3(-4.6, -16.1, 29.0), Vector3(-7.6, -17.0, 35), 76],
	"07_stage_house": [Vector3(4.5, -11.6, 27.2), Vector3(-1.0, -10.4, -10), 82],
	"08_stage": [Vector3(-10.5, -11.9, 15.6), Vector3(5.5, -10.6, 27), 82],
	"09_auditorium": [Vector3(0.6, -11.9, -24.2), Vector3(0, -9.9, 14), 76],
	"10_dome": [Vector3(-9.5, -12.5, 7.4), Vector3(7.4, -7.0, -9.5), 84],
	"11_from_the_pit": [Vector3(2.8, -12.9, 12.0), Vector3(-2.0, -8.9, -24), 82],
	"12_balcony": [Vector3(-14.6, -7.4, -23.6), Vector3(5, -10.0, 10), 78],
	"13_booth": [Vector3(4.2, -7.4, -24.9), Vector3(-3, -8.2, -21), 84],
	"14_foyer": [Vector3(0, -11.9, -49.0), Vector3(0, -10.2, -32), 82],
	"15_foyer_above": [Vector3(-16.4, -7.3, -32.4), Vector3(8, -10.6, -45), 82],
	"16_lobby": [Vector3(0.3, -11.9, -50.9), Vector3(0, -11.4, -62), 84],
	"17_west_gallery": [Vector3(-22, -11.9, 12.6), Vector3(-22, -11.0, -20), 76],
	"18_workshop": [Vector3(-18.9, -11.9, 15.2), Vector3(-27.5, -12.5, 26), 82],
	"19_stage_door_hall": [Vector3(19.4, -11.8, -19.4), Vector3(27, -11.0, -31), 84],
	"20_dressing_room": [Vector3(21.8, -12.0, -12.4), Vector3(28, -12.5, -17), 82],
	"21_power_room": [Vector3(19.3, -11.8, 18.6), Vector3(28.6, -12.4, 8.6), 80],
	"22_old_tunnel": [Vector3(-18.6, -16.3, 27.2), Vector3(-18.55, -9.4, 44.5), 76],
	"24_tunnel_top": [Vector3(-18.9, -11.0, 39.0), Vector3(-18.5, -8.9, 45), 78],
	"25_sheeted_row": [Vector3(3.4, -16.3, 31.6), Vector3(7.2, -17.0, 35.4), 72],
	"26_foyer_sofa": [Vector3(-12.2, -12.0, -43.6), Vector3(-17.8, -12.2, -40.2), 74],
	"27_portrait": [Vector3(-23.4, -11.9, -5.8), Vector3(-26, -11.0, -8.6), 62],
	"28_from_the_throne": [Vector3(0.0, -11.3, 20.5), Vector3(0, -10.2, -20), 84],
	"23_galleries_door": [Vector3(-16.4, -8.4, 50.6), Vector3(-18.6, -8.7, 45), 72],
}
var _out: String = "user://shots_theater"
var _only: PackedStringArray = []
var _dark: bool = false
var _hud: bool = false
var _front: bool = false
var _plan: bool = false
var _preset: String = "high"
var map: MapRoot
var cam: Camera3D


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.substr(6)
		elif a.begins_with("--only="): _only = a.substr(7).split(",")
		elif a.begins_with("--preset="): _preset = a.substr(9)
		elif a == "--dark": _dark = true
		elif a == "--hud": _hud = true
		elif a == "--front": _front = true
		elif a == "--plan": _plan = true
	ProfileSave.path = "user://_qa_theater_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_theater_settings.cfg"
	GLSettings.values["film_grain"] = false
	GLSettings.set_preset(_preset)
	GameState.bot_count = 0
	Campaign.reset()
	_run.call_deferred()


func _secs(s: float) -> void:
	var t: float = 0.0
	while t < s:
		await get_tree().process_frame
		t += minf(get_process_delta_time(), 0.1)


func _run() -> void:
	PermaPerks.mode = 0
	map = (load("res://gravelight/maps/front_inn.tscn" if _front else "res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _secs(3.0)
	if map.has_node("Gameplay/InnOpening"):
		map.get_node("Gameplay/InnOpening").call("cancel")
	var h: HollowTheater = map.get_node_or_null("HollowTheater") as HollowTheater
	if h == null:
		print("[shots_theater] no theatre")
		get_tree().quit(1)
		return
	for z: StringName in HollowTheater.ZONES + [&"GALLERIES"]:
		GameState.open_zone(z)
	if not _dark:
		GameState.power_on = true
		GLBus.power_activated.emit()
		GameState.set_flag(StringName(str(h.cfg["power"]["flag"])))
	for d: BuyDoor in h.doors.values():
		if not str(d.door_id) in ["hollow_main", "hollow_back"]:
			d.open()
	if not _hud:
		for cl: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
			if not (cl is LookPost):
				(cl as CanvasLayer).visible = false
	var p: Player = map.player
	p.set_physics_process(false)
	p.visible = false
	cam = Camera3D.new()
	cam.far = 1500.0
	cam.cull_mask &= ~(1 << 19)
	map.add_child(cam)
	cam.current = true
	DirAccess.make_dir_recursive_absolute(_out)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if _plan:
		await _plans(h, p)
		get_tree().quit()
		return
	var first: bool = true
	for nm: String in VIEWS:
		if not _only.is_empty() and not _only.has(nm) and not _only.has(nm.substr(3)):
			continue
		var v: Array = VIEWS[nm]
		p.global_position = h.global_position + (v[0] as Vector3) - Vector3(0, 1.6, 0)
		cam.fov = float(v[2])
		cam.global_position = h.global_position + (v[0] as Vector3)
		cam.look_at(h.global_position + (v[1] as Vector3), Vector3.UP)
		for cl2: Node in get_tree().root.find_children("*", "WorldMarks", true, false):
			(cl2 as Node3D).visible = false
		await _secs(9.0 if first else 1.3)
		first = false
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		var path: String = "%s/%s%s.jpg" % [_out, nm, "_dark" if _dark else ""]
		img.save_jpg(path, 0.9)
		print("[shots_theater] %s  %d draws, %.1f M tris, %.1f ms gpu, %.1f ms cpu, room %s" % [path.get_file(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()),
			RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()), h.eye_room])
	print("[shots_theater] DONE")
	get_tree().quit()


## The district from straight above, its ceilings cut off: the theatre's floor, then the tunnels and the catacombs.
func _plans(h: HollowTheater, p: Player) -> void:
	p.global_position = h.global_position + Vector3(0, -12, 0)
	cam.global_position = h.global_position + Vector3(0, -11.0, 0)
	await _secs(6.0)
	h.set_process(false)
	for r: Node3D in h.rooms.values():
		r.visible = true
	h.lights.rooms_changed()
	for l: Node in h.find_children("*", "Light3D", true, false):
		(l as Light3D).visible = true
		(l as Light3D).distance_fade_enabled = false
		(l as Light3D).shadow_enabled = false
	for v: Node in map.find_children("*", "VisualInstance3D", true, false):   # the theatre alone, over nothing
		if not h.is_ancestor_of(v):
			(v as VisualInstance3D).visible = false
	get_viewport().use_occlusion_culling = false
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.near = 0.01
	cam.far = 30.0
	cam.rotation = Vector3(-PI * 0.5, PI * 0.5, 0)   # the lobby on the left, the stage on the right
	for pl: Array in [["plan_floor", -10.6, 72.0, Vector2(4, -9)], ["plan_under", -14.7, 72.0, Vector2(4, -9)], ["plan_tunnels", -8.2, 72.0, Vector2(4, -9)]]:
		cam.size = float(pl[2])   # metres, top to bottom
		cam.global_position = h.global_position + Vector3((pl[3] as Vector2).x, float(pl[1]), (pl[3] as Vector2).y)
		for cl: Node in get_tree().root.find_children("*", "WorldMarks", true, false):
			(cl as Node3D).visible = false
		await _secs(2.0)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [_out, pl[0]], 0.92)
		print("[shots_theater] ", pl[0])
