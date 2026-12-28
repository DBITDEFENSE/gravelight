extends GutTest
## T-590: what a rider's view does aboard a train under way (gravelight/world/ride_feel.gd; the numbers are "feel"
## in data/gravelight/front_express.json and front_train.json). What these hold: nothing moves at a stand, the
## rattle is small and has no steps in it, both bogies knock at every joint, the body follows the train's pull
## without snapping or overshooting and the same at any frame rate, braking tips the view forward and a curve leans
## it in, whichever way the player looks, and the comfort settings turn it down to nothing. Also of the Express:
## the snow streams in at its coaches' open sides only under way, and its line's masts stand at the piers,
## clear of the train, of its boosters and of the stops.
const Train := preload("res://gravelight/world/front_train.gd")
const Express := preload("res://gravelight/world/front_express.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const FILES := ["res://data/gravelight/front_express.json", "res://data/gravelight/front_train.json"]


func _feel(file: String) -> Dictionary:
	return GLData.load_json(file).feel


func test_every_train_that_has_a_feel_has_sane_numbers() -> void:
	for file: String in FILES:
		var feel := _feel(file)
		var r: Dictionary = feel.rattle
		var p: Dictionary = feel.pull
		assert_gt(float(r.full_mps), 1.0, file)
		var share := 0.0
		for i in (r.waves_m as Array).size():
			share += float(r.shares[i])
			assert_gt(float(r.waves_m[i]), 0.2, "a wave the frames can show")
			if i > 0:
				assert_lt(float(r.waves_m[i]), float(r.waves_m[i - 1]), "long waves first")
				assert_lt(float(r.shares[i]), float(r.shares[i - 1]), "and the short ones weaker")
		assert_almost_eq(share, 1.0, 0.001, "the shares are shares")
		assert_eq((r.waves_m as Array).size(), (r.shares as Array).size())
		assert_lt(float(r.lift_mm) + 1.8 * float(r.joint_mm), 8.0, "millimetres, not a bounce")
		assert_lt(float(r.roll_deg), 0.3)
		assert_lt(float(r.bogies_m), float(r.joint_m), "the second bogie knocks before the next joint")
		assert_lt(exp(-(float(r.joint_m) - float(r.bogies_m)) / float(r.joint_fade_m)), 0.01, "a knock has died before the next joint")
		assert_between(float(p.hz), 0.5, 4.0, "a body, not a spring toy")
		assert_lt(float(p.most_mps2) * float(p.head_m_per_mps2), 0.05, "the head stays within 5 cm of its place")
		assert_lt(float(p.most_mps2) * maxf(float(p.bank_deg_per_mps2), float(p.nod_deg_per_mps2)), 2.0, "and the view within 2 degrees")


func test_the_rails_are_still_at_a_stand_and_grow_with_the_speed() -> void:
	for file: String in FILES:
		var r: Dictionary = _feel(file).rattle
		var full := float(r.full_mps)
		for s: float in [0.0, 1.3, 7.77, 55.5, 412.0]:
			assert_eq(RideFeel.rattle(s, 0.0, r), Vector2.ZERO, "nothing at a stand (%s, %.1f m)" % [file, s])
			var whole := RideFeel.rattle(s, full, r)
			assert_lt((RideFeel.rattle(s, full * 0.5, r) - whole * 0.5).length(), 1e-9, "half at half the speed")
			assert_lt((RideFeel.rattle(s, full * 3.0, r) - whole).length(), 1e-9, "and no more past full speed")


func test_the_rattle_is_small_and_has_no_steps_in_it() -> void:
	for file: String in FILES:
		var r: Dictionary = _feel(file).rattle
		var most_lift := (float(r.lift_mm) + 1.8 * float(r.joint_mm)) * 0.001
		var before := RideFeel.rattle(0.0, float(r.full_mps), r)
		var high := 0.0
		var roll := 0.0
		var jump := 0.0
		var s := 0.0
		while s < 4.0 * float(r.joint_m):   # four joints' worth, five millimetres at a time
			s += 0.005
			var now := RideFeel.rattle(s, float(r.full_mps), r)
			high = maxf(high, absf(now.x))
			roll = maxf(roll, absf(now.y))
			jump = maxf(jump, absf(now.x - before.x))
			before = now
		assert_lt(high, most_lift, "%s: lifted %.2f mm at most" % [file, high * 1000.0])
		assert_gt(high, float(r.lift_mm) * 0.0005, "and it does move")
		assert_lt(roll, deg_to_rad(float(r.roll_deg)) + 1e-9)
		assert_lt(jump, 0.00012, "%s: no step in it, a joint included (%.3f mm in 5 mm of track)" % [file, jump * 1000.0])


func test_both_bogies_knock_at_every_joint() -> void:
	var r: Dictionary = _feel(FILES[0]).rattle.duplicate(true)
	r.lift_mm = 0.0   # the knocks alone
	r.roll_deg = 0.0
	var joint := float(r.joint_m)
	var bogies := float(r.bogies_m)
	var v := float(r.full_mps)
	var quarter := float(r.joint_wave_m) * 0.25   # a knock is highest a quarter of its wave in
	for n: int in [1, 2, 5]:
		assert_lt(absf(RideFeel.rattle(n * joint - 0.01, v, r).x), float(r.joint_mm) * 1e-5, "quiet just before joint %d" % n)
		assert_gt(RideFeel.rattle(n * joint + quarter, v, r).x, float(r.joint_mm) * 0.0005, "the leading bogie knocks")
		assert_gt(RideFeel.rattle(n * joint + bogies + quarter, v, r).x, float(r.joint_mm) * 0.0004, "and the trailing one after it")
		assert_lt(RideFeel.rattle(n * joint + bogies + quarter, v, r).x, RideFeel.rattle(n * joint + quarter, v, r).x + 1e-9, "a little softer")


func test_the_body_follows_without_overshoot_and_the_same_at_any_frame_rate() -> void:
	var target := Vector3(2.0, 0.0, -1.0)
	var hz := 1.5
	var once := RideFeel.follow(Vector3.ZERO, Vector3.ZERO, target, hz, 0.5)
	var x := Vector3.ZERO
	var rate := Vector3.ZERO
	var most := 0.0
	for i in 500:   # the same half second in 500 frames
		var next := RideFeel.follow(x, rate, target, hz, 0.001)
		x = next[0]
		rate = next[1]
		most = maxf(most, x.dot(target) / target.length_squared())
	assert_lt(x.distance_to(once[0]), 1e-5, "one long frame or many short ones: the same place")   # (vectors are 32-bit)
	assert_lt(rate.distance_to(once[1]), 1e-4, "and the same speed")
	assert_lt(most, 1.0, "it never passes what it follows")
	assert_gt(most, 0.9, "and is nearly there in half a second")
	var late := RideFeel.follow(Vector3.ZERO, Vector3.ZERO, target, hz, 2.0)
	assert_lt(late[0].distance_to(target), 1e-4)
	assert_eq(RideFeel.follow(target, Vector3.ZERO, target, hz, 0.3)[0], target, "at rest it stays")


func test_braking_tips_the_view_forward_and_pulling_away_sits_it_back() -> void:
	var c: Dictionary = _feel(FILES[0]).pull
	var along := Vector3.FORWARD   # the train goes the way an unturned player faces
	var braking := RideFeel.view(-along * 2.0, along, Basis.IDENTITY, c)
	assert_lt((braking.head as Vector3).z, -0.005, "the head goes forward")
	assert_lt(float(braking.pitch), -0.001, "and the view nods down")
	assert_almost_eq(float(braking.roll), 0.0, 1e-9)
	assert_almost_eq((braking.head as Vector3).x, 0.0, 1e-9)
	var away := RideFeel.view(along * 2.0, along, Basis.IDENTITY, c)
	assert_gt((away.head as Vector3).z, 0.005, "pulling away: back in the seat")
	assert_gt(float(away.pitch), 0.001, "the view tips up")
	# a player who rides looking back sees the same braking the other way round
	var back := RideFeel.view(-along * 2.0, along, Basis(Vector3.UP, PI), c)
	assert_gt((back.head as Vector3).z, 0.005, "thrown toward the way the train goes, which is behind him")
	assert_gt(float(back.pitch), 0.001)


func test_a_curve_leans_the_view_in_and_carries_the_head_out() -> void:
	var c: Dictionary = _feel(FILES[0]).pull
	var along := Vector3.FORWARD
	var left := RideFeel.view(Vector3.LEFT * 2.0, along, Basis.IDENTITY, c)   # the pull of a left-hand curve
	assert_gt((left.head as Vector3).x, 0.005, "the head is carried to the outside, the right")
	assert_gt(float(left.roll), 0.001, "the view banks left with the coach (a turn about the view's own +Z)")
	assert_almost_eq(float(left.pitch), 0.0, 1e-9)
	var right := RideFeel.view(Vector3.RIGHT * 2.0, along, Basis.IDENTITY, c)
	assert_almost_eq(float(right.roll), -float(left.roll), 1e-9)
	# looking into the curve, the same lean is a nod forward
	var inward := RideFeel.view(Vector3.LEFT * 2.0, along, Basis(Vector3.UP, PI * 0.5), c)
	assert_lt(float(inward.pitch), -0.001)
	assert_almost_eq(float(inward.roll), 0.0, 1e-9)
	assert_gt((inward.head as Vector3).z, 0.005, "and the head is carried back, away from the inside")


func test_a_hard_pull_counts_as_no_more_than_the_most() -> void:
	var c: Dictionary = _feel(FILES[0]).pull
	var hard := RideFeel.view(Vector3(60, 0, -80), Vector3.FORWARD, Basis.IDENTITY, c)
	assert_almost_eq((hard.head as Vector3).length(), float(c.most_mps2) * float(c.head_m_per_mps2), 1e-6)
	assert_lt(absf(float(hard.roll)) + absf(float(hard.pitch)), deg_to_rad(2.0 * 1.5))
	var up := RideFeel.view(Vector3.UP * 9.0, Vector3.FORWARD, Basis.IDENTITY, c)
	assert_lt((up.head as Vector3).length(), 1e-9, "only what is level is felt (a ramp does not tip the view)")
	assert_almost_eq(float(up.pitch), 0.0, 1e-9)


## A straight run of `metres` in `seconds`, played at `fps`: [[t, head, pitch, roll] every frame], then two seconds
## at a stand. The coach lies along -Z and goes that way; the player faces the way the train goes.
func _ride(feel: RideFeel, metres: float, seconds: float, fps: float, motion := 1.0, shake := 1.0) -> Array:
	var run := func(t: float) -> float: return metres * Train.glide(t / seconds, 0.35)
	var lie := Basis(Vector3.FORWARD, Vector3.UP, Vector3.RIGHT)   # the coach's +X along the way
	var out: Array = []
	var t := 0.0
	while t < seconds:
		var view := feel.step(Transform3D(lie, Vector3.FORWARD * float(run.call(t))), t, run, 1.0 / fps, Basis.IDENTITY, motion, shake)
		out.append([t, view.head, float(view.pitch), float(view.roll)])
		t += 1.0 / fps
	for i in int(2.0 * fps):
		var rest := feel.rest(1.0 / fps, Basis.IDENTITY, motion)
		out.append([seconds + (i + 1) / fps, rest.head, float(rest.pitch), float(rest.roll)])
	return out


func _at(rows: Array, t: float) -> Array:
	for row: Array in rows:
		if float(row[0]) >= t:
			return row
	return rows[rows.size() - 1]


func test_a_run_is_felt_at_both_ends_and_is_gone_at_the_stand() -> void:
	var feel := RideFeel.new()
	feel.spec = _feel(FILES[0])
	var rows := _ride(feel, 185.0, 19.0, 60.0)
	assert_lt(((rows[0] as Array)[1] as Vector3).length(), 1e-6, "nothing to see in the first frame")
	assert_gt(((_at(rows, 3.0) as Array)[1] as Vector3).z, 0.003, "pulling away sits the rider back")
	assert_gt(float((_at(rows, 3.0) as Array)[2]), 0.0)
	assert_lt(absf(((_at(rows, 9.5) as Array)[1] as Vector3).z), 0.0015, "at a steady speed only the rails are felt")
	assert_lt(((_at(rows, 16.0) as Array)[1] as Vector3).z, -0.003, "braking tips him forward")
	assert_lt(float((_at(rows, 16.0) as Array)[2]), 0.0)
	var worst := 0.0
	var hop := 0.0
	for i in range(1, rows.size()):
		worst = maxf(worst, ((rows[i] as Array)[1] as Vector3).length())
		hop = maxf(hop, ((rows[i] as Array)[1] as Vector3).distance_to((rows[i - 1] as Array)[1]))
	assert_lt(worst, 0.05, "the head stays within 5 cm (%.1f cm)" % (worst * 100.0))
	assert_lt(hop, 0.004, "and never jumps (%.2f mm in one frame at 60 a second)" % (hop * 1000.0))
	var last: Array = rows[rows.size() - 1]
	assert_lt((last[1] as Vector3).length(), 0.0005, "two seconds after the stop the view is back in its place")
	assert_true(feel.settled(), "and the body is at rest")
	# the same ride at 144 frames a second feels the same
	var fast := RideFeel.new()
	fast.spec = _feel(FILES[0])
	var quick := _ride(fast, 185.0, 19.0, 144.0)
	assert_almost_eq(((_at(quick, 3.0) as Array)[1] as Vector3).z, ((_at(rows, 3.0) as Array)[1] as Vector3).z, 0.0015)


func test_reduce_camera_motion_turns_it_all_off_and_screen_shake_scales_the_rails() -> void:
	var still := RideFeel.new()
	still.spec = _feel(FILES[0])
	for row: Array in _ride(still, 185.0, 19.0, 60.0, 0.0, 1.0):
		if (row[1] as Vector3) != Vector3.ZERO or float(row[2]) != 0.0 or float(row[3]) != 0.0:
			fail_test("the view moved with camera motion reduced to nothing (%.1f s)" % float(row[0]))
			return
	var calm := RideFeel.new()
	calm.spec = _feel(FILES[0])
	var none: Array = _at(_ride(calm, 185.0, 19.0, 60.0, 1.0, 0.0), 9.5)   # steady speed, no shake
	assert_almost_eq((none[1] as Vector3).y, 0.0, 1e-9, "screen shake at nothing: no rattle")
	assert_almost_eq(float(none[3]), 0.0, 1e-6)
	pass_test("camera motion at nothing leaves the view alone")


# ---------------------------------------------------------------- the snow through the coaches, the masts

func test_the_snow_streams_only_under_way_and_at_the_open_sides() -> void:
	var cfg: Dictionary = GLData.load_json(FILES[0])
	var c: Dictionary = cfg.feel.drift
	assert_eq(RideFeel.drift(0.0, c).x, 0.0, "none at a stand")
	assert_eq(RideFeel.drift(float(c.from_mps), c).x, 0.0, "none at a crawl")
	assert_eq(RideFeel.drift(float(c.full_mps), c).x, 1.0)
	assert_eq(RideFeel.drift(float(c.full_mps) * 2.0, c).x, 1.0)
	var mid := RideFeel.drift((float(c.from_mps) + float(c.full_mps)) * 0.5, c)
	assert_almost_eq(mid.x, 0.5, 0.001)
	assert_gt(mid.z, mid.y, "the flakes do not all pass at one speed")
	assert_lt(float(c.share[1]), 1.0, "the air in a coach is dragged along: slower than the train")
	assert_gt(float(c.share[0]), 0.2)
	# the room they start in is the open band at each side of a coach: within its length, at its side, over its
	# panels, under its roof; the way down the middle is left clear
	assert_lt(float(c.box[0]), float(cfg.coach.in_m) + float(cfg.coach.out_m) + 0.01, "within the coach's length")
	assert_lt(float(c.side_m) + float(c.box[2]) * 0.5, float(cfg.stock.sill[1]) + 0.15, "at the open side, not out in the air")
	assert_gt(float(c.side_m) - float(c.box[2]) * 0.5, float(cfg.seat_width_m) * 0.5 + 0.2, "the middle of the coach is left clear")
	assert_gt(float(c.up_m) - float(c.box[1]) * 0.5, float(cfg.stock.waist_m), "over the waist panels")
	assert_lt(float(c.up_m) + float(c.box[1]) * 0.5, float(cfg.stock.cant[0]), "under the cantrail")
	assert_gt(float(c.fade[1]), float(c.fade[0]))
	assert_gt(float(c.fade[0]), 0.3, "nothing in the rider's face")
	assert_between(float(c.life_s), 0.2, 1.5)
	assert_gt(Color(str(c.color)).a, 0.2)


## The Express as the map would make it, but off the tree: its numbers and its tracks (as test_front_moon's).
func _service() -> Express.Service:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = GLData.load_json(FILES[0])
	line.link = line.cfg
	line.path = Express.Service.main_curve(line.cfg)
	var at := Vector3.ZERO
	for row: Dictionary in links.districts:
		if str(row.id) == str(line.cfg.branch.district):
			at = ClimbLink._v3(row.origin)
	line.north = Express.Service.branch_curve(line.path, line.cfg, at)
	line.measure(at)
	return line


func test_the_masts_clear_the_train_and_its_boosters() -> void:
	var cfg: Dictionary = GLData.load_json(FILES[0])
	var m: Dictionary = cfg.masts
	assert_gt(float(m.out_m) - float(m.post_m) * 0.5, float(cfg.stock.sill[1]) + 0.35, "the post is clear of a coach's side")
	var pods: Dictionary = cfg.moon.pods
	var fins := float(pods.at[1]) + float(pods.radius_m) + 0.32
	assert_gt(float(m.arm_m) - 0.36 - 0.02, fins + 0.3, "the feeders hang over the boosters' fins (%.2f m)" % fins)
	assert_gt(float(m.arm_m) - 0.36 - 0.02, float(cfg.stock.crown_m) + 1.5, "and well over a coach's roof")
	assert_lt(float(m.arm_m) + 0.1, float(m.tall_m), "the arm and its wires are under the post's top")
	assert_lt(float(m.out_m) - float(m.arm_in_m), float(cfg.rail_gauge_m) * 0.5 + 0.2, "the arm reaches in over the near rail")
	for hang: float in m.feeders_in_m:
		assert_between(hang, 0.05, float(m.arm_in_m) - 0.3, "a feeder hangs from the arm, inside the post")
	assert_gt(float(m.keep_m), 25.0)
	assert_true(absf(float(m.side)) == 1.0)
	assert_gt(float(cfg.bridge_draw_m), float(m.fine_draw_m), "the wires go before the posts do")


func test_the_masts_stand_at_the_piers_off_every_track_and_away_from_the_stops() -> void:
	var svc := _service()
	var cfg: Dictionary = svc.cfg
	var m: Dictionary = cfg.masts
	var bounds := svc.mast_bounds()
	var stops: Array = bounds[0]
	var tracks: Array = bounds[1]
	assert_eq(stops.size(), 4)
	assert_eq(tracks.size(), 3, "the main line, the branch with the ring, the Moon line")
	var all: Array[Transform3D] = []
	var bare := 0
	for run: Array in svc.mast_runs():
		var marks := Stock.mast_marks(run[0], cfg, float(run[1]), float(run[2]), run[3], stops, tracks)
		var open := Stock.mast_marks(run[0], cfg, float(run[1]), float(run[2]))
		bare += open.size()
		for i in range(1, open.size()):
			assert_lt(open[i].origin.distance_to(open[i - 1].origin), float(cfg.pier_spacing_m) + 0.05, "a pier's spacing apart")
		for mark: Transform3D in marks:
			var curve: Curve3D = run[0]
			assert_lt(mark.origin.distance_to(curve.get_closest_point(mark.origin)), 0.02, "on its own track")
		all.append_array(marks)
	assert_gt(all.size(), 40, "the line has masts (%d)" % all.size())
	assert_lt(all.size(), bare, "fewer than it has piers' places (%d): the stops, the roads and the runway's line are kept free" % bare)
	var nearest := INF
	for mark: Transform3D in all:
		var foot := Stock.mast_foot(mark, m)
		assert_almost_eq(Vector2(foot.x - mark.origin.x, foot.z - mark.origin.z).length(), float(m.out_m), 0.001)
		for stop: Vector3 in stops:
			assert_gt(Vector2(mark.origin.x - stop.x, mark.origin.z - stop.z).length(), float(m.keep_m) - 0.001, "not at a stop")
		for box: Array in m.clear:
			assert_false(mark.origin.x >= float(box[0]) and mark.origin.x <= float(box[2]) and mark.origin.z >= float(box[1]) and mark.origin.z <= float(box[3]),
				"not on the runway's line")
		for track: Curve3D in tracks:
			var near := track.get_closest_point(foot)
			if absf(near.y - mark.origin.y) < 10.0:
				nearest = minf(nearest, Vector2(near.x - foot.x, near.z - foot.z).length())
	assert_gt(nearest, float(cfg.stock.sill[1]) + 0.35, "no post stands in a train's way on any track (the nearest is %.2f m from a track's middle)" % nearest)
	# the masts stand on the outside of the ring all the way round: further from its middle than their track is
	var middle := Vector3.ZERO
	for mark: Transform3D in all:
		middle += mark.origin / float(all.size())
	var outside := 0
	for mark: Transform3D in all:
		var foot := Stock.mast_foot(mark, m)
		if Vector2(foot.x - middle.x, foot.z - middle.z).length() > Vector2(mark.origin.x - middle.x, mark.origin.z - middle.z).length():
			outside += 1
	assert_gt(float(outside) / float(all.size()), 0.9, "on the outside of the ring (%d of %d)" % [outside, all.size()])
