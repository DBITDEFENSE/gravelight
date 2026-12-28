extends GutTest
## T-592: the snow gallery on the Express's ring and the rider's eye (gravelight/world/front_express_art.gd gallery,
## gallery_span, gallery_marks; gravelight/world/front_express.gd lay_gallery, shelter, sheltered;
## gravelight/world/ride_light.gd; the numbers are "gallery" and "feel" "eye" in data/gravelight/front_express.json).
## What these hold: the gallery clears the train, its boosters and the feeders; it stands at the deck's piers on
## the stretch the Express takes at speed, with a post in each portal; its posts go by under three times a second;
## no mast stands inside it; `shelter` is nothing outside it, half at a portal and whole inside, and points at the
## wall; no boarders come at a coach in it or about to be; the built thing has its roof and wall to stop a ray; the
## eye goes to the dark and to the light at its own rates, darkens the picture on the way in and brightens it on
## the way out, and leaves the map's own once it has come round; and the day cycle, which takes a roof over the
## camera for a room, passes over one whose body says `open_air`.
const Train := preload("res://gravelight/world/front_train.gd")
const Express := preload("res://gravelight/world/front_express.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const FILE := "res://data/gravelight/front_express.json"


## The Express as the map would make it, but off the tree: its numbers and its tracks (as test_ride_feel's).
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


## The Express's speed `metres` into the leg from stop `from` to stop `to` (m/s), and its top speed on that leg.
func _speed(line: Express.Service, from: int, to: int, metres: float) -> Array:
	var length := absf(line.way(from, to))
	var seconds := float(line.cfg.legs["%d-%d" % [mini(from, to), maxi(from, to)]].ride)
	var ramp := float(line.cfg.glide_ramp)
	var lo := 0.0
	var hi := 1.0
	for i in 40:
		var mid := (lo + hi) * 0.5
		if Train.glide(mid, ramp) * length < metres:
			lo = mid
		else:
			hi = mid
	var h := 0.0005
	return [(Train.glide(lo + h, ramp) - Train.glide(lo - h, ramp)) / (2.0 * h) * length / seconds, length / seconds / (1.0 - ramp)]


# ---------------------------------------------------------------- the gallery

func test_the_gallery_clears_the_train_its_boosters_and_the_feeders() -> void:
	var cfg: Dictionary = GLData.load_json(FILE)
	var g: Dictionary = cfg.gallery
	var m: Dictionary = cfg.masts
	assert_gt(float(g.in_m), float(cfg.stock.sill[1]) + 0.9, "the wall and the posts stand well clear of a coach's side")
	assert_gt(float(g.in_m) - 0.12, float(m.out_m) - float(m.post_m) * 0.5, "its ribs come no nearer the train than a mast's post does")
	var pods: Dictionary = cfg.moon.pods
	var fins := float(pods.at[1]) + float(pods.radius_m) + 0.32
	var under := float(g.clear_m) - float(g.beam[1]) * 1.35
	assert_gt(under, fins + 0.3, "the lowest beam (a portal's) is over the boosters' fins (%.2f m)" % fins)
	assert_gt(under, float(m.arm_m) - 0.36 + 0.05, "and over the feeders, which hang where the masts hold them outside")
	assert_gt(float(m.arm_m) - 0.36, float(cfg.stock.crown_m) + 1.5, "the feeders are well over a coach's roof")
	assert_gt(float(g.parapet_m), 0.8)
	assert_lt(float(g.parapet_m) - 0.1, float(cfg.deck_m) + float(cfg.stock.waist_m), "the parapet is under a coach's waist: the valley shows over it")
	assert_gt(float(g.lamp.up_m), float(cfg.stock.crown_m), "a lamp hangs over the coaches' roofs")
	assert_lt(float(g.lamp.up_m), float(g.clear_m) - float(g.beam[1]))
	assert_gt(float(g.lamp.range_m), float(g.in_m) * 2.0, "its light reaches across the gallery")
	assert_gt(float(cfg.bridge_draw_m), float(g.fine_draw_m), "the wires go before the wall does")
	assert_gt(float(g.bank[0]), float(g.in_m) + float(g.wall_m) + 3.0, "the slid snow lies out from the wall")
	for key: String in ["finish", "dark", "snow", "steel"]:
		assert_not_null(Mats.get_mat(str(g[key])), "%s is a finish the game has" % key)
	assert_not_null(Mats.get_mat(str(g.lamp.glow)))


func test_the_gallery_stands_at_the_decks_piers_on_the_stretch_taken_at_speed() -> void:
	var line := _service()
	var cfg: Dictionary = line.cfg
	var g: Dictionary = cfg.gallery
	var span := Stock.gallery_span(line.north, cfg, line.quay_end)
	assert_eq(span.size(), 3)
	assert_almost_eq(line.gallery_from, span[0], 1e-4)
	assert_almost_eq(line.gallery_to, span[1], 1e-4)
	var bays := int(span[2])
	assert_gt(bays, 3)
	assert_eq(bays % 2, 0, "an even number of bays: a post in both portals")
	# its ends are piers of the ring's deck, the nearest to what the data asks
	var deck := line.north.get_baked_length() - line.quay_end
	var bay := deck / float(ceili(deck / float(cfg.pier_spacing_m)))
	for end: float in [span[0], span[1]]:
		var piers := (end - line.quay_end) / bay
		assert_almost_eq(piers, roundf(piers), 1e-3, "on a pier (%.3f bays from the quay)" % piers)
	assert_lt(absf(span[0] - line.quay_end - float(g.from_m)), bay * 0.5 + 0.01)
	assert_lt(absf(span[1] - line.quay_end - float(g.to_m)), bay * 0.5 + 0.01 + bay)
	assert_almost_eq(span[1] - span[0], bay * bays, 1e-3)
	assert_gt(span[1] - span[0], 60.0, "long enough to be in for seconds (%.1f m)" % (span[1] - span[0]))
	# the lines across it: evenly from one portal to the other, on the track
	var marks := Stock.gallery_marks(line.north, cfg, line.quay_end)
	assert_eq(marks.size(), bays * int(g.per_bay) + 1)
	assert_eq(line.gallery_line.size(), marks.size())
	for i in marks.size():
		assert_lt(marks[i].origin.distance_to(line.north.get_closest_point(marks[i].origin)), 0.02, "on the ring's track")
		assert_almost_eq(line.gallery_line[i], marks[i].origin, Vector3.ONE * 1e-4)
		assert_almost_eq(line.gallery_wall[i].length(), 1.0, 1e-4)
		assert_almost_eq(line.gallery_wall[i].y, 0.0, 1e-6, "the way to the wall is level")
	# the Express takes it at speed, both portals; a stop is far from either
	var from_quay := line.gallery_from - line.quay_q
	var to_quay := line.gallery_to - line.quay_q
	for metres: float in [from_quay, to_quay]:
		var v := _speed(line, 2, 3, metres)
		assert_gt(float(v[0]), float(v[1]) * 0.9, "%.0f m from Totenhafen the Express runs %.1f of its %.1f m/s" % [metres, v[0], v[1]])
	for stop in line.stop_count():
		var at: Array = line.place(line.stop_u(stop))
		var there := line._spot(at[0], at[1]).origin
		for p: Vector3 in [marks[0].origin, marks[marks.size() - 1].origin]:
			assert_gt(Vector2(there.x - p.x, there.z - p.z).length(), 60.0, "no stop near a portal")
	# its posts go by under three times a second at the Express's best on this leg
	var between := (span[1] - span[0]) / float(marks.size() - 1) * float(g.post_every)
	var best := float(_speed(line, 2, 3, (from_quay + to_quay) * 0.5)[1])
	assert_lt(best / between, 3.0, "a post every %.2f m at %.1f m/s: %.2f a second" % [between, best, best / between])
	assert_gt(best / between, 1.0)


func test_no_mast_stands_in_the_gallery_and_the_masts_go_on_outside_it() -> void:
	var line := _service()
	var cfg: Dictionary = line.cfg
	var bounds := line.mast_bounds()
	var inside := 0
	var beside := 0
	var all := 0
	for run: Array in line.mast_runs():
		for mark: Transform3D in Stock.mast_marks(run[0], cfg, float(run[1]), float(run[2]), run[3], bounds[0], bounds[1]):
			all += 1
			if run[0] != line.north:
				continue
			var at := line.north.get_closest_offset(mark.origin)
			if at > line.gallery_from - 0.5 and at < line.gallery_to + 0.5:
				inside += 1
			elif at > line.gallery_from - 25.0 and at < line.gallery_to + 25.0:
				beside += 1
	assert_eq(inside, 0, "the feeders hang from the gallery's roof")
	assert_gt(beside, 1, "masts on both sides of it (%d within 25 m)" % beside)
	assert_gt(all, 40)
	var clear := line.gallery_clear()
	assert_eq(clear.size(), 1)
	for p: Vector3 in line.gallery_line:
		assert_true(p.x > float(clear[0][0]) and p.x < float(clear[0][2]) and p.z > float(clear[0][1]) and p.z < float(clear[0][3]))
	# a line without one keeps nothing free
	var bare: Express.Service = autofree(Express.Service.new())
	bare.cfg = cfg.duplicate()
	bare.cfg.erase("gallery")
	bare.path = line.path
	bare.north = line.north
	bare.quay_end = line.quay_end
	bare.lay_gallery()
	assert_eq(bare.gallery_clear().size(), 0)
	assert_eq(bare.shelter(line.gallery_line[4]), Vector3.ZERO)
	assert_eq(Stock.gallery_marks(line.north, bare.cfg, line.quay_end).size(), 0)


func test_shelter_is_nothing_outside_half_at_a_portal_and_whole_inside() -> void:
	var line := _service()
	var g: Dictionary = line.cfg.gallery
	var n := line.gallery_line.size()
	var head := Vector3.UP * 2.6    # a rider's head over the rails
	var mid := line.gallery_line[n / 2] + head
	var wall := line.gallery_wall[n / 2]
	assert_almost_eq(line.shelter(mid).length(), 1.0, 1e-4, "whole in the middle")
	assert_almost_eq(line.shelter(mid).normalized().dot(wall), 1.0, 1e-4, "and it points at the wall")
	assert_almost_eq(line.shelter(mid).y, 0.0, 1e-6)
	# the wall is on the masts' side: away from the middle of the ring (the branch out to the quay and the line
	# back to the Inn go round it), which is the hillside's
	var ring := Vector3.ZERO
	for i in 80:
		ring += line.north.sample_baked(line.north.get_baked_length() * i / 79.0) / 80.0
	for at: int in [0, n / 2, n - 1]:
		assert_gt((line.gallery_line[at] - ring).normalized().dot(line.gallery_wall[at]), 0.3, "the wall is on the outside of the ring")
	for end: Array in [[0, 1], [n - 1, n - 2]]:
		var portal := line.gallery_line[end[0]]
		var inward := (line.gallery_line[end[1]] - portal).normalized()
		assert_almost_eq(line.shelter(portal + head).length(), 0.5, 0.02, "half at a portal's own line")
		var ramp := float(g.portal_m)
		assert_almost_eq(line.shelter(portal + head + inward * ramp * 0.5).length(), 1.0, 0.03, "whole half a portal's length in")
		assert_almost_eq(line.shelter(portal + head - inward * ramp * 0.45).length(), 0.05, 0.03, "nearly nothing as far out")
		assert_eq(line.shelter(portal + head - inward * (ramp * 0.5 + 0.3)), Vector3.ZERO, "and nothing beyond")
		var was := -1.0
		for i in 13:   # it only grows on the way in
			var now := line.shelter(portal + head + inward * ramp * (float(i) / 12.0 - 0.5)).length()
			assert_gte(now, was - 1e-5)
			was = now
	# whole all the way through, at the wall, in the middle and by the posts, bends and all, and never a step in it
	# that a frame of the ride would show (a place on the outside of a bend lies between two of its stretches)
	for across: float in [float(g.in_m) - 0.1, 1.0, 0.0, -1.0, -(float(g.in_m) - 0.1)]:
		var was_at := -1.0
		var steps := 0
		var m := line.gallery_from - 6.0
		while m <= line.gallery_to + 6.0:
			var pose := Stock.Track.pose(line.north, m)
			var now := line.shelter(pose.origin + head + Stock.gallery_wall(pose, line.cfg) * across).length()
			if m > line.gallery_from + 4.0 and m < line.gallery_to - 4.0:
				assert_almost_eq(now, 1.0, 1e-4, "%.2f m along, %.1f m toward the wall" % [m - line.gallery_from, across])
			if was_at >= 0.0 and absf(now - was_at) > 0.06:
				steps += 1
			was_at = now
			m += 0.05
		assert_eq(steps, 0, "it grows and goes smoothly %.1f m toward the wall" % across)
	# beside it, over it and under it
	assert_eq(line.shelter(mid + wall * (float(g.in_m) + float(g.wall_m) + 1.5)), Vector3.ZERO, "behind the wall")
	assert_eq(line.shelter(mid - wall * (float(g.in_m) + 2.0)), Vector3.ZERO, "out past the posts")
	assert_almost_eq(line.shelter(mid - wall * (float(g.in_m) - 0.3)).length(), 1.0, 1e-4, "by the parapet")
	assert_eq(line.shelter(line.gallery_line[n / 2] + Vector3.UP * (float(g.clear_m) + 1.0)), Vector3.ZERO, "on the roof")
	assert_eq(line.shelter(line.gallery_line[n / 2] + Vector3.DOWN * 5.0), Vector3.ZERO, "on the road below")
	for stop in line.stop_count():
		var at: Array = line.place(line.stop_u(stop))
		assert_eq(line.shelter(line._spot(at[0], at[1]).origin + head), Vector3.ZERO, "not at a stop")


func test_no_boarders_come_at_a_coach_in_the_gallery_or_about_to_be() -> void:
	var line := _service()
	var ahead := float(GLData.load_json("res://data/gravelight/front_train.json").express_raid.shelter_ahead_s)
	assert_between(ahead, 3.0, 8.0, "about as long as a boarder runs, leaps and clings")
	assert_false(line.sheltered(ahead), "not at a stand")
	for leg: Array in [[2, 3], [3, 2]]:
		line.dock = leg[0]
		line.goal = leg[1]
		line.home = leg[0]
		line.state = &"ride"
		line.u_at = line.stop_u(line.dock)
		var total := line.seconds()
		var first := [-1.0, -1.0]   # when it is first true: in it, and about to be
		var last := [-1.0, -1.0]
		var t := 0.0
		while t <= total:
			line.elapsed = t
			for k in 2:
				if line.sheltered(ahead if k == 1 else 0.0):
					if float(first[k]) < 0.0:
						first[k] = t
					last[k] = t
			t += 0.05
		assert_gt(float(first[0]), 1.0, "%d > %d: not when it leaves the stop" % leg)
		assert_lt(float(last[0]), total - 1.0, "nor when it arrives")
		assert_gt(float(last[0]) - float(first[0]), 3.0, "in it for seconds (%.1f s)" % (float(last[0]) - float(first[0])))
		assert_almost_eq(float(first[0]) - float(first[1]), ahead, 0.11, "and counted as in it %.1f s before" % ahead)
		assert_almost_eq(float(last[1]), float(last[0]), 0.06, "clear of it at the same moment either way")
		# every wave still comes on this leg: its window, or the moment the train is clear
		for window: float in GLData.load_json("res://data/gravelight/front_train.json").express_raid.attack_windows:
			assert_lt(maxf(window * total, float(last[1])), total - 2.0, "the wave of %.2f still has its time" % window)
	# the main line has none
	line.dock = 0
	line.goal = 1
	line.home = 0
	line.u_at = line.stop_u(0)
	var t2 := 0.0
	while t2 <= line.seconds():
		line.elapsed = t2
		assert_false(line.sheltered(ahead))
		t2 += 0.5


func test_the_built_gallery_has_its_roof_its_wall_its_posts_and_its_lamps() -> void:
	var line := _service()
	var cfg: Dictionary = line.cfg
	var g: Dictionary = cfg.gallery
	var holder: Node3D = add_child_autofree(Node3D.new())
	var ground := func(p: Vector3) -> float: return p.y - 4.0   # (the land: here 4 m under any place asked about)
	var body := Stock.gallery(holder, line.north, cfg, line.quay_end, -1.0, ground)
	var marks: Array = body.get_meta("marks")
	var spans := marks.size() - 1
	var posts: PackedVector3Array = body.get_meta("posts")
	assert_eq(posts.size(), spans / int(g.post_every) + 1, "a post on every other line and in both portals")
	assert_almost_eq(Vector2(posts[0].x - line.gallery_line[0].x, posts[0].z - line.gallery_line[0].z).length(), float(g.in_m) + float(g.post[1]) * 0.5, 1e-3)
	assert_lt((posts[0] - line.gallery_line[0]).dot(line.gallery_wall[0]), 0.0, "the posts stand on the valley's side")
	assert_eq(int(body.get_meta("lamps")), spans / int(g.lamp_every), "a lamp on every fourth line, from the second")
	var lights := body.find_children("GalleryLamp*", "OmniLight3D", false, false)
	assert_eq(lights.size(), int(body.get_meta("lamps")))
	for light: OmniLight3D in lights:
		assert_false(light.shadow_enabled, "a gallery lamp throws no shadows")
		assert_true(light.distance_fade_enabled, "and is left out from far off")
		assert_gt(line.shelter(light.global_position).length(), 0.99, "it hangs inside")
	assert_true(body.has_meta(&"open_air"), "a roof over open air: the day cycle keeps the day under it")
	var solids := body.find_children("*", "CollisionShape3D", false, false)
	assert_eq(solids.size(), spans * 2, "a piece of wall and a piece of roof for every span")
	var casters := 0
	for view: Node in body.get_children():
		if view is MultiMeshInstance3D and (view as MultiMeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			casters += 1
	assert_gt(casters, 1, "the wall and the roof throw their shadow on the train")
	assert_lt(body.get_child_count() - solids.size() - lights.size(), 10, "a few batches, not a node a part")
	# a ray up from a rider's head finds the roof all the way through, and none outside (the day's light asks this)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := holder.get_world_3d().direct_space_state
	for i in marks.size():
		var from: Vector3 = (marks[i] as Transform3D).origin + Vector3.UP * 2.6
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 45.0, 1))
		if i > 0 and i < marks.size() - 1:
			assert_false(hit.is_empty(), "a roof over line %d" % i)
			if not hit.is_empty():
				assert_almost_eq(float(hit.position.y) - (marks[i] as Transform3D).origin.y, float(g.clear_m), 0.15, "at the roof's underside")
	for off: float in [-8.0, 8.0]:
		var end: Transform3D = marks[0] if off < 0.0 else marks[marks.size() - 1]
		var along := end.basis.x.normalized() * off
		var from := end.origin + along + Vector3.UP * 2.6
		assert_true(space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 45.0, 1)).is_empty(), "open sky 8 m outside a portal")
	# and a ray toward the hill stops at the wall, one toward the valley goes out between the posts
	var mid: Transform3D = marks[marks.size() / 2 + 1]
	var head := mid.origin + Vector3.UP * 2.6
	var wall := Stock.gallery_wall(mid, cfg)
	var to_wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(head, head + wall * 10.0, 1))
	assert_false(to_wall.is_empty())
	if not to_wall.is_empty():
		assert_almost_eq(head.distance_to(to_wall.position), float(g.in_m), 0.1, "the wall's inner face")
	assert_true(space.intersect_ray(PhysicsRayQueryParameters3D.create(head, head - wall * 10.0, 1)).is_empty(), "the valley's side is open")


# ---------------------------------------------------------------- the eye

func test_a_place_is_as_bright_as_the_day_that_reaches_it() -> void:
	var c: Dictionary = GLData.load_json(FILE).feel.eye
	assert_almost_eq(RideLight.brightness(1.0, 1.0, 0.0, c), 1.0, 1e-6, "noon in the open")
	assert_almost_eq(RideLight.brightness(0.0, 1.0, 0.0, c), float(c.night), 1e-6, "the night")
	assert_almost_eq(RideLight.brightness(0.0, 0.3, 0.0, c), float(c.night), 1e-6, "a roof takes nothing from the night")
	assert_lt(RideLight.brightness(1.0, 0.3, 0.0, c), 0.6, "under a roof by day")
	assert_gt(RideLight.brightness(1.0, 0.3, 0.0, c), RideLight.brightness(0.0, 1.0, 0.0, c), "which is still brighter than the night")
	assert_almost_eq(RideLight.brightness(1.0, 0.3, 1.0, c), RideLight.brightness(1.0, 0.3, 0.0, c), 1e-6, "the lamps add nothing by day")
	assert_almost_eq(RideLight.brightness(0.0, 1.0, 1.0, c), float(c.night) + float(c.lamps), 1e-6, "and their own light after dark")
	assert_between(float(c.night), 0.05, 0.5)
	assert_between(float(c.lamps), 0.0, float(c.night), "a lamp-lit gallery is not twice the night")
	var was := -1.0
	for i in 11:
		var b := RideLight.brightness(i / 10.0, 1.0, 0.0, c)
		assert_gt(b, was)
		was = b


func test_the_eye_follows_at_its_own_rates_and_the_picture_is_the_maps_once_it_has() -> void:
	var c: Dictionary = GLData.load_json(FILE).feel.eye
	assert_eq(RideLight.adapt(-1.0, 0.4, 0.016, c), 0.4, "it takes the first place as it finds it")
	assert_almost_eq(RideLight.adapt(1.0, 0.3, float(c.dark_s), c), 0.3 + 0.7 * exp(-1.0), 1e-4, "to the dark over dark_s")
	assert_almost_eq(RideLight.adapt(0.3, 1.0, float(c.light_s), c), 1.0 - 0.7 * exp(-1.0), 1e-4, "to the light over light_s")
	assert_almost_eq(RideLight.adapt(0.5, 0.5, 1.0, c), 0.5, 1e-6)
	assert_almost_eq(RideLight.adapt(0.8, 0.2, 0.0, c), 0.8, 1e-6, "no time, no change")
	# the same whatever the frame rate
	var a := 1.0
	var b := 1.0
	for i in 120:
		a = RideLight.adapt(a, 0.3, 1.0 / 120.0, c)
	for i in 30:
		b = RideLight.adapt(b, 0.3, 1.0 / 30.0, c)
	assert_almost_eq(a, b, 1e-4)
	assert_almost_eq(RideLight.exposure(0.6, 0.6, c), 1.0, 1e-6, "the map's own once the eye has come round")
	assert_lt(RideLight.exposure(1.0, 0.3, c), 0.9, "darker than it will be on the way in")
	assert_gt(RideLight.exposure(0.3, 1.0, c), 1.1, "brighter on the way out")
	assert_almost_eq(RideLight.exposure(1.0, 0.001, c), float(c.gain[0]), 1e-6, "never darker than this")
	assert_almost_eq(RideLight.exposure(0.001, 1.0, c), float(c.gain[1]), 1e-6, "nor brighter than this")
	assert_eq(RideLight.exposure(-1.0, 0.5, c), 1.0)
	assert_lt(float(c.gain[0]), 1.0)
	assert_gt(float(c.gain[0]), 0.5, "the dark of a gallery is still a picture")
	assert_gt(float(c.gain[1]), 1.0)
	assert_lt(float(c.gain[1]), 1.6, "and the day outside is not a white screen")
	assert_between(float(c.power), 0.3, 1.0)


func test_a_ride_through_the_gallery_by_day_darkens_then_brightens_and_settles() -> void:
	var line := _service()
	var c: Dictionary = line.cfg.feel.eye
	var best := float(_speed(line, 2, 3, line.gallery_from - line.quay_q)[1])
	var inside_s := (line.gallery_to - line.gallery_from) / best
	var portal_s := float(line.cfg.gallery.portal_m) / best    # a portal takes this long to cross
	assert_gt(inside_s, 3.0, "in it for %.1f s at the leg's best" % inside_s)
	assert_between(float(c.dark), 0.4, 0.85, "dark under the roof at noon, and still a picture")
	assert_between(float(c.shade), 0.1, 0.6)
	var dt := 1.0 / 60.0
	# how far under the roof a rider is `t` seconds after his coach reached the first portal
	var under := func(t: float) -> float:
		return clampf(minf(t, inside_s - t) / portal_s + 0.5, 0.0, 1.0)
	var eye := RideLight.new()
	eye.spec = c
	var lowest := 9.0
	var at_far_portal := 1.0
	var most_inside := 0.0
	var highest := 1.0
	var highest_at := 0.0
	var t := -2.0
	var last := 1.0
	var settled_at := -1.0
	while t < inside_s + 6.0:
		var u: float = under.call(t)
		last = eye.step(1.0, u, dt)
		if t < -portal_s:
			assert_almost_eq(last, 1.0, 1e-4, "nothing in the open")
		elif u >= 1.0:
			lowest = minf(lowest, last)
			most_inside = maxf(most_inside, last)
			at_far_portal = last
		elif t > inside_s:
			if last > highest:
				highest = last
				highest_at = t - inside_s
			if settled_at < 0.0 and u <= 0.0 and absf(last - 1.0) < 0.05:
				settled_at = t - inside_s
		t += dt
	assert_lt(most_inside, 0.75, "dark all the way through (x %.2f at its most)" % most_inside)
	assert_lt(lowest, float(c.dark) * 0.75, "darker still at first than the eye will have it (x %.2f)" % lowest)
	assert_gt(at_far_portal, float(c.dark) * 0.85, "and nearly round by the far portal (x %.2f of %.2f)" % [at_far_portal, float(c.dark)])
	assert_lt(at_far_portal, float(c.dark) + 1e-4)
	assert_gt(highest, 1.3, "the day is too bright for a moment outside (x %.2f, %.2f s out)" % [highest, highest_at])
	assert_lt(highest, float(c.gain[1]) + 1e-4)
	assert_lt(highest_at, 1.0, "at once")
	assert_between(settled_at, 0.4, 3.0, "and the map's own again soon (%.1f s)" % settled_at)
	assert_almost_eq(last, 1.0, 0.01)
	# no step from one frame to the next that a rider would see as a flicker
	var smooth := RideLight.new()
	smooth.spec = c
	var was := 1.0
	var jump := 0.0
	t = -1.0
	while t < inside_s + 3.0:
		var g := smooth.step(1.0, under.call(t), dt)
		jump = maxf(jump, absf(g - was))
		was = g
		t += dt
	assert_lt(jump, 0.08, "the picture never jumps (%.3f a frame at the most, at 60 a second)" % jump)
	# by night the roof takes no day away: the lamps are bright for a moment, the night dark for a moment after
	var night := RideLight.new()
	night.spec = c
	var most := 1.0
	var least := 1.0
	t = -1.0
	while t < inside_s + 4.0:
		var g := night.step(0.0, under.call(t), dt)
		most = maxf(most, g)
		least = minf(least, g)
		t += dt
	assert_between(most, 1.02, 1.3, "the lamps (x %.2f)" % most)
	assert_between(least, 0.75, 0.98, "the night after them (x %.2f)" % least)
	assert_almost_eq(RideLight.look(0.0, 1.0, c), 1.0, 1e-6, "no darker a picture under the roof after dark")
	assert_almost_eq(RideLight.look(1.0, 1.0, c), float(c.dark), 1e-6)
	assert_almost_eq(RideLight.look(1.0, 0.0, c), 1.0, 1e-6)
	assert_almost_eq(RideLight.look(0.5, 1.0, c), (1.0 + float(c.dark)) * 0.5, 1e-6, "by how much day there is")
	assert_almost_eq(RideLight.look(1.0, 0.5, c), (1.0 + float(c.dark)) * 0.5, 1e-6, "and how far in he is")
	# a rider who has turned the camera's motion down gets none of it, and off the train it goes back to 1
	var calm := RideLight.new()
	calm.spec = c
	calm.step(1.0, 0.0, dt, 0.0)
	assert_eq(calm.step(1.0, 1.0, dt, 0.0), 1.0, "Reduce camera motion: the map's own picture")
	var off := RideLight.new()
	off.spec = c
	off.step(1.0, 0.0, dt)
	assert_lt(off.step(1.0, 1.0, dt), 0.9)
	assert_false(off.settled())
	var g2 := 0.0
	for i in int(float(c.off_s) * 60.0 * 2.5):
		g2 = off.rest(dt)
	assert_eq(g2, 1.0, "back to the map's own a moment after he is off")
	assert_true(off.settled())
	assert_lt(off.eye, 0.0, "and the next ride starts with the place as it finds it")


# ---------------------------------------------------------------- the day under it

## A roof over the camera makes the day cycle take the place for a room. The gallery's roof does not: its body
## carries the meta `open_air` (gravelight/world/day_cycle.gd, the roof ray), so the day stays the day under it and
## the rider's eye is the one thing that darkens it.
func test_the_day_cycle_takes_a_roof_for_a_room_but_not_one_over_open_air() -> void:
	DayCycle.reset_cache()
	var m: Node3D = Node3D.new()
	m.set_script(load("res://gravelight/tests/unit/day_cycle_map_stub.gd"))
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = Environment.new()
	m.add_child(we)
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	m.add_child(moon)
	add_child_autofree(m)
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.global_position = Vector3(900.0, 300.0, -900.0)   # nothing of any other test stands over this place
	cam.make_current()
	var roof := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 0.4, 8.0)
	shape.shape = box
	roof.add_child(shape)
	m.add_child(roof)
	roof.global_position = cam.global_position + Vector3.UP * 6.0
	var day: DayCycle = DayCycle.attach(m)
	assert_not_null(day, "the stub map has a day")
	if day == null:
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	day._physics_process(0.25)
	assert_true(day._roofed, "a roof over the camera: a room")
	roof.set_meta(&"open_air", true)
	day._physics_process(0.25)
	assert_false(day._roofed, "the same roof over open air: the day stays the day")
	roof.remove_meta(&"open_air")
	day._physics_process(0.25)
	assert_true(day._roofed, "and a room again without the word")
	DayCycle.reset_cache()
