extends Node
## T-588: measures how the Express moves (the owner: "the trains movement it feels jerky and glitchy"). One ticket
## from the Inn round the ring with the rider seated, then the free calls between stops that are not neighbours.
##
## Per physics tick, for every leg: the top speed, the acceleration of the first and the last tick (a train that
## leaves or stops with a jolt), the largest acceleration and jerk, how much each vehicle's heading shakes from tick
## to tick (a heading that turns in steps), the largest gap at a bogie two cars share, and any reversal while the train is moving.
##
## Per drawn frame (in a window, at the screen's rate): where the rider's coach is drawn seen from the rider's own
## camera. A seated rider does not move in the coach, so that place should be the same in every frame; when it is
## not, the coach is what the rider sees shake.
##   --headless --fixed-fps 60 --audio-driver Dummy res://gravelight/tools_src/probe_express_motion.tscn
##   --position -4000,-4000 --audio-driver Dummy res://gravelight/tools_src/probe_express_motion.tscn -- --frames
## --check: fail when a figure is over the limits in data/gravelight/front_express.json "motion_limits".
## T-590: the view also moves on purpose now (the rails, the train's pull: RideFeel). This tool turns that off, so
## the frames still measure the carrier itself; with --feel it is left on, and the frames then say how far the view
## moves in one frame and how far it ever leaves its place (motion_limits view_step_cm, view_range_cm).
## --pictures=<seconds> [--hour=<0..24>]: in a window, three pictures of the ride every so many seconds, in
## .smoke_logs/ride/ (from a seat looking out past the masts, across the train from the inside of the ring, and
## back along it from ahead on the masts' side), at that hour of the day; the round only, no free calls.
## T-591, --sound=<file.wav>: the round only, with the game's whole mix (the Master bus) recorded into that file as
## the rider hears it, and what the train's sound played on each leg (RideSound.heard). The Dummy audio driver
## mixes without a sound card, so nothing is heard on the machine; run it at the clock's pace (no --fixed-fps).
## With --quiet the train's own sound is off, so the two files say what the train adds to the mix of a ride.
## T-592, the snow gallery and the rider's eye. Every leg also says how long the rider was under a roof, how far
## the day cycle took him for indoors and what the picture's exposure did (with --feel: the eye is one of the
## ride's view effects). --hour=<0..24> holds the day there for any run. --ground: the land along the line (see
## `_ground`) and how near the navigation meshes come to the gallery (`_gallery_nav`). --stills: pictures of the
## gallery itself from seven places, in .smoke_logs/ride/, and no ride; then the still along it again from a camera
## with attributes of its own at exposure 1, which must be the same picture (the eye is
## shown through them). --lamps-off: any run with the gallery's six lights hidden.
## --pictures takes two more views under the gallery's roof (ahead along it, out at the valley); --views=a,b picks
## which are taken and --gallery takes them only near it. Each picture's line says how bright it came out (the
## mean of its pixels, 0..1) and at what exposure; the views from the coach are drawn with the rider's own.
## With --frames, the leg through the gallery also says how fast its frames were drawn under the roof against the
## leg's others, and the most draw calls in one of them.
## T-593, the gangways. Every leg also says how far two neighbours bend against one another at the bogie they
## share (level, for each of the five pairs, and up and down) and how much room the two end walls keep where they
## are nearest (RideGangway.room); --check fails a pair that bends further than its sleeve is made for or ends
## that come nearer than they may ("stock" "collar": bend_deg, room_m). --views=joint,hinge,over (with
## --pictures) adds three pictures: through the gangway between the coaches from the rider's own, the van's from
## outside, and the room's from over the roofs.
## T-594, --blast: what blasts do to the train (RideRock), and nothing else. At a stand: one beside the first
## coach (on its open side), one under it, one out of reach and three in a row over the platform, each said in
## numbers (how hard every vehicle felt it, how far each rolled, lifted and slid, how long until all were at rest
## and whether they stand where they stood, what the coach's lamps did, the soot marks and the broken glass); then
## the first leg of a ride with one beside the rider's coach. --check fails what is out of "rock"'s bounds. With
## --pictures=<anything> the first blast is also drawn at six moments: the flank that faced it, along that flank,
## the panel with the soot mark from close by, and inside the coach.
const Train := preload("res://gravelight/world/front_train.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const RIDE := "res://.smoke_logs/ride/"
const TAG := "[express-motion] "

var map: MapRoot
var train: Train
var p: Player
var frames_on := "--frames" in OS.get_cmdline_user_args()
var check := "--check" in OS.get_cmdline_user_args()
var fails := 0
var _leg := ""              # the leg being recorded ("" between legs)
var _ticks: Array = []      # [{t, v: [Transform3D per vehicle]}]
var _frames: Array = []     # [Vector3: the camera in the rider's coach's frame]
var _views: Array = []      # (T-590, with --feel) [[Vector3 head, float pitch, float roll]: what the ride's feel gives the view]
var _frame_dt: Array = []
var _drawn := [[0, 0.0, 0.0, 0.0], [0, 0.0, 0.0, 0.0]]   # (T-592) the frames under the gallery's roof, then the others: [frames, seconds, the slowest, the most draw calls]
var _last_frame_us := 0
var _worst := {}            # figure -> [value, leg]
var _room: Array = []       # (T-593) [the least room two end walls kept at a gangway (m), which gangway on which leg]
var pictures := 0.0         # --pictures=<seconds>
var hour := -1.0            # --hour=<0..24>
var _eye: Camera3D
var _feet: Array[Vector3] = []   # where the line's masts stand
var _since := 0.0
var _shot := 0
var _shooting := false
var _car_was := Vector3.ZERO
var tape_path := ""         # --sound=<file.wav>
var _tape: AudioEffectRecord
var _heard_was := {}
var _passes_was := PackedInt32Array()
var views_on := PackedStringArray()   # --views=seat,across,... (empty: all)
var near_gallery := "--gallery" in OS.get_cmdline_user_args()
var _under_s := 0.0         # this leg: seconds the rider's camera was under the gallery's roof
var _indoor_hi := 0.0       # the day cycle's indoor share, at its most
var _gain := Vector2(1, 1)  # the picture's exposure: least, most
var _gain_out := 1.0        # and its most in the three seconds after he came out from under the roof
var _out_s := 99.0
var _tape_us := 0            # when the recording began (--sound)
var _roof_tape := Vector2(-1, -1)   # this leg: when on the tape the rider went under the gallery's roof and when he came out


func _ready() -> void:
	ProfileSave.path = "user://_qa_express_motion_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_express_motion_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.bot_count = 0
	GameState.bot_ai_mode = "off"
	Train.feel_on = "--feel" in OS.get_cmdline_user_args()
	RideSound.on = not ("--quiet" in OS.get_cmdline_user_args())
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--pictures="):
			pictures = maxf(0.2, float(arg.trim_prefix("--pictures=")))
		elif arg.begins_with("--hour="):
			hour = float(arg.trim_prefix("--hour="))
		elif arg.begins_with("--sound="):
			tape_path = arg.trim_prefix("--sound=")
		elif arg.begins_with("--views="):
			views_on = arg.trim_prefix("--views=").split(",", false)
	process_physics_priority = 100   # after the train and the player
	_run.call_deferred()


func _wait(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _until(test: Callable, patience: float) -> bool:
	while not test.call() and patience > 0.0:
		await get_tree().physics_frame
		patience -= 1.0 / Engine.physics_ticks_per_second
	return test.call()


## The train's vehicles from one end to the other.
func _stock() -> Array[Node3D]:
	var out: Array[Node3D] = [train.get("engine") as Node3D]
	var wagons: Array = train.get("wagons")
	out.append(wagons[0][0] as Node3D)
	out.append(train.art.cars[0])
	out.append(train.art.cars[1])
	out.append(wagons[1][0] as Node3D)
	out.append(train.get("tail") as Node3D)
	return out


## [metres from a vehicle's middle to the bogie it shares with the next in `_stock`, the same from the next one's].
func _spacing() -> Array:
	var cfg: Dictionary = train.cfg
	var e := float(cfg.engine_wheelbase_m) * 0.5
	var w := float(cfg.wagon_wheelbase_m) * 0.5
	var c := float(cfg.coach_wheelbase_m) * 0.5
	return [[e, w], [w, c], [c, c], [c, w], [w, e]]


func _physics_process(dt: float) -> void:
	if _leg != "" and train != null:
		_snapshot()
		_watch_light(dt)
		if pictures > 0.0 and train.state == &"ride" and not _shooting:
			_since += dt
			if _since >= pictures:
				_since = 0.0
				_picture()
		_car_was = (train.art.cars[0] as Node3D).global_position


## Three pictures of the ride as it is at this moment (see the header).
func _picture() -> void:
	_shooting = true
	var seat := train.riders.find(p.player_id)
	var car: Node3D = train.art.cars[train.car_of(maxi(seat, 0))]
	var at := car.global_position
	var lie := Vector3(car.global_basis.x.x, 0.0, car.global_basis.x.z).normalized()
	var fwd := lie if lie.dot((train.art.cars[0] as Node3D).global_position - _car_was) >= 0.0 else -lie
	var side := fwd.cross(Vector3.UP).normalized()
	var near := INF
	for foot: Vector3 in _feet:   # the side the masts are on here
		var d := Vector2(foot.x - at.x, foot.z - at.z).length()
		if d < near:
			near = d
			if absf((foot - at).dot(side)) > 0.5:
				side = side * signf((foot - at).dot(side))
	var floor_y := float(train.cfg.deck_m)
	var wall := train.shelter(at + Vector3.UP * (floor_y + 1.6))
	var under := wall.length()
	if under > 0.01 and side.dot(wall) < 0.0:   # no mast stands in the gallery: there the wall's side is the masts' side
		side = -side
	if near_gallery and not _near_gallery(at, 60.0):
		_shooting = false
		return
	var views := [
		["seat", at + Vector3.UP * (floor_y + 1.6) - side * 0.4 - fwd * 0.5, at + Vector3.UP * (floor_y + 1.9) + fwd * 7.5 + side * 4.1, 78.0],
		["across", at - side * 13.0 + Vector3.UP * 5.5 - fwd * 6.0, at + Vector3.UP * 3.0 + fwd * 4.0, 62.0],
		["back", at + fwd * 26.0 + side * 5.5 + Vector3.UP * 8.5, at + Vector3.UP * 2.5, 58.0]]
	if _near_gallery(at, 60.0):   # (T-592) along the gallery from the coach, and out at the valley between its posts
		views.append(["ahead", at + Vector3.UP * (floor_y + 1.65) - side * 0.3 + fwd * 1.2, at + Vector3.UP * (floor_y + 1.9) + fwd * 40.0, 78.0])
		views.append(["valley", at + Vector3.UP * (floor_y + 1.6) + side * 0.3, at + Vector3.UP * (floor_y + 1.2) - side * 9.0 + fwd * 7.0, 78.0])
	var gangs: Array = train.get("gangways") if train.get("gangways") != null else []
	if gangs.size() == 5 and (views_on.has("joint") or views_on.has("hinge") or views_on.has("over")):   # (T-593) only when asked for
		# through the gangway between the coaches from the rider's own, at one of its sides and its plate
		var room: RideGangway = gangs[2]
		var mid := room.global_transform * Vector3(room.gap * 0.5, 0.0, 0.0)
		var into := (mid - at)
		into = Vector3(into.x, 0.0, into.z).normalized()
		var right := into.cross(Vector3.UP).normalized()
		views.append(["joint", mid - into * 1.9 + Vector3.UP * (floor_y + 1.55) + right * 0.45, mid + Vector3.UP * (floor_y + 1.0) - right * 1.0, 78.0])
		# the van's gangway to the first coach from outside, and the room's from over the roofs
		var hinge: RideGangway = gangs[1]
		var joint := hinge.global_transform * Vector3(hinge.gap * 0.5, 0.0, 0.0)
		views.append(["hinge", joint - side * 5.2 + Vector3.UP * 3.4 + fwd * 1.6, joint + Vector3.UP * 2.1, 58.0])
		views.append(["over", mid + Vector3.UP * 8.5 - fwd * 0.4, mid + Vector3.UP * 3.0, 62.0])
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	var said: Array[String] = []
	for view: Array in views:
		if not views_on.is_empty() and not views_on.has(str(view[0])):
			continue
		# the views from the coach are the rider's: with his eye (Player.carry_exposure, on his camera's attributes)
		_eye.attributes = p.camera.attributes if str(view[0]) in ["seat", "ahead", "valley", "joint"] else null
		# the train has moved on a frame: follow it
		var moved := car.global_position - at
		_eye.fov = float(view[3])
		_eye.global_position = (view[1] as Vector3) + moved
		_eye.look_at((view[2] as Vector3) + moved)
		_eye.make_current()
		_eye.reset_physics_interpolation()
		await RenderingServer.frame_post_draw
		var pic := get_viewport().get_texture().get_image()
		if pic == null or pic.save_jpg(RIDE.path_join("%03d_%s.jpg" % [_shot, view[0]]), 0.9) != OK:
			print(TAG, "could not save a picture")
			fails += 1
		else:
			said.append("%s %.3f" % [view[0], _mean(pic)])
	p.camera.make_current()
	var cycle := _cycle()
	print(TAG, "pictures %03d: %s, at (%.0f, %.1f, %.0f), nearest mast %.0f m, %d flakes in the coach | under the roof %.2f, indoors %.2f, exposure x%.3f | how bright: %s" % [_shot,
		_leg, at.x, at.y, at.z, near, _drift_count(car), under, cycle.indoor if cycle != null else 0.0, p.carry_exposure, ", ".join(said)])
	_shot += 1
	_shooting = false


## T-592, --ground: the land along the line, every 7.5 m of each track: the rail, how far the ground lies under it,
## and the ground 4, 8 and 14 m out on the masts' side and on the other (metres over or under the rail), and what a
## ray from the rail's height finds within 20 m on either side. For choosing where something stands by the line.
func _ground() -> void:
	var side := float((train.cfg.get("masts", {}) as Dictionary).get("side", 1.0))
	var space := train.get_world_3d().direct_space_state
	for row: Array in [["main", train.path], ["north", train.get("north")]]:
		var track := row[1] as Curve3D
		if track == null:
			continue
		print(TAG, "ground along %s (%.0f m): at | rail x y z | under | masts' side +4 +8 +14 | other side +4 +8 +14 | first thing within 20 m: masts' side, other side" % [row[0], track.get_baked_length()])
		var at := 0.0
		while at <= track.get_baked_length():
			var pose := Stock.Track.pose(track, at)
			var rail := pose.origin
			var out := Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized() * side
			var cells: Array[String] = []
			for sign_: float in [1.0, -1.0]:
				for reach: float in [4.0, 8.0, 14.0]:
					var q := rail + out * sign_ * reach
					cells.append("%+5.1f" % (LandscapeTerrain.ground_height(q.x, q.z) - rail.y))
			var hits: Array[String] = []
			for sign_: float in [1.0, -1.0]:
				var from := rail + Vector3.UP * 2.0 + out * sign_ * 2.2
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + out * sign_ * 20.0, 1))
				hits.append("-" if hit.is_empty() else "%.0f m %s" % [from.distance_to(hit.position) + 2.2, (hit.collider as Node).name])
			print(TAG, "%5.1f | %7.1f %5.2f %7.1f | %5.1f | %s %s %s | %s %s %s | %s, %s" % [at, rail.x, rail.y, rail.z,
				rail.y - LandscapeTerrain.ground_height(rail.x, rail.z), cells[0], cells[1], cells[2], cells[3], cells[4], cells[5], hits[0], hits[1]])
			at += 7.5


## T-592: is the snow gallery in anyone's way? For each of its lines across the track, how far (level) the game's
## navigation meshes are from seven places on it: the foot of the snow bank on the hill's side, the wall, the
## track, the posts, and 6, 10 and 14 m out on the valley's side; each asked from the ground there, with the height
## of what was found against the rails. The run fails when someone's ground comes within 2 m of the wall, which
## stands in the ground, or lies within the footprint less than 3 m under the rails (the roof and the posts are up
## on the deck: a walk that passes well below them is not in their way).
func _gallery_nav() -> void:
	var line: PackedVector3Array = train.get("gallery_line")
	var walls: PackedVector3Array = train.get("gallery_wall")
	if line.is_empty():
		return
	var g: Dictionary = train.cfg.gallery
	var nav := train.get_world_3d().navigation_map
	var wall_at := float(g.in_m) + float(g.wall_m) * 0.5
	var post_at := -(float(g.in_m) + float((g.post as Array)[1]) * 0.5)
	var reaches: Array[float] = [float((g.bank as Array)[0]), wall_at, 0.0, post_at, -6.0, -10.0, -14.0]
	var by_wall := INF     # level metres from the wall's line to the nearest mesh
	var on_deck := INF     # the same from the track and the posts, of meshes less than 3 m under the rails
	var below := Vector2(INF, 0.0)   # the nearest mesh to the track and the posts that passes underneath: [level metres, metres under the rails]
	print(TAG, "navigation by the gallery: line | bank's foot | wall | track | posts | valley 6 m | 10 m | 14 m  (metres to the nearest mesh, level; its height against the rails)")
	for i in line.size():
		var cells: Array[String] = []
		for k in reaches.size():
			var q := line[i] + walls[i].normalized() * reaches[k]
			var from := Vector3(q.x, LandscapeTerrain.ground_height(q.x, q.z), q.z)
			var found := NavigationServer3D.map_get_closest_point(nav, from)
			var flat := Vector2(found.x - q.x, found.z - q.z).length()
			var under := line[i].y - found.y
			if k == 1:
				by_wall = minf(by_wall, flat)
			elif k == 2 or k == 3:
				if under < 3.0:
					on_deck = minf(on_deck, flat)
				elif flat < below.x:
					below = Vector2(flat, under)
			cells.append("%5.1f (%+5.1f)" % [flat, -under])
		print(TAG, "%3d | %s" % [i, " | ".join(cells)])
	var clear := by_wall > 2.0 and on_deck > float(g.in_m) + float(g.wall_m) + 1.0
	if not clear:
		fails += 1
	print(TAG, "the nearest navigation mesh to the wall is %.1f m off; none at the deck's height within %s of the track; the nearest that passes below is %.1f m from the posts' line and %.1f m under the rails (%s)" % [
		by_wall, "%.1f m" % on_deck if on_deck < INF else "reach", below.x, below.y, "PASS" if clear else "FAIL: someone walks where it stands"])


## The map's day cycle (none on a map without one).
func _cycle() -> DayCycle:
	var cycle := DayCycle.of(map)
	return cycle if cycle != null else get_tree().get_first_node_in_group(&"day_cycle") as DayCycle


## How bright a picture is: the mean of its pixels' luminance, 0..1.
func _mean(pic: Image) -> float:
	var small := pic.duplicate() as Image
	small.resize(32, 18, Image.INTERPOLATE_BILINEAR)
	var sum := 0.0
	for y in small.get_height():
		for x in small.get_width():
			sum += small.get_pixel(x, y).get_luminance()
	return sum / float(small.get_width() * small.get_height())


## True within `reach` metres of the snow gallery's line (level).
func _near_gallery(at: Vector3, reach: float) -> bool:
	var line: PackedVector3Array = train.get("gallery_line") if train.get("gallery_line") != null else PackedVector3Array()
	for q: Vector3 in line:
		if Vector2(q.x - at.x, q.z - at.z).length() <= reach:
			return true
	return false


## T-592: what the light does to the rider on this leg (see the header): once a tick.
func _watch_light(dt: float) -> void:
	if p == null or p.camera == null:
		return
	var under := train.shelter(p.camera.global_position).length() > 0.5
	if under:
		_under_s += dt
		_out_s = 0.0
		if _tape != null:
			var now := float(Time.get_ticks_usec() - _tape_us) / 1000000.0
			_roof_tape = Vector2(now if _roof_tape.x < 0.0 else _roof_tape.x, now)
	else:
		_out_s += dt
		if _out_s < 3.0 and _under_s > 0.0:
			_gain_out = maxf(_gain_out, p.carry_exposure)
	var cycle := _cycle()
	if cycle != null:
		_indoor_hi = maxf(_indoor_hi, cycle.indoor)
	_gain = Vector2(minf(_gain.x, p.carry_exposure), maxf(_gain.y, p.carry_exposure))


func _say_light(leg: String) -> void:
	var cycle := _cycle()
	var day := float(cycle.now.get("day", 0.0)) if cycle != null else 0.0
	print(TAG, "%s, its light: under the gallery's roof for %.1f s, the day cycle's indoors up to %.2f (the day %.2f); the picture's exposure x%.3f to x%.3f, x%.3f at its most in the 3 s after the roof" % [leg,
		_under_s, _indoor_hi, day, _gain.x, _gain.y, _gain_out])
	if _under_s > 0.5:
		_note("under_roof_s", _under_s, leg)
		_note("indoors", _indoor_hi, leg)
		_note("exposure_after_roof", _gain_out, leg)
		_note("exposure_dip", 1.0 - _gain.x, leg)
	# --check: a ride between Totenhafen and the airfield goes through the gallery: seconds under its roof, the day
	# cycle leaves it the day's air, and by day (with --feel) the rider's eye darkens the picture inside and
	# brightens it after; no other leg has the gallery's roof over the track
	if check and leg.begins_with("ride") and train.get_node_or_null("Gallery") != null:
		var through := leg.contains(str(train.cfg.names[2])) and leg.contains(str(train.cfg.names[3]))
		var rows := [["under its roof for seconds", _under_s >= 3.0], ["the day cycle keeps the day's air under it (indoors %.2f)" % _indoor_hi, _indoor_hi <= 0.2]] if through \
			else [["no roof over this leg's track", _under_s <= 0.0]]
		if through and Train.feel_on and day > 0.5:
			rows.append(["the picture darker inside (x%.2f)" % _gain.x, _gain.x < 0.9])
			rows.append(["and brighter after (x%.2f)" % _gain_out, _gain_out > 1.1])
		elif not Train.feel_on:
			rows.append(["the eye is off with the ride's other view effects", is_equal_approx(_gain.x, 1.0) and is_equal_approx(_gain.y, 1.0)])
		for row: Array in rows:
			if not bool(row[1]):
				fails += 1
			print(TAG, "   %s (%s)" % [row[0], "PASS" if bool(row[1]) else "FAIL"])
	if _roof_tape.x >= 0.0:
		print(TAG, "   on the recording he is under the roof from %.2f s to %.2f s" % [_roof_tape.x, _roof_tape.y])
	_roof_tape = Vector2(-1, -1)
	_under_s = 0.0
	_indoor_hi = 0.0
	_gain = Vector2(1, 1)
	_gain_out = 1.0
	_out_s = 99.0


## T-592, --stills: the gallery itself from six places (no ride): from the valley, at each portal, from over it,
## from the hillside and along its inside. Each view is held a second and a half before its picture, so the day
## cycle has taken the camera's place for what it is (a roof over it or the open).
func _stills() -> void:
	var line: PackedVector3Array = train.get("gallery_line")
	var walls: PackedVector3Array = train.get("gallery_wall")
	var n := line.size()
	var mid := line[n / 2]
	var wall := walls[n / 2]
	var north := (line[1] - line[0]).normalized()
	var south := (line[n - 1] - line[n - 2]).normalized()
	var shots := [
		["g_valley", line[n / 4] - walls[n / 4] * 19.0 + Vector3.UP * 3.0 + north * 4.0, line[n / 2 + 2] + Vector3.UP * 3.0, 70.0],
		["g_north", line[0] - north * 24.0 - walls[0] * 5.0 + Vector3.UP * 4.5, line[0] + Vector3.UP * 3.0, 62.0],
		["g_south", line[n - 1] + south * 24.0 - walls[n - 1] * 5.0 + Vector3.UP * 4.5, line[n - 1] + Vector3.UP * 3.0, 62.0],
		["g_above", mid - wall * 10.0 + Vector3.UP * 46.0, mid + wall * 2.0, 70.0],
		["g_hill", line[n - 1] + south * 14.0 + walls[n - 1] * 16.0 + Vector3.UP * 17.0, line[n / 2 + 4] + Vector3.UP * 6.0, 62.0],
		["g_inside", line[3] + Vector3.UP * 2.7, line[n / 2 + 4] + Vector3.UP * 2.7, 78.0],
		["g_inside_valley", line[n / 2] + Vector3.UP * 2.7 + wall * 0.6, line[n / 2 + 3] + Vector3.UP * 2.0 - wall * 9.0, 78.0]]
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	var cycle := _cycle()
	for shot: Array in shots:
		_eye.fov = float(shot[3])
		_eye.global_position = shot[1]
		_eye.look_at(shot[2])
		_eye.make_current()
		_eye.reset_physics_interpolation()
		await _wait(1.5)
		await RenderingServer.frame_post_draw
		var pic := get_viewport().get_texture().get_image()
		if pic == null or pic.save_jpg(RIDE.path_join("%s.jpg" % shot[0]), 0.9) != OK:
			print(TAG, "could not save a picture")
			fails += 1
			continue
		_shot += 1
		print(TAG, "still %s: from (%.0f, %.1f, %.0f), under the roof %.2f, indoors %.2f, how bright %.3f" % [shot[0], _eye.global_position.x, _eye.global_position.y,
			_eye.global_position.z, train.shelter(_eye.global_position).length(), cycle.indoor if cycle != null else 0.0, _mean(pic)])
	# What do a camera's own attributes do to a picture when they ask for nothing (exposure 1)? The rider's eye is
	# shown through them (Player._show_exposure), so they must leave the picture alone. The still along the gallery
	# three times: without them, with them, without them again (what the scene changes by itself in that time).
	var inside: Array = shots[5]
	_eye.fov = float(inside[3])
	_eye.global_position = inside[1]
	_eye.look_at(inside[2])
	_eye.make_current()
	var trio: Array[Image] = []
	for own: bool in [false, true, false]:
		_eye.attributes = CameraAttributesPractical.new() if own else null
		await _wait(0.5)
		await RenderingServer.frame_post_draw
		trio.append(get_viewport().get_texture().get_image())
	_eye.attributes = null
	trio[1].save_jpg(RIDE.path_join("g_inside_own.jpg"), 0.9)
	var own_off := _differ(trio[0], trio[1])
	var scene_off := _differ(trio[0], trio[2])
	var same := own_off < maxf(0.004, scene_off * 3.0)
	print(TAG, "a camera's own attributes at exposure 1, on %s: the still is %.3f bright without them and %.3f with them; a pixel differs by %.4f with them and by %.4f between two stills without (%s)" % [
		RenderingServer.get_current_rendering_method(), _mean(trio[0]), _mean(trio[1]), own_off, scene_off, "the same picture" if same else "ANOTHER PICTURE"])
	if not same:
		fails += 1


## How far two pictures of the same size are apart: the mean difference of a pixel's channels, 0..1 (both taken down
## to 64 by 36 first, so a snowflake counts for little).
func _differ(a: Image, b: Image) -> float:
	var x := a.duplicate() as Image
	var y := b.duplicate() as Image
	x.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	y.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var sum := 0.0
	for j in 36:
		for i in 64:
			var p0 := x.get_pixel(i, j)
			var p1 := y.get_pixel(i, j)
			sum += (absf(p0.r - p1.r) + absf(p0.g - p1.g) + absf(p0.b - p1.b)) / 3.0
	return sum / (64.0 * 36.0)


func _drift_count(car: Node3D) -> int:
	var flakes := 0
	for drift: Node in car.find_children("Drift*", "GPUParticles3D", false, false):
		if (drift as GPUParticles3D).emitting:
			flakes += int(round((drift as GPUParticles3D).amount * (drift as GPUParticles3D).amount_ratio))
	return flakes


func _snapshot() -> void:
	var row: Array[Transform3D] = []
	for car: Node3D in _stock():
		row.append(car.global_transform)
	_ticks.append(row)


func _pre_draw() -> void:
	if _leg == "" or train == null or p == null or p.camera == null or p.carry != train:
		return
	var seat := train.riders.find(p.player_id)
	if seat < 0:
		return
	var car: Node3D = train.art.cars[train.car_of(seat)]
	_frames.append(car.global_transform.affine_inverse() * p.camera.global_position)
	if Train.feel_on:
		_views.append([p.carry_head, p.carry_pitch, p.carry_roll])
	var now := Time.get_ticks_usec()
	if _last_frame_us > 0:
		var took := float(now - _last_frame_us) / 1000000.0
		_frame_dt.append(took)
		var row: Array = _drawn[0 if train.shelter(p.camera.global_position).length() > 0.5 else 1]
		row[0] = int(row[0]) + 1
		row[1] = float(row[1]) + took
		row[2] = maxf(float(row[2]), took)
		row[3] = maxf(float(row[3]), float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
	_last_frame_us = now


func _run() -> void:
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	map.intro_text = ""
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _wait(1.5)
	var opening := map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.cancel()
	p = map.player
	train = map.get_node("FrontExpress")
	if "--ground" in OS.get_cmdline_user_args():
		_ground()
		_gallery_nav()
		print("RESULT probe_express_motion ", "FAIL" if fails else "PASS")
		get_tree().quit(1 if fails else 0)
		return
	if frames_on:
		RenderingServer.frame_pre_draw.connect(_pre_draw)
	var masts := 0
	for holder: Node in train.find_children("Masts*", "Node3D", false, false):
		masts += int(holder.get_meta("masts", 0))
	if train.cfg.has("masts") and train.has_method("mast_runs"):
		var bounds: Array = train.call("mast_bounds")
		for run: Array in train.call("mast_runs"):
			for mark: Transform3D in Stock.mast_marks(run[0], train.cfg, float(run[1]), float(run[2]), run[3], bounds[0], bounds[1]):
				_feet.append(Stock.mast_foot(mark, train.cfg.masts))
	print(TAG, "%d masts along the line (%d by their marks), snow at %d open sides" % [masts, _feet.size(), train.art.drifts.size()])
	var gallery := train.get_node_or_null("Gallery")
	if gallery != null:
		var line: PackedVector3Array = train.get("gallery_line")
		print(TAG, "the gallery: %d lines over %.1f m, from (%.1f, %.2f, %.1f) to (%.1f, %.2f, %.1f); %d posts, %d lamps" % [line.size(), float(train.get("gallery_m")),
			line[0].x, line[0].y, line[0].z, line[line.size() - 1].x, line[line.size() - 1].y, line[line.size() - 1].z,
			(gallery.get_meta("posts") as PackedVector3Array).size(), int(gallery.get_meta("lamps"))])
	if gallery != null and "--lamps-off" in OS.get_cmdline_user_args():   # the gallery's lights out, to see what they cost a picture
		for lamp: Node in gallery.find_children("GalleryLamp*", "OmniLight3D", false, false):
			(lamp as OmniLight3D).visible = false
		print(TAG, "the gallery's lamps are out")
	var stills := "--stills" in OS.get_cmdline_user_args()
	var day := _cycle()
	if hour >= 0.0 and day != null:
		day.hold_hour(hour)
	if pictures > 0.0 or stills:
		_eye = Camera3D.new()
		_eye.far = 3000.0
		_eye.cull_mask &= ~WeaponHolder.VM_LAYER
		map.add_child(_eye)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RIDE))
		for old: String in DirAccess.get_files_at(RIDE):
			if old.ends_with(".jpg"):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(RIDE.path_join(old)))
	if stills:
		if gallery == null:
			print(TAG, "no gallery on this line")
			fails += 1
		else:
			await _wait(2.0)   # the hour's light
			await _stills()
		print("RESULT probe_express_motion ", "FAIL" if fails or _shot == 0 else "PASS")
		get_tree().quit(1 if fails or _shot == 0 else 0)
		return
	if "--blast" in OS.get_cmdline_user_args():
		await _blasts()
		print("RESULT probe_express_motion ", "FAIL" if fails else "PASS")
		get_tree().quit(1 if fails else 0)
		return
	if tape_path != "":
		_tape = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _tape)   # the Master bus: everything the rider hears
		_tape.set_recording_active(true)
		_tape_us = Time.get_ticks_usec()
		print(TAG, "recording the mix at %d Hz" % int(AudioServer.get_mix_rate()))
	print(TAG, "physics %d Hz, screen %.0f Hz, smooth view %s, window %s, %d stops" % [Engine.physics_ticks_per_second,
		DisplayServer.screen_get_refresh_rate(), p.smooth_view, DisplayServer.get_name(), train.platforms.size()])
	Economy.grant_raw(p.player_id, int(train.link.cost) * 6)
	# ---- one ticket round the ring, seated all the way
	await _stand_at(0)
	p.use_interactable(train.terminals[0])
	var legs := 0
	while legs < 6:
		var off: bool = await _until(func() -> bool: return train.state in [&"ride", &"cooldown", &"idle"], float(train.cfg.boarding_s) + float(train.cfg.get("dwell_s", 0.0)) + 3.0)
		if not off or train.state != &"ride":
			break
		var leg := "ride %s > %s" % [train.cfg.names[train.dock], train.cfg.names[train.goal]]
		await _record(leg)
		_say_sound(leg)
		_say_light(leg)
		legs += 1
	print(TAG, "the round: %d legs, the train stands at %s (%s)" % [legs, train.cfg.names[train.dock], train.state])
	if pictures > 0.0:
		while _shooting:
			await get_tree().process_frame
		print(TAG, "%d sets of pictures in %s" % [_shot, RIDE])
		print("RESULT probe_express_motion ", "FAIL" if fails or _shot == 0 else "PASS")
		get_tree().quit(1 if fails or _shot == 0 else 0)
		return
	if _tape != null:
		await _wait(1.5)   # the last stop's bell and the loops going out
		_tape.set_recording_active(false)
		var wav := _tape.get_recording()
		var out := ProjectSettings.globalize_path(tape_path) if tape_path.begins_with("res://") else tape_path
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var saved := wav != null and wav.save_to_wav(out) == OK
		var peak := _peak(wav)
		var heard: Dictionary = train.sound.heard if train.sound != null else {}
		print(TAG, "the mix of the round: %.1f s in %s, its peak %.3f of full scale; %d knocks and %d masts in all" % [wav.get_length() if wav != null else 0.0,
			out, peak, int(heard.get("knocks", 0)), int(heard.get("masts", 0))])
		var played := int(heard.get("knocks", 0)) > 0 and int(heard.get("masts", 0)) > 0
		var good := saved and peak > 0.003 and played == RideSound.on and fails == 0
		print("RESULT probe_express_motion ", "PASS" if good else "FAIL")
		get_tree().quit(0 if good else 1)
		return
	await _until(func() -> bool: return train.state == &"idle", float(train.link.cooldown) + float(train.cfg.step_max_s) + 3.0)
	# ---- free calls between stops that are not neighbours on the ring (and one that is)
	if train.platforms.size() >= 4:
		for stop: int in [2, 0, 3, 1]:
			if train.dock == stop:
				continue
			var from := train.dock
			await _stand_at(stop)
			p.use_interactable(train.terminals[stop])
			if train.state != &"call":
				print(TAG, "no call from %s to %s (%s)" % [train.cfg.names[from], train.cfg.names[stop], train.state])
				continue
			await _record("call %s > %s" % [train.cfg.names[from], train.cfg.names[stop]])
			_say_light("call %s > %s" % [train.cfg.names[from], train.cfg.names[stop]])
			await _until(func() -> bool: return train.state == &"idle", 5.0)
	print(TAG, "worst: ", _worst)
	if check and (train.cfg.get("stock", {}) as Dictionary).has("collar") and _worst.has("bend_0_deg"):   # (T-593) what its gangways are made for
		var collar: Dictionary = train.cfg.stock.collar
		var rows := Stock.gangway_rows(train.cfg)
		for c in rows.size():
			var made := float((collar.bend_deg as Array)[int(rows[c][3])])
			var bent := float((_worst["bend_%d_deg" % c] as Array)[0])
			if bent > made:
				fails += 1
			print(TAG, "PASS " if bent <= made else "FAIL ", "gangway %d bends by %.1f degrees at the most (made for %.1f) on %s" % [c + 1, bent, made, (_worst["bend_%d_deg" % c] as Array)[1]])
		if _room.size() == 2:
			var tight := float(_room[0]) >= float(collar.room_m)
			if not tight:
				fails += 1
			print(TAG, "PASS " if tight else "FAIL ", "the cars' ends keep %.3f m of room at a gangway's tightest corner (at least %.3f wanted): %s" % [float(_room[0]), float(collar.room_m), _room[1]])
	if check:
		var limits: Dictionary = train.cfg.get("motion_limits", {})
		for key: String in limits:
			var got := float((_worst.get(key, [0.0, ""]) as Array)[0])
			var ok := got <= float(limits[key])
			if not ok:
				fails += 1
			print(TAG, "PASS " if ok else "FAIL ", "%s %.3f (limit %.3f) on %s" % [key, got, float(limits[key]), (_worst.get(key, [0.0, "no leg"]) as Array)[1]])
	print("RESULT probe_express_motion ", "FAIL" if fails else "PASS")
	get_tree().quit(1 if fails else 0)


## T-591: what the train's sound played on the leg just run (RideSound.heard counts on from leg to leg).
func _say_sound(leg: String) -> void:
	if train.sound == null:
		return
	var heard: Dictionary = train.sound.heard
	print(TAG, "%s, its sound: %d knocks, %d of them back off the gallery's wall, %d masts gone by; the roll up to %.1f dB and the wind up to %.1f dB so far" % [leg,
		int(heard.knocks) - int(_heard_was.get("knocks", 0)), int(heard.get("echoes", 0)) - int(_heard_was.get("echoes", 0)),
		int(heard.masts) - int(_heard_was.get("masts", 0)), float(heard.roll), float(heard.wind)])
	_heard_was = heard.duplicate()
	# each mast goes by once on a leg: one heard twice is a fault in the count
	var passes: PackedInt32Array = train.sound.passes
	var twice := 0
	var once := 0
	for i in passes.size():
		var n := passes[i] - (_passes_was[i] if i < _passes_was.size() else 0)
		once += 1 if n == 1 else 0
		if n > 1:
			twice += 1
			if twice <= 4:
				print(TAG, "   mast %d at %s was heard %d times" % [i, train.sound.masts[i], n])
	_passes_was = passes.duplicate()
	if twice > 0:
		fails += 1
	print(TAG, "   %d masts heard once, %d more than once (%s)" % [once, twice, "FAIL" if twice > 0 else "PASS"])


## The largest sample of a recording, as a share of full scale (every 16th sample: enough to tell sound from none).
func _peak(wav: AudioStreamWAV) -> float:
	if wav == null or wav.format != AudioStreamWAV.FORMAT_16_BITS:
		return 0.0
	var data := wav.data
	var most := 0
	for i in range(0, data.size() - 1, 32):
		most = maxi(most, absi(data.decode_s16(i)))
	return most / 32768.0


## T-594, --blast: see the header.
func _blasts() -> void:
	var rock: RideRock = train.get("rock")
	if rock == null:
		print(TAG, "this train has no springs (no \"rock\" in its data)")
		fails += 1
		return
	var c: Dictionary = train.cfg.rock
	var car: Node3D = train.art.cars[0]
	var floor_y := float(train.cfg.deck_m)
	await _stand_at(0)
	await _wait(1.0)
	var side := signf(car.to_local(train.platforms[0]).z)   # the platform's side of the coach
	if side == 0.0:
		side = 1.0
	print(TAG, "blasts: the train stands at %s; its springs swing at %.2f Hz, damping %.2f; a blast of %.0f m is felt within %.1f m" % [
		train.cfg.names[train.dock], float(c.hz), float(c.damp), float(c.full_radius_m), RideRock.reach(float(c.full_radius_m), c)])
	var room_m := float(train.cfg.stock.collar.room_m)
	var most := float(c.roll_deg) * float(c.most)
	# beside the first coach, on its open side (the pictures see that flank; the three below are over the platform)
	var beside: Dictionary = await _trial("beside the first coach", car.to_global(Vector3(1.2, floor_y + 0.2, -side * 3.2)), float(c.full_radius_m), 2, true)
	if check:
		_hold(float(beside.roll) >= 0.8 and float(beside.roll) <= most + 0.01, "it rolls the coach by %.2f degrees (0.8 to %.2f wanted)" % [float(beside.roll), most])
		_hold(float(beside.away) > 0.0, "away from the blast")
		_hold(float(beside.rest_s) > 0.8 and float(beside.rest_s) < 6.0, "the set is at rest again after %.1f s" % float(beside.rest_s))
		_hold(float(beside.back_m) < 0.0005 and float(beside.back_deg) < 0.005, "and stands where it stood (%.2f mm, %.4f degrees off)" % [float(beside.back_m) * 1000.0, float(beside.back_deg)])
		_hold(int(beside.lamps) == (train.cfg.lantern.x as Array).size() and float(beside.lamp_low) < 0.5 and float(beside.lamp_end) > 0.999, "its %d lamps went down to %.2f and burn again" % [int(beside.lamps), float(beside.lamp_low)])
		_hold(int(beside.soot) >= 1, "it keeps a soot mark (%d on the train)" % int(beside.soot))
		_hold(float(beside.room) >= room_m, "the gangways' ends keep %.3f m while it swings" % float(beside.room))
		_hold(float(beside.far_roll) < float(beside.roll) * 0.6, "the power car at the far end rolls less (%.2f degrees)" % float(beside.far_roll))
	# under the coach: it lifts it
	var under: Dictionary = await _trial("under the first coach", car.to_global(Vector3(0.0, -4.5, 0.0)), float(c.full_radius_m), 2, false)
	if check:
		_hold(float(under.heave) > 0.002 and float(under.heave) <= float(c.heave_m) * float(c.most) + 0.0005, "it lifts the coach by %.1f mm" % (float(under.heave) * 1000.0))
		_hold(float(under.roll) < 0.2, "and hardly rolls it (%.2f degrees)" % float(under.roll))
	# out of reach: nothing
	var far: Dictionary = await _trial("out of reach", car.to_global(Vector3(0.0, floor_y, side * (RideRock.reach(2.5, c) + 2.0))), 2.5, 2, false)
	if check:
		_hold(float(far.felt) == 0.0 and float(far.roll) == 0.0 and float(far.rest_s) == 0.0, "nothing moves")
	# three in a row over the platform, a twelfth of a second apart: they add up, and the stops hold the coach at `most`
	var row: Array[Vector3] = []
	for i in 3:
		row.append(car.to_global(Vector3(-1.0 + i, floor_y + 0.2, side * 2.6)))
	var three: Dictionary = await _trial("three in a row beside it", row[0], float(c.full_radius_m), 2, false, null, [row[1], row[2]])
	if check:
		_hold(float(three.roll) <= most + 0.01 and float(three.roll) > float(beside.roll), "three roll it by %.2f degrees: more than one, and no more than %.2f" % [float(three.roll), most])
		_hold(float(three.back_m) < 0.0005 and float(three.back_deg) < 0.005, "and it stands where it stood afterwards (%.2f mm, %.4f degrees off)" % [float(three.back_m) * 1000.0, float(three.back_deg)])
		_hold(float(three.room) >= room_m, "the gangways' ends keep %.3f m" % float(three.room))
	var broken := 0
	var pieces := 0
	for glass: ShatterSet in train.get("racks"):
		broken += glass.broken_count()
		pieces += glass.items.size()
	print(TAG, "blasts at a stand: %d of %d pieces of glass in the racks are broken, %d soot marks are on the train" % [broken, pieces, _soot_shown()])
	if check:
		_hold(pieces > 0 and broken > 0, "glass broke in the racks")
	# ---- under way: the first leg, one beside the rider's coach
	Economy.grant_raw(p.player_id, int(train.link.cost) * 2)
	p.use_interactable(train.terminals[0])
	var off: bool = await _until(func() -> bool: return train.state == &"ride", float(train.cfg.boarding_s) + float(train.cfg.get("dwell_s", 0.0)) + 3.0)
	if not off:
		print(TAG, "the train did not leave (%s)" % train.state)
		fails += 1
		return
	var planned := train.seconds()
	await _wait(planned * 0.45)
	var mine: Node3D = train.art.cars[train.car_of(maxi(train.riders.find(p.player_id), 0))]
	var seat_was := mine.to_local(p.global_position)
	var speed := _speed_now()
	var ride: Dictionary = await _trial("under way at %.1f m/s, beside the rider's coach" % speed, mine.to_global(Vector3(0.5, floor_y, 3.4)), float(c.full_radius_m), train.art.cars.find(mine) + 2, false, mine)
	var slip := mine.to_local(p.global_position).distance_to(seat_was)
	var arrived: bool = await _until(func() -> bool: return train.state != &"ride", planned + 5.0)
	print(TAG, "blasts under way: the rider kept his place in the coach within %.1f mm; the leg of %.1f s ended in %s" % [slip * 1000.0, planned, train.state])
	if check:
		_hold(float(ride.roll) >= 0.8, "under way it rolls the rider's coach by %.2f degrees" % float(ride.roll))
		_hold(float(ride.rest_s) > 0.8 and float(ride.rest_s) < 6.0, "and it is at rest again after %.1f s" % float(ride.rest_s))
		_hold(slip < 0.02, "the rider keeps his place in the coach")
		_hold(arrived, "the train arrives")


func _hold(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print(TAG, "PASS " if ok else "FAIL ", what)


func _speed_now() -> float:
	var h := 1.0 / Engine.physics_ticks_per_second
	return absf(float(train.call("_run_m", train.elapsed)) - float(train.call("_run_m", train.elapsed - h))) / h


func _soot_shown() -> int:
	var n := 0
	for mark: MeshInstance3D in train.get("soot"):
		n += 1 if mark.visible else 0
	return n


## One blast at `at` of `radius`, then the set until it is at rest (8 s at the most): what `watch` (a vehicle,
## counted from the head) and the others did. `car`: the coach whose lamps are read (the first without one).
## With `shoot`, pictures at six moments. `more`: places of further blasts of that size, one every twelfth of a
## second after the first.
func _trial(what: String, at: Vector3, radius: float, watch: int, shoot: bool, car: Node3D = null, more: Array = []) -> Dictionary:
	var rock: RideRock = train.get("rock")
	var stock := _stock()
	var gangs: Array = train.get("gangways")
	var spans: Array = train.get("_spans")
	if car == null:
		car = train.art.cars[0]
	var lamps: Array[OmniLight3D] = []
	var lit: Array[float] = []
	for lamp: OmniLight3D in Stock.lanterns(car):
		lamps.append(lamp)
		lit.append(float(train.cfg.lantern.energy))
	var stood: Array[Transform3D] = []   # where each stands on the rails (one that still swings from a blast before: without that)
	for i in stock.size():
		stood.append(stock[i].global_transform * rock.lean(i).affine_inverse())
	var under_way: bool = train.state == &"ride" or train.state == &"call"
	var felt: Array[float] = []
	var here := stock[watch].global_transform.affine_inverse() * at
	for i in stock.size():
		felt.append(RideRock.felt(at, radius, stock[i].global_transform, Vector2(float(spans[i][0]), float(spans[i][1])), train.cfg.rock))
	Effects.explosion(at, radius)   # the real thing: drawn, heard, and given to the train by Effects.exploded
	var later := more.duplicate()
	var due := 1.0 / 12.0
	var out := {"felt": felt[watch], "roll": 0.0, "away": 0.0, "heave": 0.0, "slide": 0.0, "far_roll": 0.0, "rest_s": 0.0,
		"lamp_low": 1.0, "lamp_end": 1.0, "lamps": lamps.size(), "room": INF, "twist": 0.0, "back_m": 0.0, "back_deg": 0.0, "soot": 0}
	var moments: Array[float] = [0.0, 0.1, 0.2, 0.5, 1.0, 3.6]
	var shooting := shoot and pictures > 0.0
	var dt := 1.0 / Engine.physics_ticks_per_second
	var tick0 := Engine.get_physics_frames()
	var t := 0.0
	var rest := -1.0
	var first_roll := 0.0
	var rolls: Array[float] = []
	for i in stock.size():
		rolls.append(0.0)
	while t < 8.0:
		if not later.is_empty() and t >= due - 0.0001:
			Effects.explosion(later.pop_front(), radius)
			due += 1.0 / 12.0
		if shooting and not moments.is_empty() and t >= moments[0] - 0.0001:
			moments.pop_front()
			await _blast_pictures(car, signf(here.z) if here.z != 0.0 else 1.0, t)
		for i in stock.size():
			var x := rock.state(i)
			rolls[i] = maxf(rolls[i], absf(x.x))
			if i == watch:
				if first_roll == 0.0 and absf(x.x) > 0.05:
					first_roll = x.x
				out.heave = maxf(float(out.heave), absf(x.y))
				out.slide = maxf(float(out.slide), absf(x.z))
		for i in mini(gangs.size(), stock.size() - 1):
			var g: RideGangway = gangs[i]
			out.room = minf(float(out.room), RideGangway.room(g.outline, g.end()))
			out.twist = maxf(float(out.twist), absf(rock.state(i).x - rock.state(i + 1).x))
		for i in lamps.size():
			out.lamp_low = minf(float(out.lamp_low), lamps[i].light_energy / maxf(0.001, lit[i]))
		if rock.settled() and t > 0.0 and later.is_empty():
			if rest < 0.0:
				rest = t
			if not shooting or moments.is_empty():
				break
		await get_tree().physics_frame
		t = (Engine.get_physics_frames() - tick0) * dt
	var moved: bool = float(rolls.max()) > 0.0 or float(out.heave) > 0.0 or float(out.slide) > 0.0
	out.rest_s = (rest if rest >= 0.0 else t) if moved else 0.0
	out.roll = rolls[watch]
	out.far_roll = rolls[0 if watch >= 3 else stock.size() - 1]
	# away from the blast: a blast on the vehicle's +Z side turns it about -X (its roof goes toward -Z)
	out.away = -first_roll * signf(here.z) if here.z != 0.0 else 0.0
	await _wait(0.3)   # (a frame for the lamps, and the cars stood once more at rest)
	for i in lamps.size():
		out.lamp_end = minf(float(out.lamp_end), lamps[i].light_energy / maxf(0.001, lit[i]))
	if not under_way:
		for i in stock.size():
			out.back_m = maxf(float(out.back_m), stock[i].global_position.distance_to(stood[i].origin))
			out.back_deg = maxf(float(out.back_deg), rad_to_deg(stock[i].global_basis.y.angle_to(stood[i].basis.y)))
	out.soot = _soot_shown()
	print(TAG, "blast %s (%.1f m): %s %s (from the head to the tail) | it rolls them %s degrees, the one watched %s, lifts it by %.1f mm and slides it %.1f mm | at rest after %.2f s%s | lamps down to %.2f, then %.2f | the gangways twist by up to %.2f degrees and their ends keep %.3f m | %d soot marks" % [
		what, radius, "the first is felt" if not more.is_empty() else "felt",
		", ".join(felt.map(func(k: float) -> String: return "%.2f" % k)),
		", ".join(rolls.map(func(r: float) -> String: return "%.2f" % r)),
		"away from it" if float(out.away) > 0.0 else ("toward it" if float(out.away) < 0.0 else "neither way"),
		float(out.heave) * 1000.0, float(out.slide) * 1000.0, float(out.rest_s),
		"" if under_way else ", %.2f mm and %.4f degrees from where it stood" % [float(out.back_m) * 1000.0, float(out.back_deg)],
		float(out.lamp_low), float(out.lamp_end), float(out.twist), float(out.room), int(out.soot)])
	return out


## Four pictures of the first coach `t` seconds after a blast on its `side`: the flank that faced it, along that
## flank from the van, the panel where the soot mark is from close by, and inside toward the bench and its rack.
func _blast_pictures(car: Node3D, side: float, t: float) -> void:
	var floor_y := float(train.cfg.deck_m)
	var skin := float(train.cfg.stock.sill[1])
	var views := [   # (inside first: its pictures at 0 and 0.1 s are taken while the lamps are out)
		["inside", car.to_global(Vector3(-0.9, floor_y + 1.55, -side * 0.35)), car.to_global(Vector3(2.9, floor_y + 1.85, side * 0.1)), 74.0],
		["flank", car.to_global(Vector3(0.6, floor_y + 1.5, side * 7.6)), car.to_global(Vector3(0.4, floor_y + 0.9, 0.0)), 55.0],
		["along", car.to_global(Vector3(8.6, floor_y + 1.8, side * (skin + 1.1))), car.to_global(Vector3(-3.0, floor_y + 1.45, side * (skin - 0.2))), 50.0],
		["mark", car.to_global(Vector3(1.5, floor_y + 0.75, side * (skin + 2.5))), car.to_global(Vector3(1.5, floor_y + 0.4, side * skin)), 50.0]]
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	for view: Array in views:
		_eye.attributes = null
		_eye.fov = float(view[3])
		_eye.global_position = view[1]
		_eye.look_at(view[2])
		_eye.make_current()
		_eye.reset_physics_interpolation()
		await RenderingServer.frame_post_draw
		var pic := get_viewport().get_texture().get_image()
		if pic == null or pic.save_jpg(RIDE.path_join("%03d_%s.jpg" % [_shot, view[0]]), 0.9) != OK:
			print(TAG, "could not save a picture")
			fails += 1
	p.camera.make_current()
	print(TAG, "pictures %03d: %.2f s after the blast" % [_shot, t])
	_shot += 1


func _stand_at(stop: int) -> void:
	p.global_position = train.platforms[stop] + Vector3.UP * 0.08
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	await _wait(1.0)


## Records one leg (the train is in `ride` or `call` now) to its end, and prints its figures.
func _record(leg: String) -> void:
	_ticks.clear()
	_frames.clear()
	_frame_dt.clear()
	_drawn = [[0, 0.0, 0.0, 0.0], [0, 0.0, 0.0, 0.0]]
	_views.clear()
	_last_frame_us = 0
	_snapshot()   # where it stands before its first tick
	_leg = leg
	var state := train.state
	var planned := train.seconds()
	await _until(func() -> bool: return train.state != state, planned + 5.0)
	_leg = ""
	_report(leg, planned)


func _note(key: String, value: float, leg: String) -> void:
	if not _worst.has(key) or value > float((_worst[key] as Array)[0]):
		_worst[key] = [snappedf(value, 0.001), leg]


func _report(leg: String, planned: float) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	if _ticks.size() < 8:
		print(TAG, leg, ": too short to measure (%d ticks)" % _ticks.size())
		return
	# at rest for two ticks before the first row and after the last, so that a jolt at either end shows as one
	_ticks.push_front(_ticks[0])
	_ticks.push_front(_ticks[0])
	_ticks.append(_ticks[_ticks.size() - 1])
	_ticks.append(_ticks[_ticks.size() - 1])
	var n := _ticks.size()
	var stock := _stock().size()
	var mid := 2   # the first coach
	# ---- along the track: speed (signed by the coach's own axis), acceleration, jerk
	var speed: Array[float] = []
	var length := 0.0
	for i in range(1, n):
		var a: Transform3D = _ticks[i - 1][mid]
		var b: Transform3D = _ticks[i][mid]
		var step := b.origin - a.origin
		length += step.length()
		speed.append(step.dot(b.basis.x.normalized()) / dt)
	var accel: Array[float] = []
	for i in range(1, speed.size()):
		accel.append((speed[i] - speed[i - 1]) / dt)
	var jerk_max := 0.0
	for i in range(1, accel.size()):
		jerk_max = maxf(jerk_max, absf(accel[i] - accel[i - 1]) / dt)
	var v_max := 0.0
	var reversals := 0
	var reversal_v := 0.0
	for i in speed.size():
		v_max = maxf(v_max, absf(speed[i]))
		if i > 0 and speed[i] * speed[i - 1] < 0.0 and minf(absf(speed[i]), absf(speed[i - 1])) > 0.5:
			reversals += 1
			reversal_v = maxf(reversal_v, maxf(absf(speed[i]), absf(speed[i - 1])))
	var a_max := 0.0
	var a_at := 0
	for i in accel.size():
		if absf(accel[i]) > a_max:
			a_max = absf(accel[i])
			a_at = i
	var a_where: Vector3 = (_ticks[mini(a_at + 1, n - 1)][mid] as Transform3D).origin
	# the hardest it pulls away in its first quarter second, and the hardest it still brakes in its last
	var edge := mini(accel.size(), ceili(0.25 / dt) + 2)
	var a_first := 0.0
	var a_last := 0.0
	for i in edge:
		a_first = maxf(a_first, absf(accel[i]))
		a_last = maxf(a_last, absf(accel[accel.size() - 1 - i]))
	# ---- the heading of every vehicle: the part of its turn rate that changes from one tick to the next
	var shake := 0.0   # degrees a second, rms, the worst vehicle
	var shake_peak := 0.0
	for c in stock:
		var rate: Array[float] = []
		for i in range(1, n):
			var x0: Vector3 = (_ticks[i - 1][c] as Transform3D).basis.x
			var x1: Vector3 = (_ticks[i][c] as Transform3D).basis.x
			rate.append(rad_to_deg(wrapf(atan2(-x1.z, x1.x) - atan2(-x0.z, x0.x), -PI, PI)) / dt)
		var sum := 0.0
		var count := 0
		for i in range(2, rate.size() - 2):
			var smooth := (rate[i - 2] + rate[i - 1] + rate[i] + rate[i + 1] + rate[i + 2]) / 5.0
			var off := rate[i] - smooth
			sum += off * off
			count += 1
			shake_peak = maxf(shake_peak, absf(off))
		if count > 0:
			shake = maxf(shake, sqrt(sum / count))
	# ---- the couplings: where two neighbours' ends should meet
	var gap := 0.0
	var spacing := _spacing()
	for i in n:
		for c in stock - 1:
			var a3: Transform3D = _ticks[i][c]
			var b3: Transform3D = _ticks[i][c + 1]
			var toward := (b3.origin - a3.origin).normalized()
			var ax := a3.basis.x.normalized() * (1.0 if a3.basis.x.dot(toward) > 0.0 else -1.0)
			var bx := b3.basis.x.normalized() * (1.0 if b3.basis.x.dot(toward) < 0.0 else -1.0)
			gap = maxf(gap, (a3.origin + ax * float(spacing[c][0])).distance_to(b3.origin + bx * float(spacing[c][1])))
	print(TAG, "%s: %.1f s (planned %.1f), %.0f m, top %.1f m/s | first quarter second %.2f m/s2, last %.2f m/s2, most %.2f m/s2 (%.1f mm out of step in one tick, %.1f s in, at %.0f, %.0f), jerk %.0f m/s3 | heading shake rms %.2f deg/s (peak %.1f) | gap at a shared bogie %.3f m | reversals while moving %d%s" % [
		leg, (n - 5) * dt, planned, length, v_max, a_first, a_last, a_max, a_max * dt * dt * 1000.0, maxf(0.0, (a_at - 1) * dt), a_where.x, a_where.z,
		jerk_max, shake, shake_peak, gap, reversals, " (at %.1f m/s)" % reversal_v if reversals > 0 else ""])
	_note("step_mm", a_max * dt * dt * 1000.0, leg)
	_note("heading_peak_dps", shake_peak, leg)
	_note("start_mps2", a_first, leg)
	_note("stop_mps2", a_last, leg)
	_note("accel_mps2", a_max, leg)
	_note("jerk_mps3", jerk_max, leg)
	_note("heading_shake_dps", shake, leg)
	_note("coupling_gap_m", gap, leg)
	_note("reversals", float(reversals), leg)
	# ---- (T-593) how far two neighbours bend against one another at the bogie they share (a gangway's hinge):
	# level and up and down, the most on the leg for every pair from the head to the tail, and how fast the level
	# angle changes at its most
	var bends: Array[float] = []
	var bend_up := 0.0
	var bend_rate := 0.0
	for c in stock - 1:
		var most := 0.0
		var was := 0.0
		for i in n:
			var a4: Transform3D = _ticks[i][c]
			var b4: Transform3D = _ticks[i][c + 1]
			var toward4 := (b4.origin - a4.origin).normalized()
			var ax4 := a4.basis.x.normalized() * (1.0 if a4.basis.x.dot(toward4) > 0.0 else -1.0)
			var bx4 := b4.basis.x.normalized() * (1.0 if b4.basis.x.dot(toward4) > 0.0 else -1.0)
			var level := rad_to_deg(wrapf(atan2(-bx4.z, bx4.x) - atan2(-ax4.z, ax4.x), -PI, PI))
			most = maxf(most, absf(level))
			bend_up = maxf(bend_up, absf(rad_to_deg(asin(clampf(bx4.y, -1.0, 1.0)) - asin(clampf(ax4.y, -1.0, 1.0)))))
			if i > 0:
				bend_rate = maxf(bend_rate, absf(level - was) / dt)
			was = level
		bends.append(most)
		_note("bend_%d_deg" % c, most, leg)
	# and the room the two end walls keep where they are nearest (RideGangway.room, the sleeve's own section): on
	# a curve the inside of a gangway closes, and where the gradient changes its top or its foot does
	var rooms: Array[float] = []
	var gangs: Array = train.get("gangways") if train.get("gangways") != null else []
	for c in mini(gangs.size(), stock - 1):
		var g: RideGangway = gangs[c]
		var hung := g.transform   # the wall it hangs on, in its car
		var least := INF
		for i in n:
			var a5: Transform3D = _ticks[i][c]
			var b5: Transform3D = _ticks[i][c + 1]
			least = minf(least, RideGangway.room(g.outline, (a5 * hung).affine_inverse() * (b5 * g.far_wall)))
		rooms.append(least)
		if _room.is_empty() or least < float(_room[0]):
			_room = [least, "gangway %d on %s" % [c + 1, leg]]
	print(TAG, "%s, the gangways: neighbours bend against one another by up to %s degrees level (from the head to the tail) and %.2f degrees up and down; the level angle changes by up to %.1f degrees a second; the end walls keep %s m of room at the least" % [
		leg, ", ".join(bends.map(func(b: float) -> String: return "%.1f" % b)), bend_up, bend_rate,
		", ".join(rooms.map(func(r: float) -> String: return "%.3f" % r)) if not rooms.is_empty() else "?"])
	_note("bend_up_deg", bend_up, leg)
	# ---- what the rider sees: the coach against the camera, frame by frame
	if frames_on and _frames.size() > 20:
		var step_max := 0.0
		var step_sum := 0.0
		var over := 0   # frames in which it moved more than a millimetre
		var lo: Vector3 = _frames[0]
		var hi: Vector3 = _frames[0]
		for i in range(1, _frames.size()):
			var d := (_frames[i] as Vector3).distance_to(_frames[i - 1])
			step_max = maxf(step_max, d)
			step_sum += d * d
			if d > 0.001:
				over += 1
			lo = lo.min(_frames[i])
			hi = hi.max(_frames[i])
		# the shake in it: how far a frame's move is from the mean of the moves before and after it (a rider who
		# stands upright in a coach that tilts on a hill drifts along it, smoothly: that is no shake)
		var shake_max := 0.0
		var shake_sum := 0.0
		for i in range(2, _frames.size() - 1):
			var before: Vector3 = (_frames[i - 1] as Vector3) - (_frames[i - 2] as Vector3)
			var here: Vector3 = (_frames[i] as Vector3) - (_frames[i - 1] as Vector3)
			var after: Vector3 = (_frames[i + 1] as Vector3) - (_frames[i] as Vector3)
			var off := here.distance_to((before + after) * 0.5)
			shake_max = maxf(shake_max, off)
			shake_sum += off * off
		var shake_rms := sqrt(shake_sum / maxf(1.0, float(_frames.size() - 3)))
		var mean_dt := 0.0
		for f: float in _frame_dt:
			mean_dt += f
		mean_dt /= maxf(1.0, float(_frame_dt.size()))
		var rms := sqrt(step_sum / float(_frames.size() - 1))
		print(TAG, "%s, seen from the seat: %d frames at %.0f a second | the coach moves against the camera by up to %.2f cm from one frame to the next (rms %.3f cm, over 1 mm in %d frames), over a range of %.1f cm along the coach, %.1f cm across, %.1f cm up | the shake in that: up to %.2f cm (rms %.3f cm)" % [
			leg, _frames.size(), 1.0 / maxf(mean_dt, 0.0001), step_max * 100.0, rms * 100.0, over, (hi.x - lo.x) * 100.0, (hi.z - lo.z) * 100.0, (hi.y - lo.y) * 100.0,
			shake_max * 100.0, shake_rms * 100.0])
		if int((_drawn[0] as Array)[0]) > 10:   # (T-592) what the gallery costs: its frames against the leg's others
			var roof: Array = _drawn[0]
			var others: Array = _drawn[1]
			print(TAG, "%s, the gallery's frames: %d under its roof at %.0f a second (the slowest %.1f ms, %d draw calls at most); the leg's other %d at %.0f a second (the slowest %.1f ms, %d draw calls at most)" % [
				leg, int(roof[0]), float(roof[0]) / maxf(float(roof[1]), 0.0001), float(roof[2]) * 1000.0, int(roof[3]),
				int(others[0]), float(others[0]) / maxf(float(others[1]), 0.0001), float(others[2]) * 1000.0, int(others[3])])
			_note("gallery_draw_calls", float(roof[3]), leg)
		if Train.feel_on:   # (T-590) the view moves on purpose: how much, by the feel's own numbers
			var far := 0.0
			var hop := 0.0
			var tilt := 0.0
			for i in _views.size():
				var view: Array = _views[i]
				far = maxf(far, (view[0] as Vector3).length())
				tilt = maxf(tilt, maxf(absf(float(view[1])), absf(float(view[2]))))
				if i > 0:
					hop = maxf(hop, (view[0] as Vector3).distance_to((_views[i - 1] as Array)[0]))
			print(TAG, "%s, the ride's feel: the view leaves its place by up to %.2f cm and tilts by up to %.2f degrees; it moves %.2f cm at most from one frame to the next" % [
				leg, far * 100.0, rad_to_deg(tilt), hop * 100.0])
			_note("view_step_cm", hop * 100.0, leg)
			_note("view_range_cm", far * 100.0, leg)
			_note("view_tilt_deg", rad_to_deg(tilt), leg)
		else:
			_note("seat_shake_cm", shake_max * 100.0, leg)
			_note("seat_slip_cm", step_max * 100.0, leg)
			_note("seat_slip_rms_cm", rms * 100.0, leg)
