extends Node
## Run with -- --one-front. Check both normal starts and every rehearsal in
## one process. Only the bomber button loads a full map for the staging checks.
const Menu := preload("res://gravelight/ui/main_menu.tscn")
const Lesson := preload("res://gravelight/ui/front_practice.gd")
var errors := 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_shortcuts.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_shortcuts.cfg"
	GLSettings.values["egg_mode"] = "off"
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("[shortcuts] ", "PASS " if ok else "FAIL ", label)
	errors += int(not ok)


func wait_frames(ticks: int) -> void:
	for i in ticks:
		await get_tree().physics_frame


func capture(tag: String) -> void:
	if not "--shots" in OS.get_cmdline_user_args():
		return
	await wait_frames(90)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("res://.smoke_logs/"+tag+".jpg",0.95)


func run() -> void:
	var menu = Menu.instantiate()
	# Batch smoke runners omit user arguments. In that case verify the batch
	# script's switch before reproducing its launch choice.
	if "--one-front" not in OS.get_cmdline_user_args():
		menu._shortcuts = FileAccess.get_file_as_string("res://Play.bat").contains(" -- --one-front")
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await wait_frames(3)
	check(menu.column == "One Front", "Play.bat column")
	# T-558: a Play.bat session keeps Solo and co-op on the separate maps, and its row says so
	check(MenuCharacter.classic_session and not MenuCharacter.joined_on(), "Play.bat session keeps Solo on the separate maps")
	check(str(menu.column_rows("One Front")[2][0]) == "Classic maps & co-op", "its Classic maps & co-op row")
	if errors:
		get_tree().quit(1)
		return
	await capture("front-menu")
	for i in 2:
		var key: String = MenuCharacter.FRONTS[i][0]
		menu._links.get_child(i).pressed.emit()
		var page: MenuCharacter = menu._screen
		await wait_frames(4)
		page._pick("dutch")
		await wait_frames(4)
		var focus := get_viewport().gui_get_focus_owner()
		check(is_instance_valid(focus) and focus.name == key and page.start_on_front == key and ResourceLoader.exists(MenuCharacter.scene_of(key)),
			"survivor, squad and correct start " + key)
		page.close()
		await wait_frames(30)
	for selector: String in Lesson.LESSONS:
		menu.show_column(selector, false)
		await wait_frames(2)
		check(menu._links.get_child_count() == Lesson.LESSONS[selector].size() + 1, selector)
	check(ResourceLoader.exists(Lesson.BELL_MAP), "bell scene present")
	var station := "--station" in OS.get_cmdline_user_args()
	menu.show_column("Train & road test" if station else "Air travel test", false)
	await wait_frames(2)
	menu._links.get_child(0).pressed.emit()
	for i in 36000:
		await get_tree().process_frame
		if get_tree().current_scene is MapRoot:
			break
	var map := get_tree().current_scene as MapRoot
	check(map != null and map.has_node("PracticeSetup"), "practice map loaded")
	if map == null or not map.has_node("PracticeSetup"):
		get_tree().quit(1)
		return
	await wait_frames(25)
	var scene := map.get_node("PracticeSetup") as Lesson
	var p := map.player
	check(ProfileSave.practice and not ProfileSave.cur_match.active and not map.auto_rounds, "no profile progress")
	if station:
		var express = map.get_node("FrontExpress")
		check(not is_instance_valid(SquadSocial.of(get_tree()).lineup), "ticket clear of squad banner")
		await capture("front-ticket")
		check(map.get_node("Gameplay/Door_Front").is_open, "practice return to taproom")
		# T-567: the lesson starts at the foot of the platform's stair; the walk mesh leads from there to the coach gates
		var pad: Vector3 = express.platforms[0]
		var climb := NavigationServer3D.map_get_path(map.get_world_3d().navigation_map, p.global_position, pad, true, 1)
		check(Lesson.choice == "express" and p.is_on_floor() and p.global_position.y < 0.6 and not climb.is_empty() and climb[-1].distance_to(pad) < 0.3,
			"spawn at the foot of the platform stair (%s, %d path points)" % [p.global_position, climb.size()])
		p.global_position = pad + Vector3.UP * 0.08
		p.velocity = Vector3.ZERO
		p.look_at(Vector3(express.terminals[0].global_position.x, p.global_position.y, express.terminals[0].global_position.z))
		p.set_look_pitch(-0.15)
		p.reset_physics_interpolation()
		await wait_frames(12)
		check(p._probe_interactable() == express.terminals[0], "live coach gate from the platform")
		check(Economy.get_scrip(1) >= int(express.link.cost), "funded train practice")
		p.use_interactable(express.terminals[0])
		await wait_frames(20)
		check(p.carry == express, "actually aboard via the menu")
		print("[shortcuts] RESULT ", "PASS" if errors == 0 else "FAIL")
		get_tree().quit(0 if errors == 0 else 1)
		return
	var bomber = map.get_node("FrontBomber")
	check(bomber.unlocked() and Economy.get_scrip(1) >= int(bomber.link.cost) and p._probe_interactable() == bomber.terminals[0], "live transport radio")
	Lesson.choice = "fighter"
	scene._air()
	await wait_frames(12)
	var jet: Ho229Airframe = JetHub.find(get_tree()).front.jet
	check(p._probe_interactable() == jet and jet.can_interact(p) and map.players.size() == 2, "flyable wing and escort")
	# The remaining lessons launch solo. Retire the escort before jumping
	# directly across locked shafts, as a new map load normally does.
	map.squad.process_mode = Node.PROCESS_MODE_DISABLED
	for brain: BotBrain in map.squad.brains:
		brain.set_physics_process(false)
	for i in 3:
		scene._bell(i)
		await wait_frames(12)
		var altar: Lesson.Bell = map.get_node("TheDeep").bells[i]
		check(altar.can_interact(p) and p._probe_interactable() == altar, "use ray at altar " + str(i))
	Lesson.choice = "express"
	scene._surface()
	await wait_frames(12)
	var line = map.get_node("FrontExpress")
	check(p.global_position.distance_to(ClimbLink._v3(line.cfg.stages[0].seam[1])) < 0.6 and p.is_on_floor(), "express lesson at the stair foot")
	Lesson.choice = "drive"
	scene._surface()
	await wait_frames(12)
	check(p._probe_interactable() == map.get_node("Motorcycles/KradInnStation").use, "station bike in reach")
	var tank = map.get_node("FrontArmour")
	for model in ["tiger","is2"]:
		scene._armour(model)
		check(tank.state == &"warning" and p.weapons.find_weapon_base(&"panzerschreck") != null, "approaching " + model)
		tank._finish(false)
	check(ProfileSave.practice and not ProfileSave.cur_match.active, "practice still isolated")
	map.queue_free()
	await wait_frames(10)
	print("[shortcuts] RESULT ", "PASS" if errors == 0 else "FAIL")
	get_tree().quit(errors)
