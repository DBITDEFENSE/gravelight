extends GutTest
## T-591: what a train under way sounds like (gravelight/world/ride_sound.gd; the numbers are "sound" in
## data/gravelight/front_express.json and front_train.json; the sounds are gravelight/tools_src/gen_audio_express.py's).
## What these hold: every key is in the bank and every level is a quiet one, the loops are silent at a stand and grow
## with the speed, a wheelset knocks when it crosses a joint and at the same joints the rider's view knocks at, the
## Express names each of its seven shared bogies once and where it really is, a mast is heard once as it goes by
## and only by someone aboard, and a train at a stand is silent and starts its count again.
const Train := preload("res://gravelight/world/front_train.gd")
const Express := preload("res://gravelight/world/front_express.gd")
const FILES := ["res://data/gravelight/front_express.json", "res://data/gravelight/front_train.json"]
## What gen_audio_express.py gives every ride_ key (LUFS), a spoken line (docs/AUDIO_MIX.md), and what the one
## rumble played at aboard before T-591 (ore_cart_rumble's file, -21.1 LUFS by amb_loudness.py, at the 3 dB the
## engine held it to anywhere within 8 m).
const LEVEL := -20.0
const SPOKEN := -17.3
const RUMBLE := -18.1


func after_each() -> void:
	for p: AudioStreamPlayer3D in AudioDirector._pool3d:
		p.stop()


func _sound(file: String) -> Dictionary:
	return GLData.load_json(file).sound


func test_every_train_that_has_a_sound_has_sane_numbers_and_real_keys() -> void:
	for file: String in FILES:
		var cfg := GLData.load_json(file)
		var s: Dictionary = cfg.sound
		assert_gt(float(s.full_mps), float(s.from_mps) + 1.0, file)
		assert_between(float(s.fade_s), 0.05, 2.0, "the loops come in and go out, they do not cut")
		assert_true(s.has("roll") and s.has("knock"), "%s: a train rolls and knocks" % file)
		assert_true((cfg.get("feel", {}) as Dictionary).has("rattle"), "%s: the joints are the view's" % file)
		for part: String in ["roll", "wind", "knock", "mast"]:
			if not s.has(part):
				continue
			var row: Dictionary = s[part]
			var key := str(row.key)
			assert_true(AudioDirector.has_sound(key), "%s: %s is in the bank" % [file, key])
			assert_eq(bool((AudioDirector.bank.sounds[key] as Dictionary).get("loop", false)), part in RideSound.LOOPS, "%s: a loop loops and a knock does not" % key)
			assert_lte(float(row.db[0]), float(row.db[1]), "%s: louder with the speed" % part)
			assert_lte(float(row.db[1]), 3.0, "%s: about the level its key was given, at the most" % part)
			assert_gt(float(row.db[0]), -40.0, "%s: heard at all" % part)
			assert_lt(float(row.get("from_mps", s.from_mps)), float(s.full_mps), "%s: starts before the full speed" % part)
			if part in RideSound.LOOPS:
				assert_between(float(row.near_m), 3.0, 30.0, "%s: at its level where its riders are" % part)
			if row.has("pitch"):
				assert_between(float(row.pitch[0]), 0.5, float(row.pitch[1]), "%s: higher with the speed" % part)
				assert_lt(float(row.pitch[1]), 1.5, "%s: and not a whine" % part)
			if not (part in RideSound.LOOPS):
				assert_gt((AudioDirector.bank.sounds[key].files as Array).size(), 1, "%s: more than one take, so it does not repeat" % key)
	var ex := GLData.load_json(FILES[0])
	var mast: Dictionary = ex.sound.mast
	assert_gt(float(mast.reach_m), float(ex.masts.out_m) + 1.5, "a mast is within reach of a rider anywhere in the coach")
	assert_lt(float(mast.reach_m), float(ex.pier_spacing_m), "and one a track away is not")
	var mine := _sound(FILES[1])
	assert_false(mine.has("wind") or mine.has("mast"), "the galleries have no wind and no masts")


func test_the_ride_is_no_louder_than_the_rumble_it_replaced_and_leaves_a_voice_clearer() -> void:
	# a train is a vehicle, not a bed: it is not held 6 dB under a voice (docs/AUDIO_MIX.md asks that of beds), but
	# its loops together at their loudest are under the one rumble that played before, so a line of the conductor's
	# is clearer over a ride than it was
	var s := _sound(FILES[0])
	var power := 0.0
	for part: String in RideSound.LOOPS:
		assert_true(str(s[part].key).begins_with("ride_"), "its level is the one the generator gave it")
		power += pow(10.0, (LEVEL + float(s[part].db[1])) / 10.0)
	var loops := 10.0 * log(power) / log(10.0)
	assert_lte(loops, RUMBLE - 2.0, "the roll and the wind at full speed, against the rumble they replace")
	assert_lte(loops, SPOKEN - 3.0, "and a spoken line is 3 dB clear of them")
	assert_gte(loops, RUMBLE - 6.0, "nor has the train gone faint")
	# a one-shot is at its level at its profile's unit distance and louder nearer: from a seat in the middle of a car the
	# nearest wheelset is half the car's wheelbase along and a floor and a sitting man's height down (close, in an ore
	# car), and a mast is as far to the side as the masts stand
	for file: String in FILES:
		var cfg := GLData.load_json(file)
		var snd: Dictionary = cfg.sound
		var half := float(cfg.get("coach_wheelbase_m", cfg.get("car_wheelbase_m", 2.0))) * 0.5
		var near := {"knock": Vector2(half, float(cfg.deck_m) + 1.6 - float(snd.knock.up_m)).length()}
		if snd.has("mast"):
			near["mast"] = float(cfg.masts.out_m)
		for part: String in near:
			var profile: Dictionary = AudioDirector.bank.attenuation[str(AudioDirector.bank.sounds[str(snd[part].key)].attenuation)]
			var lift := 20.0 * log(float(profile.unit_size) / float(near[part])) / log(10.0)
			assert_between(lift, 0.0, 9.0, "%s: a %s is within its unit distance of the seat, and not at the ear" % [file, part])
			assert_lte(LEVEL + float(snd[part].db[1]) + lift, SPOKEN - 3.0, "%s: a %s heard from a seat is under a spoken line" % [file, part])
			assert_lte(LEVEL + float(snd[part].db[1]) + lift, loops + 1.0, "%s: and does not stand out of the Express's roll and wind by more than a decibel" % [file])
	for key: String in ["ride_roll", "ride_wind", "ride_knock", "ride_mast"]:
		assert_between(float(AudioDirector.bank.sounds[key].get("volume_db", 0.0)), -12.0, 9.0, "%s: the generator's own trim is a trim" % key)
	# the mine train's roll is its old rumble, by its speed: at its most under where it always was
	var mine := _sound(FILES[1])
	assert_eq(str(mine.roll.key), "ore_cart_rumble")
	var trim := float(AudioDirector.bank.sounds["ore_cart_rumble"].get("volume_db", 0.0))
	assert_lte(RUMBLE - 3.0 + float(mine.roll.db[1]) + trim, RUMBLE - 2.0, "the galleries' rumble at full speed against the rumble before (its file at its db and its key's own trim here; it played 3 dB up)")


func test_the_loops_are_silent_at_a_stand_and_grow_with_the_speed() -> void:
	for file: String in FILES:
		var s := _sound(file)
		var still := RideSound.levels(0.0, s)
		var loops := 0
		for key: String in RideSound.LOOPS:
			if s.has(key):
				loops += 1
				assert_eq(float(still[key][0]), RideSound.SILENT, "%s: nothing at a stand" % key)
		assert_eq(still.size(), loops, "one answer for each loop the service has")
		var last := {}
		for i in 80:
			var lv := RideSound.levels(i * 0.4, s)
			for key: String in lv:
				if last.has(key):
					assert_gte(float(lv[key][0]), float(last[key][0]) - 1e-6, "%s never gets quieter as the train gets faster" % key)
					assert_gte(float(lv[key][1]), float(last[key][1]) - 1e-6, "%s never gets lower" % key)
				last[key] = lv[key]
		var full := RideSound.levels(float(s.full_mps) + 4.0, s)
		for key: String in full:
			assert_almost_eq(float(full[key][0]), float(s[key].db[1]), 1e-4, "%s: its full level" % key)
			assert_almost_eq(float(full[key][1]), float(s[key].pitch[1]), 1e-4, "%s: its full pitch" % key)
		var slow := RideSound.levels(float(s.get("roll").get("from_mps", s.from_mps)) + 0.01, s)
		assert_almost_eq(float(slow.roll[0]), float(s.roll.db[0]), 1.0, "it comes in at its quiet end")


func test_a_wheelset_knocks_when_it_crosses_a_joint_and_once_a_frame() -> void:
	var offs := PackedFloat32Array([0.0, -6.0, 13.14])
	assert_eq(Array(RideSound.crossings(0.0, 0.2, offs, 12.5)), [], "nothing as the run starts")
	assert_eq(Array(RideSound.crossings(12.4, 12.6, offs, 12.5)), [0], "the wheelset the joints are counted from, at the joint")
	assert_eq(Array(RideSound.crossings(18.4, 18.6, offs, 12.5)), [1], "the one 6 m behind it, 6 m later")
	assert_eq(Array(RideSound.crossings(11.8, 11.9, offs, 12.5)), [2], "one ahead of it, sooner")
	assert_eq(Array(RideSound.crossings(0.0, 40.0, offs, 12.5)), [0, 1, 2], "once each, however many joints a long frame took")
	assert_eq(Array(RideSound.crossings(5.0, 5.0, offs, 12.5)), [], "nothing at a stand")
	assert_eq(Array(RideSound.crossings(13.0, 12.0, offs, 12.5)), [], "nothing going back")
	assert_eq(Array(RideSound.crossings(0.0, 40.0, offs, 0.0)), [], "no joints, no knocks")


func test_the_knocks_fall_where_the_view_knocks() -> void:
	for file: String in FILES:
		var r: Dictionary = GLData.load_json(file).feel.rattle
		var joint := float(r.joint_m)
		var bogies := float(r.bogies_m)
		var offs := PackedFloat32Array([0.0, -bogies])   # the coach's leading wheelset and its trailing one
		var step := 0.07
		var heard: Array = [[], []]
		var m := 0.0
		while m < joint * 6.5:
			for i in RideSound.crossings(m, m + step, offs, joint):
				(heard[i] as Array).append(m + step)
			m += step
		assert_eq((heard[0] as Array).size(), 6, "%s: the leading wheelset at each of six joints" % file)
		assert_eq((heard[1] as Array).size(), 7, "%s: the trailing one at the joint the train started over, and at each after" % file)
		for i in 2:
			for at: float in heard[i]:
				# RideFeel.rattle's knock of bogie i begins where fposmod(s - bogies * i, joint) comes round to 0
				assert_lt(fposmod(at - bogies * i, joint), step + 1e-4, "the view's knock has just begun (%s, wheelset %d, %.2f m)" % [file, i, at])


func test_a_mast_is_heard_as_it_passes_and_only_within_reach() -> void:
	assert_true(RideSound.passed(0.3, -0.1, 3.0, 7.0), "it was ahead, it is behind")
	assert_true(RideSound.passed(0.3, 0.0, 3.0, 7.0), "level with him counts")
	assert_false(RideSound.passed(-0.3, -0.6, 3.0, 7.0), "already behind")
	assert_false(RideSound.passed(0.6, 0.3, 3.0, 7.0), "still ahead")
	assert_false(RideSound.passed(0.3, -0.1, 9.0, 7.0), "too far to the side")
	assert_false(RideSound.passed(NAN, -0.1, 3.0, 7.0), "a mast not seen before has not passed")


## The Express with stand-ins for its vehicles, in the tree, its middle `m` metres along +X (the tail faces away
## from the coaches, as Service.stand_stock stands it).
func _express(m := 0.0) -> Express.Service:
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = GLData.load_json(FILES[0])
	for i in 2:
		line.art.cars.append(add_child_autofree(Node3D.new()))
	line.engine = add_child_autofree(Node3D.new())
	line.tail = add_child_autofree(Node3D.new())
	line.tail.rotation.y = PI
	var out := float(line.cfg.wagon_offset_m)
	line.wagons = [[add_child_autofree(Node3D.new()), out], [add_child_autofree(Node3D.new()), -out]]
	_stand(line, m)
	return line


func _stand(line: Express.Service, m: float) -> void:
	for i in 2:
		line.art.cars[i].position = Vector3(m + (0.5 - i) * float(line.cfg.seat_spacing_m), 0, 0)
	for w: Array in line.wagons:
		(w[0] as Node3D).position = Vector3(m + float(w[1]), 0, 0)
	line.engine.position = Vector3(m + float(line.cfg.engine_offset_m), 0, 0)
	line.tail.position = Vector3(m - float(line.cfg.engine_offset_m), 0, 0)


func test_the_express_names_each_of_its_seven_bogies_once_and_where_it_is() -> void:
	var line := _express()
	var cfg := line.cfg
	var rows := line.axles()
	var at: Array[float] = []
	for row: Array in rows:
		at.append(snappedf(float(row[2]), 0.01))
		assert_almost_eq((row[0] as Node3D).to_global(Vector3(float(row[1]), 0, 0)).x, float(row[2]), 0.01, "the wheelset is where its vehicle has it (%.2f m)" % float(row[2]))
	at.sort()
	var far := float(cfg.engine_offset_m) + float(cfg.engine_wheelbase_m) * 0.5
	var near := float(cfg.engine_offset_m) - float(cfg.engine_wheelbase_m) * 0.5
	var coach := float(cfg.coach_wheelbase_m)
	var want: Array[float] = [snappedf(-far, 0.01), snappedf(-near, 0.01), -coach, 0.0, coach, snappedf(near, 0.01), snappedf(far, 0.01)]
	assert_eq(at, want, "seven bogies, each once")
	assert_almost_eq(float(cfg.wagon_offset_m) + float(cfg.wagon_wheelbase_m) * 0.5, near, 0.01, "a wagon and its engine share one")
	var bogies := float(cfg.feel.rattle.bogies_m)
	for c in 2:
		for way: float in [1.0, -1.0]:
			var lead := line._lead_axle(c, way)
			assert_has(at, snappedf(lead, 0.01), "coach %d going %+d: the joints are counted from a real wheelset" % [c, int(way)])
			assert_has(at, snappedf(lead - way * bogies, 0.01), "and the view's second knock is the coach's other one")
			assert_almost_eq(absf(lead - (0.5 - c) * float(cfg.seat_spacing_m)), coach * 0.5, 0.001, "its own, at its leading end")


func test_the_mine_train_names_its_four_wheelsets() -> void:
	var line: Train = autofree(Train.new())
	line.cfg = GLData.load_json(FILES[1])
	for i in 2:
		var car: Node3D = add_child_autofree(Node3D.new())
		car.position = Vector3((0.5 - i) * float(line.cfg.car_spacing_m), 0, 0)
		line.art.cars.append(car)
	var rows := line.axles()
	assert_eq(rows.size(), 4)
	var at: Array[float] = []
	for row: Array in rows:
		at.append(snappedf(float(row[2]), 0.01))
		assert_almost_eq((row[0] as Node3D).to_global(Vector3(float(row[1]), 0, 0)).x, float(row[2]), 0.01)
	var bogies := float(line.cfg.feel.rattle.bogies_m)
	for c in 2:
		for way: float in [1.0, -1.0]:
			assert_has(at, snappedf(line._lead_axle(c, way), 0.01))
			assert_has(at, snappedf(line._lead_axle(c, way) - way * bogies, 0.01), "the view's second knock is the car's other axle")


## Rides the Express `metres` along +X at `v` m/s from a stand at 0, a rider in its leading coach when `aboard`
## (someone `aside` metres off the track when not). The first frame's metres come back (nothing knocks on it).
## `shake`: the rider's ear is that many metres ahead of his place on one frame and behind it on the next, as a
## camera is that stands at the tick on one frame and is drawn between two ticks on the others.
func _run(sound: RideSound, line: Express.Service, metres: float, v: float, aboard: bool, aside := 0.0, shake := 0.0) -> float:
	var rows := line.axles()
	var lead := line._lead_axle(0, 1.0)
	var dt := 1.0 / 60.0
	var m := 0.0
	var first := -1.0
	var frame := 0
	while m < metres:
		m += v * dt
		frame += 1
		if first < 0.0:
			first = m
		_stand(line, m)
		var ear := Vector3(m + 3.0 + (shake if frame % 2 == 0 else -shake), 2.6, 0.4) if aboard else Vector3(metres * 0.5, 1.6, aside)
		sound.step(Vector3(m, 1.5, 0), rows, lead, 1.0, Vector3.RIGHT, m, v, dt, ear, aboard)
	return first


## How many joints the train's wheelsets cross between `m0` and `m1` metres of a run (the count RideSound should play).
func _joints(line: Express.Service, m0: float, m1: float, joint: float) -> int:
	var lead := line._lead_axle(0, 1.0)
	var n := 0
	for row: Array in line.axles():
		var o := float(row[2]) - lead
		n += int(floorf((m1 + o) / joint) - floorf((m0 + o) / joint))
	return n


func test_a_run_knocks_at_every_joint_passes_every_mast_and_is_silent_at_the_stand() -> void:
	var line := _express()
	var s: Dictionary = line.cfg.sound
	var joint := float(line.cfg.feel.rattle.joint_m)
	# three masts by the track, and one of another line 30 m to the side
	var feet := PackedVector3Array([Vector3(40, 0, 2.3), Vector3(51, 0, 2.3), Vector3(62, 0, 2.3), Vector3(73, 0, 30.0)])
	var sound: RideSound = add_child_autofree(RideSound.new())
	sound.setup(s, joint, feet)
	assert_eq(sound.loops.size(), 2, "the roll and the wind")
	var v := float(s.full_mps)
	var first := _run(sound, line, 100.0, v, true)
	var m := sound._was_m
	assert_gt(m, 100.0)
	assert_eq(int(sound.heard.knocks), _joints(line, first, m, joint), "a knock for every joint every wheelset crossed")
	assert_gt(int(sound.heard.knocks), 40, "seven wheelsets over eight joints")
	assert_eq(int(sound.heard.masts), 3, "the three by the track, each once; not the one far to the side")
	for key: String in RideSound.LOOPS:
		var p := sound.loops[key] as AudioStreamPlayer3D
		assert_true(p.playing, "%s plays under way" % key)
		assert_almost_eq(float(sound.heard[key]), float(s[key].db[1]), 1e-4, "%s reached its full level" % key)
		assert_almost_eq(p.max_db, p.volume_db, 1e-4, "and is no louder close to than the data says (the engine adds the distance's gain before it caps)")
		assert_almost_eq(p.volume_db, float(s[key].db[1]) + float(AudioDirector.bank.sounds[str(s[key].key)].get("volume_db", 0.0)), 0.01, "the data's level and the key's own trim")
		assert_almost_eq(p.unit_size, float(s[key].near_m), 1e-4, "out to near_m")
		assert_almost_eq(p.pitch_scale, float(s[key].pitch[1]), 1e-4)
	assert_almost_eq(sound.global_position.x, m, 0.01, "it rides at the train's middle")
	# the stand: the loops go out and stop
	sound.rest(0.1)
	assert_true((sound.loops.roll as AudioStreamPlayer3D).playing, "not cut: it is on its way out")
	assert_lt((sound.loops.roll as AudioStreamPlayer3D).volume_db, float(sound._last.roll) - 1.0, "and quieter than it was under way")
	assert_almost_eq((sound.loops.roll as AudioStreamPlayer3D).max_db, (sound.loops.roll as AudioStreamPlayer3D).volume_db, 1e-4, "its cap goes down with it")
	for i in 40:
		sound.rest(1.0 / 60.0)
	for key: String in RideSound.LOOPS:
		assert_false((sound.loops[key] as AudioStreamPlayer3D).playing, "%s is silent at the stand" % key)
	# the next run counts again from its own start, masts and all
	var knocks := int(sound.heard.knocks)
	first = _run(sound, line, 70.0, v, true)
	assert_eq(int(sound.heard.knocks) - knocks, _joints(line, first, sound._was_m, joint), "the second run's own joints")
	assert_eq(int(sound.heard.masts), 6, "and the masts again")


## T-592: under the snow gallery's roof the roll is louder by its hall_db and every knock comes back off the wall.
func test_under_a_roof_the_roll_is_louder_and_a_knock_comes_back_off_the_wall() -> void:
	var s := _sound(FILES[0])
	var v := float(s.full_mps)
	var hall := float(s.roll.hall_db)
	assert_between(hall, 0.5, 4.0, "louder, not another train")
	assert_almost_eq(float(RideSound.levels(v, s, 1.0).roll[0]), float(RideSound.levels(v, s).roll[0]) + hall, 1e-5)
	assert_almost_eq(float(RideSound.levels(v, s, 0.5).roll[0]), float(RideSound.levels(v, s).roll[0]) + hall * 0.5, 1e-5, "by how far in the listener is")
	assert_almost_eq(float(RideSound.levels(v, s, 1.0).wind[0]), float(RideSound.levels(v, s).wind[0]), 1e-5, "the wind has no hall of its own")
	assert_eq(float(RideSound.levels(0.0, s, 1.0).roll[0]), RideSound.SILENT, "a train at a stand is silent under a roof too")
	assert_almost_eq(float(RideSound.levels(v, s, 1.0).roll[1]), float(RideSound.levels(v, s).roll[1]), 1e-6, "its pitch is the speed's")
	# with the echo the whole is still under a spoken line by a decibel or more for the seconds it lasts
	var loud := 0.0
	for key: String in RideSound.LOOPS:
		loud += db_to_linear(LEVEL + float(RideSound.levels(v, s, 1.0)[key][0])) ** 2
	assert_lt(linear_to_db(sqrt(loud)), SPOKEN - 1.0, "the loops under a roof (%.1f LUFS)" % linear_to_db(sqrt(loud)))
	assert_between(float(s.knock.echo_s), 0.03, 0.15, "an echo off a wall a few metres away, not a second knock")
	assert_lt(float(s.knock.echo_db), -3.0)
	var line := _express()
	var joint := float(line.cfg.feel.rattle.joint_m)
	var sound: RideSound = add_child_autofree(RideSound.new())
	sound.setup(s, joint, PackedVector3Array())
	_run(sound, line, 60.0, v, true)
	assert_gt(int(sound.heard.knocks), 20)
	assert_eq(int(sound.heard.echoes), 0, "none in the open")
	assert_almost_eq(float(sound.heard.roll), float(s.roll.db[1]), 1e-4)
	sound.rest(1.0)
	var open_knocks := int(sound.heard.knocks)
	sound.hall = 1.0
	_run(sound, line, 60.0, v, true)
	var knocks := int(sound.heard.knocks) - open_knocks
	assert_gt(knocks, 20)
	for i in 12:   # the last ones are still on their way back
		sound.step(sound.global_position, line.axles(), line._lead_axle(0, 1.0), 1.0, Vector3.RIGHT, sound._was_m, v, 1.0 / 60.0, sound.global_position, true)
	assert_eq(int(sound.heard.echoes), knocks, "every knock comes back once under the roof")
	assert_almost_eq(float(sound.heard.roll), float(s.roll.db[1]) + hall, 1e-4, "and the roll was at its level under a roof")
	# a train that stops under the roof takes no echo with it into the next run
	sound.hall = 1.0
	_run(sound, line, 13.0, v, true)
	sound.rest(0.1)
	assert_eq(sound._echoes.size(), 0)


func test_a_mast_goes_by_once_though_the_listener_is_not_steady_from_frame_to_frame() -> void:
	# found in a recorded ride: the camera stands at the tick on the frame after one and is drawn between two ticks
	# on the others, so a mast level with the rider was behind him, ahead of him and behind him again, and was
	# heard twice (118 masts on a round that passes 77)
	var line := _express()
	var s: Dictionary = line.cfg.sound
	var feet := PackedVector3Array([Vector3(40, 0, 2.3), Vector3(51, 0, 2.3), Vector3(62, 0, 2.3)])
	var sound: RideSound = add_child_autofree(RideSound.new())
	sound.setup(s, float(line.cfg.feel.rattle.joint_m), feet)
	_run(sound, line, 100.0, float(s.full_mps), true, 0.0, 0.25)
	assert_eq(int(sound.heard.masts), 3, "each once")
	assert_eq(Array(sound.passes), [1, 1, 1])
	# and a run whose frames do not all go forward keeps its count: no joint is knocked twice, no mast forgotten
	var knocks := int(sound.heard.knocks)
	var rows := line.axles()
	var lead := line._lead_axle(0, 1.0)
	for back: float in [0.2, 0.05, 0.3]:
		sound.step(Vector3(100.0, 1.5, 0), rows, lead, 1.0, Vector3.RIGHT, sound._was_m - back, float(s.full_mps), 1.0 / 60.0, Vector3(103.0, 2.6, 0.4), true)
	assert_eq(int(sound.heard.knocks), knocks, "a frame a hair behind the last one knocks nothing")
	assert_eq(int(sound.heard.masts), 3, "and brings no mast back")


func test_someone_on_the_ground_hears_the_train_go_by_but_no_masts() -> void:
	var line := _express()
	var s: Dictionary = line.cfg.sound
	var joint := float(line.cfg.feel.rattle.joint_m)
	var feet := PackedVector3Array([Vector3(40, 0, 2.3), Vector3(51, 0, 2.3)])
	var near: RideSound = add_child_autofree(RideSound.new())
	near.setup(s, joint, feet)
	_run(near, line, 100.0, float(s.full_mps), false, 12.0)
	assert_gt(int(near.heard.knocks), 20, "the joints, from beside the line")
	assert_eq(int(near.heard.masts), 0, "the masts' rush is for someone aboard")
	assert_true((near.loops.roll as AudioStreamPlayer3D).playing, "and the roll")
	_stand(line, 0.0)
	var far: RideSound = add_child_autofree(RideSound.new())
	far.setup(s, joint, feet)
	_run(far, line, 100.0, float(s.full_mps), false, float(s.knock.within_m) + 60.0)
	assert_eq(int(far.heard.knocks), 0, "nothing is played for a listener far from the line")


func test_a_slow_train_does_not_knock_or_rush() -> void:
	var line := _express()
	var s: Dictionary = line.cfg.sound
	var sound: RideSound = add_child_autofree(RideSound.new())
	sound.setup(s, float(line.cfg.feel.rattle.joint_m), PackedVector3Array([Vector3(20, 0, 2.3)]))
	_run(sound, line, 40.0, minf(float(s.knock.from_mps), float(s.mast.from_mps)) * 0.8, true)
	assert_eq(int(sound.heard.knocks), 0, "a train that creeps does not knock")
	assert_eq(int(sound.heard.masts), 0, "and no mast rushes by")
	assert_false((sound.loops.wind as AudioStreamPlayer3D).playing, "no wind yet")
