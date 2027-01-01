extends Node
## T-637: the Express's upgrades in the real One Front map: buys every level, rides with the dead round the line, and
## checks the shorter ride, the guns' shots and the supply at the stop. Headless: --fixed-fps 60. With a renderer and
## --out=<folder> it takes pictures on the way (the board, the screen, the train before and after, the guns at work).
##   Godot --path . res://gravelight/tools_src/smoke_train_works.tscn -- [--out=<folder>]

var map: MapRoot
var train: Node3D
var works: TrainWorks
var _out: String = ""
var _cam: Camera3D
var _fails: int = 0


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	ProfileSave.path = "user://_qa_train_works_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.bot_count = 0
	GameState.bot_ai_mode = "off"
	_run.call_deferred()


func _process(_d: float) -> void:
	if _out != "":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _check(ok: bool, label: String) -> void:
	if not ok:
		_fails += 1
	print("[works] ", "PASS " if ok else "FAIL ", label)


func _wait(seconds: float) -> void:
	for i: int in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _shot(shot_name: String) -> void:
	if _out == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(_out.path_join(shot_name + ".jpg"), 0.92)
	print("[works] picture ", shot_name)


func _look(eye: Vector3, at: Vector3, fov: float = 62.0) -> void:
	if _cam == null:
		_cam = Camera3D.new()
		_cam.far = 1500.0
		map.add_child(_cam)
	_cam.fov = fov
	_cam.global_position = eye
	_cam.look_at(at, Vector3.UP)
	_cam.current = true


func _run() -> void:
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _wait(3.0 if _out == "" else 7.0)
	map.get_node("Gameplay/InnOpening").call("cancel")
	train = map.get_node("FrontExpress") as Node3D
	works = train.get("works") as TrainWorks
	_check(works != null and works.boards.size() == 4, "a board on each of the four platforms")
	var p: Player = map.player
	var deck: Vector3 = (train.get("platforms") as Array)[0]
	p.global_position = deck + Vector3.UP * 0.08
	p.reset_physics_interpolation()
	await _wait(0.6)
	for b: Node3D in works.boards:
		var dir: Vector3 = b.global_basis.z
		print("[works] board at %s, front %s" % [str(b.global_position.snappedf(0.01)), str(-dir.snappedf(0.01))])
	var board: Node3D = works.boards[0]
	_look(deck + Vector3(3.4, 1.5, 0.6), board.global_position + Vector3.UP * 0.8, 58.0)
	await _wait(0.5)
	await _shot("train_1_board")
	var mid: Vector3 = ((train.get("art") as Object).get("cars")[0] as Node3D).global_position
	_look(mid + Vector3(9.0, 4.6, 9.5), mid + Vector3(4.0, 2.2, 0.0), 60.0)
	await _wait(0.5)
	await _shot("train_2_plain")
	var plain: float = float(train.call("ride_s"))
	Economy.grant_raw(p.player_id, 60000)
	var ui: CanvasLayer = null
	if _out != "":
		_cam.current = false
		p.camera.current = true
		ui = (load("res://gravelight/ui/train_works_ui.gd") as GDScript).new() as CanvasLayer
		ui.set("works", works)
		ui.set("player", p)
		map.add_child(ui)
		works.buy(p.player_id, "guns")
		works.buy(p.player_id, "engine")
		await _wait(0.8)
		await _shot("train_3_screen")
		ui.queue_free()
	for id: String in TrainWorks.IDS:
		while works.level(id) < 3:
			works.buy(p.player_id, id)
	_check(works.levels == [3, 3, 3, 3], "every level bought: %s" % str(works.levels))
	_check(float(train.call("ride_s")) < plain * 0.75, "the ride is shorter: %.1f s of %.1f" % [float(train.call("ride_s")), plain])
	await _wait(0.5)
	if _out != "":
		_look(mid + Vector3(9.0, 4.6, 9.5), mid + Vector3(4.0, 2.2, 0.0), 60.0)
		await _wait(0.6)
		await _shot("train_4_fitted")
		_look(mid + Vector3(-1.0, 5.2, -3.4), mid + Vector3(-1.0, 4.1, 0.0), 58.0)
		await _wait(0.4)
		await _shot("train_5_gun")
		_cam.current = false
		p.camera.current = true
	# a trip with the dead on the ground beside the line
	RoundManager.current_round = 9
	var w: WeaponInstance = p.weapons.current()
	w.reserve = 0
	var stop: Interactable = (train.get("terminals") as Array)[0] as Interactable
	train.call("request", stop, p)
	_check(StringName(train.get("state")) == &"boarding", "aboard")
	var dead: int = 0
	var spawned: Array = []
	for i: int in 6:
		var z: Zombie = map.director.activate_reserved(RoundManager.take_extra_spawn(), deck + Vector3(-5.0 + 2.0 * i, 0.1, -0.4))
		if z != null:
			spawned.append([z, z.life_serial])
	await _wait(1.0)
	await _shot("train_6_fight")
	await _wait(2.5)
	for row: Array in spawned:
		if not (row[0] as Zombie).is_active() or (row[0] as Zombie).life_serial != int(row[1]):
			dead += 1
	_check(works.shots > 0, "the guns fired %d times" % works.shots)
	_check(spawned.is_empty() or dead > 0, "%d of %d fell to them" % [dead, spawned.size()])
	var t: float = 0.0
	while StringName(train.get("state")) in [&"boarding", &"ride"] and t < 70.0:
		await _wait(0.25)
		t += 0.25
		if absf(t - 14.0) < 0.1:
			await _shot("train_7_ride")
	_check(int(train.get("dock")) != 0, "it got there in %.1f s" % t)
	_check(w.reserve > 0, "the supply car filled the gun (%d)" % w.reserve)
	_check(StringName(train.get("state")) in [&"dwell", &"cooldown", &"idle"], "and stands (%s)" % str(train.get("state")))
	print("[works] RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(_fails)
