extends Node
## T-564: voice chat between three real games over the LAN transport: the host and two clients on 127.0.0.1. A tone
## stands in for the microphone, so it needs no device and no window. Checks that a client's voice reaches the host and
## the other client, that the key, a mute, Off and the public-lobby rule each stop it, and what one talker costs.
## Prints RESULT PASS / FAIL. Usage: godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_voice_chat.tscn

const SCENE: String = "res://gravelight/tools_src/smoke_voice_chat.tscn"
const WALL_S: float = 75.0

var _role: String = "host"
var _port: int = 0
var _pids: Array[int] = []
var _fails: PackedStringArray = []
var _reports: Dictionary = {}
var _t: float = 0.0


func _ready() -> void:
	if name != "VoiceSmoke":
		var d: Node = (load("res://gravelight/tools_src/smoke_voice_chat.gd") as GDScript).new() as Node
		d.name = "VoiceSmoke"
		get_tree().root.add_child.call_deferred(d)
		queue_free.call_deferred()
		set_process(false)
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			_role = a.get_slice("=", 1)
		elif a.begins_with("--port="):
			_port = int(a.get_slice("=", 1))
	GLSettings.path = "user://_qa_voice_%s.cfg" % _role
	GLSettings.values.merge({"voice_chat": "push", "voice_public": false}, true)
	GLSettings.apply_bindings()
	var last: Array = [Time.get_ticks_usec()]
	VoiceChat.mic_rate = 48000.0
	VoiceChat.mic_source = func() -> PackedVector2Array:
		var now: int = Time.get_ticks_usec()
		var n: int = mini(9600, (now - int(last[0])) * 48 / 1000)
		last[0] = now
		var out: PackedVector2Array = []
		for i: int in n:
			out.append(Vector2.ONE * sin(i * 0.06) * 0.5)
		return out
	if _role == "host":
		_host()
	else:
		Net.my_name = _role
		Net.join_game("127.0.0.1", _port)


func _process(delta: float) -> void:
	_t += delta
	if _t > WALL_S:
		if _role == "host":
			_fails.append("timed out")
			_finish()
		else:
			get_tree().quit(1)
	elif _role != "host" and _t > 20.0 and not Net.is_online():
		get_tree().quit(1)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _host() -> void:
	_port = 25900 + OS.get_process_id() % 900
	if Net.host_game(_port, "127.0.0.1") != OK:
		_fails.append("couldn't host")
		_finish()
		return
	for who: String in ["Ann", "Bo"]:
		_pids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path",
			ProjectSettings.globalize_path("res://"), SCENE, "--", "--role=%s" % who, "--port=%d" % _port]))
	while Net.human_pids().size() < 3 or VoiceChat._masks.size() < 2:
		await _wait(0.2)
	await _wait(0.5)
	var talker: int = 2
	var other: int = 3
	await _step("the key is up", talker, other, {}, {}, false, false, false)
	await _step("a client talks", talker, other, {}, {}, true, true, true)
	await _step("the other client muted them", talker, other, {}, {"mute": talker}, true, true, false)
	await _step("unmuted again", talker, other, {}, {"unmute": talker}, true, true, true)
	await _step("the other client is Off", talker, other, {}, {"set": ["voice_chat", "off"]}, true, true, false)
	await _step("the talker is Off", talker, other, {"set": ["voice_chat", "off"]}, {"set": ["voice_chat", "push"]}, true, false, false)
	await _step("back on", talker, other, {"set": ["voice_chat", "push"]}, {}, true, true, true)
	Net.share_lobby({"is_public": true})
	await _step("a public lobby of strangers", talker, other, {}, {}, true, false, false)
	await _step("only the talker allows everyone", talker, other, {"set": ["voice_public", true]}, {}, true, false, false)
	GLSettings.set_value("voice_public", true)
	await _step("everyone allows it", talker, other, {}, {"set": ["voice_public", true]}, true, true, true)
	_finish()


## One situation: both clients set up, the talker talks for a second, and both listeners count what they heard.
func _step(what: String, talker: int, other: int, talker_do: Dictionary, other_do: Dictionary, key: bool, host_hears: bool, other_hears: bool) -> void:
	_do.rpc_id(Net.peer_of(talker), talker_do)
	_do.rpc_id(Net.peer_of(other), other_do)
	await _wait(0.5)
	var host0: int = _heard(talker)
	_reports.clear()
	_count.rpc_id(Net.peer_of(other), talker)
	await _wait(0.2)
	var other0: int = int(_reports.get(other, -1))
	_talk.rpc_id(Net.peer_of(talker), key)
	await _wait(1.0)
	_talk.rpc_id(Net.peer_of(talker), false)
	await _wait(0.4)
	_count.rpc_id(Net.peer_of(other), talker)
	await _wait(0.2)
	var host_n: int = _heard(talker) - host0
	var other_n: int = int(_reports.get(other, -1)) - other0
	var ok: bool = (host_n >= 12 if host_hears else host_n == 0) and (other_n >= 12 if other_hears else other_n == 0)
	print("[voice] %s: the host heard %d packets, the other client %d%s" % [what, host_n, other_n, "" if ok else "   <- WRONG"])
	if not ok:
		_fails.append(what)


func _heard(pid: int) -> int:
	return (VoiceChat._speakers[pid] as VoiceSpeaker).heard if VoiceChat._speakers.has(pid) else 0


@rpc("authority", "call_remote", "reliable")
func _do(d: Dictionary) -> void:
	if d.has("mute"):
		VoiceChat.set_muted(int(d["mute"]), true)
	if d.has("unmute"):
		VoiceChat.set_muted(int(d["unmute"]), false)
	if d.has("set"):
		GLSettings.set_value(str((d["set"] as Array)[0]), (d["set"] as Array)[1])


@rpc("authority", "call_remote", "reliable")
func _talk(on: bool) -> void:
	if on:
		Input.action_press(VoiceChat.ACTION)
	else:
		Input.action_release(VoiceChat.ACTION)


@rpc("authority", "call_remote", "reliable")
func _count(pid: int) -> void:
	_report.rpc_id(1, _heard(pid))


@rpc("any_peer", "call_remote", "reliable")
func _report(n: int) -> void:
	_reports[Net.pid_of_peer(multiplayer.get_remote_sender_id())] = n


func _finish() -> void:
	set_process(false)
	print("[voice] RESULT: %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	Net.leave("")
	await _wait(1.0)
	for p: int in _pids:
		if OS.is_process_running(p):
			OS.kill(p)   # (the two this smoke started)
	get_tree().quit(0 if _fails.is_empty() else 1)
