extends Node
## Rendered smoke. Run offscreen with --audio-driver Dummy --position -4000,-4000
## --resolution 960x540 --path . res://gravelight/tools_src/smoke_arrival.tscn


func _ready() -> void:
	ProfileSave.path = "user://_qa_arrival_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_arrival_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GameState.bot_count = 0
	Campaign.reset()
	_run.call_deferred()


func _run() -> void:
	var tree := get_tree()
	if DisplayServer.get_name() == "headless":
		push_error("smoke_arrival needs a renderer")
		tree.quit(1)
		return
	# Keep the probe under root through both scene changes.
	tree.current_scene = null
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.smoke_logs"))
	LoadingScreen.go(tree, Campaign.scene_for(&"map00_crossroads"), "map00_crossroads")
	var card := false
	var black := false
	var frames := 0
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		if LoadPump.drawing():   # T-580: a frame the loading card drew for itself in the middle of the map's build
			continue
		if tree.current_scene is LoadingScreen:
			card = true
			(tree.current_scene as LoadingScreen)._skip_min = true
			continue
		var map := tree.current_scene as MapRoot
		if map == null:
			continue
		frames += 1
		var covered := map.has_node("ArrivalFade")
		if frames > 1 and covered:
			continue
		var image := tree.root.get_texture().get_image()
		var low := 1.0
		var high := 0.0
		var sum := 0.0
		var samples := 0
		for y: int in range(4, image.get_height(), 8):
			for x: int in range(4, image.get_width(), 8):
				var value := image.get_pixel(x, y).get_luminance()
				sum += value
				low = minf(low, value)
				high = maxf(high, value)
				samples += 1
		var mean := sum / maxi(1, samples)
		if frames == 1:
			# T-580: the map is built under the loading card, which is still up above the map's black cover
			var carded: bool = is_instance_valid(LoadPump.card)
			black = covered and (carded or (mean < 0.01 and high < 0.04))
			print("[arrival] first frame covered=%s card=%s mean=%.4f max=%.4f" % [covered, carded, mean, high])
			continue
		var ready := is_instance_valid(map.player) and map.player.is_node_ready() and is_instance_valid(map.player.camera) and tree.root.get_camera_3d() == map.player.camera
		var saved := image.save_png("res://.smoke_logs/arrival.png") == OK
		var ok := card and black and ready and saved and mean > 0.015 and high - low > 0.10
		print("[arrival] RESULT %s card=%s black=%s camera=%s frame=%d mean=%.4f range=%.4f saved=%s" % ["PASS" if ok else "FAIL", card, black, ready, frames, mean, high - low, saved])
		tree.quit(0 if ok else 1)
		return
	push_error("[arrival] Timed out waiting for the scene to be revealed")
	tree.quit(1)
