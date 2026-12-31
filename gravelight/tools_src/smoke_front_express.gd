extends Node
## --headless --fixed-fps 60 --audio-driver Dummy res://gravelight/tools_src/smoke_front_express.tscn
const Train := preload("res://gravelight/world/front_train.gd")
var map: MapRoot
var train: Train
var p: Player
var fails := 0
var with_bot := not "--solo" in OS.get_cmdline_user_args()


func _ready() -> void:
	ProfileSave.path = "user://_qa_surface_express_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_surface_express_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.bot_count = 1 if with_bot else 0
	GameState.bot_ai_mode = "off"
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
	print("[express] ", "PASS " if ok else "FAIL ", label)


func _wait(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _run() -> void:
	var origin := 1 if "--valley" in OS.get_cmdline_user_args() else 0
	map = (load("res://gravelight/maps/front_valley.tscn" if origin else "res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _wait(1.3)
	map.get_node("Gameplay/InnOpening").cancel()
	p = map.player
	train = map.get_node("FrontExpress")
	_check(train.dock == origin and train.has_node("ExpressEngine"), "locomotive starts in the selected district")
	_check(train.unlocked() and not GameState.is_zone_open(&"F_CHAPEL"), "surface line independent of underground locks")
	_check(map.get_node("FrontTrain").flag_key != train.flag_key, "separate replication keys")
	var fare := int(train.link.cost)
	Economy.grant_raw(p.player_id, fare*3)
	if origin == 0:
		(map.get_node("Gameplay/Door_Front") as BuyDoor).open()
	if "--film" in OS.get_cmdline_user_args():
		_film()
	var before := BoundsGuard.rescues_total
	var bot: Player = map.squad.brains[0].player if with_bot else null
	for i in 2:
		var side := (origin + i)%2
		var t := train.terminals[side]
		if i == 0:
			p.global_position = train.platforms[side]+Vector3.UP*0.08
			p.velocity = Vector3.ZERO
			p.rotation.y = PI if side == 0 else 0.0
			p.set_look_pitch(-0.16)
		if bot != null:
			bot.global_position = p.global_position+Vector3(-1.4,0.07,0)
			bot.velocity = Vector3.ZERO
		await _wait(5.0 if "--shots" in OS.get_cmdline_user_args() else 0.2)
		if "--shots" in OS.get_cmdline_user_args():
			await _shot("platform%d" % side, train.platforms[side]+Vector3(-6,2.5,-8) if side == 0 else train.platforms[side]+Vector3(4,2.4,6), t.global_position+Vector3(2,4,0))
		_check(p._probe_interactable()==t, "ticket reachable from %s, actual target %s" % [p.global_position,p._probe_interactable()])
		_check(t.get_prompt(p).contains(train.cfg.names[1-side]),"destination in prompt")
		var recall := train.terminals[1-side].get_prompt(p)
		_check(recall.contains("Free call") and recall.contains(train.cfg.names[side]), "opposite gate names destination and free recall")
		p.use_interactable(train.terminals[1-side])
		_check(train.state==&"idle","reject distant fare")
		var balance := Economy.get_scrip(p.player_id)
		p.use_interactable(t)
		p.use_interactable(t)
		_check(train.state==&"boarding" and Economy.get_scrip(p.player_id)==balance-fare,"one payment")
		# T-567: the train leaves once everyone is aboard, so wait for the departure, not for the longest wait
		var patience := float(train.cfg.boarding_s)+1.0
		while train.state==&"boarding" and patience>0.0:
			await get_tree().physics_frame
			patience -= 1.0/Engine.physics_ticks_per_second
		_check(train.elapsed<1.0 and patience>float(train.cfg.boarding_s)-float(train.cfg.all_aboard_s)-float(train.cfg.step_max_s)-1.0,"all aboard leaves early (%.1f s of %d)" % [float(train.cfg.boarding_s)+1.0-patience,int(train.cfg.boarding_s)])
		await _wait(float(train.link.duration)*0.43)
		_check(train.state==&"ride" and p.carry==train and p.global_position.distance_to(t.global_position)>30,"moving passenger")
		var boards: Array = map.get_node("Stations").boards
		_check(boards[side].text=="EN ROUTE" and boards[1-side].text.begins_with("ARRIVES"),"live departure and arrival times")
		_check(GameState.flags[train.flag_key].p.has(1) and GameState.front_passenger(1),"host manifests the rider")
		if bot != null:
			_check(bot.carry == train, "nearby bot boards")
		if "--shots" in OS.get_cmdline_user_args():
			await _shot("express%d" % side,p.global_position+Vector3(9,5,-15),p.global_position)
		patience = float(train.link.duration)
		while train.state==&"ride" and patience>0.0:
			await get_tree().physics_frame
			patience -= 1.0/Engine.physics_ticks_per_second
		# T-568: the far stop is a stop on the train's round: it waits there with its riders aboard, and a rider
		# who wants this stop holds Use (the request goes through the stop's ticket line)
		_check(train.state==&"dwell" and train.dock==1-side and p.carry==train,"the train waits at %s with its riders aboard (%s)" % [train.cfg.names[1-side],train.state])
		await _wait(0.2)
		_check(p.prompt_text.contains("get off at "+str(train.cfg.names[1-side])) and (bot==null or bot.carry==train),"the rider reads how to get off: "+p.prompt_text)
		p.use_interactable(train.terminals[1-side])
		_check(p.carry==train,"riders walk out of the coach")
		await _wait(float(train.cfg.step_max_s)+0.3)
		var deck: Vector3 = train.platforms[1-side]
		_check(p.carry==null and not GameState.front_passenger(1) and absf(p.global_position.y-deck.y)<0.2 and p.is_on_floor()
			and train.exit_spots[1-side].any(func(spot: Vector3) -> bool: return spot.distance_to(p.global_position)<0.3),"on foot on the far platform at %s" % p.global_position)
		if bot != null:
			# T-567: the bot gets off by its own door and is free to walk on, so the check is the deck, not the player's side
			_check(bot.carry==null and absf(bot.global_position.y-deck.y)<0.3 and Vector2(bot.global_position.x-deck.x,bot.global_position.z-deck.z).length()<9.0,"bot on platform at %s, carried by %s" % [bot.global_position,bot.carry])
		var gate := train.terminals[1-side]
		_check(p._probe_interactable() == gate, "return gate in sight after stepping off")
		var ready := gate.get_prompt(p)
		_check(ready.contains(train.cfg.names[side]) and ready.contains("Board in"), "countdown names the next departure: " + ready)
		if i==0:
			await _wait(float(train.link.cooldown))
	_check(GameState.is_zone_open(&"GROUNDS") and map.get_node("Gameplay/Door_Front").is_open, "arrival opens return route")
	if origin == 0 and train.platforms.size() > 2:
		await _round(bot)
	_check(BoundsGuard.rescues_total==before,"no rescue")
	print("[express] RESULT ", "PASS" if fails==0 else "FAIL")
	get_tree().quit(0 if fails==0 else 1)

func _until(test: Callable, patience: float) -> bool:
	while not test.call() and patience > 0.0:
		await get_tree().physics_frame
		patience -= 1.0 / Engine.physics_ticks_per_second
	return test.call()


## T-568, T-584: one ticket from the Inn round the ring: the stop at Kaltenbrunn, the quay halt at Totenhafen and
## off at the airfield halt, with the conductor calling the stops and telling his jokes on the way.
func _round(bot: Player) -> void:
	await _wait(float(train.link.cooldown) + 0.3)
	p.global_position = train.platforms[0] + Vector3.UP * 0.08
	p.velocity = Vector3.ZERO
	if bot != null:
		bot.global_position = p.global_position + Vector3(-1.4, 0.07, 0)
		bot.velocity = Vector3.ZERO
	await _wait(0.3)
	var said: Array[String] = []
	var hear := func(_id: StringName, speaker: StringName, text: String, _s: float) -> void:
		if speaker == &"CND":
			said.append(text)
	GLBus.vo_line_started.connect(hear)
	_check(train.stop_count() == 4 and train.platforms.size() == 4 and train.terminals.size() == 4 and train.stages.size() == 4, "four stops, each with a platform and a ticket line")
	_check(train.has_node("ExpressEngineTail") and train.wagons.size() == 2 and train.conductor != null and train.conductor.body != null, "an engine at each end, two wagons and the conductor aboard")
	var balance := Economy.get_scrip(p.player_id)
	var offer: String = train.terminals[0].get_prompt(p)
	_check(offer.contains("Kaltenbrunn") and offer.contains("then Totenhafen"), "the ticket names the round: " + offer)
	p.use_interactable(train.terminals[0])
	await _until(func() -> bool: return train.state == &"dwell", float(train.cfg.boarding_s) + float(train.link.duration) + 3.0)
	_check(train.dock == 1 and p.carry == train, "the round stops at Kaltenbrunn (%s at %d)" % [train.state, train.dock])
	_check(said.size() >= 2 and said[0].contains("Kaltenbrunn") and (train.conductor.cfg.jokes as Array).has(said[1]), "the conductor calls the stop and tells a joke on the way: %s" % [said])
	await _until(func() -> bool: return train.state == &"ride", float(train.cfg.dwell_s) + 1.0)
	_check(train.goal == 2 and p.carry == train and Economy.get_scrip(p.player_id) == balance - int(train.link.cost), "a rider who stays seated goes on to Totenhafen on the same ticket")
	var notices: Array = [train.board_text(0), train.board_text(1), train.board_text(2), train.board_text(3)]
	_check(notices[0] == "EN ROUTE" and notices[1] == "EN ROUTE" and str(notices[2]).begins_with("ARRIVES") and notices[3] == "EN ROUTE", "only the next stop's notice counts the arrival down: %s" % [notices])
	# the whole way: the riders stay in their coach and the train never jumps
	var worst := 0.0
	var last: Vector3 = train.art.cars[0].global_position
	while train.state == &"ride":
		await get_tree().physics_frame
		var here: Vector3 = train.art.cars[0].global_position
		worst = maxf(worst, here.distance_to(last))
		last = here
	_check(worst < 0.5 and train.dock == 2 and train.state == &"dwell" and p.carry == train and (bot == null or bot.carry == train), "arrives at the quay halt with everyone aboard, never more than %.2f m a tick" % worst)
	await _wait(0.2)
	_check(p.prompt_text.contains("get off at Totenhafen") and p.prompt_text.contains("Airfield"), "the halt's prompt names the stop and the next one: " + p.prompt_text)
	# the halt's flight comes down onto the ropeway's platform, and that one's stair onto the quay
	var quay: Vector3 = (map.districts["harbour"] as Node3D).global_position + Vector3(8, 0, 16)
	var way := NavigationServer3D.map_get_path(map.get_world_3d().navigation_map, train.exit_spots[2][0], quay, true, map.director.nav_mask)
	_check(way.size() > 2 and way[-1].distance_to(quay) < 1.0, "a walk from the halt down to the quay (%d corners)" % way.size())
	await _until(func() -> bool: return train.state == &"ride", float(train.cfg.dwell_s) + 1.0)
	_check(train.goal == 3 and p.carry == train, "and on round the ring to the airfield halt")
	await _until(func() -> bool: return train.state == &"dwell", train.seconds() + 2.0)
	_check(train.dock == 3 and p.carry == train and (bot == null or bot.carry == train), "arrives at the airfield halt with everyone aboard")
	await _wait(0.2)
	_check(p.prompt_text.contains("get off at Airfield") and p.prompt_text.contains("Crossroads Inn"), "the halt's prompt names the stop and the next one: " + p.prompt_text)
	p.use_interactable(train.terminals[3])
	await _wait(float(train.cfg.step_max_s) + 0.5)
	var deck: Vector3 = train.platforms[3]
	_check(p.carry == null and p.is_on_floor() and absf(p.global_position.y - deck.y) < 0.2
		and train.exit_spots[3].any(func(spot: Vector3) -> bool: return spot.distance_to(p.global_position) < 0.3), "on foot on the airfield halt at %s" % p.global_position)
	await _wait(1.5)
	_check(bot == null or (bot.carry == null and absf(bot.global_position.y - deck.y) < 0.3), "the bot gets off with the player it follows")
	_check(train.state == &"cooldown" and train.dock == 3 and train.aboard() == 0, "the trip ends where the last rider got off (%s)" % train.state)
	var zone := ZoneVolume.first_at(get_tree(), p.global_position)
	_check(zone != null and zone.zone_id == &"FLUGFELD", "the halt's platform counts as the airfield (%s)" % (str(zone.zone_id) if zone != null else "no zone"))
	_check((map.get_node("Gameplay/Door_Airfield") as BuyDoor).is_open, "getting off there opens the airfield's gate to the Inn's grounds")
	# its stair comes down inside the airfield: a walk to the hangars' apron, and one through the gate to the Inn's yard
	var apron := Vector3(-58.0, 0.0, 12.0)
	var down := NavigationServer3D.map_get_path(map.get_world_3d().navigation_map, p.global_position, apron, true, map.director.nav_mask)
	_check(down.size() > 2 and down[-1].distance_to(apron) < 2.0, "a walk from the halt down to the airfield (%d corners, ends %s)" % [down.size(), str(down[-1]) if down.size() > 0 else "nowhere"])
	var yard := Vector3(-8.0, 0.0, 30.0)
	var home_way := NavigationServer3D.map_get_path(map.get_world_3d().navigation_map, p.global_position, yard, true, map.director.nav_mask)
	_check(home_way.size() > 2 and home_way[-1].distance_to(yard) < 2.0, "and a walk from the halt to the Inn's yard (%d corners, ends %s)" % [home_way.size(), str(home_way[-1]) if home_way.size() > 0 else "nowhere"])
	_check(said.size() >= 5, "the conductor had something to say on every leg (%d lines)" % said.size())
	GLBus.vo_line_started.disconnect(hear)
	await _wait(2.0)


func _shot(tag: String, eye: Vector3, focus: Vector3) -> void:
	var cam := Camera3D.new()
	map.add_child(cam)
	cam.global_position = eye
	cam.look_at(focus)
	cam.current = true
	for i in 5:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("res://.smoke_logs/"+tag+".jpg",0.94)
	p.camera.current = true
	cam.queue_free()


func _film() -> void:
	var directory := "res://.smoke_logs/film/express"
	DirAccess.make_dir_recursive_absolute(directory)
	while train.state != &"ride" or train.elapsed < 9.35:
		await get_tree().physics_frame
	for layer: CanvasLayer in get_tree().root.find_children("*","CanvasLayer",true,false):
		layer.hide()
		layer.offset = Vector2(9000,0)
	var eye := Camera3D.new()
	eye.fov = 48
	eye.cull_mask &= ~WeaponHolder.VM_LAYER
	map.add_child(eye)
	eye.make_current()
	var count := 0
	for f in range(-10,300):
		await get_tree().process_frame
		var u := clampf(f/299.0,0,1)
		var center := train.art.cars[0].global_position
		eye.global_position = center + Vector3(lerpf(14.0,3.0,u),lerpf(4.0,2.0,u),-15.0)
		eye.look_at(center+Vector3(3.5,1.8,0),Vector3.UP)
		if f != floori(count*2.5):
			continue
		await RenderingServer.frame_post_draw
		var frame := get_viewport().get_texture().get_image()
		if frame.save_jpg(directory.path_join("%04d.jpg" % count),.96) != OK:
			_check(false,"save frame")
			return
		count += 1
	p.camera.make_current()
	eye.queue_free()
	_check(count==120, "saved express film")
