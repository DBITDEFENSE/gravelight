extends Node
## Dev tool (T-635, T-636): pictures of the perk card, the perks in the HUD and the strongbox, in the running game.
##   Godot --path . --position -4000,-4000 --audio-driver Dummy res://gravelight/tools_src/shots_perma.tscn -- --out=<folder> [--what=box,card,loadout] [--tier=ashlight]
## With --write-movie the same run is a film of it (--film: no pictures, the camera moves).

var _out: String = "user://shots_perma"
var _what: PackedStringArray = ["box", "card", "loadout"]
var _gun: String = "ppsh41"
var _film: bool = false
var _cam: Camera3D
var _map: MapRoot


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--what="):
			_what = a.substr(7).split(",", false)
		elif a.begins_with("--gun="):
			_gun = a.substr(6)
		elif a == "--film":
			_film = true
	DirAccess.make_dir_recursive_absolute(_out)
	ProfileSave.path = "user://_qa_capture_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	# a profile that has played for a while: levels from 1 to the top
	ProfileSave.profile["perk_mastery"] = {"hawkeye_brandy": 12650, "twin_barrel": 6420, "ironhide_stout": 4700, "trigger_tonic": 2210, "marathon_malt": 1260,
		"second_wind": 830, "cutthroat_kirsch": 610, "packmule_porter": 330, "rocket_man": 240, "ledger_lager": 90}
	ProfileSave.profile["perma_picks"] = ["hawkeye_brandy", "twin_barrel"]
	_run.call_deferred()


func _process(_d: float) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(shot_name: String) -> void:
	if _film:
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".jpg")
	get_viewport().get_texture().get_image().save_jpg(path, 0.92)
	print("[shots_perma] ", path)


func _run() -> void:
	GameState.character_id = &"dutch"
	GameState.bot_count = 0
	GameState.bot_ai_mode = "off"
	Campaign.reset()
	PermaPerks.mode = 1 if _what.has("card") else 0
	_map = (load("res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	await _secs(7.0)
	if _what.has("card"):
		await _card()
	RoundManager.stop()
	if _map.director != null:
		_map.director.kill_all(true)
	if _what.has("loadout"):
		await _loadout()
	if _what.has("box"):
		await _box()
	print("[shots_perma] DONE")
	get_tree().quit()


func _card() -> void:
	var p: PermaPerks = PermaPerks.of(_map)
	var t: float = 0.0
	while p.card == null and t < 20.0:
		await _secs(0.1)
		t += 0.1
	await _secs(0.8)
	await _shot("card_1_open")
	var c: Node = p.card
	c.call(&"toggle", "marathon_malt")
	(c.get("_tiles")["marathon_malt"] as Control).grab_focus()
	await _secs(0.5)
	await _shot("card_2_changed")
	c.call(&"toggle", "hawkeye_brandy")
	(c.get("_tiles")["hawkeye_brandy"] as Control).grab_focus()
	await _secs(0.5)
	await _shot("card_3_top_level")
	c.call(&"take")
	await _secs(1.2)
	await _shot("hud_1_two_perks")
	for id: Variant in (GLData.table("perks")["perks"] as Dictionary).keys():
		PerkManager.grant(1, StringName(str(id)), true)
	await _secs(0.8)
	await _shot("hud_2_every_perk")


func _loadout() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var m: MenuMuster = MenuMuster.new("dutch")
	layer.add_child(m)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	await _secs(1.0)
	var row: Control = m.find_child("Perma_trigger_tonic", true, false) as Control
	if row != null:
		row.grab_focus()
	await _secs(0.6)
	await _shot("loadout_perma")
	layer.queue_free()
	await _secs(0.3)


func _aim(eye: Vector3, target: Vector3, feet: Vector3, fov: float) -> void:
	_cam.fov = fov
	_cam.global_position = eye
	_cam.look_at(target, Vector3.UP)
	_map.player.global_position = feet
	_map.player.velocity = Vector3.ZERO
	_map.player.visible = false
	_map.player.set_physics_process(false)


func _box() -> void:
	for cl: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if not (cl is LookPost):
			(cl as CanvasLayer).visible = false
	_cam = Camera3D.new()
	_cam.far = 1500.0
	_map.add_child(_cam)
	_cam.current = true
	_map.player.set_process_unhandled_input(false)
	var box: MysteryCrate = null
	CrateManager.location_index = 0
	for n: Node in get_tree().get_nodes_in_group(&"crate_spots"):
		(n as MysteryCrate).refresh()
		if (n as MysteryCrate).spot_index == 0:
			box = n as MysteryCrate
	var xf: Transform3D = box.global_transform
	var feet: Vector3 = xf * Vector3(0.0, 0.05, -2.6)
	_aim(xf * Vector3(0.95, 1.15, -1.95), xf * Vector3(0.0, 0.5, 0.0), feet, 52.0)
	await _secs(1.5)
	await _shot("box_1_shut")
	_aim(xf * Vector3(-0.3, 0.75, -1.25), xf * Vector3(0.05, 0.38, 0.0), feet, 48.0)
	await _secs(0.4)
	await _shot("box_2_close")
	for run: Array in [[_gun, "a"], ["ashlight", "w"]]:
		_aim(xf * Vector3(0.7, 1.45, -2.7), xf * Vector3(0.0, 0.95, 0.0), feet, 56.0)
		box.call("_net_open", 1, run[0])
		await _secs(0.16)
		await _shot("box_%s1_clamps" % run[1])
		await _secs(0.5)
		await _shot("box_%s2_open" % run[1])
		await _secs(0.7)
		await _shot("box_%s3_reel" % run[1])
		await _secs(2.6)
		await _shot("box_%s4_tease" % run[1])
		while box.phase != MysteryCrate.Phase.OFFERED:
			await _secs(0.02)
		await _secs(0.1)
		await _shot("box_%s5_settle" % run[1])
		await _secs(0.35)
		await _shot("box_%s6_settle2" % run[1])
		await _secs(1.2)
		await _shot("box_%s7_offer" % run[1])
		box.call("_close")
		await _secs(1.2)
		await _shot("box_%s8_shut" % run[1])
