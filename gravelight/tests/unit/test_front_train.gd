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
	var path := Express.Service.main_curve(cfg)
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
		assert_lt(ClimbLink._v3(drive.stands[i].pos).distance_to(ClimbLink._v3(cfg.stages[i].flights[0].foot)),[72.0, 12.0][i])   # (T-606: the Inn's stands at the grounds' road gate; the station is across the town from it)


# T-568, T-584: the Express goes round a ring of four stops.
const Express := preload("res://gravelight/world/front_express.gd")
const Conductor := preload("res://gravelight/world/front_conductor.gd")


func _service() -> Express.Service:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = GLData.load_json("res://data/gravelight/front_express.json")
	line.link = line.cfg
	line.path = Express.Service.main_curve(line.cfg)
	var at := Vector3.ZERO
	for row: Dictionary in links.districts:
		if str(row.id) == str(line.cfg.branch.district):
			at = ClimbLink._v3(row.origin)
	line.north = Express.Service.branch_curve(line.path, line.cfg, at)
	line.measure(at)
	line.set_meta(&"origin", at)
	return line


## Where the middle of the coaches is, `u` metres round the ring.
func _at(line: Express.Service, u: float) -> Vector3:
	var spot: Array = line.place(u)
	return (line.north if spot[0] else line.path).sample_baked(float(spot[1]))


func test_every_round_calls_at_each_stop_and_the_old_crossing_is_still_one_ride() -> void:
	var line := _service()
	assert_eq(line.stop_count(), 4)
	assert_eq((line.cfg.names as Array).size(), 4, "a name for every stop")
	for home in 4:
		line.home = home
		line.state = &"ride"
		var seen := [home]
		var at := home
		var run := 0.0
		for leg in 3:
			var to := line.next_stop(at)
			assert_does_not_have(seen, to, "round %d never calls twice at a stop" % home)
			assert_true(line.runs_on(to), "round %d goes on from stop %d" % [home, to])
			assert_eq(absi(to - at) % 2, 1, "stops %d and %d are neighbours on the ring" % [at, to])
			assert_lt(absf(line.way(at, to)), line.lap_m * 0.5, "so the leg is the track between them, not the long way")
			assert_true(line.cfg.legs.has("%d-%d" % [mini(at, to), maxi(at, to)]), "a time for the leg %d-%d" % [at, to])
			run += line.way(at, to)
			seen.append(to)
			at = to
		assert_eq(line.next_stop(at), home, "round %d ends where it began" % home)
		assert_false(line.runs_on(home), "and the trip ends there")
		assert_almost_eq(absf(run + line.way(at, home)), line.lap_m, 0.01, "round %d is once round the ring" % home)
		line.state = &"idle"
		assert_eq(line.next_stop(home), seen[1], "the stop a platform names is the first of its own round")
	line.state = &"idle"
	assert_eq(line.next_stop(0), 1, "Inn to Kaltenbrunn is still the first ride")
	assert_eq(line.next_stop(1), 0, "and Kaltenbrunn to the Inn")
	assert_eq(line.next_stop(3), 0, "the airfield halt's first stop is the Inn")
	assert_eq(line.next_stop(2), 3, "and the quay's is the halt")


func test_kaltenbrunn_gate_distinguishes_through_train_from_return_ticket() -> void:
	var train := _service()
	var gate: Train.Terminal = autofree(Train.Terminal.new())
	gate.side = 1
	gate.train = train
	var p: Player = autofree(Player.new())
	train.home = 0
	train.dock = 1
	train.state = &"dwell"
	assert_string_contains(gate.get_prompt(p), "Totenhafen")
	train.state = &"cooldown"
	assert_string_contains(gate.get_prompt(p), "Crossroads Inn")
	train.state = &"idle"
	assert_string_contains(gate.get_prompt(p), "Crossroads Inn")
	train.dock = 0
	assert_string_contains(gate.get_prompt(p), "Crossroads Inn")
	assert_string_contains(gate.get_prompt(p), "Free call")


func test_the_ring_is_one_track_and_a_locomotive_can_take_its_curves() -> void:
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
	# T-584: the way into Kaltenbrunn was a 14 m kink; it is a curve a train can take at speed now
	var throat := INF
	var d3 := 2.0
	while d3 < main - 2.0:
		throat = minf(throat, 2.0 / maxf(Art.pose(line.path, d3 - 1.0).basis.x.angle_to(Art.pose(line.path, d3 + 1.0).basis.x), 0.0001))
		d3 += 1.0
	assert_gt(throat, 20.0, "nor on the main line (%.1f m)" % throat)
	# the ring closes: its last rail is the main line's first, and runs straight onto it
	var far := line.north.get_baked_length()
	assert_lt(line.north.sample_baked(far).distance_to(line.path.sample_baked(0.0)), 0.02, "the ring ends where the main line begins")
	assert_lt(rad_to_deg(Art.pose(line.north, far - 0.5).basis.x.angle_to(Art.pose(line.path, 0.5).basis.x)), 1.5, "and runs onto it without a kink")
	# the coaches stand at the quay halt's gates, doors to the platform
	var origin: Vector3 = line.get_meta(&"origin")
	var stand := line.north.sample_baked(float(line.stand(2)[1]))
	var ticket := ClimbLink._v3(line.cfg.stations[2]) + origin
	assert_lt(absf(stand.x - ticket.x), 0.1, "the coaches' middle is at the middle of the ticket line")
	assert_almost_eq(absf(stand.z - ticket.z), float(line.cfg.sill_m), 0.15, "a door's width from the gates")
	assert_almost_eq(stand.y + float(line.cfg.deck_m), ticket.y, 0.02, "the coach floor is level with the platform")
	# and at the airfield halt, on a straight long enough for the two coaches
	var halt: Dictionary = line.cfg.ring.halt
	var here := _at(line, line.stop_u(3))
	assert_lt(Vector2(here.x - float(halt.at[0]), here.z - float(halt.at[2])).length(), 0.05, "the halt's stand is where its platform is set down")
	assert_almost_eq(here.y + float(line.cfg.deck_m), float(line.cfg.stages[3].top), 0.02, "the coach floor is level with the halt's platform")
	for off: float in [-6.0, -3.0, 3.0, 6.0]:
		assert_lt(absf(_at(line, line.stop_u(3) + off).x - here.x), 0.03, "the coaches stand straight at the halt (%.0f m)" % off)


func test_a_train_never_jumps_on_any_ride_or_call() -> void:
	var line := _service()
	for from in 4:
		for to in 4:
			if from == to:
				continue
			for paid: bool in [true, false]:
				line.state = &"idle"
				if paid and to != line.next_stop(from) and from != line.next_stop(to):
					continue   # (a ticket only ever rides between neighbours)
				line.state = &"ride" if paid else &"call"
				line.dock = from
				line.goal = to
				var run: float = line.way(from, to)
				var fastest := 0.0
				var last := Vector3.INF
				var steps := int(line.seconds() * 60.0)
				for k in steps + 1:
					var here := _at(line, line.stop_u(from) + run * line.ease_run(float(k) / steps))
					if last != Vector3.INF:
						fastest = maxf(fastest, here.distance_to(last) * 60.0)
					last = here
				var what := "%s %d-%d" % ["ride" if paid else "call", from, to]
				assert_lt(last.distance_to(_at(line, line.stop_u(to))), 0.05, "%s ends at its stop, whichever lap it is on" % what)
				assert_lt(fastest, 26.0, "%s: never faster than 26 m/s, so never a jump (%.1f)" % [what, fastest])
				assert_lte(absf(run), line.lap_m * 0.5 + 0.01, "%s takes the shorter way round" % what)


func test_the_train_turns_at_kaltenbrunn_and_is_whole_everywhere() -> void:
	var line := _service()
	# two rounds: the stock faces the other way on the second, and no point of the train ever jumps
	var reach := float(line.cfg.engine_offset_m) + float(line.cfg.engine_wheelbase_m) * 0.5
	for d: float in [-reach, -float(line.cfg.wagon_offset_m), 0.0, float(line.cfg.wagon_offset_m), reach]:
		var last := Vector3.INF
		var worst := 0.0
		var u := -40.0
		while u < line.lap_m * 2.0 + 40.0:
			var ref: Array = line.place(u)
			var here: Vector3 = line._rail(ref[0], float(ref[1]) + float(ref[2]) * d)
			if last != Vector3.INF:
				worst = maxf(worst, here.distance_to(last))
			last = here
			u += 0.5
		assert_lt(worst, 0.56, "a point %.1f m from the train's middle moves no faster than the train (%.2f m a step)" % [d, worst])
	assert_eq(float(line.place(line.stop_u(0))[2]), 1.0, "on the first round the first coach leads out of the Inn")
	assert_eq(float(line.place(line.stop_u(0) + line.lap_m)[2]), -1.0, "on the second the train has been turned")
	assert_lt(_at(line, line.stop_u(0)).distance_to(_at(line, line.stop_u(0) + line.lap_m)), 0.02, "and stands at the same platform")
	# both ends of the train fit between Kaltenbrunn's stand and its buffer stop
	var nose := float(line.cfg.engine_offset_m) + float(line.cfg.power.tip_m)   # (T-588: a power car's prow, from the train's middle)
	assert_lt(nose, float(line.cfg.coach_centre_m[1]) - 0.6, "a power car's prow stops short of the buffer stop (%.2f m)" % nose)
	# T-588: the cars are joined over the bogies they share: the next car's first bogie is this one's second, and the
	# end walls of two neighbours keep off one another in the ring's tightest curve
	var pivot := float(line.cfg.seat_spacing_m)
	assert_almost_eq(float(line.cfg.coach_wheelbase_m), pivot, 0.001, "a coach rides between the middle bogie and its outer one")
	assert_almost_eq(float(line.cfg.wagon_offset_m) - float(line.cfg.wagon_wheelbase_m) * 0.5, pivot, 0.001, "the van's first bogie is the coach's second")
	assert_almost_eq(float(line.cfg.engine_offset_m) - float(line.cfg.engine_wheelbase_m) * 0.5, float(line.cfg.wagon_offset_m) + float(line.cfg.wagon_wheelbase_m) * 0.5, 0.001, "a power car's first bogie is the van's second")
	var gap := float(line.cfg.wagon_offset_m) - float(line.cfg.wagon.half_m) - pivot * 0.5 - float(line.cfg.coach.out_m)
	var bend := (pivot * 0.5 + float(line.cfg.wagon_wheelbase_m) * 0.5) / 24.0   # (the turn between the two on the 24 m curve)
	assert_gt(gap, float(line.cfg.stock.sill[1]) * bend, "a coach's and the van's end walls do not meet in the tightest curve (%.2f m apart)" % gap)
	assert_gt(float(line.cfg.coach.out_m), float(GLData.load_json("res://data/gravelight/front_train.json").express_raid.end_m) + 0.05, "a rider walks to the bench, not through the end wall")


func test_the_conductor_has_a_joke_for_every_leg_and_the_squad_hears_the_same_one() -> void:
	var cfg := GLData.load_json(Conductor.DATA)
	var jokes: Array = cfg.jokes
	assert_gt(jokes.size(), 20, "enough jokes for a long match")
	var seen := {}
	for j: String in jokes:
		assert_false(seen.has(j), "no joke twice: %s" % j.left(40))
		seen[j] = true
		assert_lt(j.length(), 170, "a joke fits two lines of subtitle: %s" % j.left(40))
		assert_gt(Conductor.say_s(j, cfg), 2.5, "and stays up long enough to read")
	var order := Conductor.shuffled(jokes.size(), 1944)
	assert_eq(order, Conductor.shuffled(jokes.size(), 1944), "the same order on every machine of a match")
	assert_ne(order, Conductor.shuffled(jokes.size(), 1945), "another match, another order")
	var sorted := Array(order)
	sorted.sort()
	assert_eq(sorted, range(jokes.size()), "every joke comes round once")
	var line := _service()
	var told := {}
	for lap in 3:
		for stop in 4:
			var u := line.stop_u(stop) + lap * line.lap_m
			assert_gt(absf(line.way(stop, (stop + 1) % 4)), float(cfg.leg_m), "leg_m is shorter than the leg from stop %d" % stop)
			for slot in int(cfg.jokes_per_leg):
				var pick := Conductor.joke_at(order, u, slot, float(cfg.leg_m))
				assert_between(pick, 0, jokes.size() - 1, "a joke for stop %d, lap %d" % [stop, lap])
				told[pick] = true
	assert_gt(told.size(), 12, "three rounds do not hear the same few jokes over again (%d different)" % told.size())
	assert_eq(Conductor.joke_at(PackedInt32Array(), 0.0, 0, 40.0), -1, "no jokes, nothing said")


## T-586 (the owner: "add some voice quotes as well to him and the train station guy. And make the train station
## guy look better too"): everything the conductor says has a take with the same words, and he has a modelled body.
func test_every_line_of_the_conductor_has_a_take_and_he_has_a_modelled_body() -> void:
	var cfg := GLData.load_json(Conductor.DATA)
	var express := GLData.load_json("res://data/gravelight/front_express.json")
	var takes: Dictionary = Conductor.takes()
	var said: Array = (cfg.jokes as Array).duplicate()
	for stop: String in express.names:
		said.append(str(cfg.next_stop).format({"stop": stop}))
	assert_eq((cfg.arrivals as Array).size(), (express.names as Array).size(), "a call for every stop he draws in at")
	said.append_array(cfg.arrivals)
	said.append(str(express.moon.text.conductor_open))
	said.append(str(express.moon.text.conductor_go))
	for text: String in said:
		assert_true(takes.has(text), "a CND line says: %s" % text.left(50))
		if takes.has(text):
			assert_ne(GLVO.audio_path(StringName(str(takes[text]))), "", "%s is baked" % str(takes[text]))
	assert_eq(takes.size(), said.size(), "and no CND line that the game never says")
	var look: Dictionary = cfg.look
	assert_true(PeopleBodies.available(str(look.person)), "his body is one of the cast's")
	for extra: String in look.get("extras", []):
		assert_true(CinemaPerson.EXTRAS.has(extra), "%s is a piece CinemaPerson makes" % extra)
	assert_true((cfg.look_plain as Dictionary).has("base"), "the dressed body is kept for a machine without the cast")


# ---- T-588: how the trains move (the owner: "the trains movement it feels jerky and glitchy")

func test_a_run_pulls_away_and_stops_without_a_jolt() -> void:
	for ramp: float in [0.2, 0.35, 0.5]:
		assert_eq(Train.glide(0.0, ramp), 0.0)
		assert_almost_eq(Train.glide(1.0, ramp), 1.0, 0.000001)
		assert_almost_eq(Train.glide(0.5, ramp), 0.5, 0.000001, "half the way in half the time")
		var n := 2000
		var last := 0.0
		var fastest := 0.0
		var steps: Array[float] = []
		for i in range(1, n + 1):
			var here := Train.glide(float(i) / n, ramp)
			assert_gte(here, last, "never backwards (ramp %.2f, step %d)" % [ramp, i])
			steps.append(here - last)
			fastest = maxf(fastest, (here - last) * n)
			last = here
			assert_almost_eq(Train.glide(1.0 - float(i) / n, ramp), 1.0 - here, 0.000001, "it brakes as it pulled away")
		assert_almost_eq(fastest, 1.0 / (1.0 - ramp), 0.002, "its speed between the ramps is the whole run over the time left")
		# the pull (the change of speed from one step to the next) starts at nothing and never jumps
		var hardest := 0.0
		for i in range(1, steps.size()):
			hardest = maxf(hardest, absf(steps[i] - steps[i - 1]))
		assert_lt(absf(steps[1] - steps[0]), hardest * 0.02, "no pull in the first instant (ramp %.2f)" % ramp)
		assert_lt(absf(steps[steps.size() - 1] - steps[steps.size() - 2]), hardest * 0.02, "nor in the last")
		for i in range(2, steps.size()):
			assert_lt(absf((steps[i] - steps[i - 1]) - (steps[i - 1] - steps[i - 2])), hardest * 0.02, "the pull never jumps (ramp %.2f, step %d)" % [ramp, i])
	# the old run (a smoothstep over the whole of it) began at its hardest pull
	var old_first := smoothstep(0.0, 1.0, 0.002) - 2.0 * smoothstep(0.0, 1.0, 0.001)
	var new_first := Train.glide(0.002, 0.35) - 2.0 * Train.glide(0.001, 0.35)
	assert_lt(absf(new_first), absf(old_first) * 0.05)
	var cfg := GLData.load_json("res://data/gravelight/front_express.json")
	assert_between(float(cfg.glide_ramp), 0.2, 0.5)


func test_a_vehicle_rides_on_two_bogies() -> void:
	# on straight rails: its middle on the rails, its length along them
	var straight := func(m: float) -> Vector3: return Vector3(m, 5.0, 2.0)
	var on := Train.ride(straight, 10.0, 4.0)
	assert_almost_eq(on.origin, Vector3(10.0, 5.0, 2.0), Vector3.ONE * 0.0001)
	assert_almost_eq(on.basis.x, Vector3.RIGHT, Vector3.ONE * 0.0001)
	assert_almost_eq(on.basis.y, Vector3.UP, Vector3.ONE * 0.0001)
	var back := Train.ride(straight, 10.0, 4.0, Basis(Vector3.UP, PI))
	assert_almost_eq(back.basis.x, Vector3.LEFT, Vector3.ONE * 0.0001, "turned about, it faces back down the line")
	assert_almost_eq(back.origin, on.origin, Vector3.ONE * 0.0001)
	# on a curve of 25 m: both bogies on the rails, the middle inside the curve by the chord's height, and its
	# length along the chord (so it has turned half-way into the curve when its leading bogie has)
	var r := 25.0
	var on_curve := func(m: float) -> Vector3: return Vector3(sin(m / r) * r, 5.0, (1.0 - cos(m / r)) * r)
	var w := 8.0
	var at := Train.ride(on_curve, 30.0, w)
	var centre := Vector3(0.0, 5.0, r)
	var sag := r * (1.0 - cos(w * 0.5 / r))
	assert_almost_eq(at.origin.distance_to(centre), r - sag, 0.0001, "its middle cuts the curve by %.2f m" % sag)
	assert_almost_eq(at.basis.x.dot((at.origin - centre).normalized()), 0.0, 0.0001, "and it lies across the radius")
	assert_almost_eq(at.basis.determinant(), 1.0, 0.0001)
	var chord := 2.0 * r * sin(w * 0.5 / r)
	for end: float in [-0.5, 0.5]:
		assert_almost_eq((at * Vector3(end * chord, 0.0, 0.0)).distance_to(centre), r, 0.001, "a bogie on the rails")
	# past the end of a track a vehicle runs straight on
	var short := Train.curve([[0, 5, 0], [10, 5, 0]], 0.1)
	assert_almost_eq(Train.rail_of(short, 12.0), Vector3(12.0, 5.0, 0.0), Vector3.ONE * 0.001)
	assert_almost_eq(Train.rail_of(short, -3.0), Vector3(-3.0, 5.0, 0.0), Vector3.ONE * 0.001)
	assert_almost_eq(Train.rail_of(short, 4.0), Vector3(4.0, 5.0, 0.0), Vector3.ONE * 0.001)


func test_the_express_keeps_one_speed_round_the_whole_ring() -> void:
	var line := _service()
	assert_almost_eq(line.path.bake_interval, float(line.cfg.bake_m), 0.0001, "the main line is baked as the data says")
	assert_almost_eq(line.north.bake_interval, float(line.cfg.bake_m), 0.0001, "and so is the ring")
	# every bogie of the train, a step of 25 cm at a time (a tick at 15 m/s), twice round: each step moves it 25 cm,
	# also where the ring's end runs onto the main line's start (it lost and gained 3 to 5 cm there)
	var reach := float(line.cfg.engine_offset_m) + float(line.cfg.engine_wheelbase_m) * 0.5
	for d: float in [-reach, -float(line.cfg.wagon_offset_m), -2.1, 2.1, float(line.cfg.wagon_offset_m), reach]:
		var last := Vector3.INF
		var shortest := INF
		var longest := 0.0
		var u := line.stop_u(1) + 2.0   # (the train turns at Kaltenbrunn: it stands there, it never passes)
		while u < line.stop_u(1) + line.lap_m - 2.0:
			var ref: Array = line.place(u)
			var here: Vector3 = line._rail(ref[0], float(ref[1]) + float(ref[2]) * d)
			if last != Vector3.INF:
				shortest = minf(shortest, here.distance_to(last))
				longest = maxf(longest, here.distance_to(last))
			last = here
			u += 0.25
		assert_gt(shortest, 0.2490, "a bogie %.1f m from the middle never lags (%.4f m in a 25 cm step)" % [d, shortest])
		assert_lt(longest, 0.2504, "and never leaps (%.4f m)" % longest)   # (0.1 mm is the engine's own rounding of a place 700 m along a curve)
	# the stock is whole on a curve: a coach and the van turn about the one bogie they share
	var gap := 0.0
	var u2 := line.stop_u(1) + 30.0
	while u2 < line.stop_u(1) + line.lap_m - 30.0:
		var ref2: Array = line.place(u2)
		var on_north: bool = ref2[0]
		var rail := func(m: float) -> Vector3: return line._rail(on_north, m)
		var coach := Train.ride(rail, float(ref2[1]) + float(line.cfg.seat_spacing_m) * 0.5, float(line.cfg.coach_wheelbase_m))
		var wagon := Train.ride(rail, float(ref2[1]) + float(line.cfg.wagon_offset_m), float(line.cfg.wagon_wheelbase_m))
		var here := (coach * Vector3(float(line.cfg.coach_wheelbase_m) * 0.5, 0, 0)).distance_to(wagon * Vector3(-float(line.cfg.wagon_wheelbase_m) * 0.5, 0, 0))
		gap = maxf(gap, here)
		u2 += 1.0
	assert_lt(gap, 0.04, "a coach's and the van's ends keep together round the ring (%.3f m; a chord is a little shorter than its arc)" % gap)


func test_a_clients_clock_follows_the_hosts_without_a_hop() -> void:
	var link: Dictionary = GLData.load_json("res://data/gravelight/world_links.json").train
	var line: Train = autofree(Train.new())
	line.cfg = GLData.load_json("res://data/gravelight/front_train.json")
	line.link = link
	line.state = &"ride"
	var dt := 1.0 / 60.0
	var share := float(line.cfg.get("resync_share", 0.1))
	# the host's clock arrives five times a second, each packet a different time on its way (20 to 70 ms)
	var rng := RandomNumberGenerator.new()
	rng.seed = 588
	line._host_clock(0.0, true)
	var host := 0.0
	var due: Array = []   # [[arrives at, the host's clock when it left]]
	var slowest := INF
	var fastest := 0.0
	var worst := 0.0
	for tick in 600:
		host += dt
		if tick % 12 == 0:
			due.append([host + rng.randf_range(0.02, 0.07), host])
		while not due.is_empty() and float(due[0][0]) <= host:
			line._host_clock(float(due[0][1]), false)
			due.pop_front()
		var before := line.elapsed
		line._advance(dt)
		slowest = minf(slowest, line.elapsed - before)
		fastest = maxf(fastest, line.elapsed - before)
		if tick > 120:
			worst = maxf(worst, absf((host - line.elapsed) - 0.045))
	assert_gt(slowest, dt * (1.0 - share) - 0.000001, "the clock never stops or runs back (%.4f s in a tick)" % slowest)
	assert_lt(fastest, dt * (1.0 + share) + 0.000001, "and never hops on (%.4f s)" % fastest)
	assert_lt(worst, 0.04, "it keeps a steady step behind the host (%.3f s off)" % worst)
	# a clock far out is simply set, and so is the clock of a run that has only now begun
	line._host_clock(line.elapsed + 3.0, false)
	assert_almost_eq(line._behind, 0.0, 0.000001)
	var set_to := line.elapsed
	line._advance(dt)
	assert_almost_eq(line.elapsed, set_to + dt, 0.000001)
	line._host_clock(0.2, true)
	assert_almost_eq(line.elapsed, 0.2, 0.000001)
	assert_almost_eq(line._elapsed_was, 0.2, 0.000001, "nothing is drawn between the old clock and the new")

