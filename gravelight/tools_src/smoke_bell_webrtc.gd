extends "res://gravelight/tools_src/smoke_bell_client_online.gd"
## The client rings the Chapel bell as smoke_bell_client_online does, but the way a real online match runs: a lobby
## (the mock lobby service and signaling relay standing in for Supabase), Lobbies.start() (so the host's start picks
## the joined One Front map itself, T-558) and WebRTC data channels in place of ENet.

var _code := ""
var _client_lobby_t := 0.0
var _client_ready := false


func _start_host() -> void:
	if _port <= 0:
		_port = randi_range(28100, 28900)
	if Lobbies.use_mock(_port, true) != OK:
		_fail("couldn't start the mock signal server on %d" % _port)
		_finish()
		return
	GameState.character_id = &"dutch"
	Lobbies.joined.connect(func(lobby: Dictionary) -> void:
		_code = str(lobby.get("code", ""))
		_log("lobby %s open (transport %s)" % [_code, "WebRTC" if Net.is_webrtc() else "ENet"])
		# BELL_RENDER=native (the owner's PC, a real GPU): the guest draws with the game's own renderer in a window kept
		# off the screen and silent, as the host does when it was started that way; the default is the headless guest.
		var head: PackedStringArray = ["--headless", "--audio-driver", "Dummy"]
		if OS.get_environment("BELL_RENDER") == "native":
			head = PackedStringArray(["--audio-driver", "Dummy", "--position", "-4000,-4000", "--resolution", "1280x720"])
		var args: PackedStringArray = head + PackedStringArray(["--path", ProjectSettings.globalize_path("res://"),
			(get_script() as Script).resource_path.get_basename() + ".tscn", "--", "--role=client", "--port=%d" % _port, "--code=%s" % _code])
		_child_pid = OS.create_process(OS.get_executable_path(), args)
		_log("client process %d" % _child_pid))
	Lobbies.failed.connect(func(reason: String) -> void:
		_fail("host lobby failed: " + reason)
		_finish())
	Lobbies.create("map00_crossroads", true, "Hosty", 2, _live)


func _start_client() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--code="):
			_code = a.get_slice("=", 1)
	GameState.character_id = &"peg"
	Lobbies.use_mock(_port, false)
	Lobbies.set_display_name("Clienta")
	Lobbies.failed.connect(func(reason: String) -> void:
		_fail("lobby failed in '%s': %s" % [_step, reason])
		_client_finish())
	Lobbies.join(_code)


func _host_tick(dt: float) -> void:
	if _step == "lobby":
		if Net.human_pids().size() >= 2 and Net.all_ready():
			if not Lobbies.start():
				_fail("Lobbies.start() refused")
				_finish()
				return
			_goto("loading")
		elif _step_t > 120.0:
			_fail("the client never joined/readied (roster %s)" % str(Net.roster.keys()))
			_finish()
		return
	if _step == "loading":
		var map := get_tree().current_scene as MapRoot
		if map != null and map.session != null and map.session.begun:
			_log("match begun on %s over %s" % [map.scene_file_path, "WebRTC" if Net.is_webrtc() else "ENet"])
			if not map.one_front:
				_fail("the host's start did not pick the joined map")
	super._host_tick(dt)


func _client_tick(dt: float) -> void:
	if _step == "lobby" and not _client_ready:
		if Lobbies.state == LobbyService.State.IN_LOBBY and Net.local_player_id() == 2:
			_client_lobby_t += dt
			if _client_lobby_t > 1.0:
				_client_ready = true
				Lobbies.set_character("wren")
				Lobbies.set_ready(true)
				_log("client ready over %s" % ("WebRTC" if Net.is_webrtc() else "ENet"))
		return
	super._client_tick(dt)
