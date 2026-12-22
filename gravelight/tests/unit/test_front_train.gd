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
