extends GutTest
## T-647: the weight in the walk. Zombies (ZombieGait), the human (WalkWeight), bodies seen from outside (BodyStride).

const DT: float = 1.0 / 60.0


func _zc() -> Dictionary:
	return GLData.table("enemies")["walk_physics"]


func _wc() -> Dictionary:
	return GLData.table("movement")["weight"]


# ---------------------------------------------------------------- zombies

func test_the_table_gets_heavier_toward_the_slow_end() -> void:
	var slow: Dictionary = ZombieGait.row(1.3, _zc())
	var fast: Dictionary = ZombieGait.row(5.6, _zc())
	assert_lt(float(slow["accel"]), float(fast["accel"]))
	assert_gt(float(slow["surge"]), float(fast["surge"]), "a shambler lurches most")
	var mid: Dictionary = ZombieGait.row(4.1, _zc())
	assert_between(float(mid["accel"]), float(ZombieGait.row(3.4, _zc())["accel"]), float(ZombieGait.row(4.8, _zc())["accel"]))
	assert_eq(float(ZombieGait.row(20.0, _zc())["accel"]), float(fast["accel"]), "past the table: its last row")


func test_a_surging_zombie_covers_the_ground_at_its_tiers_speed() -> void:
	for mps: float in [1.3, 2.0, 3.4, 4.8, 5.6]:
		var r: Dictionary = ZombieGait.row(mps, _zc())
		var norm: float = ZombieGait.surge_norm(r["surge"], r["limp"])
		var phase: float = 0.0
		var dist: float = 0.0
		for i: int in 3600:
			var v: float = mps * norm * ZombieGait.surge_at(phase, r["surge"], r["surge_peak"], r["limp"])
			assert(v > 0.0)
			dist += v * DT
			phase = fposmod(phase + v * DT / 1.1, 1.0)
		assert_almost_eq(dist / 60.0, mps, mps * 0.01, "the mean at %.1f" % mps)


func test_it_works_up_to_its_speed_and_curves_through_a_turn() -> void:
	var c: Dictionary = _zc()
	var a: float = float(ZombieGait.row(5.6, c)["accel"])
	var v: Vector2 = Vector2.ZERO
	var ticks: int = 0
	while v.length() < 5.55 and ticks < 200:
		v = ZombieGait.steer(v, Vector2(0, -5.6), a, DT, c)
		ticks += 1
	assert_between(ticks * DT, 0.2, 0.6, "a sprinter is up to speed in a few strides")
	var slowest: float = 9.0
	for i: int in 60:
		v = ZombieGait.steer(v, Vector2(5.6, 0), a, DT, c)
		slowest = minf(slowest, v.length())
	assert_almost_eq(v.x, 5.6, 0.01)
	assert_lt(slowest, 4.6, "a right angle at a sprint costs speed")


func test_it_turns_first_and_then_goes() -> void:
	var c: Dictionary = _zc()
	assert_almost_eq(ZombieGait.dare(Vector2(0, -1), Vector2(0, -1), c), 1.0, 0.001)
	assert_almost_eq(ZombieGait.dare(Vector2(0, -1), Vector2(0, 1), c), float(c["turn_floor"]), 0.001)
	var yaw: float = 0.0
	var n: int = 0
	var dps: float = float(ZombieGait.row(1.3, c)["turn_dps"])
	while absf(wrapf(PI * 0.9 - yaw, -PI, PI)) > 0.05 and n < 600:
		var was: float = yaw
		yaw = ZombieGait.turn(yaw, PI * 0.9, dps, DT, c)
		assert(absf(yaw - was) <= deg_to_rad(dps) * DT + 0.0001)
		n += 1
	assert_between(n * DT, 0.6, 2.5, "a shambler takes its time to come round")


func test_a_climb_costs_speed() -> void:
	var c: Dictionary = _zc()
	var up: Vector3 = Vector3(0, cos(0.5), sin(0.5))   # rises toward -Z
	assert_lt(ZombieGait.hill(up, Vector2(0, -1), c), 0.9)
	assert_gt(ZombieGait.hill(up, Vector2(0, 1), c), 1.0)
	assert_eq(ZombieGait.hill(Vector3.UP, Vector2(0, -1), c), 1.0)


# ---------------------------------------------------------------- the human

func test_steps_back_and_aside_are_shorter() -> void:
	var c: Dictionary = _wc()
	assert_almost_eq(WalkWeight.way_mult(Vector2(0, -1), c), 1.0, 0.0001)
	assert_almost_eq(WalkWeight.way_mult(Vector2(1, 0), c), float(c["side"]), 0.0001)
	assert_almost_eq(WalkWeight.way_mult(Vector2(0, 1), c), float(c["back"]), 0.0001)
	assert_between(WalkWeight.way_mult(Vector2(0.7, -0.7), c), float(c["side"]), 1.0)
	assert_eq(WalkWeight.way_mult(Vector2.ZERO, c), 1.0)


func test_a_sprint_is_run_up_to() -> void:
	var c: Dictionary = _wc()
	assert_almost_eq(WalkWeight.run_up(0.0, 4.5, 6.8, c) * 6.8, 4.5, 0.001, "from the walk")
	assert_almost_eq(WalkWeight.run_up(float(c["run_up_s"]), 4.5, 6.8, c), 1.0, 0.0001)
	assert_eq(WalkWeight.run_up(0.0, 4.5, 6.8, {}), 1.0, "an empty table is the old walk")


func test_a_runner_stops_later_and_the_stop_keeps_its_length() -> void:
	var c: Dictionary = _wc()
	var w: WalkWeight = WalkWeight.new()
	assert_almost_eq(w.stop_s(0.17, 4.5, 4.5, 6.8, c), 0.17, 0.0001, "a walker as before")
	w.reset()
	var full: float = w.stop_s(0.17, 6.8, 4.5, 6.8, c)
	assert_gt(full, 0.2)
	assert_eq(w.stop_s(0.17, 2.0, 4.5, 6.8, c), full, "fixed when the stick was let go")
	w.speed_up_s(0.12, false, c)
	assert_almost_eq(w.stop_s(0.17, 4.5, 4.5, 6.8, c), 0.17, 0.0001, "a new step, a new stop")
	w.reset()
	w.surface = "snow"
	assert_gt(w.stop_s(0.17, 4.5, 4.5, 6.8, c), 0.17, "snow gives")


func test_bots_and_a_switched_off_table_walk_as_before() -> void:
	assert_true(WalkWeight.cfg({}).is_empty())
	assert_true(WalkWeight.cfg({"weight": {"enabled": false, "side": 0.5}}).is_empty())


func test_the_head_lags_a_little_and_settles() -> void:
	var c: Dictionary = _wc()
	var w: WalkWeight = WalkWeight.new()
	w.acc = Vector3(0, 0, -60)   # setting off ahead
	var at: Vector3 = Vector3.ZERO
	for i: int in 30:
		at = w.head_lag(Basis.IDENTITY, DT, 0.15, c)
	assert_gt(at.z, 0.0, "behind the body")
	assert_lt(at.length(), float(c["head_max_m"]) * 1.2)
	w.acc = Vector3.ZERO
	for i: int in 120:
		at = w.head_lag(Basis.IDENTITY, DT, 0.15, c)
	assert_lt(at.length(), 0.0005)


# ---------------------------------------------------------------- bodies seen from outside

func test_a_planted_sole_goes_back_as_fast_as_the_body_goes_on() -> void:
	var c: Dictionary = GLData.table("movement")["body_stride"]
	var bone: float = 0.44
	for mps: float in [1.3, 2.4, 4.5, 6.8]:
		var g: Array = BodyStride.gait(mps, c)
		var drop: float = 2.0 * bone * (float(c["stand_drop"]) - float(c["speed_sink"]) * mps)
		var x: Array[float] = []
		for k: int in 5:
			var phase: float = lerpf(0.03, float(g[1]) - 0.03, k / 4.0)
			var l: Array = BodyStride.leg(phase, g[0], g[1], g[2], drop, bone)
			var t: float = l[0]
			var s: float = t + float(l[1])
			x.append(bone * sin(t) + bone * sin(s))                       # ahead of the hip
			assert_almost_eq(bone * cos(t) + bone * cos(s), drop, 0.02, "on the floor at %.1f m/s" % mps)
		var dphase: float = (float(g[1]) - 0.06)
		assert_almost_eq(x[0] - x[4], 2.0 * float(g[0]) * dphase, 0.04, "a stance is as long as the way covered, %.1f m/s" % mps)


func test_the_legs_turn_to_the_way_of_travel() -> void:
	var c: Dictionary = GLData.table("movement")["body_stride"]
	var b: BodyStride = BodyStride.new()
	var at: Transform3D = Transform3D.IDENTITY
	for i: int in 90:
		at.origin += Vector3(-3.0, 0, 0) * DT   # to its left
		b.follow(at, 3.0, 0.0, DT, c)
	assert_false(b.back)
	assert_almost_eq(rad_to_deg(b.yaw), 90.0, 3.0)
	for i: int in 90:
		at.origin += Vector3(0, 0, 3.0) * DT    # backwards
		b.follow(at, 3.0, 0.0, DT, c)
	assert_true(b.back)
	assert_almost_eq(rad_to_deg(b.yaw), 0.0, 3.0)
	for i: int in 60:
		b.follow(at, 0.0, 0.0, DT, c)
	assert_almost_eq(b.yaw, 0.0, 0.01, "standing: the legs under the body")
