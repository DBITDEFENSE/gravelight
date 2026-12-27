extends Node
## Rendered One Front benchmark. Pass -- low before (or high after, etc) after the scene.
## With --fixed-fps 10 each frame advances six physics ticks, so compare wall ms per
## rendered sample on the same machine, never use this as the live play FPS.
const Train := preload("res://gravelight/world/front_train.gd")
var map: MapRoot
var args := OS.get_cmdline_user_args()
var failed := false

func _ready() -> void:
	ProfileSave.path = "user://_qa_war.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_war.cfg"
	GLSettings.values.bot_local_ai = false
	GLSettings.set_preset(args[0] if args.size() else "low")
	var baseline := args.size() > 1 and args[1] == "before"
	GLSettings.values.far_battles = "off" if baseline else "full"
	Campaign.reset()
	GameState.bot_count = 0
	Net.match_seed = 1944
	_run.call_deferred()

func _run() -> void:
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	Engine.max_fps = 0
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await get_tree().create_timer(2.0).timeout
	map.get_node("Gameplay/InnOpening").cancel()
	(map.get_node("Gameplay/Door_Front") as BuyDoor).open()
	Economy.grant_raw(map.player.player_id, 50000)
	if not (args.size() > 1 and args[1] == "before"):
		var sites := map.get_node_or_null("FrontWar/FarBattles")
		if sites == null or sites.get_child_count() != GLData.load_json("res://data/gravelight/front_war.json").far_battles.sites.size():
			print("[route] FAIL missing sites")
			get_tree().quit(1)
			return
	await _ride(map.get_node("FrontExpress"), 4, 0)   # T-584: four legs round the ring
	await _ride(map.get_node("FrontCoastLine"), 1, 1)
	print("[route] ", args, " RESULT FAIL" if failed else " RESULT PASS")
	get_tree().quit(int(failed))

func _ride(train: Train, legs: int, destination: int) -> void:
	var p := map.player
	p.global_position = train.platforms[0] + Vector3.UP * 0.08
	p.velocity = Vector3.ZERO
	await get_tree().create_timer(0.3).timeout
	p.use_interactable(train.terminals[0])
	var samples: Array[float] = []
	var leg := -1
	var active := false
	var left := 230.0
	var prev := Time.get_ticks_usec()
	var taken := false
	var express := legs > 1
	while train.state in [&"boarding", &"ride", &"dwell"] and left > 0.0:
		await get_tree().process_frame
		left -= get_process_delta_time()
		var now := Time.get_ticks_usec()
		if active and train.state == &"ride":
			samples.append((now - prev) * 0.001)
		prev = now
		active = train.state == &"ride"
		if not active:
			continue
		if leg != train.dock:
			leg = train.dock
			legs -= 1
			taken = false
		if p.carry != train:
			failed = true
		var u := train.elapsed / train.seconds()
		p.rotation.y = [PI, -PI/2, PI/2, -PI/2][leg] if express else -PI/2
		p.set_look_pitch(-0.22 if express else -0.58)
		if not taken and u > 0.45 and args.size() > 1 and args[0] == "high" and DisplayServer.get_name() != "headless":
			taken = true
			await RenderingServer.frame_post_draw
			var file := "res://.smoke_logs/u48/%s-%s%d.png" % [args[1], train.name, leg]
			get_viewport().get_texture().get_image().save_png(file)
			prev = Time.get_ticks_usec()
	if samples.is_empty() or train.dock != destination or legs != 0 or left <= 0.0:
		print("[route] FAIL ", train.name, train.state, train.dock, legs)
		failed = true
	else:
		samples.sort()
		print("[route] %s %s n=%d median=%.2f p95=%.2f" % [GLSettings.values.graphics_preset, train.name, samples.size(),samples[samples.size()/2], samples[int(samples.size()*0.95)]])
	await get_tree().create_timer(2.0).timeout
