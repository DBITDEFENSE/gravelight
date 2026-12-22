extends Node
## --headless --fixed-fps 60 --audio-driver Dummy res://gravelight/tools_src/smoke_front_access.tscn
var map: MapRoot
var p: Player
var fails := 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_surface_express_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_surface_express_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.bot_ai_mode = "off"
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
	print("[access] ", "PASS " if ok else "FAIL ", label)


func _wait(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _run() -> void:
	GameState.bot_count = 0
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _wait(1.5)
	map.get_node("Gameplay/InnOpening").cancel()
	p = map.player
	var guide = get_tree().get_first_node_in_group(&"front_travel")
	_check(guide != null and guide.targets.size()==3, "three travel choices")
	if fails:
		get_tree().quit(1)
		return
	var view := PauseMapView.new()
	map.hud.add_child(view)
	await _wait(0.2)
	var from_inn := p.global_position
	var from_valley := map.valley.to_global(ClimbLink._v3(map.links.valley_spawns[0]))
	var nav := map.get_world_3d().navigation_map
	print("[access] starts ",from_inn, " / ",from_valley)
	(map.get_node("Gameplay/Door_Front") as BuyDoor).open()
	await _wait(0.3)
	for route in 3:
		if route==2:
			(map.get_node("Gameplay/Door_Airfield") as BuyDoor).open()
			(map.get_node("Kaltenbrunn/Gameplay/Door_RailYard") as BuyDoor).open()
			await _wait(0.3)
		for side in 2:
			var anchor := from_valley if side else from_inn
			p.global_position = anchor
			var button := view.find_child(["Train","Drive","Fly"][route],true,false) as Button
			_check(button != null, "travel button "+str(route))
			if button:
				button.pressed.emit()
				_check(guide.side==side and guide.mode==route and view._highlights.size()==1,"selected terminal for correct district")
			var to: Vector3 = guide.targets[route][side]
			if route == 1:
				# T-567: the platform is up on the viaduct, so the bike is measured to the foot of its stair
				var foot := ClimbLink._v3(map.get_node("FrontExpress").cfg.stages[side].flights[0].foot)
				_check(to.distance_to(foot) < 12.0,"bike by the right station")
			var path := NavigationServer3D.map_get_path(nav,anchor,to,true,map.director.nav_mask)
			var good := not path.is_empty() and path[0].distance_to(anchor)<1.6 and path[-1].distance_to(to)<1.5
			_check(good, "path from %s to %s ends %s" % [anchor,to,path[-1] if not path.is_empty() else Vector3.INF])
			if not good:
				print("[access] nav mask ",map.director.nav_mask," nearest ",NavigationServer3D.map_get_closest_point(nav,to))
	view.queue_free()
	p.global_position = from_inn
	guide.select_route(0)
	await _wait(0.35)
	_check(guide.visible, "guide during play")
	_check(guide._corner.is_finite(),"first turn computed")
	if "--shots" in OS.get_cmdline_user_args():
		for i in 6:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("res://.smoke_logs/bearing.jpg",0.95)
	guide.select_route(-1)
	_check(not guide.visible,"clear travel direction")
	print("[access] RESULT ", "PASS" if fails==0 else "FAIL")
	get_tree().quit(0 if fails==0 else 1)
