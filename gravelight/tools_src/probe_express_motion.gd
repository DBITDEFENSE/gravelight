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
var _last_frame_us := 0
var _worst := {}            # figure -> [value, leg]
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
	var views := [
		["seat", at + Vector3.UP * (floor_y + 1.6) - side * 0.4 - fwd * 0.5, at + Vector3.UP * (floor_y + 1.9) + fwd * 7.5 + side * 4.1, 78.0],
		["across", at - side * 13.0 + Vector3.UP * 5.5 - fwd * 6.0, at + Vector3.UP * 3.0 + fwd * 4.0, 62.0],
		["back", at + fwd * 26.0 + side * 5.5 + Vector3.UP * 8.5, at + Vector3.UP * 2.5, 58.0]]
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	for view: Array in views:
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
	p.camera.make_current()
	print(TAG, "pictures %03d: %s, at (%.0f, %.1f, %.0f), nearest mast %.0f m, %d flakes in the coach" % [_shot, _leg, at.x, at.y, at.z, near,
		_drift_count(car)])
	_shot += 1
	_shooting = false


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
		_frame_dt.append(float(now - _last_frame_us) / 1000000.0)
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
	if pictures > 0.0:
		_eye = Camera3D.new()
		_eye.far = 3000.0
		_eye.cull_mask &= ~WeaponHolder.VM_LAYER
		map.add_child(_eye)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RIDE))
		for old: String in DirAccess.get_files_at(RIDE):
			if old.ends_with(".jpg"):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(RIDE.path_join(old)))
		var day := get_tree().get_first_node_in_group(&"day_cycle")
		if hour >= 0.0 and day != null:
			day.call("hold_hour", hour)
	if tape_path != "":
		_tape = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _tape)   # the Master bus: everything the rider hears
		_tape.set_recording_active(true)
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
			await _until(func() -> bool: return train.state == &"idle", 5.0)
	print(TAG, "worst: ", _worst)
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
	print(TAG, "%s, its sound: %d knocks, %d masts gone by; the roll up to %.1f dB and the wind up to %.1f dB so far" % [leg,
		int(heard.knocks) - int(_heard_was.get("knocks", 0)), int(heard.masts) - int(_heard_was.get("masts", 0)), float(heard.roll), float(heard.wind)])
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
