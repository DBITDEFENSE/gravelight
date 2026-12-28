extends GutTest
## T-594: what a blast does to the Express (gravelight/world/ride_rock.gd; Service.blast, _ride_rock, _mark in
## gravelight/world/front_express.gd; Stock.spans, lanterns, dish_glow, soot, dust, rack; the numbers are "rock" in
## data/gravelight/front_express.json). What these hold: the spring's curve is the same however the time is cut,
## swings from side to side and comes to rest; a blast is felt by how near and how large it is and not beyond its
## reach; it shoves a car away from it, out to what the data says when it is felt whole; blast on blast adds up and
## the stops hold a body at `most` times that however many there are and whenever they come; a coach's lamps go out
## and flutter back; the set's six bodies are where the gangways' walls say; every blast that Effects draws reaches
## the train; and on a set made by hand (its two coaches as they are built) a blast beside the first coach rocks
## that coach the most, puts both its lamps out and their dishes with them, starts its dust, breaks glass in its
## rack and leaves a soot mark on the flank toward it, and everything is as it was a few seconds on.
const Train := preload("res://gravelight/world/front_train.gd")
const Express := preload("res://gravelight/world/front_express.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const Ride := preload("res://gravelight/world/ride_mesh.gd")
const FILE := "res://data/gravelight/front_express.json"


func _rock() -> Dictionary:
	return GLData.load_json(FILE).rock


## The Express as the map would make it, but off the tree: its numbers and its tracks (as test_ride_gangway's).
func _service() -> Express.Service:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = GLData.load_json(FILE)
	line.link = line.cfg
	line.path = Express.Service.main_curve(line.cfg)
	var at := Vector3.ZERO
	for row: Dictionary in links.districts:
		if str(row.id) == str(line.cfg.branch.district):
			at = ClimbLink._v3(row.origin)
	line.north = Express.Service.branch_curve(line.path, line.cfg, at)
	line.measure(at)
	return line


## That service with six vehicles in the tree, its springs raised: the two coaches as they are built (their
## lamps and dishes, the rack's board), the other four bare.
func _set_with_springs() -> Express.Service:
	var line := _service()
	var holder: Node3D = add_child_autofree(Node3D.new())
	var made: Array[Node3D] = []
	for i in 6:
		var car: Node3D = null
		if i == 2 or i == 3:
			car = Stock.coach(holder, i - 2, line.cfg)
		else:
			car = Node3D.new()
			holder.add_child(car)
		made.append(car)
	line.engine = made[0]
	line.tail = made[5]
	line.wagons = [[made[1], float(line.cfg.wagon_offset_m)], [made[4], -float(line.cfg.wagon_offset_m)]]
	line.art.cars.append(made[2])
	line.art.cars.append(made[3])
	line._raise_rock()
	line.u_at = line.stop_u(0)
	line._stand_cars(0.0)
	return line


# ---------------------------------------------------------------- the spring

func test_the_spring_is_the_same_however_the_time_is_cut_and_comes_to_rest() -> void:
	var c := _rock()
	var hz := float(c.hz)
	var damp := float(c.damp)
	var x0 := Vector3(0.02, -0.01, 0.005)
	var v0 := Vector3(0.3, 0.1, -0.2)
	var whole := RideRock.swing(x0, v0, hz, damp, 1.0)
	var x := x0
	var v := v0
	for i in 60:
		var next := RideRock.swing(x, v, hz, damp, 1.0 / 60.0)
		x = next[0]
		v = next[1]
	assert_almost_eq(x.distance_to(whole[0]), 0.0, 1e-5, "sixty steps of a sixtieth are one step of a second")
	assert_almost_eq(v.distance_to(whole[1]), 0.0, 1e-4)
	x = x0
	v = v0
	for i in 7:
		var next := RideRock.swing(x, v, hz, damp, 1.0 / 7.0)
		x = next[0]
		v = next[1]
	assert_almost_eq(x.distance_to(whole[0]), 0.0, 1e-5, "and seven of a seventh")
	assert_almost_eq(RideRock.swing(x0, v0, hz, damp, 0.0)[0].distance_to(x0), 0.0, 1e-7, "no time, no change")
	# set moving from rest, it swings out, back through its place to the other side, and each swing is smaller
	var gain := RideRock.first_swing(damp)
	assert_between(gain, 0.4, 0.95, "the first swing loses something to the damping (%.3f)" % gain)
	assert_gt(RideRock.first_swing(damp * 0.5), gain, "less with more of it")
	var at := Vector3.ZERO
	var rate := Vector3(TAU * hz / gain, 0.0, 0.0)   # sized to swing out to 1
	var tops: Array[float] = []
	var was := 0.0
	var rising := true
	for i in 1200:
		var next := RideRock.swing(at, rate, hz, damp, 1.0 / 240.0)
		at = next[0]
		rate = next[1]
		if rising and at.x < was or not rising and at.x > was:
			tops.append(was)
			rising = not rising
		was = at.x
	assert_gt(tops.size(), 3)
	assert_almost_eq(tops[0], 1.0, 0.002, "it swings out as far as it was sized to")
	assert_lt(tops[1], 0.0, "then to the other side")
	assert_gt(tops[2], 0.0)
	for i in range(1, tops.size()):
		assert_lt(absf(tops[i]), absf(tops[i - 1]) * 0.6, "each swing is well under the one before (%.3f after %.3f)" % [tops[i], tops[i - 1]])
	assert_lt(absf(tops[2]), 0.25, "the third is a quarter of the first at the most: about three swings can be seen")
	assert_lt(absf(at.x), 0.001, "and after five seconds it is at rest")
	assert_between(1.0 / hz, 0.5, 1.5, "a swing takes about a second (%.2f s): a body on springs, not a bell" % (1.0 / hz))


# ---------------------------------------------------------------- the blast

func test_a_blast_is_felt_by_how_near_and_how_large_it_is() -> void:
	var c := _rock()
	var car := Transform3D(Basis(Vector3.UP, 0.7), Vector3(30.0, 6.0, -12.0))
	var span := Vector2(-2.7, 2.9)
	var full := float(c.full_radius_m)
	var body := float(c.body_m)
	var far := RideRock.reach(full, c)
	assert_between(far, full, 30.0, "a grenade is felt within %.1f m of a car's body" % far)
	assert_almost_eq(RideRock.felt(car * Vector3(0.0, body, 0.0), full, car, span, c), 1.0, 1e-6, "whole, at the body itself")
	assert_almost_eq(RideRock.felt(car * Vector3(0.0, body, far), full, car, span, c), 0.0, 1e-6, "nothing at its reach")
	assert_eq(RideRock.felt(car * Vector3(0.0, body, far + 5.0), full, car, span, c), 0.0, "nor beyond it")
	assert_eq(RideRock.felt(car * Vector3(0.0, body, 1.0), 0.0, car, span, c), 0.0, "and a blast of no size is none")
	var was := 1.0
	for i in range(1, 40):
		var k := RideRock.felt(car * Vector3(0.0, body, far * i / 40.0), full, car, span, c)
		assert_lt(k, was, "less the further off (%.1f m)" % (far * i / 40.0))
		assert_true(k > 0.0)
		was = k
	# the nearest point of the body counts: beside any part of it is the same, past its end is further
	var beside := RideRock.felt(car * Vector3(0.0, body, 4.0), full, car, span, c)
	assert_almost_eq(RideRock.felt(car * Vector3(span.y, body, 4.0), full, car, span, c), beside, 1e-6, "beside its end as beside its middle")
	assert_almost_eq(RideRock.felt(car * Vector3(span.x, body, -4.0), full, car, span, c), beside, 1e-6, "on either side")
	assert_lt(RideRock.felt(car * Vector3(span.y + 3.0, body, 4.0), full, car, span, c), beside, "less past the end")
	# size: one of full_radius_m and more counts whole; a smaller one less, down to `least`
	assert_almost_eq(RideRock.felt(car * Vector3(0.0, body, 0.0), full * 3.0, car, span, c), 1.0, 1e-6)
	assert_almost_eq(RideRock.felt(car * Vector3(0.0, body, 0.0), full * 0.7, car, span, c), 0.7, 1e-6)
	assert_almost_eq(RideRock.felt(car * Vector3(0.0, body, 0.0), 0.5, car, span, c), float(c.least), 1e-6)
	assert_gt(RideRock.reach(full * 1.5, c), far, "and a larger one reaches further")


func test_it_shoves_a_car_away_from_it() -> void:
	var c := _rock()
	var car := Transform3D(Basis(Vector3.UP, -1.1), Vector3(-40.0, 5.5, 18.0))
	var span := Vector2(-3.1, 3.1)
	var full := float(c.full_radius_m)
	var body := float(c.body_m)
	var right := RideRock.push(car * Vector3(0.5, body, 3.0), full, car, span, c)
	var left := RideRock.push(car * Vector3(0.5, body, -3.0), full, car, span, c)
	assert_lt(right.x, 0.0, "from its +Z side: it turns about -X, its roof toward -Z")
	assert_lt(right.z, 0.0, "and slides toward -Z")
	assert_almost_eq(right.y, 0.0, 1e-6, "a blast level with its middle neither lifts it nor presses it")
	assert_almost_eq(left.x, -right.x, 1e-6, "from the other side, the other way")
	assert_almost_eq(left.z, -right.z, 1e-6)
	var under := RideRock.push(car * Vector3(0.0, body - 5.0, 0.0), full, car, span, c)
	assert_gt(under.y, 0.0, "from under it: lifted")
	assert_almost_eq(under.x, 0.0, 1e-6, "and not rolled")
	assert_lt(RideRock.push(car * Vector3(0.0, body + 4.0, 0.0), full, car, span, c).y, 0.0, "from over it: pressed down")
	var ahead := RideRock.push(car * Vector3(span.y + 4.0, body, 0.0), full, car, span, c)
	assert_almost_eq(ahead.length(), 0.0, 1e-6, "from straight past its end: none of the three")
	assert_eq(RideRock.push(car * Vector3(0.0, body, RideRock.reach(full, c) + 1.0), full, car, span, c), Vector3.ZERO, "out of reach: nothing")
	# by how hard it is felt
	var near := RideRock.push(car * Vector3(0.0, body, 2.0), full, car, span, c)
	var off := RideRock.push(car * Vector3(0.0, body, 7.0), full, car, span, c)
	assert_almost_eq(off.x / near.x, RideRock.felt(car * Vector3(0.0, body, 7.0), full, car, span, c) / RideRock.felt(car * Vector3(0.0, body, 2.0), full, car, span, c), 1e-4)
	# felt whole from the side, the body swings out to roll_deg and slide_m; from under, it lifts by heave_m
	var whole := RideRock.push(car * Vector3(0.0, body, 0.01), full, car, span, c)
	var x := Vector3.ZERO
	var v := whole
	var most := Vector3.ZERO
	for i in 480:
		var next := RideRock.swing(x, v, float(c.hz), float(c.damp), 1.0 / 240.0)
		x = next[0]
		v = next[1]
		most = Vector3(maxf(most.x, absf(x.x)), maxf(most.y, absf(x.y)), maxf(most.z, absf(x.z)))
	assert_almost_eq(rad_to_deg(most.x), float(c.roll_deg), float(c.roll_deg) * 0.01, "out to roll_deg (%.2f degrees)" % rad_to_deg(most.x))
	assert_almost_eq(most.z, float(c.slide_m), float(c.slide_m) * 0.01, "and slide_m")
	x = Vector3.ZERO
	v = RideRock.push(car * Vector3(0.0, body - 0.01, 0.0), full, car, span, c)
	var up := 0.0
	for i in 480:
		var next := RideRock.swing(x, v, float(c.hz), float(c.damp), 1.0 / 240.0)
		x = next[0]
		v = next[1]
		up = maxf(up, x.y)
	assert_almost_eq(up, float(c.heave_m), float(c.heave_m) * 0.01, "up by heave_m")
	# what the numbers come to at a roof 3.84 m over the rails: a hand's breadth, not a capsize
	assert_between(float(c.roll_deg), 1.0, 3.5)
	assert_lt(float(c.roll_deg) * float(c.most), 4.5, "blast on blast rolls it %.1f degrees at the most" % (float(c.roll_deg) * float(c.most)))
	assert_lt(float(c.heave_m) * float(c.most), 0.08)
	assert_lt(float(c.slide_m) * float(c.most), 0.06)


func test_blast_on_blast_adds_up_and_no_further_than_most() -> void:
	var c := _rock()
	var car := Transform3D(Basis.IDENTITY, Vector3(0.0, 6.0, 0.0))
	var span := Vector2(-3.0, 3.0)
	var full := float(c.full_radius_m)
	var at := car * Vector3(0.0, float(c.body_m), 1.6)
	var one := RideRock.new(c, 2)
	one.shove(0, at, full, car, span)
	var many := RideRock.new(c, 2)
	for i in 6:
		many.shove(0, at, full, car, span)
	assert_false(one.settled())
	assert_eq(one.state(1), Vector3.ZERO, "the other vehicle was not touched")
	var top_one := 0.0
	var top_many := 0.0
	var steps := 0
	while steps < 900 and (one.step(1.0 / 120.0) or steps == 0):
		many.step(1.0 / 120.0)
		top_one = maxf(top_one, absf(one.state(0).x))
		top_many = maxf(top_many, absf(many.state(0).x))
		steps += 1
	assert_true(one.settled(), "one blast: at rest after %.1f s" % (steps / 120.0))
	assert_between(steps / 120.0, 1.0, 6.0)
	assert_eq(one.lean(0), Transform3D.IDENTITY, "and exactly where it stood")
	assert_gt(top_many, top_one * 1.2, "six roll it further than one (%.2f against %.2f degrees)" % [top_many, top_one])
	assert_almost_eq(top_many, float(c.roll_deg) * float(c.most), float(c.roll_deg) * float(c.most) * 0.01, "to `most` times roll_deg and no further")
	# however they come: three a twelfth of a second apart would pass that (the body has already swung out when
	# the later ones reach it), and the stops hold it there
	var late := RideRock.new(c, 1)
	var far := 0.0
	for i in 480:
		if i == 0 or i == 10 or i == 20:
			late.shove(0, at, full, car, span)
		late.step(1.0 / 120.0)
		far = maxf(far, absf(late.state(0).x))
	assert_almost_eq(far, float(c.roll_deg) * float(c.most), 1e-4, "three in a row: held at the stop (%.3f degrees)" % far)
	assert_true(late.settled(), "and it comes to rest from there")
	# two hundred bombardments from either side, over it and under it, at any moment: never past a stop
	var rng := RandomNumberGenerator.new()
	rng.seed = 594
	var worst := Vector3.ZERO
	for run in 200:
		var body := RideRock.new(c, 1)
		for i in 480:
			if rng.randf() < 0.03:
				var side := 1.0 if rng.randf() < 0.75 else -1.0
				body.shove(0, car * Vector3(rng.randf_range(-3.0, 3.0), float(c.body_m) + rng.randf_range(-4.0, 2.0), side * rng.randf_range(0.5, 4.0)), full * rng.randf_range(0.5, 1.5), car, span)
			body.step(1.0 / 60.0)
			var x := body.state(0)
			worst = Vector3(maxf(worst.x, absf(x.x)), maxf(worst.y, absf(x.y)), maxf(worst.z, absf(x.z)))
	assert_gt(worst.x, float(c.roll_deg), "they do roll it further than one blast (%.2f degrees)" % worst.x)
	assert_lt(worst.x, float(c.roll_deg) * float(c.most) + 1e-4, "and never past most times roll_deg")
	assert_lt(worst.y, float(c.heave_m) * float(c.most) + 1e-6, "nor heave_m (%.1f mm)" % (worst.y * 1000.0))
	assert_lt(worst.z, float(c.slide_m) * float(c.most) + 1e-6, "nor slide_m (%.1f mm)" % (worst.z * 1000.0))
	# the lean is the body about the rails under it: its floor's middle hardly moves, its roof does
	var leaning := RideRock.new(c, 1)
	leaning.shove(0, at, full, car, span)
	for i in 20:
		leaning.step(1.0 / 120.0)
	var lean := leaning.lean(0)
	assert_gt((lean * Vector3(0.0, 3.8, 0.0)).z, -1.0)
	assert_lt((lean * Vector3(0.0, 3.8, 0.0)).z, -0.02, "the roof has gone toward -Z, away from a blast on the +Z side")
	assert_almost_eq((lean * Vector3(5.0, 0.0, 0.0)).x, 5.0, 1e-5, "nothing along the rails")
	# a rider with Reduce camera motion on is shown none of it
	leaning.share = 0.0
	assert_eq(leaning.lean(0), Transform3D.IDENTITY)
	leaning.share = 1.0
	leaning.clear()
	assert_true(leaning.settled())
	assert_eq(leaning.lean(0), Transform3D.IDENTITY)


func test_the_stops_hold_a_body_and_do_not_throw_it_back() -> void:
	var stop := Vector3(0.05, 0.04, 0.03)
	var inside := RideRock.stopped(Vector3(0.01, -0.02, 0.0), Vector3(1.0, -1.0, 0.5), stop)
	assert_eq(inside[0], Vector3(0.01, -0.02, 0.0), "inside the stops nothing changes")
	assert_eq(inside[1], Vector3(1.0, -1.0, 0.5))
	var past := RideRock.stopped(Vector3(0.07, -0.05, 0.03), Vector3(1.0, -1.0, -0.5), stop)
	assert_eq(past[0], Vector3(0.05, -0.04, 0.03), "past a stop: at the stop")
	assert_eq(past[1], Vector3(0.0, 0.0, -0.5), "it no longer moves outward; one on its way back keeps its speed")
	# the stops are `most` times what one blast felt whole gives, so one blast never reaches them
	var c := _rock()
	assert_gt(float(c.most), 1.0)
	var one := RideRock.new(c, 1)
	var car := Transform3D(Basis.IDENTITY, Vector3(0.0, 6.0, 0.0))
	one.shove(0, car * Vector3(0.0, float(c.body_m), 0.01), float(c.full_radius_m), car, Vector2(-3.0, 3.0))
	var top := 0.0
	for i in 480:
		one.step(1.0 / 240.0)
		top = maxf(top, absf(one.state(0).x))
	assert_almost_eq(top, float(c.roll_deg), float(c.roll_deg) * 0.01, "one blast felt whole: roll_deg, clear of the stop")


func test_a_coachs_lamps_go_out_and_flutter_back() -> void:
	var c: Dictionary = _rock().lamps
	assert_eq(RideRock.lamp(-1.0, c), 1.0, "before a blast they burn")
	assert_almost_eq(RideRock.lamp(0.0, c), float(c.low), 1e-6, "out at once")
	assert_almost_eq(RideRock.lamp(float(c.dark_s) * 0.9, c), float(c.low), 1e-6, "for dark_s")
	var end := float(c.dark_s) + float(c.flicker_s)
	assert_almost_eq(RideRock.lamp(end, c), 1.0, 1e-6, "burning again after flicker_s")
	assert_eq(RideRock.lamp(end + 3.0, c), 1.0)
	var t := float(c.dark_s)
	var low := 1.0
	var high := 0.0
	var turns := 0
	var was := RideRock.lamp(t, c)
	var rising := true
	while t < end:
		var k := RideRock.lamp(t, c)
		assert_between(k, float(c.low) - 1e-6, 1.0 + 1e-6)
		low = minf(low, k)
		high = maxf(high, k)
		if rising and k < was - 1e-4 or not rising and k > was + 1e-4:
			turns += 1
			rising = not rising
		was = k
		t += 1.0 / 240.0
	assert_lt(low, 0.4, "in the flutter they dip again (%.2f)" % low)
	assert_gt(high, 0.9)
	assert_gt(turns, 6, "several times (%d turns)" % turns)
	assert_gt(RideRock.lamp(end - 0.02, c), 0.9, "and they come up to full without a step")
	assert_lt(float(c.dark_s), 0.3, "a blink, not a blackout")


# ---------------------------------------------------------------- the set

func test_the_sets_six_bodies_are_where_the_gangways_walls_are() -> void:
	var cfg := GLData.load_json(FILE)
	var spans := Stock.spans(cfg)
	var rows := Stock.gangway_rows(cfg)
	assert_eq(spans.size(), 6)
	for i in rows.size():
		# the wall a gangway hangs on is the end of that body toward the tail (-X; the tail's own is turned round)
		assert_almost_eq(float(rows[i][0]), float(spans[i][0]), 1e-6, "body %d ends at the wall its gangway hangs on" % i)
		var next_end := float(spans[i + 1][1]) if i + 1 < 5 else float(spans[i + 1][0])
		assert_almost_eq(float(rows[i][1]), next_end, 1e-6, "and the next body begins at the wall it reaches")
	for i in spans.size():
		assert_lt(float(spans[i][0]), float(spans[i][1]))
		for flat: Array in spans[i][2]:
			assert_true(float(flat[0]) >= float(spans[i][0]) - 1e-6 and float(flat[1]) <= float(spans[i][1]) + 1e-6, "a flat stretch is on the body")
			assert_gt(float(flat[1]) - float(flat[0]), float(cfg.rock.soot.size_m[1]), "and long enough for the largest soot mark")
	assert_almost_eq(float(spans[0][2][0][1]), float(cfg.power.nose_m), 1e-6, "a power car's flank is flat as far as its nose")
	for i in [2, 3]:
		assert_eq((spans[i][2] as Array).size(), 2, "a coach's flank is two stretches, one each side of its doorway")
		assert_lt(float(spans[i][2][0][1]), -float(cfg.coach.door_half_m))
		assert_gt(float(spans[i][2][1][0]), float(cfg.coach.door_half_m))


func test_every_blast_that_is_drawn_reaches_the_train() -> void:
	var line := _set_with_springs()
	var c: Dictionary = line.cfg.rock
	var coach := line.stock()[2]
	assert_true(Effects.exploded.is_connected(line._on_blast), "the Express listens to every blast Effects draws")
	assert_true(line.rock.settled())
	watch_signals(Effects)
	var at := coach.to_global(Vector3(0.0, float(c.body_m), 3.0))
	Effects.explosion(at, float(c.full_radius_m), "grenade")
	assert_signal_emitted_with_parameters(Effects, "exploded", [at, float(c.full_radius_m)])
	assert_false(line.rock.settled(), "a grenade drawn beside the coach rocks it")
	assert_lt(line.rock._v[2].x, 0.0, "away from it")
	# one that is drawn out of reach is heard of and does nothing
	line.rock.clear()
	Effects.explosion(coach.to_global(Vector3(0.0, float(c.body_m), 80.0)), float(c.full_radius_m))
	assert_signal_emit_count(Effects, "exploded", 2)
	assert_true(line.rock.settled())


func test_a_blast_beside_the_first_coach_marks_it_and_a_few_seconds_on_all_is_as_it_was() -> void:
	var line := _set_with_springs()
	var c: Dictionary = line.cfg.rock
	var cars := line.stock()
	var coach := cars[2]
	assert_not_null(line.rock)
	assert_true(line.rock.settled())
	assert_eq(line.racks.size(), 2)
	assert_eq(line.soot.size(), int(c.soot.count))
	for m: MeshInstance3D in line.soot:
		assert_eq(m.get_parent(), line, "the marks wait under the service: none is left outside the tree")
		assert_false(m.visible)
	var lamps := Stock.lanterns(coach)
	assert_eq(lamps.size(), (line.cfg.lantern.x as Array).size(), "both of the coach's lamps (the second is not named as the first)")
	assert_eq(lamps.size(), 2)
	assert_eq(Stock.lanterns(cars[0]).size(), 0, "a power car has none")
	var lit := float(line.cfg.lantern.energy)
	for lamp: OmniLight3D in lamps:
		assert_almost_eq(lamp.light_energy, lit, 1e-6)
	# the dishes of each coach glow with a material of that coach's own, so they can go out with its lamps
	var finish := Ride.mat(str(line.cfg.lantern.dish)) as StandardMaterial3D
	assert_eq(line._glows.size(), 2)
	var glow := line._glows[0][0] as StandardMaterial3D
	var glows := float(line._glows[0][1])
	assert_ne(glow, finish, "not the one every such dish shares")
	assert_ne(glow, line._glows[1][0] as StandardMaterial3D, "nor the other coach's")
	assert_gt(glows, 0.0)
	assert_almost_eq(glows, finish.emission_energy_multiplier, 1e-6)
	var worn := 0
	var shell := coach.get_node("Body") as MeshInstance3D
	for surface in shell.mesh.get_surface_count():
		worn += 1 if shell.get_surface_override_material(surface) == glow else 0
	assert_eq(worn, 1, "it is on the coach's body")
	var dust := coach.get_node("RoofDust") as CPUParticles3D
	assert_not_null(dust)
	assert_false(dust.emitting)
	assert_true(dust.local_coords, "the dust falls through the coach, wherever the coach goes")
	var stood: Array[Transform3D] = []
	for car: Node3D in cars:
		stood.append(car.global_transform)
	var rack := line.racks[0]
	assert_eq(rack.get_parent(), coach)
	assert_eq(rack.broken_count(), 0)
	# a grenade over the platform, 2 m off the coach's +Z flank, by its bench
	var at := coach.to_global(Vector3(2.0, float(line.cfg.deck_m) + 0.3, float(line.cfg.stock.sill[1]) + 2.0))
	var felt := line.blast(at, float(c.full_radius_m))
	assert_eq(felt.size(), 6)
	assert_gt(felt[2], 0.5, "the coach beside it feels it (%.2f)" % felt[2])
	for i in 6:
		if i != 2:
			assert_lt(felt[i], felt[2], "vehicle %d less (%.2f)" % [i, felt[i]])
	assert_gt(felt[1], felt[0], "the van more than the power car beyond it")
	assert_false(line.rock.settled())
	assert_true(dust.emitting, "dust falls from its ceiling")
	assert_gt(rack.broken_count(), 0, "glass breaks in its rack (%d of %d pieces)" % [rack.broken_count(), rack.items.size()])
	var marks := 0
	var mark: MeshInstance3D = null
	for m: MeshInstance3D in line.soot:
		if m.visible:
			marks += 1
			mark = m
	assert_eq(marks, 1, "one soot mark")
	assert_eq(mark.get_parent(), coach, "on the coach")
	var core := mark.get_node("Core") as MeshInstance3D
	assert_not_null(core, "the black of the soot lies on a paler ring of burnt paint")
	assert_true(core.scale.x < 1.0 and core.scale.y < 1.0, "inside the ring")
	assert_between(core.position.z, 0.001, 0.01, "a hair further out than it")
	assert_gt(core.sorting_offset, mark.sorting_offset, "and drawn after it")
	assert_ne(core.material_override, mark.material_override)
	assert_gt(mark.position.z, float(line.cfg.stock.sill[1]), "on the flank toward the blast, just off the skin")
	assert_lt(mark.position.z, float(line.cfg.stock.sill[1]) + 0.05)
	assert_between(mark.position.y, float(line.cfg.stock.sill[0]), float(line.cfg.deck_m) + float(line.cfg.stock.waist_m), "on the panel under the waist")
	assert_gt(mark.position.x - mark.scale.x * 0.5, float(line.cfg.coach.door_half_m), "clear of the doorway")
	assert_lt(mark.position.x + mark.scale.x * 0.5, float(line.cfg.coach.out_m) + 1e-4, "and on the body")
	# the frames after it: the coach rolls away, its lamps are out and flutter, and then all is as it was
	var top := 0.0
	var dark := 1.0
	var first := 0.0
	var seconds := 0.0
	while seconds < 8.0:
		line._ride_rock(null, 1.0 / 60.0)
		seconds += 1.0 / 60.0
		var x := line.rock.state(2)
		if first == 0.0 and absf(x.x) > 0.05:
			first = x.x
		top = maxf(top, absf(x.x))
		dark = minf(dark, lamps[0].light_energy / lit)
		assert_almost_eq(lamps[1].light_energy, lamps[0].light_energy, 1e-6, "its two lamps go together")
		assert_almost_eq(glow.emission_energy_multiplier / glows, lamps[0].light_energy / lit, 1e-5, "and their dishes with them")
		if seconds < 0.1:
			assert_almost_eq(lamps[1].light_energy / lit, float(c.lamps.low), 1e-5, "both lamps are out at once")
		if line.rock.settled() and line._lamp_t[0] < 0.0:
			break
	assert_lt(first, 0.0, "the coach's roof goes away from the blast (a blast on +Z turns it about -X)")
	assert_between(top, 0.8, float(c.roll_deg), "it rolls %.2f degrees" % top)
	assert_almost_eq(dark, float(c.lamps.low), 1e-5)
	assert_between(seconds, 1.0, 6.0, "at rest after %.1f s" % seconds)
	line._ride_rock(null, 1.0 / 60.0)   # (the frame after: the cars are stood once more, at rest)
	for i in cars.size():
		assert_almost_eq(cars[i].global_position.distance_to(stood[i].origin), 0.0, 1e-4, "vehicle %d stands where it stood" % i)
		assert_almost_eq(cars[i].global_basis.y.angle_to(stood[i].basis.y), 0.0, 1e-4)
	for i in [2, 3]:
		for lamp: OmniLight3D in Stock.lanterns(cars[i]):
			assert_almost_eq(lamp.light_energy, lit, 1e-6, "the lamps burn as they did")
	for row: Array in line._glows:
		assert_almost_eq((row[0] as StandardMaterial3D).emission_energy_multiplier, glows, 1e-6, "and their dishes glow as they did")
	assert_almost_eq(finish.emission_energy_multiplier, glows, 1e-6, "no other lamp of that finish was ever dimmed")
	assert_true(mark.visible, "the soot stays")
	assert_gt(rack.broken_count(), 0, "and broken glass stays broken")
	# a blast over the roof leaves no mark on a flank, and one far off does nothing at all
	line.blast(coach.to_global(Vector3(0.0, 7.0, 0.2)), float(c.full_radius_m))
	marks = 0
	for m: MeshInstance3D in line.soot:
		marks += 1 if m.visible else 0
	assert_eq(marks, 1, "over the roof: no flank faces it")
	line.rock.clear()
	var none := line.blast(coach.to_global(Vector3(0.0, 2.0, 90.0)), float(c.full_radius_m))
	assert_eq(none.max(), 0.0)
	assert_true(line.rock.settled())
	# more blasts than there are marks: the oldest mark is used again
	for i in int(c.soot.count) + 3:
		line.blast(cars[4].to_global(Vector3(-2.0 + 0.4 * i, 2.0, -3.0)), float(c.full_radius_m))
	marks = 0
	for m: MeshInstance3D in line.soot:
		marks += 1 if m.visible else 0
	assert_eq(marks, int(c.soot.count), "never more than soot.count")
	assert_ne(mark.get_parent(), coach, "the first mark has moved to the galley")
	for m: MeshInstance3D in line.soot:
		assert_not_null(m.get_parent())
