extends Node
## The Hollow Theater walked and played without a window (T-639 to T-642):
##   Godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_theater.tscn [-- --front]
## The way in and out on foot both ways, every door and what it opens, the walk mesh from room to room, nobody held or
## dropped anywhere, the dead coming up in the room the player is in and reaching them, everything for sale answering,
## the breaker, and the whole of "The Winter King" to its reward.
var map: MapRoot
var h: HollowTheater
var p: Player
var fails: int = 0
var front: bool = false


func _ready() -> void:
	front = OS.get_cmdline_user_args().has("--front")
	ProfileSave.path = "user://_qa_theater_smoke.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_theater_smoke.cfg"
	Campaign.reset()
	GameState.bot_count = 0
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print("[theater] %s  %s" % ["ok  " if ok else "FAIL", what])


func _secs(s: float) -> void:
	var t: float = 0.0
	while t < s:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()


func _at(local: Vector3) -> Vector3:
	return h.global_position + local


func _put(local: Vector3) -> void:
	p.global_position = _at(local)
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()


## The length of the walk from a to b, -1 when the mesh does not get there.
func _walk(a: Vector3, b: Vector3) -> float:
	var nav: RID = map.get_world_3d().navigation_map
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, a, b, true, 1)
	if path.size() < 2 or path[path.size() - 1].distance_to(b) > 1.3:
		return -1.0
	var d: float = 0.0
	for i: int in range(1, path.size()):
		d += path[i].distance_to(path[i - 1])
	return d


func _use(n: Interactable) -> void:
	if n.can_interact(p):
		n.interact(p)


func _run() -> void:
	PermaPerks.mode = 0
	map = (load("res://gravelight/maps/front_inn.tscn" if front else "res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	await _secs(2.0)
	if map.has_node("Gameplay/InnOpening"):
		map.get_node("Gameplay/InnOpening").call("cancel")
	p = map.player
	p.set_process_unhandled_input(false)
	GameState.god_mode = true
	h = map.get_node_or_null("HollowTheater") as HollowTheater
	_check(h != null and h.rooms.size() == 14, "the district stands")
	if h == null:
		get_tree().quit(1)
		return
	NavigationServer3D.map_force_update(map.get_world_3d().navigation_map)
	Economy.grant_raw(p.player_id, 200000)
	_ground()
	await _doors()
	await _stand()
	await _sale()
	await _dead()
	await _story()
	print("[theater] %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(0 if fails == 0 else 1)


## Every spawn and every sale has a floor under it, head room, and the zone it says.
func _ground() -> void:
	var space: PhysicsDirectSpaceState3D = map.get_world_3d().direct_space_state
	for row: Dictionary in h.cfg["spawns"]:
		var at: Vector3 = _at(h.v3(row["pos"]))
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, at + Vector3.DOWN * 1.0, 1))
		var head: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.UP * 2.2, 1))
		var zone: StringName = ZoneVolume.zone_at(get_tree(), at + Vector3.UP * 0.2)
		_check(not hit.is_empty() and absf((hit["position"] as Vector3).y - at.y) < 0.35 and head.is_empty() and zone == StringName(str(row["zone"])),
			"%s rises at %s (floor %s, head %s, zone %s)" % [row["name"], str(h.v3(row["pos"])), "%.2f" % (hit["position"] as Vector3).y if not hit.is_empty() else "none", "free" if head.is_empty() else "blocked", zone])


func _doors() -> void:
	var tally: Vector3 = Vector3(-0.4, -10, 17.4)
	var west: Vector3 = Vector3(-50, -10, 50)
	_check(_walk(tally, _at(Vector3(-3, -18, 26.3))) < 0.0, "shut: no way in from the Tally Room")
	_check(_walk(west, _at(Vector3(-18.5, -10, 43))) < 0.0, "shut: no way in from the galleries")
	_check(h.cfg["doors"].size() == h.doors.size(), "%d doors" % h.doors.size())
	var order: Array = ["hollow_main", "hollow_stair", "hollow_foyer_2", "hollow_west_2", "hollow_east_3", "hollow_wing_1", "hollow_hall_1", "hollow_back"]
	for id: String in order:
		var d: BuyDoor = h.doors[id]
		var before: int = Economy.get_scrip(p.player_id)
		_use(d)
		await _secs(0.3)
		var all: bool = not d.blocks()
		for o: BuyDoor in h.doors.values():
			if d.link_group != &"" and o.link_group == d.link_group:
				all = all and not o.blocks()
		var zones: bool = true
		for z: String in h.cfg["doors"].filter(func(r: Dictionary) -> bool: return str(r["id"]) == id)[0]["zones"]:
			zones = zones and GameState.is_zone_open(StringName(z))
		_check(all and zones, "%s opens (%s, %d)" % [id, d.label, before])
	NavigationServer3D.map_force_update(map.get_world_3d().navigation_map)
	await _secs(0.3)
	var stops: Dictionary = {"catacombs": Vector3(-3, -18, 26.3), "stage": Vector3(0.5, -13.6, 26), "auditorium": Vector3(-16, -14.05, -12), "foyer": Vector3(-14, -13.6, -43), "lobby": Vector3(-8.3, -13.6, -52.4),
		"balcony": Vector3(-5.9, -9.2, -18.9), "west gallery": Vector3(-22, -13.6, -28), "workshop": Vector3(-26, -13.6, 24), "stage door hall": Vector3(26, -13.6, -30), "dressing rooms": Vector3(25.5, -13.6, -7.4), "power room": Vector3(26.9, -13.6, 17)}
	for nm: String in stops:
		var a: float = _walk(tally, _at(stops[nm]))
		var b: float = _walk(_at(stops[nm]), west)
		_check(a > 0.0 and b > 0.0, "%s: %.0f m from the Tally Room, %.0f m on to the galleries" % [nm, a, b])
	# the loops: two ways between the same places that share no door
	_check(_walk(_at(stops["foyer"]), _at(stops["west gallery"])) < 45.0 and _walk(_at(stops["stage"]), _at(stops["workshop"])) < 40.0, "foyer, gallery, workshop, stage and auditorium make a ring")
	_check(_walk(_at(stops["foyer"]), _at(stops["stage door hall"])) < 50.0 and _walk(_at(stops["power room"]), _at(stops["stage"])) < 40.0, "foyer, stage door hall, dressing rooms, power room and stage make a ring")


## Set down all over the house: nobody sinks, falls or is taken back.
func _stand() -> void:
	var guard: BoundsGuard = get_tree().get_first_node_in_group(&"bounds_guard") as BoundsGuard
	var before: int = guard.rescues if guard != null else 0
	var bad: Array = []
	for row: Dictionary in h.cfg["spawns"]:
		var at: Vector3 = h.v3(row["pos"])
		_put(at + Vector3.UP * 0.3)
		await _secs(0.5)
		if absf(p.global_position.y - _at(at).y) > 0.5 or not p.is_on_floor():
			bad.append("%s %s -> %s" % [row["name"], str(at), str((p.global_position - h.global_position).snappedf(0.01))])
	_check(bad.is_empty() and (guard == null or guard.rescues == before), "a survivor stands in every room %s" % str(bad))
	# on the chairs, and off the edge of everything that has one
	_put(Vector3(0, -13.2, -15))
	await _secs(0.8)
	_check(p.is_on_floor() and p.global_position.y < -13.2, "the chairs can be climbed over (%.2f)" % p.global_position.y)
	for fall: Array in [[Vector3(0, -13.3, 19.2), -18.3, "the trap"], [Vector3(0, -8.0, -11.0), -14.9, "over the balcony"]]:
		_put(fall[0])
		await _secs(2.2)
		_check(p.is_on_floor() and p.global_position.y > float(fall[1]) and h.holds(p.global_position + Vector3.UP * 0.2), "%s comes down inside (%.2f)" % [fall[2], p.global_position.y])


func _sale() -> void:
	GameState.power_on = true
	GLBus.power_activated.emit()
	for n: Node in h.find_children("*", "Node3D", true, false):
		if not (n is WallBuy or n is PerkMachine or n is AmmoBox or n is ArmorersBench or n is Crucible):
			continue
		var it: Interactable = n as Interactable
		var front_at: Vector3 = it.global_position - it.global_basis.z * 1.15
		var floor_y: float = -18.0 if it.global_position.y < -15.5 else -13.6
		p.global_position = Vector3(front_at.x, floor_y + 0.1, front_at.z)
		p.velocity = Vector3.ZERO
		await _secs(0.3)
		var moved: float = Vector2(p.global_position.x - front_at.x, p.global_position.z - front_at.z).length()
		var eye: Vector3 = p.global_position + Vector3.UP * 1.6
		var aim: Vector3 = it.area.global_transform * it.interact_offset
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, eye + (aim - eye).normalized() * 3.0, 1 | Interactable.LAYER_INTERACTABLE)
		q.collide_with_areas = true
		q.exclude = [p.get_rid()]
		var hit: Dictionary = map.get_world_3d().direct_space_state.intersect_ray(q)
		var seen: bool = not hit.is_empty() and (hit["collider"] as Node == it.area or it.is_ancestor_of(hit["collider"] as Node))
		_check(moved < 0.5 and seen and it.get_prompt(p) != "", "%s: stood before it, \"%s\"%s" % [n.name, it.get_prompt(p).left(60), "" if seen else "  (the view meets %s)" % (str((hit["collider"] as Node).get_path()).right(60) if not hit.is_empty() else "nothing")])
	var spots: Array = get_tree().get_nodes_in_group(&"crate_spots").filter(func(c: Node) -> bool: return h.is_ancestor_of(c))
	_check(spots.size() == 2, "two places for the strongbox, %s" % str(spots.map(func(c: Node) -> int: return int(c.get("spot_index")))))


## The dead come up in the player's own rooms and find him.
func _dead() -> void:
	for stop: Array in [["auditorium", Vector3(-16, -14.3, -7.8)], ["catacombs", Vector3(-3, -18, 29)], ["balcony", Vector3(-12, -9.2, -24)], ["dressing rooms", Vector3(25.5, -13.6, -13)]]:
		map.director.kill_all(true)
		_put(stop[1] + Vector3.UP * 0.1)
		await _secs(0.4)
		var zone: StringName = ZoneVolume.zone_at(get_tree(), p.global_position)
		var spawns: Array = get_tree().get_nodes_in_group(&"zombie_spawns").filter(func(s: Node) -> bool:
			return h.is_ancestor_of(s) and (s as ZombieSpawn).zone_id == zone and (s as ZombieSpawn).global_position.distance_to(p.global_position) < 30.0)
		RoundManager.current_round = 6
		for i: int in mini(4, spawns.size()):
			map.director.activate_reserved(RoundManager.take_extra_spawn(), (spawns[i] as Node3D).global_position + Vector3.UP * 0.05)
		var t: float = 0.0
		var near: float = INF
		var got: int = 0
		while t < 22.0 and got < mini(4, spawns.size()):
			await _secs(0.5)
			t += 0.5
			got = 0
			for z: Zombie in map.director.active_zombies():
				var d: float = z.global_position.distance_to(p.global_position)
				near = minf(near, d)
				if d < 2.4:
					got += 1
		_check(spawns.size() >= 3 and got >= mini(3, spawns.size()), "%s (%s): %d rises near, %d of %d reach him in %.0f s (nearest %.1f m)" % [stop[0], zone, spawns.size(), got, mini(4, spawns.size()), t, near])
	map.director.kill_all(true)


func _story() -> void:
	var q: StringName = &"map00_theater"
	_check(QuestManager.has_quest(q) and QuestManager.is_active(q, &"s1_house"), "The Winter King waits for the lights")
	var lever: TheaterDevice = h.get_node("HouseBreaker") as TheaterDevice
	_use(lever)
	await _secs(0.5)
	_check(GameState.has_flag(&"theater_lights") and QuestManager.is_active(q, &"s2_reels"), "the breaker lights the house")
	for id: String in ["I", "II", "III"]:
		var reel: TheaterDevice = h.get_node("Reel_" + id) as TheaterDevice
		_check(reel.visible and reel.can_interact(p), "reel %s lies there (%s)" % [id, h.task()])
		_use(reel)
	_check(QuestManager.is_active(q, &"s3_film"), "three reels")
	_use(h.get_node("Projector") as Interactable)
	_check(QuestManager.is_active(q, &"s4_lines"), "the film runs")
	var order: Array = QuestManager.sequence_inputs(q, &"s4_lines")
	_use(h.get_node("Line_" + str(order[1])) as Interactable)
	_check(int(QuestManager.progress(q, &"s4_lines") if QuestManager.progress(q, &"s4_lines") != null else 0) == 0, "the wrong line lets the star slip")
	for k: Variant in order:
		_use(h.get_node("Line_" + str(k)) as Interactable)
	_check(QuestManager.is_active(q, &"s5_act"), "the star hangs (%s)" % str(order))
	_put(Vector3(-2, -13.5, 20))
	PerkManager.grant(p.player_id, &"hawkeye_brandy")
	var tier: int = PerkManager.tier_of(p.player_id, &"hawkeye_brandy")
	_use(h.get_node("Throne") as Interactable)
	_check(not QuestManager.holdout_state(q, &"s5_act").is_empty(), "the third act begins (%s)" % h.task())
	_put(Vector3(4, -13.5, 20))
	var t: float = 0.0
	while not QuestManager.is_complete(q) and t < 95.0:
		await _secs(1.0)
		t += 1.0
	_check(QuestManager.is_complete(q) and GameState.has_flag(&"theater_complete"), "and is played to its end (%.0f s)" % t)
	_check(PerkManager.tier_of(p.player_id, &"hawkeye_brandy") == tier + 1, "every tonic held is a tier stronger")
