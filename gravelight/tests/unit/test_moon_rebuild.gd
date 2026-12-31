extends GutTest
## T-617 to T-620: the rebuilt Moon's rules that need no map: the ground's shape, what stands on it, how far apart the
## air is, the plates' arcs over the hills, the rover's numbers. (Played: smoke_moon.)

const RUN: float = 5.0            # m/s, slower than anybody runs


func test_the_ground_is_the_same_every_time_and_has_craters_in_it() -> void:
	assert_eq(MoonGround.height(12.3, 98.7), MoonGround.height(12.3, 98.7))
	assert_lt(MoonGround.height(34, 131), -4.5, "the great crater is deep")
	assert_lt(MoonGround.height(-31, 79) - MoonGround.height(-31, 88.5), -0.8, "the near one is a bowl")
	var lo: float = 99.0
	var hi: float = -99.0
	for i: int in 60:
		for j: int in 28:
			var x: float = MoonGround.PLAY.position.x + 4.0 + i * 4.2
			var z: float = MoonGround.PLAY.position.y + 6.0 + j * 4.0
			if MoonGround.rille(x, z) > 0.0:
				continue   # (the Rille is a cliff by nature: T-623)
			var h: float = MoonGround.height(x, z)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	assert_between(hi - lo, 5.0, 14.0, "hills and holes, no cliffs in the ground one walks on")


func test_the_rille_is_deep_and_has_ways_down() -> void:
	assert_lt(MoonGround.height(-104, 124), -7.0, "its floor")
	assert_gt(MoonGround.height(-84, 112), 0.0, "the bridge's near end")
	assert_gt(MoonGround.height(-122, 112), 0.0, "and its far end")
	for r: Array in MoonGround.RAMPS:   # down each ramp, metre by metre, to the nearest point of the middle line
		var top: Vector2 = Vector2(r[0], r[1])
		var low: Vector2 = Vector2.INF
		for i: int in MoonGround.RILLE.size() - 1:
			var a: Vector2 = Vector2(MoonGround.RILLE[i][0], MoonGround.RILLE[i][1])
			var b: Vector2 = Vector2(MoonGround.RILLE[i + 1][0], MoonGround.RILLE[i + 1][1])
			var q: Vector2 = Geometry2D.get_closest_point_to_segment(top, a, b)
			if not low.is_finite() or q.distance_to(top) < low.distance_to(top):
				low = q
		var steep: float = 1.0
		for k: int in 20:
			var p: Vector2 = top.lerp(low, k / 20.0)
			steep = minf(steep, MoonGround.normal(p.x, p.y).y)
		assert_gt(steep, 0.7, "one can walk down at %s" % str(top))


func test_one_walks_nearly_everywhere_and_the_rim_keeps_one_in() -> void:
	var steep: int = 0
	var n: int = 0
	for i: int in 84:
		for j: int in 38:
			var x: float = MoonGround.PLAY.position.x + 3.0 + i * 3.0
			var z: float = MoonGround.PLAY.position.y + 4.0 + j * 3.0
			if MoonGround.outside(x, z) > 0.0 or MoonGround.rille(x, z) > 0.0:
				continue
			n += 1
			if MoonGround.normal(x, z).y < 0.74:
				steep += 1
	assert_lt(float(steep) / n, 0.03, "%d of %d places are too steep" % [steep, n])
	for p: Vector2 in [Vector2(-170, 120), Vector2(104, 120), Vector2(0, 190), Vector2(-70, 52)]:
		assert_gt(MoonGround.outside(p.x, p.y), 5.0)
	assert_gt(MoonGround.height(6, 192) - MoonGround.height(6, 178), 4.0, "the rim climbs")
	assert_gt(MoonGround.height(6, 380), 12.0, "mountains behind it")


func test_the_base_stands_on_flat_ground() -> void:
	for x: float in [-38.0, -20.0, 0.0, 12.0, 28.0, 40.0]:
		assert_almost_eq(MoonGround.height(x, 61.0), 0.0, 0.06, "level before the front at x %.0f" % x)
	for p: Vector2 in [Vector2(0, 12), Vector2(0, 42), Vector2(28, 42), Vector2(28, 4), Vector2(28, -30)]:
		assert_lt(MoonGround.height(p.x, p.y), 0.0, "under the floors, out of sight")


func test_the_signal_posts_and_log_stand_on_the_rebuilt_terrain() -> void:
	for x: float in [-20.0, -10.0, 10.0, 20.0]:
		for z: float in [181.5, 185.0, 189.0]:
			assert_almost_eq(MoonGround.height(x, z), 2.4, 0.01, "the observation post foundations")
	for x: float in [-41.0, -15.0, 0.0, 15.0, 41.0]:
		for z: float in [190.25, 191.5, 192.75]:
			assert_almost_eq(MoonGround.height(x, z), 6.0, 0.01, "the searchlight track")
	for p: Vector2 in [Vector2(0, 104), Vector2(22.5, 84)]:
		assert_almost_eq(MoonGround.height(p.x, p.y), 0.0, 0.01, "the patrol log and field radio")
		assert_false(MoonGround.free_ground(p.x, p.y, 0.5), "no rock can cover the interactable")


func test_the_rebuilt_ground_answers_only_where_it_stands() -> void:
	assert_eq(MoonGround.at(Vector3(34, 0, 131), 7.5), 7.5, "no Moon built: whoever asks keeps his own height")
	assert_eq(MoonGround.lie(Vector3(1, 2, 3)), Vector3(1, 2, 3))


func test_what_stands_on_the_plain_stands_level() -> void:
	var places: Array = []
	for a: Array in MoonPlaces.AIR:
		places.append([a[0], a[1], 1.2])
	for r: Array in MoonPlaces.PADS:
		places.append([r[1][0], r[1][1], 1.0])
	for r: Array in MoonPlaces.ROVERS:
		places.append([r[0], r[1], 1.2])
	for p: Array in places:
		var h: float = MoonGround.height(p[0], p[1])
		for d: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			assert_almost_eq(MoonGround.height(p[0] + d.x * p[2], p[1] + d.y * p[2]), h, 0.12, "level at %s" % str(p))


## Whoever is anywhere on the plain gets to air on what is in the suit, with some to spare (map04d: 25 s).
func test_air_is_always_near_enough() -> void:
	var posts: Array[Vector2] = [Vector2(-24, 84), Vector2(24, 84), Vector2(0, 60), Vector2(28, 60), Vector2(-34, 137)]
	for a: Array in MoonPlaces.AIR:
		posts.append(Vector2(a[0], a[1]))
	var worst: float = 0.0
	for i: int in 51:
		for j: int in 24:
			var p: Vector2 = MoonGround.PLAY.position + Vector2(2.0 + i * 5.0, 2.0 + j * 5.0)
			if MoonGround.outside(p.x, p.y) > 0.0:
				continue
			var best: float = 999.0
			for q: Vector2 in posts:
				best = minf(best, p.distance_to(q))
			worst = maxf(worst, best)
	assert_lt(worst / RUN, 13.0, "the farthest place is %.0f m from air" % worst)


## The long plates throw clear of the ground between, in the act's gravity.
func test_the_plates_arcs_clear_the_hills() -> void:
	var g: float = Player.GRAVITY * float(RoundManager.act_block_of(&"map04d_mondlicht").get("gravity_scale", 0.38))
	for r: Array in MoonPlaces.PADS:
		var a: Vector3 = MoonGround.on(r[1][0], r[1][1])
		var b: Vector3 = MoonGround.on(r[2][0], r[2][1])
		assert_eq(MoonGround.outside(b.x, b.z), 0.0, "%s lands inside" % r[0])
		var v: Vector3 = JumpPad.launch_velocity(a, b, float(r[3]), g)
		var t: float = 0.3
		while t < float(r[3]) - 0.4:
			var p: Vector3 = JumpPad.arc_point(a, v, g, t)
			assert_gt(p.y, MoonGround.height(p.x, p.z) + 0.3, "%s at %.1f s" % [r[0], t])
			t += 0.2


func test_the_dead_come_up_all_over_it() -> void:
	assert_gt(MoonPlaces.SPAWNS.size(), 10)
	var worst: float = 0.0
	for i: int in 25:
		for j: int in 12:
			var p: Vector2 = MoonGround.PLAY.position + Vector2(4.0 + i * 10.0, 4.0 + j * 10.0)
			var near: float = 999.0
			for s: Array in MoonPlaces.SPAWNS:
				near = minf(near, p.distance_to(Vector2(s[0], s[1])))
			for s: Vector2 in [Vector2(-30, 100), Vector2(30, 100)]:
				near = minf(near, p.distance_to(s))
			worst = maxf(worst, near)
	assert_lt(worst, MoonPlaces.SPAWN_REACH, "wherever one stands there is one within reach (%.0f m)" % worst)
	for s: Array in MoonPlaces.SPAWNS:
		assert_eq(MoonGround.outside(s[0], s[1]), 0.0)
		assert_gt(MoonGround.normal(s[0], s[1]).y, 0.8, "none on a steep place: %s" % str(s))


func test_the_rovers_numbers() -> void:
	var own: Dictionary = MoonBuggy.numbers()
	assert_lt(float(own.ride.boost_speed), float(MotorcycleRules.block("ride").boost_speed), "slower than the Krad")
	assert_gt(float(own.crash.health), float(MotorcycleRules.block("crash").health), "and stronger")
	for k: String in ["ride", "fire", "trample", "crash", "park", "bounds", "body", "light", "sounds"]:
		assert_true(own.has(k), k)
		for key: String in (MotorcycleRules.block(k) as Dictionary):
			assert_true((own[k] as Dictionary).has(key), "%s.%s" % [k, key])


func test_a_rover_gives_air_until_it_is_wrecked() -> void:
	var m: MoonBuggy = MoonBuggy.new()
	add_child_autofree(m)
	assert_true(m.gives_air())
	assert_eq(m.health, float(MoonBuggy.numbers().crash.health))
	m.net_health(0.0)
	assert_false(m.gives_air())
	assert_eq(m.vis.get_child_count() > 3, true, "it has a body and four wheels")


func test_every_paint_of_the_moon_kit_exists() -> void:
	for table: Dictionary in [MoonKit.FLAT, MoonKit.SETS, MoonKit.PANELS]:
		for k: String in table:
			assert_not_null(MoonKit.mat(k), k)
	for k: String in ["gold", "solar", "frond", "leaves_a", "leaves_b", "leaves_c"]:
		assert_not_null(MoonKit.mat(k), k)


func test_a_spawn_with_a_reach_is_left_alone_from_afar() -> void:
	var src: String = FileAccess.get_file_as_string("res://gravelight/enemies/zombie_director.gd")
	assert_true(src.contains("sp.reach_m > 0.0 and not any_active and far_from_all"))
	var sp: ZombieSpawn = autofree(ZombieSpawn.new())
	assert_eq(sp.reach_m, 0.0, "off unless a map asks for it")
