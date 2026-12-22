extends GutTest
const Train := preload("res://gravelight/world/front_train.gd")
const Art := preload("res://gravelight/world/front_train_art.gd")


func test_both_orientations_stay_inside_the_tunnel() -> void:
	var link: Dictionary = GLData.load_json("res://data/gravelight/world_links.json").train
	var cfg := GLData.load_json("res://data/gravelight/front_train.json")
	var path := Train.curve(link.points)
	var length := path.get_baked_length()
	assert_gt(length, 185.0)
	var max_heading_change := 0.0
	var min_gap := INF
	var previous := Vector3.RIGHT
	for i in 201:
		var t := lerpf(float(cfg.clearance_m), length - float(cfg.clearance_m), i / 200.0)
		var front := Art.pose(path, t + cfg.car_spacing_m * 0.5)
		var back := Art.pose(path, t - cfg.car_spacing_m * 0.5)
		max_heading_change = maxf(max_heading_change, previous.angle_to(front.basis.x))
		min_gap = minf(min_gap, front.origin.distance_to(back.origin))
		previous = front.basis.x
	assert_lt(max_heading_change, deg_to_rad(15.0), "a coupled car cannot pivot abruptly at a route knot")
	assert_gt(min_gap, 3.35, "the tubs never intersect")
	assert_gt(float(cfg.clearance_m), float(cfg.car_spacing_m) * 0.5 + 1.68, "both end buffers fit")


func test_each_boarding_window_finishes_before_the_next_stop() -> void:
	var link: Dictionary = GLData.load_json("res://data/gravelight/world_links.json").train
	var cfg := GLData.load_json("res://data/gravelight/front_train.json")
	assert_eq(cfg.attack_windows.size(), 2)
	var free := 0.0
	for t: float in cfg.attack_windows:
		assert_gt(t * float(link.duration), free)
		free = t * float(link.duration) + float(cfg.defend_s)
	assert_lt(free, float(link.duration))
	assert_gt(float(cfg.defend_s), float(cfg.climb_s) + float(cfg.attack_delay_s))


func test_host_packet_occupancy_is_a_snapshot() -> void:
	var train := Train.new()
	autofree(train)
	train.cfg = {"sync_s":0.25}
	var prior: Variant = GameState.flags.get(Train.FLAG)
	train.dock = 1
	train.state = &"ride"
	train.elapsed = 12.25
	train.riders.append(4)
	train._publish()
	var packet: Dictionary = GameState.flags[Train.FLAG]
	train.riders.clear()
	assert_eq(packet.p.size(), 1)
	assert_eq(packet.p[0], 4)
	assert_eq(packet.s, &"ride")
	assert_eq(packet.d, 1)
	assert_eq(packet.t, 12.25)
	if prior == null:
		GameState.flags.erase(Train.FLAG)
	else:
		GameState.flags[Train.FLAG] = prior


func test_express_has_an_independent_first_crossing_from_both_ends() -> void:
	var cfg := GLData.load_json("res://data/gravelight/front_express.json")
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var path := Train.curve(cfg.points)
	assert_true(cfg.requires.is_empty())
	assert_true(links.bomber.requires.is_empty())
	assert_has(links.train.requires,"power")
	assert_has(links.train.requires,"F_CHAPEL")
	var start := float(cfg.coach_centre_m[0])
	var end := path.get_baked_length() - float(cfg.coach_centre_m[1])
	assert_gt(start, float(cfg.seat_spacing_m))
	assert_gt(path.get_baked_length() - end, float(cfg.engine_offset_m))
	for side in 2:
		var platform := ClimbLink._v3(cfg.platforms[side])
		var ticket := ClimbLink._v3(cfg.stations[side])
		assert_lt(ticket.distance_to(platform), 2.0, "operable from the arrival pad")
		assert_lt(absf(path.sample_baked(start if side == 0 else end).x - ticket.x), 0.5)
	for i in 100:
		var at := lerpf(start, end, i / 99.0)
		var loco := Art.pose(path, at + float(cfg.engine_offset_m))
		var carriage := Art.pose(path, at + float(cfg.seat_spacing_m)*0.5)
		assert_gt(loco.origin.distance_to(carriage.origin),9.1,"engine clears passenger coach")
		assert_gt(carriage.origin.y,4.0,"through traffic clears the deck")


func test_road_bikes_cover_both_entrances() -> void:
	var drive: Dictionary = GLData.load_json("res://data/gravelight/front_road.json").drive
	var cfg := GLData.load_json("res://data/gravelight/front_express.json")
	assert_has(drive.zones,"SWITCH")
	assert_has(drive.zones,"A_MINEHEAD")
	assert_eq(drive.stands.size(),2)
	for i in 2:
		# T-567: the platforms are up on the viaduct now, so a stand is measured to the foot of its platform's stair
		assert_lt(ClimbLink._v3(drive.stands[i].pos).distance_to(ClimbLink._v3(cfg.stages[i].flights[0].foot)),12.0)


# T-568: the Express goes round three stops.
const Express := preload("res://gravelight/world/front_express.gd")


func _service() -> Express.Service:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = GLData.load_json("res://data/gravelight/front_express.json")
	line.link = line.cfg
	line.path = Train.curve(line.cfg.points)
	var at := Vector3.ZERO
	for row: Dictionary in links.districts:
		if str(row.id) == str(line.cfg.branch.district):
			at = ClimbLink._v3(row.origin)
	line.north = Express.Service.branch_curve(line.path, line.cfg, at)
	var junction := line.path.get_point_position(int(line.cfg.branch.junction))
	line.turn.x = line.path.get_closest_offset(junction) + float(line.cfg.branch.turn_m)
	line.turn.y = line.north.get_closest_offset(line.path.sample_baked(line.turn.x))
	line.set_meta(&"origin", at)
	return line


func test_every_round_calls_at_each_stop_and_the_old_crossing_is_still_one_ride() -> void:
	var line := _service()
	assert_eq(line.stop_count(), 3)
	for home in 3:
		line.home = home
		line.state = &"ride"
		var seen := [home]
		var at := home
		for leg in 2:
			at = line.next_stop(at)
			assert_does_not_have(seen, at, "round %d never calls twice at a stop" % home)
			assert_true(line.runs_on(at), "round %d goes on from stop %d" % [home, at])
			assert_true(line.cfg.legs.has("%d-%d" % [mini(seen[-1], at), maxi(seen[-1], at)]), "a time for the leg")
			seen.append(at)
		assert_eq(line.next_stop(at), home, "round %d ends where it began" % home)
		assert_false(line.runs_on(home), "and the trip ends there")
		line.state = &"idle"
		assert_eq(line.next_stop(home), seen[1], "the stop a platform names is the first of its own round")
	line.state = &"idle"
	assert_eq(line.next_stop(0), 1, "Inn to Kaltenbrunn is still the first ride")
	assert_eq(line.next_stop(1), 0, "and Kaltenbrunn to the Inn")


func test_the_branch_is_one_track_with_the_main_line_and_a_locomotive_can_take_its_curves() -> void:
	var line := _service()
	var main := line.path.get_baked_length()
	var shared := line.north.get_closest_offset(line.path.get_point_position(int(line.cfg.branch.junction)))
	for i in 40:
		var d := shared * i / 39.0
		assert_lt(line.north.sample_baked(d).distance_to(line.path.sample_baked(main - d)), 0.02, "the same rails %d m from Kaltenbrunn's buffer" % d)
	var tight := INF
	var steep := 0.0
	var d2 := shared + 2.0
	while d2 < line.north.get_baked_length() - 2.0:
		var a := Art.pose(line.north, d2 - 1.0).basis.x
		var b := Art.pose(line.north, d2 + 1.0).basis.x
		tight = minf(tight, 2.0 / maxf(a.angle_to(b), 0.0001))
		steep = maxf(steep, absf(a.y))
		d2 += 1.0
	assert_gt(tight, 18.0, "no curve tighter than the locomotive can take (%.1f m)" % tight)
	assert_lt(steep, 0.06, "no grade steeper than 6 in 100 (%.3f)" % steep)
	# the coaches stand at the quay halt's gates, doors to the platform
	var origin: Vector3 = line.get_meta(&"origin")
	var stand := line.north.sample_baked(float(line.stand(2)[1]))
	var ticket := ClimbLink._v3(line.cfg.stations[2]) + origin
	assert_lt(absf(stand.x - ticket.x), 0.1, "the coaches' middle is at the middle of the ticket line")
	assert_almost_eq(absf(stand.z - ticket.z), float(line.cfg.sill_m), 0.15, "a door's width from the gates")
	assert_almost_eq(stand.y + float(line.cfg.deck_m), ticket.y, 0.02, "the coach floor is level with the platform")
	assert_gt(float(line.cfg.branch.stand_m), float(line.cfg.seat_spacing_m), "the far coach clears the buffer")


func test_a_train_never_jumps_on_any_leg() -> void:
	var line := _service()
	line.state = &"ride"
	for pair: Array in [[0, 1], [1, 0], [1, 2], [2, 1], [0, 2], [2, 0]]:
		line.dock = pair[0]
		line.goal = pair[1]
		var fastest := 0.0
		var last := Vector3.INF
		var steps := int(line.seconds() * 60.0)
		for k in steps + 1:
			var at: Array = line.along(pair[0], pair[1], float(k) / steps)
			var here: Vector3 = (line.north if at[0] else line.path).sample_baked(float(at[1]))
			if last != Vector3.INF:
				fastest = maxf(fastest, here.distance_to(last) * 60.0)
			last = here
		# (a stop on the shared rails is the same place on either curve)
		var ends: Array[Vector3] = []
		for spot: Array in [line.along(pair[0], pair[1], 0.0), line.stand(pair[0]), line.along(pair[0], pair[1], 1.0), line.stand(pair[1])]:
			ends.append((line.north if spot[0] else line.path).sample_baked(float(spot[1])))
		assert_lt(ends[0].distance_to(ends[1]), 0.02, "leg %s starts at its stop" % [pair])
		assert_lt(ends[2].distance_to(ends[3]), 0.02, "leg %s ends at its stop" % [pair])
		assert_lt(fastest, 24.0, "leg %s: never faster than 24 m/s, so never a jump (%.1f)" % [pair, fastest])
