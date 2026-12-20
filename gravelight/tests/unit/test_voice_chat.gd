extends GutTest
## T-564: voice chat. The packet format, the rules for who hears whom, the host's relay limits and the settings rows.

const FRAME: int = 640

var _roster: Dictionary = {}
var _lobby: Dictionary = {}
var _values: Dictionary = {}
var _blocked: Array = []
var _friends: Array = []
var _peer_pid: Dictionary = {}


func before_all() -> void:
	GLSettings.apply_bindings()   # (the bindings exist only in Gravelight mode, T-024)


func before_each() -> void:
	_roster = Net.roster
	_lobby = Net.lobby
	_peer_pid = Net._peer_pid
	_blocked = Friends.blocked
	_friends = Friends.friends
	_values = GLSettings.values.duplicate(true)
	GLSettings.values.merge({"voice_chat": "push", "voice_public": false}, true)
	Net.mode = Net.Mode.HOST
	Net.local_pid = 1
	Net.lobby = {}
	Net.roster = {1: {"peer": 1, "name": "Host"}, 2: {"peer": 22, "name": "Ann", "identity": {"friend_code": "BCDFGHJKM"}},
		3: {"peer": 33, "name": "Bo", "identity": {"friend_code": "NPQRSTVWX"}}, 4: {"peer": 0, "name": "Bot", "bot": true}}
	Net._peer_pid = {22: 2, 33: 3}
	VoiceChat._sync_listen()


func after_each() -> void:
	VoiceChat.mic_source = Callable()
	VoiceChat.mic_rate = 0.0
	Input.action_release(VoiceChat.ACTION)
	Net.mode = Net.Mode.OFFLINE
	Net.roster = _roster
	Net.lobby = _lobby
	Net._peer_pid = _peer_pid
	Friends.blocked = _blocked
	Friends.friends = _friends
	GLSettings.values = _values
	VoiceChat._muted.clear()
	VoiceChat._reset()


func _tone(samples: int, rate: float, hz: float = 440.0, amp: float = 0.5) -> PackedVector2Array:
	var out: PackedVector2Array = []
	for i: int in samples:
		out.append(Vector2.ONE * sin(TAU * hz * i / rate) * amp)
	return out


func _mono(frames: PackedVector2Array) -> PackedFloat32Array:
	var out: PackedFloat32Array = []
	for f: Vector2 in frames:
		out.append(f.x)
	return out


# ------------------------------------------------------------------ the format

func test_a_voice_survives_the_round_trip() -> void:
	var src: PackedFloat32Array = _mono(_tone(FRAME * 3, 16000.0))
	var state: PackedInt32Array = [0, 0]
	var err: float = 0.0
	var power: float = 0.0
	for p: int in 3:
		var part: PackedFloat32Array = src.slice(p * FRAME, (p + 1) * FRAME)
		var packet: PackedByteArray = VoiceCodec.encode(part, 65535 + p, state)
		assert_true(VoiceCodec.valid(packet, FRAME))
		assert_eq(packet.size(), 326)
		assert_eq(VoiceCodec.seq_of(packet), (65535 + p) & 0xFFFF)
		if p == 0:
			continue   # (the first packet climbs from silence)
		var back: PackedVector2Array = VoiceCodec.decode(packet)   # alone: no packet needs the one before it
		for i: int in FRAME:
			err += pow(back[i].x - part[i], 2.0)
			power += part[i] * part[i]
	assert_gt(10.0 * log(power / err) / log(10.0), 20.0, "signal to noise in dB")


func test_junk_from_the_network_is_refused() -> void:
	var good: PackedByteArray = VoiceCodec.encode(_mono(_tone(FRAME, 16000.0)), 1, [0, 0])
	assert_false(VoiceCodec.valid(PackedByteArray(), FRAME))
	assert_false(VoiceCodec.valid(good.slice(0, 325), FRAME), "short")
	var bad: PackedByteArray = good.duplicate()
	bad[5] = 89
	assert_false(VoiceCodec.valid(bad, FRAME), "a step index past the table")
	bad = good.duplicate()
	bad[0] = 0
	assert_false(VoiceCodec.valid(bad, FRAME), "another version")


func test_sequence_numbers_wrap() -> void:
	assert_eq(VoiceCodec.seq_ahead(5, 4), 1)
	assert_eq(VoiceCodec.seq_ahead(0, 65535), 1)
	assert_eq(VoiceCodec.seq_ahead(65535, 0), -1)


func test_the_resampler_keeps_pitch_and_level() -> void:
	for rate: float in [48000.0, 44100.0, 16000.0, 8000.0]:
		var r: VoiceCodec.Resampler = VoiceCodec.Resampler.new(rate, 16000.0)
		var src: PackedVector2Array = _tone(int(rate), rate)
		var out: PackedFloat32Array = []
		for c: int in range(0, src.size(), 777):   # (uneven chunks, the way a driver hands them over)
			r.push(src.slice(c, c + 777), 1.0)
			var got: PackedFloat32Array = r.pull(FRAME)
			while not got.is_empty():
				out.append_array(got)
				got = r.pull(FRAME)
		assert_between(out.size(), 14500, 16000, "%d Hz: a second in, about a second out" % int(rate))
		var ups: int = 0
		for i: int in range(1, out.size()):
			if out[i - 1] < 0.0 and out[i] >= 0.0:
				ups += 1
		assert_almost_eq(float(ups) / out.size() * 16000.0, 440.0, 4.0, "%d Hz: the pitch" % int(rate))
		assert_almost_eq(VoiceCodec.level_db(out), -9.0, 0.7, "%d Hz: the level" % int(rate))


# ------------------------------------------------------------------ who hears whom

func test_a_private_lobby_talks_freely_and_bots_never_count() -> void:
	assert_true(VoiceChat.hears(2))
	assert_true(VoiceChat.hears(3))
	assert_false(VoiceChat.hears(1), "not myself")
	assert_false(VoiceChat.hears(4), "not a bot")


func test_a_public_lobby_is_friends_only_until_allowed() -> void:
	Net.lobby = {"is_public": true}
	assert_false(VoiceChat.talks_to(2))
	Friends.friends = [{"code": "BCDFGHJKM", "name": "Ann", "card": {}}]
	assert_true(VoiceChat.talks_to(2), "a friend")
	assert_false(VoiceChat.talks_to(3), "a stranger")
	GLSettings.values["voice_public"] = true
	assert_true(VoiceChat.talks_to(3), "everyone, once allowed")


func test_a_block_is_both_ways_and_a_mute_is_one_way() -> void:
	Friends.blocked = [{"code": "BCDFGHJKM", "name": "Ann", "card": {}}]
	assert_false(VoiceChat.talks_to(2))
	assert_false(VoiceChat.hears(2))
	VoiceChat.set_muted(3, true)
	assert_true(VoiceChat.talks_to(3), "they still hear me")
	assert_false(VoiceChat.hears(3))
	Net.roster[3]["name"] = "Cy"
	assert_true(VoiceChat.hears(3), "a new player in that seat is not muted")


func test_off_is_off() -> void:
	GLSettings.values["voice_chat"] = "off"
	assert_false(VoiceChat.talks_to(2))
	VoiceChat._sync_listen()
	assert_eq(VoiceChat._mask | VoiceChat._speak, 0)


func test_the_host_relays_only_where_both_agree() -> void:
	VoiceChat._masks = {}
	assert_eq(VoiceChat.listeners(2), [] as Array[int], "nobody has asked yet")
	VoiceChat._masks = {22: [0b1010, 0b1010], 33: [0b0110, 0b0110]}   # 2 and 3 want and talk to everyone
	assert_eq(VoiceChat.listeners(2), [33] as Array[int])
	assert_eq(VoiceChat.listeners(1), [22, 33] as Array[int])
	VoiceChat._masks[33] = [0b0010, 0b0110]   # 3 muted 2
	assert_eq(VoiceChat.listeners(2), [] as Array[int])
	assert_eq(VoiceChat.listeners(3), [22] as Array[int], "2 still hears 3")
	VoiceChat._masks[33] = [0b0110, 0b0010]   # 3 talks to the host only
	assert_eq(VoiceChat.listeners(3), [] as Array[int])


func test_the_host_stops_a_flood() -> void:
	VoiceChat._tokens = {}
	var ok: int = 0
	for i: int in 200:
		ok += int(VoiceChat._within_rate(22, 1000))
	assert_eq(ok, 20, "the burst")
	ok = 0
	for i: int in 250:   # ten seconds of normal speech
		ok += int(VoiceChat._within_rate(33, 1000 + i * 40))
	assert_eq(ok, 250)


# ------------------------------------------------------------------ the microphone

func _speak_for(ms: int) -> int:
	var before: int = VoiceChat.sent
	var until: int = Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	return VoiceChat.sent - before


func _feed(amp: float) -> void:
	var last: Array = [Time.get_ticks_usec()]
	VoiceChat.mic_rate = 16000.0
	VoiceChat.mic_source = func() -> PackedVector2Array:
		var now: int = Time.get_ticks_usec()
		var n: int = (now - int(last[0])) * 16 / 1000
		last[0] = int(last[0]) + n * 1000 / 16
		return _tone(n, 16000.0, 440.0, amp)


func test_push_to_talk_sends_only_while_held() -> void:
	_feed(0.5)
	assert_eq(await _speak_for(200), 0, "nothing before the key")
	assert_false(VoiceChat.mic_open, "the microphone is not even open")
	Input.action_press(VoiceChat.ACTION)
	assert_gt(await _speak_for(400), 5)
	assert_true(VoiceChat.talking(1), "my own mark shows")
	Input.action_release(VoiceChat.ACTION)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(await _speak_for(200), 0, "nothing after it")


func test_no_listener_keeps_the_microphone_shut() -> void:
	_feed(0.5)
	Net.lobby = {"is_public": true}
	VoiceChat._sync_listen()
	Input.action_press(VoiceChat.ACTION)
	assert_eq(await _speak_for(200), 0)
	assert_false(VoiceChat.mic_open)


func test_open_mic_sends_speech_and_not_the_room() -> void:
	GLSettings.values["voice_chat"] = "open"
	_feed(0.002)
	assert_eq(await _speak_for(250), 0, "a quiet room")
	_feed(0.5)
	assert_gt(await _speak_for(400), 5, "speech")
	VoiceChat.self_muted = true
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(await _speak_for(200), 0, "muted")


## Settings > Audio > Test my microphone, from the main menu (no lobby): it records, plays back and shuts the microphone.
func test_the_microphone_test_plays_you_back_and_sends_nothing() -> void:
	Net.mode = Net.Mode.OFFLINE
	var says: Array = []
	var note: Callable = func(t: String) -> void: says.append(t)
	VoiceChat.test_changed.connect(note)
	var seconds: Variant = VoiceChat._cfg["test_seconds"]
	VoiceChat._cfg["test_seconds"] = 0.5
	_feed(0.5)
	VoiceChat.start_test()
	assert_eq(await _speak_for(1600), 0, "nothing is sent")
	assert_eq(says.size(), 3, str(says))
	assert_string_contains(str(says[-1]), "Done")
	assert_false(VoiceChat.mic_open)
	says.clear()
	_feed(0.0)
	VoiceChat.start_test()
	await _speak_for(800)
	assert_string_contains(str(says[-1]), "heard nothing")
	assert_false(VoiceChat.mic_open)
	VoiceChat._cfg["test_seconds"] = seconds
	VoiceChat.test_changed.disconnect(note)


# ------------------------------------------------------------------ playing it

func test_the_speaker_drops_old_packets_and_a_backlog() -> void:
	var s: VoiceSpeaker = VoiceSpeaker.new()
	s.setup(GLData.table("voice_chat"), &"Master")
	add_child_autofree(s)
	var state: PackedInt32Array = [0, 0]
	var packets: Array = []
	for i: int in 30:
		packets.append(VoiceCodec.encode(_mono(_tone(FRAME, 16000.0)), i, state))
	assert_true(s.push(packets[1]))
	assert_false(s.push(packets[1]), "twice")
	assert_false(s.push(packets[0]), "late")
	var played: int = 0
	for i2: int in range(2, 30):
		played += int(s.push(packets[i2]))
	assert_between(played, 4, 12, "a burst after a hitch is cut to a short delay")
	assert_gt(s.peak, 0.4)
	s.hush()


# ------------------------------------------------------------------ settings

func test_the_key_the_bus_and_the_tables_exist() -> void:
	assert_true(InputMap.has_action(VoiceChat.ACTION))
	assert_true(MenuSettings.ACTION_NAMES.has("voice_talk"))
	assert_gte(AudioServer.get_bus_index(VoiceChat.BUS), 0)
	assert_true(bool(ProjectSettings.get_setting("audio/driver/enable_input")))
	var inputs: Dictionary = GLData.table("input_defaults")
	for a: Variant in inputs.keys():
		if inputs[a] is Dictionary and str(a) != "voice_talk":
			assert_ne(str((inputs[a] as Dictionary).get("key", "")), str((inputs["voice_talk"] as Dictionary)["key"]), "%s shares the talk key" % a)


func test_the_pause_panel_lists_people_and_mutes_them() -> void:
	var p: VoicePanel = VoicePanel.new()
	add_child_autofree(p)
	var sw: CheckButton = p.find_child("Hear2", true, false) as CheckButton
	assert_not_null(sw)
	assert_null(p.find_child("Hear4", true, false), "no switch for a bot")
	sw.button_pressed = false
	assert_true(VoiceChat.is_muted(2))
