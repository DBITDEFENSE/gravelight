class_name RideSound
extends Node3D
## T-591 (the owner's brief of 27 December: "Rail vibration", "Passing electrical poles", "Wind pressure and
## spatial audio"): what a train under way sounds like. One node on the train, moved to its middle every drawn
## frame; the numbers are the service's "sound" (its data file), and a service without them keeps the one loop it
## had. All generated (gravelight/tools_src/gen_audio_express.py, our own work; keys ride_*), on the SFX bus.
##   the roll    steel on steel, a loop at the train's middle, louder and higher with the speed; heard from the
##               ground as the train goes by
##   the wind    the air through the open coaches, a loop, from a few metres a second up; a service whose cars
##               are shut has none
##   the joints  a knock at the wheelset that crosses a rail joint, where that wheelset is: the same joints the
##               rider's view knocks at (RideFeel.rattle), counted from the leading wheelset of the car he rides
##               in, so the ear and the eye agree. Every wheelset of the train knocks in its turn, and what is
##               far along the train is faint
##   the masts   a short rush of air as a mast of the line goes by the open side, at the mast; only for someone
##               aboard
## Every level is decibels from one known loudness: gen_audio_express.py sets each key's own volume so that the key
## measures -20 LUFS, so "roll" "db" [-22, -7] is a roll of -42 to -27 LUFS in a rider's ear. A loop plays at its
## level out to its near_m and falls off beyond it, and is never louder close to: the engine adds what the
## distance gives to the player's own volume and only then holds the sum to max_db, so a loop a few metres from
## the ear played at max_db whatever its volume said (a recorded ride measured -20 LUFS where the numbers said
## -25); here max_db is set to the level with it. A one-shot is at its level at its profile's unit distance (5 m)
## and louder nearer, as everywhere in the game.
## T-592, under a roof over the line (the Express's snow gallery; `hall`, 0 in the open to 1 well under it): a
## loop that has a hall_db is that much louder (the roll comes back off the wall and the roof), and a knock is
## heard again off the wall echo_s later, echo_db quieter. The gallery's posts go by as the masts do.
## `levels`, `crossings` and `passed` are pure (test_ride_sound).

const SILENT := -80.0
const LOOPS: Array[String] = ["roll", "wind"]

## The measuring tool turns every train's sound off to hear what else the mix of a ride holds
## (probe_express_motion -- --sound=<file> --quiet).
static var on := true

var spec: Dictionary
var joint_m := 12.5
var masts := PackedVector3Array()   # where the line's masts stand, at the rails' height (the world)
var loops := {}                     # "roll" / "wind" -> AudioStreamPlayer3D
## What this node has played since it was made (the tools and the tests read it): knocks and masts counted, each
## loop's loudest level in dB as the data gives it.
var heard := {"knocks": 0, "masts": 0, "echoes": 0, "roll": SILENT, "wind": SILENT}
## T-592: how far the listener is under a roof over the line (Train.shelter), set by the train before `step`.
var hall := 0.0
var passes := PackedInt32Array()    # how often each mast has been heard going by
var _trim := {}                     # each loop's own volume in the bank
var _last := {}                     # each loop's level at its last frame under way (dB, the bank's own in it)
var _share := 0.0                   # 0..1: how far the loops have come in (fade_s)
var _was_m := -1.0                  # metres run at the last drawn frame of this run (-1: none yet)
var _offsets := PackedFloat32Array()
var _offsets_of := [0, NAN, 0.0]    # what `_offsets` was worked out for: wheelsets, the lead's place, the way
var _ahead := PackedFloat32Array()  # each mast: metres ahead of the listener at the last frame (NAN: not yet seen; -INF: gone by on this run)
var _ahead_live := false
var _echoes: Array = []             # knocks on their way back off the wall: [seconds left, the car, the place in it, dB]


## Each loop's [volume_db, pitch] at `v` m/s (the service's "sound"): silent up to its from_mps, its full level
## and pitch from full_mps. `under`: 0..1, how far the listener is under a roof (a loop's hall_db). Pure.
static func levels(v: float, c: Dictionary, under := 0.0) -> Dictionary:
	var out := {}
	for key: String in LOOPS:
		if not c.has(key):
			continue
		var l: Dictionary = c[key]
		var from := float(l.get("from_mps", c.from_mps))
		var k := clampf((v - from) / maxf(0.1, float(c.full_mps) - from), 0.0, 1.0)
		var db := lerpf(float(l.db[0]), float(l.db[1]), sqrt(k)) + float(l.get("hall_db", 0.0)) * clampf(under, 0.0, 1.0)
		out[key] = [SILENT if v <= from else db, lerpf(float(l.pitch[0]), float(l.pitch[1]), k)]
	return out


## The wheelsets that cross a rail joint as a run goes on from `m0` to `m1` metres: their places in `offsets`
## (each wheelset's metres ahead of the one the joints are counted from; behind it: negative). A joint lies every
## `joint_m`, the first one `joint_m` ahead of the counting wheelset as the run starts. Each wheelset is named
## once however many joints a long frame took it over. Pure.
static func crossings(m0: float, m1: float, offsets: PackedFloat32Array, joint: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if joint <= 0.0 or m1 <= m0:
		return out
	for i in offsets.size():
		if floorf((m1 + offsets[i]) / joint) > floorf((m0 + offsets[i]) / joint):
			out.append(i)
	return out


## True when something that was `was` metres ahead of the listener a frame ago is level with him or behind him
## now, `side` metres off his line and no more than `reach`. Pure. (NAN, a thing not seen yet, never passes.)
static func passed(was: float, now: float, side: float, reach: float) -> bool:
	return was > 0.0 and now <= 0.0 and side <= reach


## `sound`: the service's "sound"; `joint`: metres between rail joints (the feel's, so both knock together);
## `mast_feet`: where the line's masts stand.
func setup(sound: Dictionary, joint: float, mast_feet: PackedVector3Array) -> void:
	name = "RideSound"
	spec = sound
	joint_m = joint
	masts = mast_feet
	passes.resize(masts.size())
	passes.fill(0)
	for key: String in LOOPS:
		if not spec.has(key):
			continue
		var p := AudioDirector.make_loop_3d(str(spec[key].key), self, SILENT)
		if p == null:
			continue
		_trim[key] = p.volume_db - SILENT
		p.unit_size = float(spec[key].get("near_m", p.unit_size))
		p.max_db = SILENT
		loops[key] = p
	# the knocks' and the masts' files are read now, with the map, not in the frame that first plays one (a measured
	# 2.6 ms; a frame of the ride costs 43 microseconds after that)
	for key: String in ["knock", "mast"]:
		if spec.has(key):
			AudioDirector.has_sound(str(spec[key].key))


## One drawn frame of a run. `at`: the train's middle; `axles`: every wheelset as Train.axles gives them;
## `lead_at`: where along the train the joints are counted from (Train._lead_axle); `way`: 1 when the cars' +X
## leads, -1 when it trails; `along`: the way the train goes (unit); `m`: metres run; `v`: its speed; `ear`: the
## listener, and `aboard` when he rides this train.
func step(at: Vector3, axles: Array, lead_at: float, way: float, along: Vector3, m: float, v: float, dt: float, ear: Vector3, aboard: bool) -> void:
	global_position = at
	_share = minf(1.0, _share + dt / maxf(0.01, float(spec.get("fade_s", 0.4))))
	_set_loops(levels(v, spec, hall))
	for i in range(_echoes.size() - 1, -1, -1):
		var e: Array = _echoes[i]
		e[0] = float(e[0]) - dt
		if float(e[0]) > 0.0:
			continue
		_echoes.remove_at(i)
		if is_instance_valid(e[1]):
			AudioDirector.play_3d(str(spec.knock.key), (e[1] as Node3D).to_global(e[2]), float(e[3]))
			heard.echoes += 1
	if m < _was_m - 1.0:   # a new run (a frame a hair behind the last one is not)
		_was_m = -1.0
		_ahead_live = false
	var full := clampf(v / maxf(0.1, float(spec.full_mps)), 0.0, 1.0)
	if spec.has("knock") and _was_m >= 0.0:
		var k: Dictionary = spec.knock
		if v >= float(k.get("from_mps", 1.0)) and at.distance_to(ear) <= float(k.within_m):
			if _offsets_of != [axles.size(), lead_at, way]:
				_offsets_of = [axles.size(), lead_at, way]
				_offsets.resize(axles.size())
				for i in axles.size():
					_offsets[i] = (float(axles[i][2]) - lead_at) * way
			for i in crossings(_was_m, m, _offsets, joint_m):
				var car := (axles[i][0] if is_instance_valid(axles[i][0]) else null) as Node3D
				if not is_instance_valid(car):
					continue
				var where := Vector3(float(axles[i][1]), float(k.get("up_m", 0.3)), 0.0)
				var db := lerpf(float(k.db[0]), float(k.db[1]), full)
				AudioDirector.play_3d(str(k.key), car.to_global(where), db)
				heard.knocks += 1
				if hall > 0.5 and k.has("echo_s"):
					_echoes.append([float(k.echo_s), car, where, db + float(k.get("echo_db", -6.0))])
	_was_m = maxf(_was_m, m)
	if not aboard or not spec.has("mast") or masts.is_empty():
		_ahead_live = false
		return
	var mast: Dictionary = spec.mast
	if not _ahead_live:
		_ahead_live = true
		_ahead.resize(masts.size())
		_ahead.fill(NAN)
	var loud := v >= float(mast.get("from_mps", 5.0))
	var reach := float(mast.reach_m)
	for i in masts.size():
		var was := _ahead[i]
		if was == -INF:   # it has gone by on this run
			continue
		var to := masts[i] - ear
		var now := to.x * along.x + to.z * along.z
		_ahead[i] = now
		if was > 0.0 and now <= 0.0 and passed(was, now, Vector2(to.x - along.x * now, to.z - along.z * now).length(), reach):
			# once a run: the listener's own place is not steady from frame to frame (a camera is drawn between two
			# ticks and stands at the tick in between), and a mast that has gone by must not go by again
			_ahead[i] = -INF
			if not loud:
				continue
			var p := AudioDirector.play_3d(str(mast.key), masts[i] + Vector3.UP * float(mast.get("up_m", 2.6)), lerpf(float(mast.db[0]), float(mast.db[1]), full))
			if p != null:
				p.pitch_scale *= lerpf(float(mast.pitch[0]), float(mast.pitch[1]), full)
			heard.masts += 1
			passes[i] += 1


## The train stands: the loops go out over fade_s and stop, and the next run starts its count again.
func rest(dt: float) -> void:
	_was_m = -1.0
	_ahead_live = false
	_echoes.clear()
	if _share <= 0.0:
		return
	_share = maxf(0.0, _share - dt / maxf(0.01, float(spec.get("fade_s", 0.4))))
	for key: String in loops:
		var p := loops[key] as AudioStreamPlayer3D
		if not p.playing:
			continue
		if _share <= 0.0:
			p.stop()
		else:
			_level(p, float(_last.get(key, SILENT)) + linear_to_db(maxf(_share, 0.001)))


func _set_loops(lv: Dictionary) -> void:
	for key: String in loops:
		var p := loops[key] as AudioStreamPlayer3D
		var want: Array = lv.get(key, [SILENT, 1.0])
		var db := float(want[0])
		if db <= SILENT + 1.0:
			if p.playing:
				p.stop()
			continue
		heard[key] = maxf(float(heard[key]), db)
		_last[key] = db + float(_trim[key])
		_level(p, float(_last[key]) + linear_to_db(maxf(_share, 0.001)))
		p.pitch_scale = clampf(float(want[1]), 0.05, 4.0)
		if not p.playing:
			p.play()


## A loop at `db`: that level out to its unit distance, less beyond it, and no more close to.
func _level(p: AudioStreamPlayer3D, db: float) -> void:
	p.volume_db = db
	p.max_db = db
