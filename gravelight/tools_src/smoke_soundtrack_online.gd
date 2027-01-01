extends "res://gravelight/tools_src/smoke_evac_online.gd"
## Two actual processes on the joined map (T-631): the album online.
##   client: turns the taproom's radio on by a real request to the host, hears the host's song on its own machine, turns
##           it off, takes the Inn's three records the same way and hears the same song as the host
##   host:   draws every song; its radio and its egg follow the client's requests
## Usage (real time): godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_soundtrack_online.tscn
const INN := "res://gravelight/maps/front_inn.tscn"

var _asked := -9.0
var _heard := ""


func _radio(map: MapRoot) -> MusicRadio:
	return map.get_node("MusicRadio1") as MusicRadio


func _egg(map: MapRoot) -> SongEgg:
	return map.get_node("SongEgg") as SongEgg


## A request to the host, not a call on this peer's copy.
func _use(map: MapRoot, n: Interactable) -> void:
	map.player.global_position = n.global_position - n.global_basis.z * 1.1 + Vector3.UP * 0.05
	map.player.velocity = Vector3.ZERO
	if _step_t > 0.8 and _step_t - _asked > 1.2 and n.can_interact(map.player):
		_asked = _step_t
		map.player.use_interactable(n)


func _client_finish() -> void:
	if _done:
		return
	var map := get_tree().current_scene as MapRoot
	_qa_send("result", {"pass": _fails.is_empty(), "fails": Array(_fails), "egg": _egg(map).song})
	_log("RESULT: %s" % ("PASS" if _fails.is_empty() else "FAIL"))
	_done = true
	get_tree().create_timer(1.5).timeout.connect(func() -> void:
		Net.leave("")
		get_tree().quit(0 if _fails.is_empty() else 1))


func _goto(step: String) -> void:
	super._goto(step)
	_asked = -9.0


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	match _step:
		"lobby":
			if Net.roster.size() >= 2 and Net.all_ready():
				Net.start_match(INN)
				_goto("loading")
			elif _step_t > 60.0:
				_fail("the client never joined (roster %d)" % Net.roster.size())
				_finish()
		"loading":
			if map != null and map.session != null and map.session.begun:
				map.get_node("Gameplay/InnOpening").call("cancel")
				GameState.god_mode = true
				map.director.set_physics_process(false)
				RoundManager.stop()
				GameState.set_flag(&"song_qa", true)
				_goto("report")
			elif _step_t > 150.0:
				_fail("host: no map")
				_finish()
		"report":
			if not _client_result.is_empty():
				var id: String = str(_client_result.get("egg", ""))
				if _egg(map).song == "" or _egg(map).song != id or not _egg(map).done():
					_fail("host: the egg's song here is \"%s\", the client heard \"%s\"" % [_egg(map).song, id])
				if _radio(map).songs.on:
					_fail("host: the radio is still on")
				_log("host's egg song: %s, radio off" % _egg(map).song)
				_host_report()
			elif _step_t > 120.0:
				_fail("the client never reported")
				_finish()


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	match _step:
		"lobby":
			if GameState.has_flag(&"song_qa"):
				map.get_node("Gameplay/InnOpening").call("cancel")
				_goto("on")
		"on":
			var s: SongSet = _radio(map).songs
			if s.playing():
				_heard = s.song
				_log("client hears \"%s\" from the radio" % Soundtrack.title_of(s.song))
				_goto("off")
			elif not s.on:
				_use(map, _radio(map))
			if _step_t > 20.0:
				_fail("client: the radio stayed silent (on %s, %s)" % [s.on, s.song])
				_client_finish()
		"off":
			if not _radio(map).songs.on:
				_goto("records")
			else:
				_use(map, _radio(map))
			if _step_t > 15.0:
				_fail("client: the radio can't be turned off")
				_client_finish()
		"records":
			var egg: SongEgg = _egg(map)
			for r: SongRecord in egg.records:
				if not r.taken:
					_use(map, r)
					break
			if egg.done() and AudioDirector.song_playing():
				_log("client hears \"%s\" for the three records" % Soundtrack.title_of(egg.song))
				if egg.song == _heard:
					_fail("client: the same song twice in a row")
				_client_finish()
			elif _step_t > 40.0:
				_fail("client: %d records, song \"%s\"" % [egg.got, egg.song])
				_client_finish()
