extends Node
## Headless lobby smoke (UPDATE 09 section 2e, T-138): the LobbyService state machine on the mock backend (the
## MockSignalServer's lobby table + relay, in this process; no internet, no second instance; the full two-player
## flow over WebRTC is smoke_webrtc). Steps:
##   create      a public 2-slot lobby: the row is stored, the WebRTC host is up, the code is 6 letters
##   browse      the lobby shows up in the Browse list
##   join        a second player joins by code (through the table): the row lists 2; the host's heartbeat
##               rewrites the list from its own roster
##   full        a 2-slot lobby with 2 players refuses a third
##   start       ready check passes (host alone), start(): match_starting, the row says "playing", a join by
##               code is refused ("already started"), leave() closes the row
##   bad code    "abc" -> "A join code is 6 letters."
##   timeout     joining a lobby whose host never answers fails after connect_timeout_s with a clear message and
##               the service is back to IDLE
##   expiry      120 s without a heartbeat: gone from Browse, join by code says "No lobby with that code"
##   quick       Quick Match with nothing open creates a public lobby; with one open lobby it joins that one
##   rejoin      a dropped session can rejoin for rejoin_grace_s (60 s), not after
## UPDATE 22 section 6 (T-303), each a "[lobby] CHECK <name>: PASS" line:
##   tags        the lobby is created with tags: the row's column, the host's player entry, Browse and Net.lobby carry
##               them; set_tags reaches the row on the next heartbeat; Quick Match with a tag filter joins only a
##               tagged lobby
##   settings    Classic Rules / Easter Egg Mode go into Net.lobby and apply to the match, then the player's own
##               settings come back
##   vote        the host's 3-map vote: two stand-in humans out-vote the host, a tie goes to the host's pick, Start
##               plays the vote's map
##   kick        the host kicks a stand-in human: gone from the roster, its token refused for 30 s (the kick clock
##               stepped), welcome after; the host and bots can't be kicked
##   play again  game over in the match: the vote opens, "again" (a lone host is a majority) restarts the same map
##               with the same lobby code; the second game over's "lobby" takes the squad back to the lobby, still
##               the same code, and the row says open again; the lobby room's 3D lineup shows the host
## T-558, the steps above run with the joined map off (the separate maps); then:
##   joined      the host's joined map on: a lobby on the Crossroads Inn starts the joined map, the row names it, and
##               with bots filling the seats the row offers a reserve seat once the match runs; back in the lobby the
##               lobby and its row name the Inn again and the room card the joined map; switched off, Start plays the
##               separate Crossroads Inn
## Prints one RESULT line. Usage: godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_lobby.tscn

const TIMEOUT_S: float = 420.0   # (T-558: the joined map's load on top)

var _fails: PackedStringArray = []
var _t: float = 0.0
var _starting: Array = []
var _failed: Array = []
var _joined: Array = []
var _lists: int = 0
var _checks: int = 0


func _ready() -> void:
	if get_parent() != get_tree().root or name != "LobbySmoke":
		var d: Node = (load("res://gravelight/tools_src/smoke_lobby.gd") as GDScript).new() as Node
		d.name = "LobbySmoke"
		get_tree().root.add_child.call_deferred(d)
		queue_free.call_deferred()
		return
	ProfileSave.path = "user://_qa_lobby.json"
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen"]   # T-303: a 3-map vote
	GLSettings.path = "user://_qa_lobby.cfg"   # (a rules restore saves: never into the run's own settings file)
	GLSettings.values["joined_world"] = false   # T-558: the steps up to "joined" are about the separate maps
	_run()


func _process(delta: float) -> void:
	_t += delta
	if _t > TIMEOUT_S:
		_fail("timed out")
		_finish()


func _fail(msg: String) -> void:
	_fails.append(msg)
	print("[lobby] FAIL: " + msg)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


## T-303: a named check ("" = pass), printed as one CHECK line.
func _named(check_name: String, problem: String) -> void:
	_checks += 1
	if problem == "":
		print("[lobby] CHECK %s: PASS" % check_name)
	else:
		_fail("CHECK %s: FAIL (%s)" % [check_name, problem])


func _wait(cond: Callable, seconds: float) -> bool:
	var left: float = seconds
	while not cond.call():
		if left <= 0.0:
			return false
		await get_tree().process_frame
		left -= get_process_delta_time()
	return true


func _sleep(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _run() -> void:
	if not RtcTransport.available():
		_fail("WebRTC isn't available (addons/webrtc)")
		_finish()
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	var port: int = rng.randi_range(29100, 29900)
	_check(Lobbies.use_mock(port, true) == OK, "mock server on %d" % port)
	var table: MockLobbyBackend = Lobbies.mock_server.backend
	Lobbies.match_starting.connect(func(scene: String, _s: int) -> void: _starting.append(scene))
	Lobbies.failed.connect(func(reason: String) -> void: _failed.append(reason))
	Lobbies.joined.connect(func(l: Dictionary) -> void: _joined.append(l))
	Lobbies.lobbies_changed.connect(func(_l: Array) -> void: _lists += 1)
	Lobbies.set_display_name("Hosty")
	GameState.character_id = &"dutch"

	# ---- create
	print("[lobby] create")
	var code0: String = Lobbies.create("map00_crossroads", true, "", 2, false, {"tags": ["egg_hunt", "casual"]})
	_check(LobbyService.is_valid_code(code0), "create returned '%s'" % code0)
	_check(await _wait(func() -> bool: return not _joined.is_empty(), 10.0), "never joined our own lobby")
	var code: String = str(Lobbies.current.get("code", ""))
	_check(Lobbies.state == LobbyService.State.IN_LOBBY and Lobbies.is_host, "host state after create (%d)" % Lobbies.state)
	_check(Net.is_host() and Net.is_webrtc(), "Net is a WebRTC host")
	_check(table.rows.has(code), "the row is stored")

	# ---- browse
	print("[lobby] browse")
	var n0: int = _lists
	Lobbies.refresh()
	_check(await _wait(func() -> bool: return _lists > n0, 5.0), "Browse never refreshed")
	var listed: bool = false
	for r: Variant in Lobbies.lobbies:
		listed = listed or str((r as Dictionary).get("code", "")) == code
	_check(listed, "our lobby isn't in Browse")

	# ---- T-303 tags
	print("[lobby] tags")
	var row0: Dictionary = table.rows.get(code, {})
	var host_entry: Dictionary = ((row0.get("players", []) as Array)[0] as Dictionary) if not (row0.get("players", []) as Array).is_empty() else {}
	var tag_bad: PackedStringArray = []
	if row0.get("tags", []) != ["casual", "egg_hunt"]:
		tag_bad.append("row column %s" % str(row0.get("tags", null)))
	if LobbyRules.clean_tags(host_entry.get("tags", [])) != ["casual", "egg_hunt"]:
		tag_bad.append("host entry %s" % str(host_entry.get("tags", null)))
	if LobbyRules.clean_tags(Net.lobby.get("tags", [])) != ["casual", "egg_hunt"]:
		tag_bad.append("Net.lobby %s" % str(Net.lobby.get("tags", null)))
	var browse_tags: Array = []
	for r3: Variant in Lobbies.lobbies:
		if str((r3 as Dictionary).get("code", "")) == code:
			browse_tags = LobbyRules.row_tags(r3 as Dictionary)
	if browse_tags != ["casual", "egg_hunt"]:
		tag_bad.append("Browse row %s" % str(browse_tags))
	_named("tags_on_create", "; ".join(tag_bad))
	Lobbies.set_tags(["high_round"])
	Lobbies.heartbeat()
	await _sleep(0.3)
	_named("tags_update_reaches_row", "" if (table.rows.get(code, {}) as Dictionary).get("tags", []) == ["high_round"]
		and LobbyRules.row_tags(table.rows.get(code, {}) as Dictionary) == ["high_round"] else "row %s" % str((table.rows.get(code, {}) as Dictionary).get("tags", null)))

	# ---- T-303 settings: Classic Rules / Easter Egg Mode for everyone, the player's own come back
	print("[lobby] settings")
	var own_classic: bool = bool(GLSettings.values.get("classic_rules", false))
	Lobbies.set_classic(not own_classic)
	Lobbies.set_egg_mode("sparse")
	Net.apply_lobby_rules()
	var applied: bool = bool(GLSettings.values.get("classic_rules", false)) == (not own_classic) and str(GLSettings.values.get("egg_mode", "")) == "sparse"
	Net.restore_own_rules()
	var restored: bool = bool(GLSettings.values.get("classic_rules", false)) == own_classic and str(GLSettings.values.get("egg_mode", "off")) != "sparse"
	_named("settings_apply_and_restore", "" if applied and restored else "applied %s restored %s" % [str(applied), str(restored)])
	Lobbies.set_classic(own_classic)
	Lobbies.set_egg_mode("off")

	# ---- T-303 vote: two stand-in humans (peer 0, no connection) out-vote the host; a tie goes to the host's pick
	print("[lobby] map vote")
	Lobbies.set_map_vote(true)
	var vmaps: Array = ((Net.lobby.get("vote", {}) as Dictionary).get("maps", []) as Array)
	_named("vote_three_maps_host_first", "" if vmaps.size() == 3 and str(vmaps[0]) == "map00_crossroads" else "maps %s" % str(vmaps))
	if vmaps.size() == 3:
		Net.roster[2] = {"peer": 0, "character": "peg", "ready": true, "egg_slot": false, "name": "StandInA"}
		Net.roster[3] = {"peer": 0, "character": "wren", "ready": true, "egg_slot": false, "name": "StandInB"}
		Net.map_vote(str(vmaps[0]))
		Net._apply_map_vote(2, str(vmaps[1]))
		Net._apply_map_vote(3, str(vmaps[1]))
		Net._apply_map_vote(3, "map99_nowhere")   # not on the list: ignored (pid 3 keeps its vote)
		_named("vote_majority_wins", "" if Net.vote_result() == str(vmaps[1]) else "result %s" % Net.vote_result())
		Net._apply_map_vote(3, str(vmaps[2]))
		_named("vote_tie_goes_to_host", "" if Net.vote_result() == str(vmaps[0]) else "result %s" % Net.vote_result())

	# ---- T-303 kick: the stand-in loses its slot and its token is refused for 30 s
	print("[lobby] kick")
	Net._tokens["k".repeat(32)] = 2
	var kick_bad: PackedStringArray = []
	if Lobbies.kick(1) or Net.kick(1):
		kick_bad.append("the host kicked itself")
	if not Lobbies.kick(2):
		kick_bad.append("kick(2) refused")
	if Net.roster.has(2):
		kick_bad.append("pid 2 still in the roster")
	var left_s: float = Net.join_block_left("k".repeat(32))
	if left_s < 29.0 or left_s > 30.5:
		kick_bad.append("block %.1f s, want 30" % left_s)
	Net.kick_clock_offset_ms += 31_000
	if Net.join_block_left("k".repeat(32)) > 0.0:
		kick_bad.append("still blocked after 31 s")
	Net.kick_clock_offset_ms -= 31_000
	_named("kick_and_rejoin_block", "; ".join(kick_bad))
	Net.roster.erase(3)
	Net.roster_changed.emit()
	if vmaps.size() == 3:
		# Start plays the vote's map: the host's pick moves to another map, but the host's own ballot is Crossroads
		Lobbies.set_map(str(vmaps[1]))
		var vm2: Array = ((Net.lobby.get("vote", {}) as Dictionary).get("maps", []) as Array)
		if vm2.has("map00_crossroads"):
			Net.map_vote("map00_crossroads")
		_named("vote_result_before_start", "" if Net.vote_result() == "map00_crossroads" else "result %s (maps %s)" % [Net.vote_result(), str(vm2)])

	# ---- join by code (a second player, through the table), then the host's heartbeat owns the list
	print("[lobby] join by code")
	var j: Dictionary = table.join(code.to_lower(), {"name": "Clienta", "character": "peg"}, Lobbies.mock_server.now())
	_check(bool(j["ok"]), "join by code: %s" % str(j["error"]))
	_check(((table.rows[code] as Dictionary)["players"] as Array).size() == 2, "the row lists the joiner")
	Lobbies.heartbeat()
	await _sleep(0.3)
	_check(((table.rows[code] as Dictionary)["players"] as Array).size() == 1, "the heartbeat rewrites the list from the roster")

	# ---- full
	print("[lobby] full")
	table.create({"code": "FULLAA", "map_id": "map00_crossroads", "host_name": "Other", "max_players": 2,
		"players": [{"name": "a"}, {"name": "b"}]}, "f".repeat(32), Lobbies.mock_server.now())
	_check(str(table.join("FULLAA", {"name": "c"}, Lobbies.mock_server.now())["error"]) == MockLobbyBackend.ERR_FULL, "a full lobby takes a third")
	table.close_lobby("FULLAA", "f".repeat(32))

	# ---- start (ready check: the host alone is ready), row says playing, joins refused, leave closes the row
	print("[lobby] start")
	_check(Net.all_ready(), "a lone host is ready")
	_check(Lobbies.start(), "start() refused")
	_check(await _wait(func() -> bool: return not _starting.is_empty(), 5.0), "no match_starting")
	_check(Lobbies.state == LobbyService.State.IN_MATCH, "state after start (%d)" % Lobbies.state)
	await _sleep(0.3)
	_check(str((table.rows.get(code, {}) as Dictionary).get("status", "")) == "playing", "the row doesn't say playing")
	_check(str(table.join(code, {"name": "late"}, Lobbies.mock_server.now())["error"]) == MockLobbyBackend.ERR_CLOSED, "a started match took a joiner")
	await _wait(func() -> bool: return get_tree().current_scene is MapRoot, 30.0)
	_named("start_plays_the_vote_map", "" if str(Lobbies.current.get("map_id", "")) == "map00_crossroads" else "map %s" % str(Lobbies.current.get("map_id", "")))
	await _play_again(code, table)
	Lobbies.leave()
	await _sleep(0.3)
	_check(not table.rows.has(code), "leave() didn't close the row")
	_check(Lobbies.state == LobbyService.State.IDLE and not Net.is_online(), "not idle after leave")
	var empty: PackedScene = PackedScene.new()   # off the map (the driver lives on the root)
	var blank: Node = Node.new()
	empty.pack(blank)
	blank.free()
	get_tree().change_scene_to_packed(empty)
	await _sleep(0.5)

	# ---- bad code
	print("[lobby] bad code")
	_failed.clear()
	Lobbies.join("abc")
	_check(await _wait(func() -> bool: return not _failed.is_empty(), 2.0) and str(_failed[0]).contains("6 letters"), "bad code message: %s" % str(_failed))

	# ---- timeout: a lobby whose host never answers
	print("[lobby] connect timeout (%d s)" % int(Lobbies.cfg().get("connect_timeout_s", 15)))
	table.create({"code": "GHOSTA", "map_id": "map00_crossroads", "host_name": "Ghost"}, "g".repeat(32), Lobbies.mock_server.now())
	_failed.clear()
	Lobbies.join("ghosta")
	_check(Lobbies.state == LobbyService.State.JOINING, "not joining")
	var waited: bool = await _wait(func() -> bool: return not _failed.is_empty(), float(Lobbies.cfg().get("connect_timeout_s", 15)) + 5.0)
	_check(waited and str(_failed[0]).contains("timed out"), "no timeout message: %s" % str(_failed))
	_check(Lobbies.state == LobbyService.State.IDLE and not Net.is_online(), "not back to idle after the timeout")

	# ---- expiry (the ghost lobby never heartbeats)
	print("[lobby] expiry")
	Lobbies.mock_server.time_offset = 125.0
	var n1: int = _lists
	Lobbies.refresh()
	await _wait(func() -> bool: return _lists > n1, 5.0)
	var ghost: bool = false
	for r2: Variant in Lobbies.lobbies:
		ghost = ghost or str((r2 as Dictionary).get("code", "")) == "GHOSTA"
	_check(not ghost, "an expired lobby is still listed")
	_failed.clear()
	Lobbies.join("GHOSTA")
	_check(await _wait(func() -> bool: return not _failed.is_empty(), 5.0) and str(_failed[0]).contains("No lobby"), "expired join: %s" % str(_failed))
	Lobbies.mock_server.time_offset = 0.0

	# ---- quick match: nothing open -> create; one open -> join it
	print("[lobby] quick match")
	_joined.clear()
	Lobbies.quick_match("map01_kaltenbrunn")
	_check(await _wait(func() -> bool: return not _joined.is_empty(), 10.0), "quick match with nothing open didn't create")
	_check(Lobbies.is_host and str(Lobbies.current.get("map_id", "")) == "map01_kaltenbrunn" and bool(Lobbies.current.get("is_public", false)),
		"quick match created %s" % str(Lobbies.current))
	Lobbies.leave()
	table.create({"code": "OPENAA", "map_id": "map00_crossroads", "host_name": "Open", "max_players": 4,
		"players": [{"name": "a"}]}, "o".repeat(32), Lobbies.mock_server.now())
	Lobbies.quick_match("map00_crossroads")
	_check(await _wait(func() -> bool: return str(Lobbies.current.get("code", "")) == "OPENAA", 5.0),
		"quick match joined '%s', not OPENAA" % str(Lobbies.current.get("code", "")))
	_check(Lobbies.state == LobbyService.State.JOINING, "quick match isn't connecting (%d)" % Lobbies.state)
	Lobbies.leave()
	# T-303: with a tag filter Quick Match passes the untagged lobby by and joins the tagged one
	table.create({"code": "TAGGAA", "map_id": "map00_crossroads", "host_name": "Tagged", "max_players": 4, "tags": ["egg_hunt"],
		"players": [{"name": "a", "pid": 1}, {"name": "b", "pid": 2}]}, "q".repeat(32), Lobbies.mock_server.now())
	Lobbies.quick_match("map00_crossroads", "egg_hunt")
	var tq: bool = await _wait(func() -> bool: return str(Lobbies.current.get("code", "")) != "", 5.0)
	_named("quick_match_tag_filter", "" if tq and str(Lobbies.current.get("code", "")) == "TAGGAA" else "joined '%s'" % str(Lobbies.current.get("code", "")))
	Lobbies.leave()

	# ---- the rejoin window
	print("[lobby] rejoin window")
	var now: float = Time.get_unix_time_from_system()
	Lobbies._save_session("OPENAA", "t".repeat(32), now - 10.0)
	_check(Lobbies.can_rejoin() and Lobbies.rejoin_seconds_left() > 45.0, "a 10 s old drop can rejoin")
	Lobbies._save_session("OPENAA", "t".repeat(32), now - 61.0)
	_check(not Lobbies.can_rejoin(), "a 61 s old drop can still rejoin")
	Lobbies._save_session("OPENAA", "t".repeat(32), 0.0)
	_check(not Lobbies.can_rejoin(), "a live session isn't a rejoin")
	Lobbies._clear_session()
	await _joined_start(table)
	_finish()


## T-558: the host's joined-map setting (on by default): a lobby on the Crossroads Inn starts the joined map. The row
## names it, so the bots that fill the empty seats are kept as reserve seats, as in a One Front lobby.
func _joined_start(table: MockLobbyBackend) -> void:
	print("[lobby] joined start")
	GLSettings.values["joined_world"] = true
	_joined.clear()
	_starting.clear()
	Lobbies.create("map00_crossroads", false, "", 2, true)
	if not await _wait(func() -> bool: return not _joined.is_empty(), 10.0):
		_named("joined_start_plays_the_joined_map", "never joined our own lobby")
		return
	var code: String = str(Lobbies.current.get("code", ""))
	var bad: PackedStringArray = []
	if not Lobbies.start():
		_named("joined_start_plays_the_joined_map", "start() refused")
		return
	if not await _wait(func() -> bool: return not _starting.is_empty(), 5.0):
		bad.append("no match_starting")
	if str(Lobbies.current.get("map_id", "")) != "front_inn":
		bad.append("lobby map %s, want front_inn" % str(Lobbies.current.get("map_id", "")))
	if not _starting.is_empty() and str(_starting[0]) != MenuCharacter.scene_of("front_inn"):
		bad.append("scene %s" % str(_starting[0]))
	if Net._front_reserves.is_empty():
		bad.append("the bots are not kept as reserve seats")
	var loaded: bool = await _wait(func() -> bool:
		var m: MapRoot = get_tree().current_scene as MapRoot
		return m != null and m.session != null and m.session.begun, 300.0)
	var map: MapRoot = get_tree().current_scene as MapRoot
	if not loaded or map == null or not map.one_front or GameState.joined_start != &"map00_crossroads":
		bad.append("map %s, joined start '%s'" % [map.scene_file_path if map != null else "not loaded", GameState.joined_start])
	await _sleep(1.0)
	Lobbies.heartbeat()
	await _sleep(0.5)
	var row: Dictionary = table.rows.get(code, {}) as Dictionary
	if str(row.get("map_id", "")) != "front_inn" or not LobbyService.offers_reserve(row):
		bad.append("row map %s, reserve seat %s" % [str(row.get("map_id", "")), str(LobbyService.offers_reserve(row))])
	_named("joined_start_plays_the_joined_map", "; ".join(bad))
	if loaded:
		await _joined_back_to_lobby(code, table)
	Lobbies.leave()
	await _sleep(0.5)


## T-558: back in the lobby the lobby names the place again: the lobby and its row say the Crossroads Inn (Quick Match
## for the Inn finds it), and the room card names what Start loads. Then the host switches the joined map off (in a
## real match, the pause menu's Settings): the guests are told, and Start plays the separate Crossroads Inn.
func _joined_back_to_lobby(code: String, table: MockLobbyBackend) -> void:
	print("[lobby] joined: back to the lobby")
	Net.return_to_lobby()
	var back: bool = await _wait(func() -> bool: return not Net.in_match and not (get_tree().current_scene is MapRoot), 20.0)
	await _wait(func() -> bool: return Lobbies.state == LobbyService.State.IN_LOBBY, 5.0)
	await _wait(func() -> bool: return _room_map_label() != null, 10.0)   # the main menu reopens the Co-op screen
	await _sleep(1.0)   # the debounced heartbeat
	var bad: PackedStringArray = []
	if not back or Lobbies.state != LobbyService.State.IN_LOBBY:
		bad.append("not back in the lobby (state %d)" % Lobbies.state)
	if str(Lobbies.current.get("map_id", "")) != "map00_crossroads" or str(Net.lobby.get("map_id", "")) != "map00_crossroads" \
			or Lobbies.current.has("place_id"):
		bad.append("lobby map %s / %s, want the Inn" % [str(Lobbies.current.get("map_id", "")), str(Net.lobby.get("map_id", ""))])
	var row: Dictionary = table.rows.get(code, {}) as Dictionary
	if str(row.get("map_id", "")) != "map00_crossroads" or str(row.get("status", "")) != "open":
		bad.append("row map %s, status %s (Quick Match for the Inn compares the map id)" % [str(row.get("map_id", "")), str(row.get("status", ""))])
	if not bool(Net.lobby.get("joined", false)):
		bad.append("the guests are not told that Start loads the joined map")
	var card: Label = _room_map_label()
	if card == null or card.text != LobbyService.map_name("front_inn"):
		bad.append("the room card says '%s'" % (card.text if card != null else "nothing"))
	_named("joined_back_to_lobby_names_the_place", "; ".join(bad))
	GLSettings.values["joined_world"] = false
	var bad2: PackedStringArray = []
	if not await _wait(func() -> bool: return not bool(Net.lobby.get("joined", true)), 3.0):
		bad2.append("the guests are still told the joined map")
	_starting.clear()
	if not Lobbies.start():
		_named("joined_off_starts_the_separate_inn", "start() refused")
		return
	if not await _wait(func() -> bool: return not _starting.is_empty(), 5.0):
		bad2.append("no match_starting")
	elif str(_starting[0]) != MenuCharacter.scene_of("map00_crossroads"):
		bad2.append("scene %s" % str(_starting[0]))
	if str(Lobbies.current.get("map_id", "")) != "map00_crossroads":
		bad2.append("lobby map %s" % str(Lobbies.current.get("map_id", "")))
	var loaded: bool = await _wait(func() -> bool:
		var m: MapRoot = get_tree().current_scene as MapRoot
		return m != null and m.session != null and m.session.begun, 120.0)
	var map: MapRoot = get_tree().current_scene as MapRoot
	if not loaded or map == null or map.one_front or GameState.joined_start != &"":
		bad2.append("map %s, joined start '%s'" % [map.scene_file_path if map != null else "not loaded", GameState.joined_start])
	_named("joined_off_starts_the_separate_inn", "; ".join(bad2))


## The lobby room's map line (MenuLobby._room_head), once the Co-op screen is up; null before.
func _room_map_label() -> Label:
	for head: Node in get_tree().root.find_children("RoomHead", "", true, false):
		var l: Label = head.find_child("Map", true, false) as Label
		if l != null and not head.is_queued_for_deletion():
			return l
	return null


## T-303: game over -> the Play Again vote -> "again" (same map, same code) -> game over -> "lobby" (back to the lobby,
## same code, the row open again).
func _play_again(code: String, table: MockLobbyBackend) -> void:
	print("[lobby] play again")
	var map: MapRoot = get_tree().current_scene as MapRoot
	await _wait(func() -> bool: return map != null and map.session != null and map.session.begun, 30.0)
	if map == null:
		_named("play_again_vote_opens", "no map")
		return
	map._game_over()
	var t: Dictionary = Net.play_again_tally()
	var go: AfterAction = null
	for ch: Node in map.get_children():
		if ch is AfterAction:
			go = ch
	_named("play_again_vote_opens", "" if bool(t.get("open", false)) and int(t.get("humans", 0)) == 1 and go != null and go.play_again != null
		else "tally %s, panel %s" % [str(t), str(go != null and go.play_again != null)])
	go.play_again.vote("again")
	var old_id: int = map.get_instance_id()   # (the old map is freed while we wait: compare ids, never the node)
	var reloaded: bool = await _wait(func() -> bool:
		var m: MapRoot = get_tree().current_scene as MapRoot
		return m != null and m.get_instance_id() != old_id and m.session != null and m.session.begun, 40.0)
	await _sleep(0.3)
	var bad: PackedStringArray = []
	if not reloaded:
		bad.append("the map never restarted")
	if str(Net.lobby.get("code", "")) != code or str(Lobbies.current.get("code", "")) != code:
		bad.append("code %s / %s, want %s" % [Net.lobby.get("code", ""), Lobbies.current.get("code", ""), code])
	if Lobbies.state != LobbyService.State.IN_MATCH or not Net.in_match:
		bad.append("state %d, in_match %s" % [Lobbies.state, str(Net.in_match)])
	if not table.rows.has(code):
		bad.append("the row is gone")
	if Net.play_again.has("open") and bool(Net.play_again["open"]):
		bad.append("the vote is still open")
	_named("play_again_restarts_same_code", "; ".join(bad))
	# the second game over: "Back to lobby"
	map = get_tree().current_scene as MapRoot
	map._game_over()
	Lobbies.play_again_vote("lobby")
	var back: bool = await _wait(func() -> bool: return not Net.in_match and not (get_tree().current_scene is MapRoot), 20.0)
	await _wait(func() -> bool: return Lobbies.state == LobbyService.State.IN_LOBBY, 5.0)
	await _sleep(1.0)   # the debounced heartbeat says "open" again
	var bad2: PackedStringArray = []
	if not back:
		bad2.append("never left the map")
	if not Net.is_online() or str(Net.lobby.get("code", "")) != code:
		bad2.append("lobby code %s" % str(Net.lobby.get("code", "")))
	if Lobbies.state != LobbyService.State.IN_LOBBY:
		bad2.append("state %d" % Lobbies.state)
	if str((table.rows.get(code, {}) as Dictionary).get("status", "")) != "open":
		bad2.append("row status %s" % str((table.rows.get(code, {}) as Dictionary).get("status", "")))
	_named("play_again_back_to_lobby_same_code", "; ".join(bad2))
	# the lobby room shows the squad in 3D (the main menu reopens the Co-op screen while online)
	await _sleep(1.5)
	var lineups: Array = get_tree().root.find_children("*", "SquadLineup", true, false)
	var lineup: SquadLineup = lineups[0] as SquadLineup if not lineups.is_empty() else null
	_named("lineup_shows_the_squad", "" if lineup != null and lineup.visible and lineup.slots.has(1) else
		"lineup %s" % ("missing" if lineup == null else "slots %s visible %s" % [str(lineup.slots.keys()), str(lineup.visible)]))


func _finish() -> void:
	set_process(false)
	if Net.is_online():
		Net.leave("")
	print("[lobby] RESULT: %s (%d T-303 checks)" % ["PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size(), _checks])
	get_tree().quit(0 if _fails.is_empty() else 1)
