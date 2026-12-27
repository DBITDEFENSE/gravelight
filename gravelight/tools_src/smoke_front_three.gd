extends Node
## T-565: the joined map with three districts. One match from each start (the Inn, Kaltenbrunn, Totenhafen), each
## crossing to the other two: the coast road on foot through both paid gates, the ropeway, and the express.
## --headless --audio-driver Dummy res://gravelight/tools_src/smoke_front_three.tscn   [-- --only=front_harbour]
const Regions := preload("res://gravelight/world/front_stream.gd")
const World := preload("res://gravelight/world/front_world.gd")
const Train := preload("res://gravelight/world/front_train.gd")
const Coast := preload("res://gravelight/world/front_coast_road.gd")
const HARBOUR := 3
var map: MapRoot
var p: Player
var fails := 0
var tag := ""


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_three_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen"]
	GLSettings.path = "user://_qa_front_three_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	GameState.bot_ai_mode = "off"
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
	print("[three] ", "PASS " if ok else "FAIL ", tag, ": ", label)


func _wait(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _region() -> int:
	return Regions.district(p.global_position, map.links)


func _run() -> void:
	var only := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	for start: Array in [["front_inn", Regions.INN, "map00_crossroads"], ["front_valley", Regions.MINE, "map01_kaltenbrunn"],
			["front_harbour", HARBOUR, "map02_totenhafen"]]:
		if only != "" and only != start[0]:
			continue
		tag = start[0]
		await _match(start[0], start[1], start[2])
	print("RESULT smoke_front_three ", "FAIL" if fails else "PASS")
	get_tree().quit(1 if fails else 0)


func _match(scene: String, region: int, place: String) -> void:
	Campaign.reset()
	GameState.bot_count = 1 if region == HARBOUR else 0
	map = (load("res://gravelight/maps/%s.tscn" % scene) as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _wait(1.3)
	var opening := map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.cancel()
	p = map.player
	var nav := map.get_world_3d().navigation_map
	_check(_region() == region, "starts in its own district (region %d at %s)" % [_region(), p.global_position])
	_check(GameState.joined_start == StringName(place), "records count for %s (%s)" % [place, GameState.joined_start])
	_check(NavigationServer3D.map_get_closest_point(nav, p.global_position).distance_to(p.global_position) < 1.0, "spawn on the navigation mesh")
	var harbour := map.get_node_or_null("Totenhafen") as Node3D
	var road := map.get_node_or_null("FrontCoastRoad") as Coast
	var rope := map.get_node_or_null("FrontCoastLine") as Train
	var express := map.get_node_or_null("FrontExpress") as Train
	_check(harbour != null and road != null and rope != null and express != null, "harbour, coast road, ropeway and express are built")
	if harbour == null or road == null or rope == null or express == null:
		map.queue_free()
		await _wait(0.3)
		return
	_check(map.get_node_or_null("Kaltenbrunn") != null and map.get_node_or_null("FrontRoad") != null, "Kaltenbrunn and its freight road as before")
	# T-568: the express has a stop in each district (0 the Inn, 1 Kaltenbrunn, 2 the quay halt); T-584: and 3, the
	# airfield halt on the ring
	_check(rope.dock == int(region == HARBOUR) and express.dock == (2 if region == HARBOUR else int(region == Regions.MINE)) and express.platforms.size() == 4,
		"each ride waits at the start's own stop (express at %d)" % express.dock)
	var th := Totenhafen.of(get_tree())
	_check(th != null and map.get_path_to(th) == NodePath("Totenhafen/Systems") and map.has_node("Totenhafen/Gameplay/Tide"),
		"the harbour's systems and tide sit under its mount")
	var stream := map.get_node("FrontStream")
	await _wait(1.0)
	var sets: Array = stream.get("_sets")
	_check(sets.size() == 2 and bool(sets[0].resident) == (region == HARBOUR),
		"the harbour's interior is %s from this start" % ("resident" if region == HARBOUR else "streamed out"))
	_spawns(road, harbour, nav)
	Economy.grant_raw(p.player_id, 9000)
	p.set_physics_process(false)
	(map.get_node("Gameplay/Door_Front") as BuyDoor).open()
	match region:
		Regions.INN:
			GameState.open_zone(&"FRIEDHOF")
			await _walk_coast(road, harbour, false)
			await _ride(rope, 1, Regions.INN)
			await _ride(express, 0, Regions.MINE)
		Regions.MINE:
			await _ride(express, 1, Regions.INN)
			await _ride(rope, 0, HARBOUR)
			await _walk_coast(road, harbour, true)
			_check(GameState.is_zone_open(&"FRIEDHOF"), "walking in from the coast opens the churchyard")
		_:
			await _walk_coast(road, harbour, true)
			_check(GameState.is_zone_open(&"FRIEDHOF"), "walking in from the coast opens the churchyard")
			await _bot_follows()
			await _bot_rides(rope)
			await _ride(rope, 1, Regions.INN)
			await _ride(express, 0, Regions.MINE)
	_check(BoundsGuard.rescues_total == 0, "no out-of-bounds rescue (%d)" % BoundsGuard.rescues_total)
	map.queue_free()
	await _wait(0.5)


## Every ground spawn of the coast road reaches both of its ends.
func _spawns(road: Coast, harbour: Node3D, nav: RID) -> void:
	var ends: Array[Vector3] = [ClimbLink._v3(road._cfg.link_from), harbour.position + ClimbLink._v3(road._cfg.link_to)]
	var bad := []
	var n := 0
	for child: Node in road.get_children():
		if not child is ZombieSpawn:
			continue
		n += 1
		var at: Vector3 = (child as Node3D).global_position
		for goal: Vector3 in ends:
			var path := NavigationServer3D.map_get_path(nav, at, goal, true, map.director.nav_mask)
			if path.is_empty() or path[0].distance_to(at) > 0.4 or path[-1].distance_to(goal) > 0.8:
				bad.append(at)
	_check(n >= 6 and bad.is_empty(), "%d coast road spawns path to both ends; bad %s" % [n, bad])


## On foot along the coast road, paying each gate from the side the walker comes from.
func _walk_coast(road: Coast, harbour: Node3D, south: bool) -> void:
	var pts: Array[Vector3] = [ClimbLink._v3(road._cfg.link_from)]
	pts.append_array(road.centres)
	pts.append(harbour.position + ClimbLink._v3(road._cfg.link_to))
	var gates: Array = road.gates.duplicate()
	if south:
		pts.reverse()
		gates.reverse()
	for gate: BuyDoor in gates:
		var axis := gate.global_basis.z
		if axis.dot(pts[-1] - pts[0]) < 0.0:
			axis = -axis
		p.global_position = gate.global_position - axis * 1.3 + Vector3.UP * 0.05
		p.velocity = Vector3.ZERO
		await _wait(0.1)
		_check(not gate.is_open and p.test_move(p.global_transform, axis * 2.6), "%s shut and solid" % gate.door_id)
		var before := Economy.get_scrip(p.player_id)
		gate.interact(p)
		gate.interact(p)
		await _wait(0.1)
		_check(gate.is_open and before - Economy.get_scrip(p.player_id) == gate.cost and GameState.is_zone_open(gate.opens_zone),
			"%s: one payment of %d" % [gate.door_id, gate.cost])
		_check(not p.test_move(p.global_transform, axis * 2.6), "%s open" % gate.door_id)
	await _wait(0.2)
	var world := map.get_world_3d()
	var route := NavigationServer3D.map_get_path(world.navigation_map, pts[0], pts[-1], true, map.director.nav_mask)
	_check(not route.is_empty() and route[0].distance_to(pts[0]) < 0.8 and route[-1].distance_to(pts[-1]) < 0.8,
		"navigation the whole way, ends %s" % (route[-1] if route.size() else Vector3.INF))
	var space := world.direct_space_state
	var metres := 0.0
	p.global_position = pts[0] + Vector3.UP * 0.05
	var regions := {}
	for i in pts.size() - 1:
		var steps := ceili(pts[i].distance_to(pts[i + 1]) / 0.25)
		for j in steps:
			var at := pts[i].lerp(pts[i + 1], (j + 1.0) / steps)
			var delta := at + Vector3.UP * 0.05 - p.global_position
			var bump := p.move_and_collide(delta)
			if bump:
				_check(false, "walker blocked at %s by %s" % [at, bump.get_collider()])
				return
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.2, at - Vector3.UP * 0.25, 1)).is_empty():
				_check(false, "no floor under the walker at %s" % at)
				return
			regions[Regions.district(at, map.links)] = true
			metres += delta.length()
	_check(true, "walked %.0f m to %s" % [metres, p.global_position])
	_check(regions.has(4) and _region() == (Regions.INN if south else HARBOUR), "crossed the coast road's own region into %d (%s)" % [_region(), regions.keys()])
	await _wait(0.6)
	var sets: Array = map.get_node("FrontStream").get("_sets")
	_check(bool(sets[0].resident) == (not south), "the harbour's interior %s on arrival" % ("streams out" if south else "is resident"))


func _ride(train: Train, side: int, expect: int) -> void:
	var t: Interactable = train.terminals[side]
	if train.dock != side:
		p.global_position = train.platforms[side] + Vector3.UP * 0.08
		await _wait(0.2)
		p.use_interactable(t)
		await _wait(train.seconds() + 0.5)
	if train.state == &"cooldown":
		await _wait(float(train.link.cooldown) + 0.2)
	p.global_position = train.platforms[side] + Vector3.UP * 0.08
	p.velocity = Vector3.ZERO
	await _wait(0.2)
	var fare := int(train.link.cost)
	var balance := Economy.get_scrip(p.player_id)
	_check(train.state == &"idle" and train.dock == side and t.can_interact(p), "%s waits at stop %d" % [train.name, side])
	_check(t.get_prompt(p).contains(str(train.cfg.names[train.next_stop(side)])), "%s names its destination: %s" % [train.name, t.get_prompt(p)])
	p.use_interactable(t)
	p.use_interactable(t)
	_check(train.state == &"boarding" and Economy.get_scrip(p.player_id) == balance - fare, "%s: one fare of %d" % [train.name, fare])
	await _wait(float(train.cfg.boarding_s) + float(train.link.duration) * 0.5)
	_check(train.state == &"ride" and p.carry == train and GameState.front_passenger(p.player_id), "%s: riding at %s" % [train.name, p.global_position])
	# (a train leaves as soon as everyone is aboard, so the arrival is waited for, not timed)
	var patience := float(train.link.duration) + 1.0
	while train.state == &"ride" and patience > 0.0:
		await get_tree().physics_frame
		patience -= 1.0 / Engine.physics_ticks_per_second
	if train.state == &"dwell":   # T-568: the express waits at a stop of its round; whoever wants it gets off there
		p.use_interactable(train.terminals[1 - side])
	await _wait(float(train.cfg.get("step_max_s", 0.0)) + 0.6)
	var space := map.get_world_3d().direct_space_state
	var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 0.4, p.global_position - Vector3.UP * 0.6, 1))
	# T-567: a rider gets off by its own car's door, at one of the places marked on that platform
	var landed := p.global_position.distance_to(train.platforms[1 - side]) < 3.0
	if not train.stages.is_empty():
		landed = train.exit_spots[1 - side].any(func(spot: Vector3) -> bool: return spot.distance_to(p.global_position) < 0.3)
	_check(p.carry == null and not GameState.front_passenger(p.player_id) and landed and not floor_hit.is_empty(),
		"%s: on foot at the far stop, %s" % [train.name, p.global_position])
	_check(_region() == expect, "%s: arrived in region %d (%d)" % [train.name, expect, _region()])


## A bot beside its leader at the Inn's ropeway lever boards on the leader's ticket and is set down on the quay.
func _bot_rides(train: Train) -> void:
	if map.squad == null or map.squad.brains.is_empty():
		_check(false, "a bot to ride with")
		return
	var bot: Player = map.squad.brains[0].player
	bot.global_position = train.platforms[0] + Vector3(0.0, 0.08, 1.5)
	bot.velocity = Vector3.ZERO
	var balance := Economy.get_scrip(bot.player_id)
	# A defender can earn Scrip en route. Check every debit as well as
	# reconciling the closing balance against all observed credits.
	var credits: Array[int] = []
	var debits: Array[int] = []
	var on_delta := func(pid: int, _total: int, delta: int) -> void:
		if pid == bot.player_id:
			if delta < 0:
				debits.append(delta)
			else:
				credits.append(delta)
	GLBus.scrip_changed.connect(on_delta)
	await _ride(train, 0, HARBOUR)
	GLBus.scrip_changed.disconnect(on_delta)
	for credit in credits:
		balance += credit
	_check(Regions.district(bot.global_position, map.links) == HARBOUR and bot.global_position.distance_to(train.platforms[1]) < 6.0 and bot.carry == null,
		"the bot rode the ropeway with its leader (at %s)" % bot.global_position)
	_check(debits.is_empty() and Economy.get_scrip(bot.player_id) == balance, "the bot paid no second fare (debits %s, credits %s)" % [debits,credits])


## The bot left at the quay walks the coast road after its leader, through the gates the leader opened.
func _bot_follows() -> void:
	if map.squad == null or map.squad.brains.is_empty():
		_check(false, "a bot to follow")
		return
	var bot: Player = map.squad.brains[0].player
	_check(Regions.district(bot.global_position, map.links) == HARBOUR, "the bot starts at the harbour too (%s)" % bot.global_position)
	p.set_physics_process(true)
	var left := 150.0
	Engine.time_scale = 2.0
	while left > 0.0 and (Regions.district(bot.global_position, map.links) != Regions.INN or bot.global_position.distance_to(p.global_position) > 14.0):
		await _wait(1.0)
		left -= 1.0
	Engine.time_scale = 1.0
	p.set_physics_process(false)
	_check(left > 0.0, "the bot followed by the coast road in %.0f s (at %s, region %d)" % [150.0 - left, bot.global_position, Regions.district(bot.global_position, map.links)])
