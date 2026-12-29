extends Node
## godot --audio-driver Dummy --fixed-fps 60 --position -4000,-4000 --resolution 1280x720 --path . res://gravelight/tools_src/smoke_body_view.tscn

var p: Player
var rig: PersonRig
var suit: MeshInstance3D
var failures := 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_body_view_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_body_view_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	# Use a known reference even when the local profile already uses the maximum.
	GLSettings.values["fov"] = 80.0
	Campaign.reset()
	GameState.bot_count = 0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.smoke_logs"))
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
	print("[body] %s %s" % ["PASS" if ok else "FAIL", what])


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _tap(action: StringName) -> void:
	Input.action_press(action)
	await _ticks(2)
	Input.action_release(action)


func _capture(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "res://.smoke_logs/body_%s.png" % label
		_check(get_tree().root.get_texture().get_image().save_png(path) == OK, path)
	_check(p.camera == get_viewport().get_camera_3d(), label + " uses local first-person camera")
	if label == "forward":
		return
	_check(suit.is_visible_in_tree() and (suit.layers & p.camera.cull_mask) != 0, label + " suit visible")
	var sk := rig.skeleton
	var soles := PackedFloat32Array()
	for side: String in ["Left", "Right"]:
		var ankle := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side + "Foot"))
		var heel := ankle * Vector3(0, -0.07, 0.03)
		var toe := ankle * Vector3(0, -0.06, -0.15)
		soles.append(minf(heel.y, toe.y) - p.global_position.y)
		if label == "stand":
			_check(p.camera.is_position_in_frustum(toe), side + " toe in view")
	print("[body] %s pitch=%.1f fov=%.1f sole offsets=%s" % [label, p.head.rotation_degrees.x, p.camera.fov, str(soles)])
	if label in ["stand", "crouch"]:
		_check(absf(minf(soles[0], soles[1])) < 0.05, label + " feet planted")


func _run() -> void:
	var tree := get_tree()
	var map := (load("res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate() as MapRoot
	tree.root.add_child(map)
	tree.current_scene = map
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await tree.create_timer(1.5).timeout
	RoundManager.stop()
	GameState.god_mode = true
	GameState.input_blocked = false
	p = map.player
	p.set_smooth_view(false)
	p.set_process_unhandled_input(false)
	var body := p.get_node_or_null("FirstPersonBody")
	# Player skips the visual rig on headless servers. Exercise it explicitly
	# in that environment while still testing normal startup in a window.
	if body == null and DisplayServer.get_name() == "headless":
		body = preload("res://gravelight/player/first_person_body.gd").new()
		body.name = "FirstPersonBody"
		p.add_child(body)
	if body != null:
		rig = body.get("rig") as PersonRig
		suit = body.get("suit") as MeshInstance3D
	_check(rig != null and rig.skeleton != null and rig.body != null and suit != null and suit.mesh != null, "local body and skeleton initialized")
	if failures > 0:
		tree.quit(1)
		return
	_check(rig.body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "complete body only casts shadows")
	for id: String in ["dutch", "peg", "deacon", "wren"]:
		var full := PeopleBodies.mesh(id, false, "")
		_check(full != null and full.has_meta("first_person_mesh"), "local uniform for " + id)
	p.set_look_pitch(0.0)
	await _ticks(5)
	await _capture("forward")
	p.set_look_pitch(deg_to_rad(-88.0))
	await _ticks(12)
	await _capture("stand")
	_check(absf(p.camera.fov - 80.0) < 0.1, "rendered standard view at 80 degrees")
	# The movement tick rewrites camera.fov. Exercise the real settings path
	# and check the value that actually reached the renderer.
	var standard := GLSettings.get_f("fov")
	GLSettings.values["fov"] = 110.0
	await _ticks(42)
	await _capture("wide")
	_check(absf(p.camera.fov - 110.0) < 0.1, "rendered wide view at 110 degrees")
	GLSettings.values["fov"] = standard
	await _ticks(42)
	_check(absf(p.camera.fov - standard) < 0.1, "returned to original field of view")
	await _tap(&"crouch")
	await _ticks(18)
	_check(p.crouching, "crouched")
	await _capture("crouch")
	await _tap(&"crouch")
	await _ticks(18)
	await _tap(&"jump")
	await _ticks(9)
	_check(not p.is_on_floor(), "airborne")
	await _capture("jump")
	await _ticks(50)
	Input.action_press(&"move_forward")
	await _ticks(17)
	_check(p.velocity.length() > 0.5, "walking")
	await _capture("walk")
	Input.action_press(&"sprint")
	await _ticks(16)
	_check(p.sprinting, "sprinting")
	await _capture("sprint")
	Input.action_release(&"move_forward")
	Input.action_release(&"sprint")
	GameState.open_zone(&"YARD")
	var ladder := map.find_child("TowerLadder_Foot", true, false) as LadderClimb
	_check(ladder != null, "tower ladder found")
	if ladder != null:
		p.global_position = ladder.global_position + Vector3.UP * 0.05
		p.velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		await _ticks(6)
		var mid := ladder.ride_seconds(p.global_position.y) * 0.5
		ladder.climb(p)
		await tree.create_timer(mid).timeout
		_check(p.carry == ladder and ladder.is_climbing(p), "climbing")
		await _capture("ladder")
	print("[body] RESULT %s" % ["PASS" if failures == 0 else "FAIL"])
	tree.quit(0 if failures == 0 else 1)
