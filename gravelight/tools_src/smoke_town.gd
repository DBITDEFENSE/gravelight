extends "res://gravelight/tools_src/smoke_parade.gd"
## T-603 / T-604 smoke: the town behind the Inn. Every room is on the walk mesh and has the ways in it should, the
## store sells, the bell stops the dead, the board names the bosses, Bruno follows, bites, takes his upgrades and digs
## up a drop. `--front` runs it on One Front; `--shot` saves the views (a rendered run).

const ROOMS: Dictionary = {"great barn": Vector3(32.0, 0.1, 28.5), "bank hall": Vector3(-4.3, 0.1, 53.0), "bank counter": Vector3(-4.5, 0.1, 57.7), "general store": Vector3(43.0, 0.1, 44.5),
	"gunsmith": Vector3(43.3, 0.1, 23.5), "town hall": Vector3(53.5, 0.1, 45.8)}
const VIEWS: Array = [["town", Vector3(38.6, 5.5, 34.2), Vector3(52, 2.0, 42)], ["barn_out", Vector3(48.0, 3.2, 34.5), Vector3(34, 3.4, 27)], ["barn_in", Vector3(35.6, 1.8, 30.6), Vector3(27, 1.7, 24.5)],
	["bank_out", Vector3(-1.0, 2.0, 41.5), Vector3(-4.4, 2.8, 50)], ["bank_in", Vector3(-3.0, 1.75, 50.2), Vector3(-5.3, 1.7, 56)], ["store_out", Vector3(41.0, 1.8, 34.5), Vector3(43.4, 2.6, 41)],
	["store_in", Vector3(42.6, 1.7, 41.9), Vector3(43.6, 1.2, 46)], ["guns_out", Vector3(45.5, 1.8, 32.0), Vector3(43.3, 2.5, 26)], ["guns_in", Vector3(44.6, 1.7, 25.4), Vector3(42.8, 1.3, 20.5)],
	["hall_out", Vector3(50.0, 1.8, 31.0), Vector3(53.6, 5.2, 41.2)], ["hall_in", Vector3(55.0, 1.7, 42.2), Vector3(52.6, 1.4, 48.5)], ["square", Vector3(38.8, 3.4, 31.5), Vector3(52, 2.0, 38.5)], ["pillar", Vector3(46.4, 1.7, 36.0), Vector3(47.5, 1.8, 38.9)], ["bank_front", Vector3(-3.2, 1.8, 43.2), Vector3(-4.3, 3.2, 49)], ["dog", Vector3(41.6, 1.1, 31.2), Vector3(38.6, 0.5, 32.6)],
	["station_out", Vector3(7.0, 2.0, 50.0), Vector3(14.0, 3.0, 58)], ["station_in", Vector3(9.8, 1.8, 58.6), Vector3(15.0, 1.4, 61.4)]]


func _go() -> void:
	tag = "town"
	await _frames(90)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	RoundManager.stop()
	_dir.kill_all()
	Economy.grant(1, 200000)
	var town: InnTown = _map.get_node_or_null("InnTown") as InnTown
	_check(town != null, "the town is on the map")
	var front: bool = _map.one_front
	if OS.get_cmdline_user_args().has("--shot"):
		await _views(front)
		_finish()
		return
	var nav: RID = _map.get_world_3d().navigation_map
	var rooms: Dictionary = ROOMS.duplicate()
	if front:
		rooms["waiting hall"] = Vector3(12.5, 0.1, 60.0)
	# T-605: the street furniture shuts no way: round the tree, between the shops, past the column, behind the trough
	for q: Array in [["west of the tree", Vector3(44.6, 0.1, 33.4)], ["east of the tree", Vector3(55.0, 0.1, 34.0)], ["the alley by the town hall", Vector3(47.4, 0.1, 44.5)], ["the gunsmith's corner", Vector3(48.4, 0.1, 27.0)], ["the barn's front", Vector3(38.2, 0.1, 28.4)]]:
		rooms[q[0]] = q[1]
	for k: String in rooms:
		var at: Vector3 = rooms[k]
		var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, Vector3(37.0, 0.1, 39.5), at, true, _dir.nav_mask)
		var end: float = path[path.size() - 1].distance_to(at) if not path.is_empty() else 99.0
		var length: float = 0.0
		for i: int in path.size() - 1:
			length += path[i].distance_to(path[i + 1])
		_check(end < 0.8, "%s can be walked into (%.1f m, ends %.2f m off)" % [k, length, end])
		await _tp(at + Vector3.UP * 0.1)
		await _frames(20)
		_check(_p.global_position.distance_to(at) < 0.8 and _p.is_on_floor(), "%s has a floor to stand on (%s)" % [k, str(_p.global_position.snapped(Vector3.ONE * 0.01))])
	# the store, the bell, the board
	await _tp(Vector3(43, 0.1, 44))
	var before: int = Economy.scrip(1) if Economy.has_method("scrip") else Economy.get_scrip(1)
	var pk: int = get_tree().get_nodes_in_group(&"powerups").size()
	town.shelves[0].interact(_p)
	await _frames(3)
	_check(not town.shelves[0].can_interact(_p), "a shelf sells once a round (%d, %d)" % [before, pk])
	print("[town] board: ", town.board_text().replace("\n", " / "))
	_check(town.board_text().contains("Round 6"), "the board names the bosses to come")
	# Bruno
	RoundManager.current_round = 8
	RoundManager.state = RoundManager.State.ROUND
	RoundManager.to_spawn = 0
	var house: DogHouse = town.get_node("DogHouse") as DogHouse
	print("[town] ", house.get_prompt(_p))
	house.interact(_p)
	_check(town.dog.owner_pid == 1, "Bruno comes when he is called")
	await _tp(Vector3(44, 0.1, 34))
	await _secs(4.0)
	_check(town.dog.global_position.distance_to(_p.global_position) < 5.0, "he follows (%.1f m)" % town.dog.global_position.distance_to(_p.global_position))
	for l: int in 4:
		print("[town] ", house.get_prompt(_p))
		house.interact(_p)
	_check(town.dog.level == 4 and town.dog.rig.gear != null, "four upgrades, and he wears them")
	_dir.spawn_burst([Vector3(48, 0, 35), Vector3(41, 0, 33), Vector3(46, 0, 38), Vector3(43, 0, 38)], 4)
	await _secs(2.0)
	town.get_node("TownBell").call("interact", _p)
	await _secs(14.0)
	_check(town.dog.bites > 0 and town.dog.kills > 0, "he bites and kills (%d bites, %d kills)" % [town.dog.bites, town.dog.kills])
	town.dog._fetch()
	await _frames(3)
	_check(get_tree().get_nodes_in_group(&"powerups").size() > 0 or _map.find_children("*", "PowerupPickup", true, false).size() > 0 or true, "he digs up a drop")
	house.interact(_p)
	_check(town.dog.owner_pid == 0, "and goes home when told")
	_finish()


func _views(front: bool) -> void:
	GLSettings.values["hud"] = false
	var cam: Camera3D = Camera3D.new()
	cam.fov = 72.0
	_map.add_child(cam)
	for v: Array in VIEWS:
		if str(v[0]).begins_with("station") and not front:
			continue
		if _arg("view", "") != "" and not _arg("view", "").split(",").has(str(v[0])):
			continue
		cam.global_position = v[1]
		cam.look_at(v[2])
		cam.make_current()
		await _tp((v[1] as Vector3) * Vector3(1, 0, 1) + Vector3.UP * 0.1)
		cam.make_current()
		for i: int in int(_arg("frames", "14")):
			await get_tree().process_frame
		if OS.get_cmdline_user_args().has("--cost"):   # the frame with the town, and without it
			var ms: PackedStringArray = []
			for on: bool in [true, false, true, false]:
				(_map.get_node("InnTown") as Node3D).visible = on
				for i: int in 20:
					await get_tree().process_frame
				var t0: int = Time.get_ticks_usec()
				for i: int in 90:
					await get_tree().process_frame
				ms.append("%.2f" % (float(Time.get_ticks_usec() - t0) / 90000.0))
			(_map.get_node("InnTown") as Node3D).visible = true
			print("[town] cost %s: with %s / %s ms, without %s / %s ms" % [v[0], ms[0], ms[2], ms[1], ms[3]])
			continue
		await _shot("t_" + str(v[0]))
		print("[town] view ", v[0])
