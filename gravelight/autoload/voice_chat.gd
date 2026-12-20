extends Node
## T-564: voice chat for co-op, in the lobby and in the match, over LAN and online alike.
##
## The microphone (AudioServer's input frames) is brought down to 16 kHz, cut into 40 ms packets (VoiceCodec) and sent
## to the host, which relays each one to the players the speaker talks to and who want that voice (_rpc_listen: two
## sets of pids). So Off, a mute, a block and the public-lobby rule all stop the sound at the host, not only at the ear.
##
## What the player is promised (docs/ONLINE.md, Voice chat):
##   - nothing is sent unless the talk key is held (Push to talk) or the player picked Open mic
##   - the microphone is not opened before the first press, and is closed on leaving the lobby or the match
##   - in a public lobby it works with friends only, until the player allows everyone (voice_public)
##   - nothing is recorded or stored, and no voice goes through the lobby service

signal changed                     # who is talking, who is muted, my own mute
signal test_changed(text: String)  # the microphone test's status line

const BUS: StringName = &"VoiceChat"
const ACTION: StringName = &"voice_talk"
const MODES: PackedStringArray = ["push", "open", "off"]
const MODE_NAMES: PackedStringArray = ["Push to talk", "Open mic", "Off"]

## Tests and the smoke: called instead of the microphone, returns the frames that came in since the last call.
var mic_source: Callable = Callable()
var mic_rate: float = 0.0          # the rate of mic_source (0: the driver's)
var mic_open: bool = false
var mic_failed: bool = false
var self_muted: bool = false       # Open mic: the talk key mutes and unmutes
var sent: int = 0                  # packets this peer has sent

var _cfg: Dictionary = {}
var _rate: int = 16000
var _frame: int = 640
var _speakers: Dictionary = {}     # pid -> VoiceSpeaker (0: the microphone test)
var _talk_until: Dictionary = {}   # pid -> msec
var _muted: Dictionary = {}        # "pid|name" -> true, until the game closes
var _masks: Dictionary = {}        # host: peer -> [the pids it wants to hear, the pids it talks to], a bit each
var _tokens: Dictionary = {}       # host: peer -> [packets left, msec]
var _told: Array = []              # client: what the host was last told
var _mask: int = 0                 # the pids I want to hear
var _speak: int = 0                # the pids I talk to
var _dirty: bool = true
var _was_online: bool = false
var _sending: bool = false
var _gate_until: int = 0
var _lead: Array[PackedFloat32Array] = []
var _resampler: VoiceCodec.Resampler = null
var _codec_state: PackedInt32Array = [0, 0]
var _seq: int = 0
var _test: Dictionary = {}         # the running microphone test: {phase, packets, next, peak, until}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg = GLData.table("voice_chat")
	_rate = int(_cfg.get("rate_hz", 16000))
	_frame = int(_cfg.get("frame_samples", 640))
	var idx: int = AudioServer.get_bus_index(BUS)
	if idx >= 0 and AudioServer.get_bus_effect_count(idx) == 0:
		var lim: AudioEffectHardLimiter = AudioEffectHardLimiter.new()   # a shout into the microphone stays bearable
		lim.ceiling_db = float(_cfg.get("limiter_ceiling_db", -3.0))
		AudioServer.add_bus_effect(idx, lim)
	Net.roster_changed.connect(_mark_dirty)
	Net.joined.connect(func() -> void:
		_told = []
		_dirty = true)
	Friends.friends_changed.connect(_mark_dirty)
	var hud: VoiceHud = VoiceHud.new()
	hud.name = "VoiceHud"
	add_child(hud)


func _exit_tree() -> void:
	_reset()


func _mark_dirty() -> void:
	_dirty = true


## A voice_* setting changed (GLSettings.set_value).
func refresh() -> void:
	_dirty = true
	mic_failed = false
	var device: String = str(GLSettings.values.get("voice_device", "Default"))
	if AudioServer.input_device != device and AudioServer.get_input_device_list().has(device):
		AudioServer.input_device = device
	_sync_listen()
	changed.emit()


# ================================================================== who hears whom

static func mode() -> String:
	var m: String = str(GLSettings.values.get("voice_chat", "push"))
	return m if MODES.has(m) else "push"


## Voice chat is on for this player and they are in a lobby or a match.
static func allowed() -> bool:
	return Net.is_online() and mode() != "off"


## Only friends talk to each other here: a public lobby, and this player has not allowed everyone.
static func friends_only() -> bool:
	return in_public_lobby() and not bool(GLSettings.values.get("voice_public", false))


static func in_public_lobby() -> bool:
	return bool(Net.lobby.get("is_public", false))


static func is_other_human(pid: int) -> bool:
	return Net.roster.has(pid) and pid != Net.local_player_id() and not Net.is_bot_pid(pid)


func _who(pid: int) -> String:
	return "%d|%s" % [pid, Net.player_name(pid)]   # the name too: someone else may get the seat


func is_muted(pid: int) -> bool:
	return _muted.has(_who(pid))


func set_muted(pid: int, on: bool) -> void:
	if on:
		_muted[_who(pid)] = true
	else:
		_muted.erase(_who(pid))
	_dirty = true
	_sync_listen()
	changed.emit()


## "friend", "blocked" or whatever else the Friends list says about the player in this seat.
static func relation(pid: int) -> String:
	var code: String = str(Net.identity(pid).get("friend_code", ""))
	return Friends.relation(code) if code != "" else ""


## Pure: may these two talk at all? (A mute is one-way and comes on top.)
static func may_talk(rel: String, only_friends: bool) -> bool:
	return rel != "blocked" and (rel == "friend" or not only_friends)


func talks_to(pid: int) -> bool:
	return allowed() and is_other_human(pid) and may_talk(relation(pid), friends_only())


func hears(pid: int) -> bool:
	return talks_to(pid) and not is_muted(pid)


func talking(pid: int) -> bool:
	return int(_talk_until.get(pid, 0)) > Time.get_ticks_msec()


func talkers() -> Array[int]:
	var out: Array[int] = []
	for pid: Variant in _talk_until.keys():
		if talking(int(pid)):
			out.append(int(pid))
	out.sort()
	return out


## One line for the lobby and the pause menu: how to talk, or why voice is off.
func hint() -> String:
	if mode() == "off":
		return "Voice chat is off. Turn it on in Settings > Audio."
	if friends_only() and _speak == 0:
		return "Public lobby: voice chat works with your friends only. Allow everyone in Settings > Audio."
	if mic_failed:
		return "No microphone found. You can still hear your squad."
	var key: String = GLSettings.action_label(ACTION)
	if key in ["-", "?"]:
		return "Voice chat: bind a talk button in Settings > Controls, or pick Open mic in Settings > Audio."
	if mode() == "open":
		return "Voice chat: your mic is open. Press [%s] to %s." % [key, "unmute" if self_muted else "mute yourself"]
	return "Voice chat: hold [%s] to talk." % key


# ================================================================== every frame

func _process(_delta: float) -> void:
	var online: bool = Net.is_online() and Net.roster.has(Net.local_player_id())
	if not online and _test.is_empty():
		if _was_online or mic_open:
			_reset()
		return
	_was_online = online
	if online and _dirty:
		_sync_listen()
	if _test.is_empty():
		_run_mic()
	else:
		_run_test()
	_expire()


## Works out whose voice this player wants and tells the host when it changed.
func _sync_listen() -> void:
	_dirty = false
	if not Net.is_online() or not Net.roster.has(Net.local_player_id()):
		return
	var spoke: int = _speak
	_mask = 0
	_speak = 0
	for pid: int in Net.human_pids():
		if pid < 32 and talks_to(pid):
			_speak |= 1 << pid
			if not is_muted(pid):
				_mask |= 1 << pid
	for pid2: Variant in _speakers.keys():
		if int(pid2) != 0 and not _mask & (1 << int(pid2)):
			(_speakers[pid2] as VoiceSpeaker).hush()
			_talk_until.erase(pid2)
	if Net.is_client() and [_mask, _speak] != _told:
		if multiplayer.get_peers().has(1):
			_told = [_mask, _speak]
			_rpc_listen.rpc_id(1, _mask, _speak)
		else:
			_dirty = true   # not connected to the host yet: try again on the next frame
	if _speak == 0 and _test.is_empty():
		_close_mic()
	if spoke != _speak:
		changed.emit()
	if Net.is_host():
		for peer: Variant in _masks.keys():
			if Net.pid_of_peer(int(peer)) == 0:
				_masks.erase(peer)
				_tokens.erase(peer)


func _expire() -> void:
	var now: int = Time.get_ticks_msec()
	for pid: Variant in _talk_until.keys():
		if int(_talk_until[pid]) <= now:
			_talk_until.erase(pid)
			changed.emit()
	for s: Variant in _speakers.values():
		(s as VoiceSpeaker).rest()


func _reset() -> void:
	_was_online = false
	_close_mic()
	for s: Variant in _speakers.values():
		(s as VoiceSpeaker).queue_free()
	_speakers.clear()
	_talk_until.clear()
	_masks.clear()
	_tokens.clear()
	_told = []
	_mask = 0
	_speak = 0
	_dirty = true
	self_muted = false
	changed.emit()


# ================================================================== the microphone

func _typing() -> bool:
	var f: Control = get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func _unhandled_input(event: InputEvent) -> void:
	if mode() == "open" and allowed() and InputMap.has_action(ACTION) and event.is_action_pressed(ACTION) and not _typing():
		self_muted = not self_muted
		changed.emit()


func _wants_to_talk() -> bool:
	if not allowed() or _speak == 0:   # (nobody there to hear it: the microphone stays shut)
		return false
	if mode() == "open":
		return not self_muted
	return InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION) and not _typing()


func _run_mic() -> void:
	var want: bool = _wants_to_talk()
	if want and not mic_open and not mic_failed:
		_open_mic()
	if not mic_open:
		return
	var came: PackedVector2Array = _mic_frames()
	if not want:
		if _sending or not _lead.is_empty():
			_hush_mic()   # what was said before the key went down is never sent
		return
	_resampler.push(came, float(GLSettings.values.get("voice_mic_gain", 1.0)))
	var samples: PackedFloat32Array = _resampler.pull(_frame)
	while not samples.is_empty():
		_spoken(samples)
		samples = _resampler.pull(_frame)


## 40 ms of the player's own voice: straight out on push to talk, through the gate on open mic.
func _spoken(samples: PackedFloat32Array) -> void:
	if mode() == "open":
		var om: Dictionary = _cfg.get("open_mic", {})
		var now: int = Time.get_ticks_msec()
		if VoiceCodec.level_db(samples) >= gate_db():
			_gate_until = now + int(om.get("hold_ms", 400))
		if now > _gate_until:
			_sending = false
			_lead.append(samples)
			if _lead.size() > int(om.get("lead_frames", 2)):
				_lead.pop_front()
			return
		for before: PackedFloat32Array in _lead:   # the start of the word that opened the gate
			_send(before)
		_lead.clear()
	_send(samples)


## How loud a sound has to be to open the gate (the sensitivity setting, 0..1).
func gate_db() -> float:
	var om: Dictionary = _cfg.get("open_mic", {})
	return lerpf(float(om.get("least_db", -20.0)), float(om.get("most_db", -60.0)), clampf(float(GLSettings.values.get("voice_sensitivity", 0.5)), 0.0, 1.0))


func _pack(samples: PackedFloat32Array) -> PackedByteArray:
	var packet: PackedByteArray = VoiceCodec.encode(samples, _seq, _codec_state)
	_seq = (_seq + 1) & 0xFFFF
	return packet


func _send(samples: PackedFloat32Array) -> void:
	_sending = true
	var packet: PackedByteArray = _pack(samples)
	sent += 1
	if Net.is_host():
		_relay(1, packet)
	elif multiplayer.get_peers().has(1):
		_rpc_up.rpc_id(1, packet)
	_mark_talking(Net.local_player_id())


func _mark_talking(pid: int) -> void:
	var fresh: bool = not talking(pid)
	_talk_until[pid] = Time.get_ticks_msec() + int(_cfg.get("talk_mark_ms", 260))
	if fresh:
		changed.emit()


func _hush_mic() -> void:
	_sending = false
	_lead.clear()
	_codec_state = [0, 0]
	if _resampler != null:
		_resampler.reset()


func _mic_frames() -> PackedVector2Array:
	if mic_source.is_valid():
		return mic_source.call()
	var n: int = AudioServer.get_input_frames_available()
	return AudioServer.get_input_frames(n) if n > 0 else PackedVector2Array()


func _open_mic() -> void:
	if not mic_source.is_valid() and AudioServer.set_input_device_active(true) != OK:
		mic_failed = true
		changed.emit()
		return
	mic_open = true
	mic_failed = false
	_resampler = VoiceCodec.Resampler.new(mic_rate if mic_rate > 0.0 else AudioServer.get_input_mix_rate(), _rate)
	_hush_mic()
	_mic_frames()   # whatever an earlier session left in the buffer


func _close_mic() -> void:
	if not mic_open:
		return
	mic_open = false
	_hush_mic()
	if not mic_source.is_valid():
		AudioServer.set_input_device_active(false)


# ================================================================== the microphone test (Settings > Audio)

## Records a few seconds and plays them back the way the squad hears them. Nothing is sent.
func start_test() -> void:
	if not _test.is_empty():
		return
	mic_failed = false
	if not mic_open:
		_open_mic()
	if not mic_open:
		test_changed.emit("No microphone found. Plug one in or pick another above.")
		return
	_hush_mic()
	_test = {"phase": "record", "packets": [], "next": 0, "peak": -80.0,
		"until": Time.get_ticks_msec() + int(float(_cfg.get("test_seconds", 4.0)) * 1000.0)}
	test_changed.emit("Say something now...")


func stop_test() -> void:
	if _test.is_empty():
		return
	_test = {}
	if _speakers.has(0):
		(_speakers[0] as VoiceSpeaker).hush()
	if _speak == 0 or mode() == "push":
		_close_mic()


func _run_test() -> void:
	var packets: Array = _test["packets"]
	if _test["phase"] == "record":
		_resampler.push(_mic_frames(), float(GLSettings.values.get("voice_mic_gain", 1.0)))
		var samples: PackedFloat32Array = _resampler.pull(_frame)
		while not samples.is_empty():
			_test["peak"] = maxf(float(_test["peak"]), VoiceCodec.level_db(samples))
			packets.append(_pack(samples))
			samples = _resampler.pull(_frame)
		if Time.get_ticks_msec() < int(_test["until"]):
			return
		if packets.is_empty() or float(_test["peak"]) < -55.0:
			stop_test()
			test_changed.emit("We heard nothing. Check the microphone and its level above, and that your system lets the game use it.")
			return
		_test["phase"] = "play"
		test_changed.emit("This is how your squad hears you...")
	var s: VoiceSpeaker = _speaker(0)
	while int(_test["next"]) < packets.size() and s.queued() < _frame * 4:
		s.push(packets[int(_test["next"])])
		_test["next"] = int(_test["next"]) + 1
	if int(_test["next"]) >= packets.size() and s.queued() < _frame / 4:
		stop_test()
		test_changed.emit("Done. Too quiet or too loud? Change the microphone level.")


# ================================================================== the network

## A client tells the host whose voice it wants and who may hear it (bit 1 << pid). Nothing is relayed to or from a
## peer that never said.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_listen(hear: int, speak: int) -> void:
	var peer: int = multiplayer.get_remote_sender_id()
	if Net.is_host() and Net.pid_of_peer(peer) != 0:
		_masks[peer] = [hear, speak]


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_up(packet: PackedByteArray) -> void:
	if not Net.is_host():
		return
	var peer: int = multiplayer.get_remote_sender_id()
	var pid: int = Net.pid_of_peer(peer)
	if pid == 0 or not VoiceCodec.valid(packet, _frame) or not _within_rate(peer, Time.get_ticks_msec()):
		return
	_relay(pid, packet)
	if _speaks_to(pid) & (1 << 1):
		_hear(pid, packet)


@rpc("authority", "call_remote", "unreliable")
func _rpc_down(pid: int, packet: PackedByteArray) -> void:
	if Net.is_client() and VoiceCodec.valid(packet, _frame):
		_hear(pid, packet)


## Host: the pids a player talks to.
func _speaks_to(pid: int) -> int:
	return _speak if pid == 1 else int((_masks.get(Net.peer_of(pid), [0, 0]) as Array)[1])


## Host: the peers that get `pid`'s voice: they want it, and the speaker talks to them.
func listeners(pid: int) -> Array[int]:
	var out: Array[int] = []
	for other: int in Net.human_pids():
		var peer: int = Net.peer_of(other)
		if other != pid and peer > 1 and pid < 32 and int((_masks.get(peer, [0, 0]) as Array)[0]) & (1 << pid) and _speaks_to(pid) & (1 << other):
			out.append(peer)
	return out


func _relay(pid: int, packet: PackedByteArray) -> void:
	var here: PackedInt32Array = multiplayer.get_peers()
	for peer: int in listeners(pid):
		if here.has(peer):
			_rpc_down.rpc_id(peer, pid, packet)


## Host: a tampered game cannot use the relay to flood the others.
func _within_rate(peer: int, now: int) -> bool:
	var h: Dictionary = _cfg.get("host", {})
	var burst: float = float(h.get("burst", 20.0))
	var t: Array = _tokens.get(peer, [burst, now])
	var left: float = minf(burst, float(t[0]) + (now - int(t[1])) / 1000.0 * float(h.get("packets_per_s", 30.0)))
	var ok: bool = left >= 1.0
	_tokens[peer] = [left - 1.0 if ok else left, now]
	return ok


func _hear(pid: int, packet: PackedByteArray) -> void:
	if pid >= 32 or not _mask & (1 << pid):
		return
	if _speaker(pid).push(packet):
		_mark_talking(pid)


func _speaker(pid: int) -> VoiceSpeaker:
	if not _speakers.has(pid):
		var s: VoiceSpeaker = VoiceSpeaker.new()
		s.name = "Voice%d" % pid
		s.setup(_cfg, BUS)
		add_child(s)
		_speakers[pid] = s
	return _speakers[pid]
