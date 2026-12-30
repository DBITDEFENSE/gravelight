extends GutTest
## T-585: the Moon line off Kaltenbrunn's spur (front_moon_line.gd, front_moon_art.gd; the numbers are
## data/gravelight/front_express.json "moon"). What these hold: it opens only once round 24 is over, it goes to the
## Moon map, the rails leave the main line smoothly, climb all the way and keep off the apron and the ropeway, the
## launch runs out of rail before the picture goes white, and the boosters fit past the stations and under the gate.
const Train := preload("res://gravelight/world/front_train.gd")
const Track := preload("res://gravelight/world/front_train_art.gd")
const Express := preload("res://gravelight/world/front_express.gd")
const MoonLine := preload("res://gravelight/world/front_moon_line.gd")
const MoonArt := preload("res://gravelight/world/front_moon_art.gd")


func _cfg() -> Dictionary:
	return GLData.load_json("res://data/gravelight/front_express.json")


## {path, end_m, flight, rail}: the main line, its length, the way on and how much of it is rails.
func _laid() -> Dictionary:
	var cfg := _cfg()
	var path := Express.Service.main_curve(cfg)
	var end_m := path.get_baked_length()
	var laid: Dictionary = MoonLine.lay(path.sample_baked(end_m), cfg.moon, path.bake_interval)
	return {"path": path, "end_m": end_m, "flight": laid.flight, "rail": float(laid.rail)}


func _heading(curve: Curve3D, at: float) -> Vector3:
	return (curve.sample_baked(at + 0.25) - curve.sample_baked(at - 0.25)).normalized()


func test_the_line_opens_only_once_round_24_is_over() -> void:
	var moon: Dictionary = _cfg().moon
	assert_eq(int(moon.after_round), 24, "the owner's order: available at round 25")
	for round_n in [0, 1, 20, 23, 24]:
		assert_false(MoonLine.is_open(round_n, int(moon.after_round)), "shut in round %d" % round_n)
	for round_n in [25, 26, 60, 200]:
		assert_true(MoonLine.is_open(round_n, int(moon.after_round)), "open in round %d" % round_n)


func test_it_goes_to_the_moon_map_and_the_loading_card_knows_the_trip() -> void:
	var moon: Dictionary = _cfg().moon
	var target := StringName(str(moon.target))
	assert_eq(target, &"map04d_mondlicht")
	assert_true(Campaign.scene_exists(target), "the Moon map is in this build")
	assert_true(Campaign.scene_for(target).ends_with("map04d.tscn"))
	var lines: Array = GLData.load_json("res://data/gravelight/tips.json").transition_lines["map00>map04d"]
	assert_gt(lines.size(), 0, "a line for the loading card")
	for i in 12:
		assert_has(lines, LoadingScreen.transition_line("map00_crossroads", str(target)))


func test_the_rails_leave_the_main_line_without_a_kink() -> void:
	var laid := _laid()
	var path: Curve3D = laid.path
	var flight: Curve3D = laid.flight
	var end_m := float(laid.end_m)
	assert_almost_eq(flight.sample_baked(0.0).distance_to(path.sample_baked(end_m)), 0.0, 0.01, "they start where the line ends")
	var kink := rad_to_deg(_heading(path, end_m - 0.5).angle_to(_heading(flight, 0.5)))
	assert_lt(kink, 2.0, "the train does not jolt as it runs on (%.2f deg)" % kink)


func test_the_ramp_only_climbs_and_no_curve_is_tight() -> void:
	var laid := _laid()
	var flight: Curve3D = laid.flight
	var rail := float(laid.rail)
	assert_between(rail, 120.0, 160.0, "the rails are a ramp's length (%.1f m)" % rail)
	var lip := flight.sample_baked(rail)
	assert_gt(lip.y - flight.sample_baked(0.0).y, 30.0, "the lip is high over the airfield")
	var steepest := 0.0
	var tightest := INF
	var s := 1.0
	while s < rail - 1.0:
		var a := flight.sample_baked(s - 1.0)
		var b := flight.sample_baked(s)
		var c := flight.sample_baked(s + 1.0)
		assert_gt(c.y - a.y, -0.01, "it never dips (%.0f m along)" % s)
		var turn := (b - a).angle_to(c - b)
		if turn > 0.0001:
			tightest = minf(tightest, 1.0 / turn)
		steepest = maxf(steepest, rad_to_deg(asin(clampf((c.y - a.y) / a.distance_to(c), -1.0, 1.0))))
		s += 1.0
	assert_gt(tightest, 20.0, "no curve tighter than the ring's own (%.1f m)" % tightest)
	assert_between(steepest, 25.0, 36.0, "steep as a launch ramp, not a wall (%.1f deg)" % steepest)
	# past the lip the way on keeps rising: the train flies up, it does not fall
	var far := flight.get_baked_length()
	assert_gt(far, rail + 600.0, "sky enough for the launch")
	assert_gt(flight.sample_baked(far).y, lip.y + 300.0)


func _service() -> Express.Service:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = _cfg()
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


## The lever as the map would make it, but off the tree: only its numbers and its path.
func _lever() -> Variant:
	var svc := _service()
	var lever: Variant = autofree(MoonLine.new())
	lever.service = svc
	lever.spec = svc.cfg.moon
	lever.end_m = svc.path.get_baked_length()
	lever.stand_m = svc.stop_u(1)
	var laid: Dictionary = MoonLine.lay(svc.path.sample_baked(lever.end_m), lever.spec, svc.path.bake_interval)
	lever.flight = laid.flight
	lever.rail_m = float(laid.rail)
	return lever


func test_the_train_stands_on_the_main_line_and_keeps_its_length_up_the_ramp() -> void:
	var lever: Variant = _lever()
	var cfg: Dictionary = lever.service.cfg
	var reach := float(cfg.engine_offset_m) + float(cfg.engine_wheelbase_m) * 0.5
	assert_gt(float(lever.end_m) - float(lever.stand_m), reach + 3.0, "the leading engine stands short of the gate")
	# the path the stock takes is one line: no step and no turn where the main line hands over to the way on
	var before: Transform3D = lever.spot(float(lever.end_m) - 0.02)
	var after: Transform3D = lever.spot(float(lever.end_m) + 0.02)
	assert_lt(before.origin.distance_to(after.origin), 0.06)
	assert_lt(rad_to_deg(before.basis.x.angle_to(after.basis.x)), 2.0)
	var shortest := INF
	var longest := 0.0
	var run := 0.0
	while run < float(lever.rail_m) + 300.0:
		var mid := float(lever.stand_m) + run
		var fore: Transform3D = lever.spot(mid + float(cfg.engine_offset_m))
		var rear: Transform3D = lever.spot(mid - float(cfg.engine_offset_m))
		var length := fore.origin.distance_to(rear.origin)
		shortest = minf(shortest, length)
		longest = maxf(longest, length)
		run += 4.0
	assert_gt(shortest, 2.0 * float(cfg.engine_offset_m) - 1.0, "the train is not squeezed in the curves (%.2f m)" % shortest)
	assert_lt(longest, 2.0 * float(cfg.engine_offset_m) + 0.05, "nor stretched (%.2f m)" % longest)
	# T-588: a bogie crosses from the main line onto the way on at one speed (with the old poses it lost and gained
	# a few centimetres there, at the launch's speed)
	var last := Vector3.INF
	var at := float(lever.end_m) - 3.0
	while at < float(lever.end_m) + 3.0:
		var here: Vector3 = lever.rail_at(at)
		if last != Vector3.INF:
			assert_almost_eq(here.distance_to(last), 0.25, 0.0015, "25 cm of rail is 25 cm of the way, %.2f m past the gate" % (at - float(lever.end_m)))
		last = here
		at += 0.25


func test_no_bent_stands_on_the_apron_and_none_is_far_from_the_next() -> void:
	var laid := _laid()
	var flight: Curve3D = laid.flight
	var moon: Dictionary = _cfg().moon
	var apron: Array = GLData.load_json("res://data/gravelight/front_strip.json").apron
	var spots := MoonArt.stations(float(laid.rail), float(moon.tower.spacing_m))
	assert_almost_eq(spots[spots.size() - 1], float(laid.rail) - 0.6, 0.01, "one bent under the lip")
	var built := 0
	var last := 0.0   # the gate's masts stand at the start of the rails
	var widest := 0.0
	for i in spots.size():
		if i > 0:
			assert_gt(spots[i], spots[i - 1], "in order")
			assert_lt(spots[i] - spots[i - 1], float(moon.tower.spacing_m) * 1.5)
		var at := flight.sample_baked(spots[i])
		if MoonArt.inside(at, moon.clear):
			continue
		built += 1
		widest = maxf(widest, spots[i] - last)
		last = spots[i]
		var on_apron := at.x > float(apron[0]) - 2.0 and at.x < float(apron[0]) + float(apron[2]) + 2.0 and at.z > float(apron[1]) - 2.0 and at.z < float(apron[1]) + float(apron[3])
		assert_false(on_apron, "the bent at %.0f m keeps its feet off the apron (%.1f, %.1f)" % [spots[i], at.x, at.z])
	assert_gt(built, 7, "bents enough to carry it (%d)" % built)
	assert_lt(widest, 40.0, "the girder over the apron's corner is the longest span (%.1f m)" % widest)
	# over the apron's corner the deck is high enough to walk and to taxi under
	for s in range(2, int(float(laid.rail)), 2):
		var p := flight.sample_baked(float(s))
		if p.x > float(apron[0]) and p.x < float(apron[0]) + float(apron[2]) and p.z > float(apron[1]):
			assert_gt(p.y, 5.0, "%.1f m over the apron at %d m" % [p.y, s])


func test_the_launch_is_off_the_rails_before_the_picture_goes_white() -> void:
	var lever: Variant = _lever()
	var launch: Dictionary = lever.spec.launch
	assert_eq(MoonLine.run_at(0.0, launch), 0.0)
	assert_eq(MoonLine.run_at(float(launch.ignite_s), launch), 0.0, "it stands until the boosters burn full")
	var was := 0.0
	var off_rails := -1.0
	var to_lip: float = float(lever.end_m) - float(lever.stand_m) + float(lever.rail_m)
	var t := 0.0
	while t <= float(launch.seconds):
		var run := MoonLine.run_at(t, launch)
		assert_true(run >= was, "it never rolls back (%.1f s)" % t)
		if off_rails < 0.0 and run >= to_lip:
			off_rails = t
		was = run
		t += 0.1
	assert_gt(off_rails, float(launch.ignite_s) + 3.0, "the climb takes its seconds")
	assert_lt(off_rails, float(launch.seconds) - float(launch.white_s) - 1.0, "it is seen flying before the white (%.1f s)" % off_rails)
	var cfg: Dictionary = lever.service.cfg
	var front: float = float(lever.stand_m) + MoonLine.run_at(float(launch.seconds), launch) + float(cfg.engine_offset_m) + float(cfg.engine_wheelbase_m)
	assert_lt(front, float(lever.end_m) + lever.flight.get_baked_length(), "the way on outlasts the launch")
	assert_eq(MoonLine.burn_at(0.0, launch), 0.0)
	assert_eq(MoonLine.burn_at(float(launch.ignite_s), launch), 1.0)
	assert_between(float(launch.top_mps), 60.0, 160.0)


func test_the_cameras_come_in_order() -> void:
	var moon: Dictionary = _cfg().moon
	var shots: Array = moon.shots
	assert_gt(shots.size(), 2)
	assert_eq(float((shots[0] as Dictionary).t), 0.0, "the first shot is on from the lever")
	for i in shots.size():
		var shot: Dictionary = shots[i]
		if i > 0:
			assert_gt(float(shot.t), float((shots[i - 1] as Dictionary).t), "shot %d comes after the one before" % i)
		assert_lt(float(shot.t), float(moon.launch.seconds) - float(moon.launch.white_s), "and before the white")
		if shot.has("ride"):   # (T-589) a camera the train carries
			assert_true((shot.ride as Array).size() == 3 and (shot.ride_aim as Array).size() == 3, "shot %d rides and looks, in the car's frame" % i)
			assert_true(not shot.has("ride_to") or (shot.ride_to as Array).size() == 3, "shot %d's second place is a place" % i)
			var gate: Dictionary = moon.gate
			for place: Array in [shot.ride, shot.get("ride_to", shot.ride)]:
				# it rides ahead of the nose (or behind the tail), where the track's own room is: between the gate's masts
				# and under its hoisted beam, whose boxes hang from 0.63 m over its node
				assert_gt(absf(float(place[0])), float(_cfg().power.tip_m) + 3.0, "shot %d rides clear of the power car's nose" % i)
				assert_lt(absf(float(place[2])), float(gate.half_m) - 0.8, "between the gate's masts")
				assert_between(float(place[1]), 1.0, float(gate.lift_m) + 0.63 - 0.3, "over the deck and under the hoisted beam")
				assert_gt(Vector3(place[0], place[1], place[2]).distance_to(Vector3(shot.ride_aim[0], shot.ride_aim[1], shot.ride_aim[2])), 5.0, "and looks at something a way off")
		else:
			assert_true(shot.has("at") and (shot.at as Array).size() == 3, "shot %d has a place" % i)
			assert_true(shot.has("aim") or shot.has("lead_m"), "shot %d looks at a place or at the train" % i)
		assert_true(str(shot.get("title", "")) == "" or (moon.text as Dictionary).has(str(shot.title)), "shot %d's title is one of the words" % i)
		assert_between(float(shot.fov), 20.0, 90.0)
		assert_eq(MoonLine.shot_at(float(shot.t), shots), i)
		assert_eq(MoonLine.shot_at(float(shot.t) + 0.05, shots), i)
	assert_eq(MoonLine.shot_at(-1.0, shots), 0)
	assert_eq(MoonLine.shot_at(999.0, shots), shots.size() - 1)


func test_the_boosters_fit_past_the_stations_and_under_the_gate() -> void:
	var moon: Dictionary = _cfg().moon
	var pods: Dictionary = moon.pods
	var gate: Dictionary = moon.gate
	var r := float(pods.radius_m)
	var side := absf(float(pods.at[2]))
	var high := float(pods.at[1])
	# the stations stand 1.5 m from the middle of the track, up to 5.3 m over the rails
	assert_lt(side + r, 1.2, "the tubes pass the platforms")
	assert_lt(side + (r + 0.32) * sin(deg_to_rad(40.0)), 1.3, "and so do their fins")
	assert_gt(side - r, 0.1, "two tubes, not one")
	assert_gt(high - r * 1.1, float(_cfg().stock.crown_m) + 0.25, "the bells clear the roof and the fairing on it")   # (T-588: a power car is lower than the engine was)
	assert_lt(float(pods.stand[0]), float(_cfg().stock.cant[1]) - 0.3, "the rack stands on the roof's shoulders")
	assert_lt(float(pods.stand[1]), float(_cfg().stock.crown_m), "and no higher than its crown")
	# the stop beam's boxes hang 0.63 to 0.93 m over its node, which is hoisted lift_m
	var top := high + (r + 0.32) * cos(deg_to_rad(40.0))
	assert_gt(float(gate.lift_m) + 0.63, top + 0.2, "the hoisted beam is over the fins (%.2f m)" % top)
	assert_gt(float(gate.tall_m) - 0.16, float(gate.lift_m) + 0.93 + 0.2, "and under the gate's own head")
	assert_gt(float(gate.half_m), 2.2, "the masts stand clear of an engine")
	assert_gt(float(pods.length_m) * 0.5, absf(float((pods.frames_x as Array)[0])), "the rack's frames are under the tubes")


func test_the_words_are_all_there() -> void:
	var moon: Dictionary = _cfg().moon
	var words: Dictionary = moon.text
	for key: String in ["sign", "sign_shut", "sign_open", "shut", "away", "ready", "opened", "aboard", "gone", "crossing", "arrive", "skip", "marker", "conductor_open", "conductor_go"]:
		assert_true(words.has(key) and str(words[key]).strip_edges() != "", "words for '%s'" % key)
	assert_string_contains(str(words.shut) % int(moon.after_round), "24")
	var ready := str(words.ready) % ["F", 1, 3]
	assert_string_contains(ready, "[F]")
	assert_string_contains(ready, "1 of 3")
	for key: String in ["whistle", "bang", "roar"]:
		assert_true(str(moon.launch[key]) != "", "a sound for the %s" % key)
	assert_string_contains(str(words.skip) % "E", "[E]")


# ---------------------------------------------------------------- T-589: the carried camera, the flight's film

func test_a_carried_camera_keeps_its_place_by_the_leading_car() -> void:
	var car := Transform3D(Basis.IDENTITY, Vector3(10, 5, 3))
	# running the way the car's +X points: ahead is +X, up +Y, right +Z
	assert_lt(MoonLine.ride_point(car, Vector3.RIGHT, [2.0, 1.0, -3.0]).distance_to(Vector3(12, 6, 0)), 0.001)
	# a car that faces the other way round carries it the same: ahead is the way the train goes
	assert_lt(MoonLine.ride_point(car, Vector3.LEFT, [2.0, 1.0, -3.0]).distance_to(Vector3(8, 6, 6)), 0.001)
	# a car nose-up on the ramp carries the camera up with it
	var climbing := Transform3D(Basis(Vector3.BACK, deg_to_rad(30.0)), Vector3.ZERO)
	var up_the_ramp := MoonLine.ride_point(climbing, climbing.basis.x, [10.0, 0.0, 0.0])
	assert_lt(up_the_ramp.distance_to(Vector3(10.0 * cos(deg_to_rad(30.0)), 5.0, 0.0)), 0.001)


func test_the_flight_comes_out_of_the_white_and_ends_in_black() -> void:
	var flight: Dictionary = _cfg().moon.flight
	var total := float(flight.seconds)
	assert_between(total, 6.0, 30.0, "a film, not a blink and not a wait")
	assert_lt(float(flight.in_s) + float(flight.out_s), total * 0.5)
	assert_gt(float(flight.roar_out_s), 0.0)
	assert_true(str(flight.clip).begins_with("res://assets/video/cutscenes/") and str(flight.clip).ends_with(".ogv"), "an Ogg Theora clip with the game's other films")
	var cover := func(t: float) -> Array:   # [white, black] to the thousandth
		var c := MoonLine.flight_cover(t, flight)
		return [snappedf(c[0], 0.001), snappedf(c[1], 0.001)]
	assert_eq(cover.call(0.0), [1.0, 0.0], "it starts under the launch's white")
	assert_eq(cover.call(float(flight.in_s) * 0.5), [0.5, 0.0])
	assert_eq(cover.call(float(flight.in_s)), [0.0, 0.0], "which clears")
	assert_eq(cover.call(total * 0.5), [0.0, 0.0], "the film is seen")
	assert_eq(cover.call(total - float(flight.out_s) * 0.5), [0.0, 0.5])
	assert_eq(cover.call(total), [0.0, 1.0], "and it ends in black")
	assert_eq(cover.call(total + 60.0), [0.0, 1.0], "which stays until the map has changed")


func test_the_flights_words_come_in_order() -> void:
	var moon: Dictionary = _cfg().moon
	var titles: Array = moon.flight.titles
	assert_gt(titles.size(), 0)
	assert_eq(MoonLine.flight_title(-1.0, titles), "")
	assert_eq(MoonLine.flight_title(0.0, titles), "", "the film opens without words")
	var shown := 0
	for i in titles.size():
		var title: Dictionary = titles[i]
		if i > 0:
			assert_gt(float(title.t), float((titles[i - 1] as Dictionary).t), "title %d comes after the one before" % i)
		assert_between(float(title.t), 0.0, float(moon.flight.seconds) - float(moon.flight.out_s))
		assert_true(str(title.title) == "" or (moon.text as Dictionary).has(str(title.title)), "title %d is one of the words" % i)
		assert_eq(MoonLine.flight_title(float(title.t) + 0.01, titles), str(title.title))
		shown += 1 if str(title.title) != "" else 0
	assert_gt(shown, 0)
	assert_lt(float(moon.flight.skip_after_s), float(moon.flight.seconds))
	assert_gt(float(moon.flight.skip_hold_s), 0.3, "a hold, not a tap")


func test_a_clip_is_only_played_when_it_is_a_real_film() -> void:
	var dir := "user://_qa_moon_clip/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	assert_false(MoonLine.clip_ready(""), "no path")
	assert_false(MoonLine.clip_ready(dir + "missing.ogv"), "no file")
	var pointer := FileAccess.open(dir + "pointer.ogv", FileAccess.WRITE)   # what a checkout without the large files holds
	pointer.store_string("version https://git-lfs.github.com/spec/v1\noid sha256:0000\nsize 12345678\n")
	pointer.close()
	assert_false(MoonLine.clip_ready(dir + "pointer.ogv"), "a pointer is not a film")
	var stub := FileAccess.open(dir + "stub.ogv", FileAccess.WRITE)
	stub.store_buffer("OggS".to_ascii_buffer())
	stub.close()
	assert_false(MoonLine.clip_ready(dir + "stub.ogv"), "nor are four bytes")
	var film := PackedByteArray("OggS".to_ascii_buffer())
	film.resize(5000)
	var whole := FileAccess.open(dir + "film.ogv", FileAccess.WRITE)
	whole.store_buffer(film)
	whole.close()
	assert_true(MoonLine.clip_ready(dir + "film.ogv"), "an Ogg file of some size is")
	for name: String in ["pointer.ogv", "stub.ogv", "film.ogv"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
