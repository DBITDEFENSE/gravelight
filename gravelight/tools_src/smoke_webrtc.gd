extends Node
## Headless online smoke (UPDATE 09 section 2e, T-138): two desktop instances play co-op over WebRTC through a
## lobby, with the mock lobby service and the mock signaling relay standing in for Supabase (no internet).
##   host    starts the MockSignalServer (lobby table + signaling relay) on 127.0.0.1:<port>, creates a public
##           lobby (map00, 3 slots, bots fill empty slots) and starts the client process
##   client  browses (the lobby must be listed), joins by code, picks a free survivor (asking for the host's one
##           first: refused), readies up
##   both    load map00 over WebRTC; 2 rounds pass (round 3 starts) with 1 bot (pid 3) that the client sees as a
##           moving puppet with its own gun
##   drop    the client's connection dies (Net.leave): the host turns its slot into a bot; the client rejoins
##           within the grace (same session token) and gets pid 2 and its body back
##   leave   the host leaves: the client gets "The host left the match." and is back at the menu
##   squad   (UPDATE 22 T-300) the host emits a board repair for each human (pids 1 and 2): the host's Squad Order total
##           counts both, the client sees the same total through the state broadcast, and when its match ends (the
##           simulated drop commits it) the client credits the final total to its own profile
## The host prints one RESULT line (PASS only when both sides passed); the client writes its result to a file the
## host reads (the network is gone by then). Silent: headless, dummy audio, loopback only.
## Usage: godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_webrtc.tscn
## Scenarios (UPDATE 10 contract C8): `-- --map=<id> --through=<a,b>` plays the same flow on another map and drives its
## host-owned events through the session; the client checks it saw each one mirrored. map04b (T-156):
## --through=turbulence (a tilt: the client's FlightController banks and its camera rolls), wingwalk (the wing walk
## opens on the client, and the host's bot goes out on the deck: its CLIPPED state arrives on the client).
## T-192 (UPDATE 11): --through=hard_truth: the host's bot (pid 3) bleeds out; its body lies as a dormant zombie in its
## survivor's risen body (the client's puppet lies still too), gets up at 4 s, the host puts it down and the death crate
## reaches the client over WebRTC (a NetMatch dynamic node).
## UPDATE 22 (T-298): identity sync end to end. Before connecting, each side sets its own identity in its profile
## (squad tag, calling card, title, an outfit that exists for its survivor, a camo on the M1911; the client also a
## bad tag text, an unknown outfit and an unknown weapon). Each must see the other's sanitized identity in
## Net.roster[pid]["identity"]; a Net.send_identity() in the lobby (both ways) updates the other peer; the host
## keeps the client's identity while it is away and after the rejoin. Every check prints a "CHECK <name>: PASS"
## line (the client's come back through its result file).
## UPDATE 22 section 2 (T-301): Player Cards, on top of the T-298 identities below (which set the tag, calling card
## and title): each side also sets an emblem, a favourite survivor and a stat showcase with its number; the client
## sees the host's card in the Browse row (LobbyService.host_card), then each peer sees the other's card data in the
## roster (Net.identity: emblem, favourite, showcase id and value) and renders it (PlayerCard, small and medium).
## UPDATE 22 section 5 (T-302): in the match the client's RemoteBody for the host (pid 1) wears the host's outfit id
## (its modelled body too) and holds the M1911 with the host's camo id from the host's identity, not the client's own
## profile camo (CHECK remote_body_wears_host_outfit_and_camo).
## UPDATE 22 section 6 (T-303): a full Play Again cycle after the rejoin. The host ends the match (game over on both
## peers), the vote opens everywhere, the host votes "again" (1 of 2 humans: no majority yet), the client votes
## "again" on its game-over panel, the host restarts: both load the same map again with the same lobby code, the same
## squad (pid 2 still Wren on the client's peer, the bot still pid 3), and each peer's profile.recent_squad now
## starts with the other player. CHECK lines: play_again_opens_on_host, play_again_waits_for_majority,
## play_again_same_code, play_again_same_squad, play_again_both_voted, recent_squad_host (host);
## client_play_again_panel, client_play_again_same_code, client_play_again_same_pid, recent_squad_client (client).
## T-303 kick, over the wire, in the lobby: the host kicks the client as soon as it joins (kick_removes_from_roster);
## the client hears why (client_kicked_message), a join by code is refused at once from its own memory
## (client_kick_local_memory), and with that memory cleared the host refuses its token (client_kick_host_refuses,
## kick_refuses_token); the host steps its kick clock 31 s and the client gets back in as pid 2
## (client_rejoined_after_block), then the normal flow goes on.

const MAP_ID: String = "map00_crossroads"
## UPDATE 10 (C8, T-153): --map=map02 plays Totenhafen; --through=flood,sail runs those host-owned events after the
## two rounds (a spring flood: the client's tide must reach spring height; the boat's cast-off: the client must see
## sail_t running from the host's mirror).
const MAP_IDS: Dictionary = {"map00": "map00_crossroads", "map01": "map01_kaltenbrunn", "map02": "map02_totenhafen", "map04b": "map04b_kranich"}
const HOST_TIMEOUT: float = 480.0     # T-303: + a Play Again cycle (a second map load on both peers)
const CLIENT_TIMEOUT: float = 460.0
const RESULT_FILE: String = "user://_qa_webrtc_client_result.json"

var _role: String = "host"
var _port: int = 0
var _code: String = ""
var _child_pid: int = -1
var _t: float = 0.0
var _step: String = "start"
var _step_t: float = 0.0
var _fails: PackedStringArray = []
var _notes: PackedStringArray = []
var _done: bool = false
var _log_path: String = ""
var _client_result: Dictionary = {}
var _host_left_msg: String = ""
var _drop_seen: bool = false
var _game_over_t: float = 0.0
var _go_seen_t: float = -1.0
var _report_ok: bool = false
var _report_problem_last: String = "no report screen"
var _rejoin_seen: bool = false
var _p2_pos: Vector3 = Vector3.ZERO
var _bot_moved: float = 0.0
var _bot_last: Vector3 = Vector3.INF
var _bot_gun: String = ""
var _old_map: Node = null
var _jakub_ok: bool = false
var _bank_t: float = -1.0
var _bank_ok: bool = false
var _bank_scrip0: int = 0
var _map_id: String = MAP_ID      # --map= (UPDATE 10 C8)
var _through: PackedStringArray = []   # --through=a,b
var _act2_sent: bool = false
var _flood_ok: bool = false       # T-153: map02 flood,sail
var _sail_ok: bool = false
var _scen_started: bool = false
var _ht_ok: bool = false          # T-192: host: the bot's body lay, rose and dropped its crate
var _ht_person: String = ""
var _saw_body: bool = false       # T-192: client
var _saw_dormant: bool = false
var _saw_crate: bool = false
var _medals_seen: Array = []      # T-299 (client): [pid, medal id] from ProfileSave.medal_awarded
var _medal_sent: bool = false     # T-299 (host)
var _sq_sent: bool = false        # T-300: host emitted the two board repairs
var _sq_host_ok: bool = false
var _sq_seen: bool = false        # T-300: client saw the host's squad total
var _social_sent: bool = false    # T-304 (host): its own gesture / chat / chalk were sent
var _sq_credit: int = -1          # T-300: client: its profile's progress on the order after the match was committed
var _rb_ok: bool = false          # T-302 (client): our RemoteBody for the host wears the host's outfit and camo
var _rb_last: String = "never saw the host's body"
var _pa_old: int = 0              # T-303: the map instance before Play Again
var _pa_voted: bool = false
var _pa_final: Dictionary = {}    # T-303 host: the tally when the vote closed
var _kick_state: int = 0          # T-303 host: 0 not yet, 1 kicked (waiting for the refused hello), 2 done
var _kicked: bool = false         # T-303 client: the host removed us (not handled yet)
var _kick_left_msg: String = ""
var _kick_fails: PackedStringArray = []
var _kick_try_t: float = 0.0
const ID_HOST: Dictionary = {"tag": "HOST", "bg": "card_snow_fence", "camo": "silver", "survivor": "dutch"}
const ID_HOST2: Dictionary = {"tag": "HST2", "bg": "card_snow_fence", "camo": "silver", "survivor": "dutch"}
const ID_CLIENT: Dictionary = {"tag": "CLNT", "raw_tag": "c.l-n t", "bg": "card_rail_spike", "camo": "bronze", "survivor": "wren"}
const ID_CLIENT2: Dictionary = {"tag": "CLN2", "raw_tag": "cln2", "bg": "card_rail_spike", "camo": "gold", "survivor": "wren"}


func _ready() -> void:
	if get_parent() != get_tree().root or name != "WebrtcSmoke":
		var d: Node = (load("res://gravelight/tools_src/smoke_webrtc.gd") as GDScript).new() as Node
		d.name = "WebrtcSmoke"
		get_tree().root.add_child.call_deferred(d)
		queue_free.call_deferred()
		set_physics_process(false)
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			_role = a.get_slice("=", 1)
		elif a.begins_with("--port="):
			_port = int(a.get_slice("=", 1))
		elif a.begins_with("--code="):
			_code = a.get_slice("=", 1)
		elif a.begins_with("--map="):
			_map_id = str(MAP_IDS.get(a.get_slice("=", 1), a.get_slice("=", 1)))
		elif a.begins_with("--through="):
			_through = a.get_slice("=", 1).split(",", false)
	ProfileSave.path = "user://_qa_webrtc_%s.json" % _role
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_webrtc_%s.cfg" % _role   # (a rules restore saves: never into the run's own settings file)
	GLSettings.values["joined_world"] = false   # T-558: this smoke plays the separate maps (map00, or --map=); smoke_lobby covers the joined start
	_set_test_card()
	_log_path = "user://_qa_webrtc_%s.log" % _role
	var f: FileAccess = FileAccess.open(_log_path, FileAccess.WRITE)
	if f != null:
		f.close()
	if not RtcTransport.available():
		_fail("WebRTC is not available in this build (addons/webrtc not loaded)")
		_finish()
		return
	if _role == "host":
		_start_host()
	else:
		_start_client()


func _log(msg: String) -> void:
	var line: String = "[webrtc:%s %.1fs] %s" % [_role, _t, msg]
	print(line)
	var f: FileAccess = FileAccess.open(_log_path, FileAccess.READ_WRITE)
	if f != null:
		f.seek_end()
		f.store_line(line)
		f.close()


func _fail(msg: String) -> void:
	_fails.append(msg)
	_log("FAIL: " + msg)


func _goto(step: String) -> void:
	_log("step -> " + step)
	_step = step
	_step_t = 0.0


# ================================================================== Player Cards (T-301)

## T-301: the card fields T-298's _set_identity leaves alone (it sets tag, calling card and title).
const CARDS: Dictionary = {
	"host": {"emblem": "emblem_anchor", "favorite": "dutch", "kills": 4321},
	"client": {"emblem": "emblem_crosshair", "favorite": "wren", "kills": 1234}}


func _set_test_card() -> void:
	var c: Dictionary = CARDS[_role]
	var p: Dictionary = ProfileSave.profile
	p["equipped"]["emblem"] = c["emblem"]
	(p["card"] as Dictionary)["showcase"] = ["stat_kills", "", ""]
	(p["card"] as Dictionary)["favorite"] = c["favorite"]
	p["stats"]["kills"] = int(c["kills"])
	Net.invalidate_identity()


## Whether `pid`'s identity in our roster carries the other side's card fields, and its card renders. "" = fine.
func _card_problem(pid: int, role: String) -> String:
	var want: Dictionary = CARDS[role]
	var d: Dictionary = Net.identity(pid)
	var c: Dictionary = d.get("card", {})
	var bad: PackedStringArray = []
	for k: String in ["emblem", "favorite"]:
		if str(c.get(k, "")) != str(want[k]):
			bad.append("%s %s" % [k, c.get(k, "")])
	if (c.get("showcase", []) as Array).is_empty() or str(c["showcase"][0]) != "stat_kills" or int((c.get("values", [0]) as Array)[0]) != int(want["kills"]):
		bad.append("showcase %s %s" % [str(c.get("showcase", [])), str(c.get("values", []))])
	for sz: int in [PlayerCard.Size.SMALL, PlayerCard.Size.MEDIUM]:
		var t: Texture2D = PlayerCard.for_pid(pid, sz)
		if t == null or Vector2i(t.get_size()) != PlayerCard.size_px(sz):
			bad.append("card %d doesn't render" % sz)
	return ", ".join(bad)


# ================================================================== host

func _start_host() -> void:
	if _port <= 0:
		var r: RandomNumberGenerator = RandomNumberGenerator.new()
		r.randomize()
		_port = r.randi_range(28100, 28900)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RESULT_FILE))
	if Lobbies.use_mock(_port, true) != OK:
		_fail("couldn't start the mock signal server on %d" % _port)
		_finish()
		return
	GameState.character_id = &"dutch"
	_set_identity(ID_HOST, false)   # T-298: before the lobby opens (the host's roster row is made then)
	Lobbies.joined.connect(func(lobby: Dictionary) -> void:
		_code = str(lobby.get("code", ""))
		_log("lobby %s open (transport %s)" % [_code, "WebRTC" if Net.is_webrtc() else "ENet"])
		_spawn_client())
	Lobbies.failed.connect(func(reason: String) -> void:
		_fail("host lobby failed: " + reason)
		_finish())
	Net.player_dropped.connect(func(pid: int, as_bot: bool) -> void:
		_log("player %d dropped (bot: %s)" % [pid, str(as_bot)])
		_drop_seen = pid == 2 and as_bot)
	Net.player_rejoined.connect(func(pid: int) -> void:
		_log("player %d rejoined" % pid)
		_rejoin_seen = pid == 2)
	Net.play_again_changed.connect(func(t: Dictionary) -> void:   # T-303
		if str(t.get("result", "")) != "" and _pa_final.is_empty():
			_pa_final = t.duplicate(true))
	Lobbies.create(_map_id, true, "Hosty", 3, true)
	_goto("lobby")


func _spawn_client() -> void:
	var args: PackedStringArray = ["--headless", "--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"),
		"res://gravelight/tools_src/smoke_webrtc.tscn", "--", "--role=client", "--port=%d" % _port, "--code=%s" % _code.to_lower(),
		"--map=%s" % _map_id, "--through=%s" % ",".join(_through)]
	_child_pid = OS.create_process(OS.get_executable_path(), args)
	if _child_pid <= 0:
		_fail("couldn't start the client process")
		_finish()
		return
	_log("client process %d" % _child_pid)


func _host_tick(delta: float) -> void:
	var map: MapRoot = get_tree().current_scene as MapRoot
	match _step:
		"lobby":
			if _kick_state == 0 and Net.roster.has(2):
				_kick_state = 1   # T-303: kick the client the moment it is in
				var kicked_ok: bool = Lobbies.kick(2)
				_check("kick_removes_from_roster", "" if kicked_ok and not Net.roster.has(2) else "kick %s, roster %s" % [str(kicked_ok), str(Net.roster.keys())])
				_log("host kicked pid 2")
			elif _kick_state == 1:
				if Net.kick_refusals >= 1:
					_kick_state = 2
					_check("kick_refuses_token", "")
					Net.kick_clock_offset_ms += 31_000   # 30 s later: the token is welcome again
					_log("host refused the kicked token; kick clock stepped 31 s")
				elif _step_t > 90.0:
					_fail("the kicked client never tried to come back (refusals %d)" % Net.kick_refusals)
					_finish()
			elif _kick_state == 2 and Net.human_pids().size() >= 2 and Net.all_ready():
				# T-298: the client's identity reached us sanitized, and its send_identity() update (made just
				# before it readied up) too; then the host changes its own and sends it.
				_check("identity_client_sanitized_on_host", _id_sanitized(_id_of(2)))
				_check("identity_send_update_reached_host", _id_matches(_id_of(2), ID_CLIENT2))
				_set_identity(ID_HOST2, false)
				Net.send_identity()
				_check("identity_host_send_updates_own_row", _id_matches(_id_of(1), ID_HOST2))
				_goto("lobby_settle")
			elif _step_t > 150.0:
				_fail("the client never joined/readied (roster %s)" % str(Net.roster.keys()))
				_finish()
		"lobby_settle":
			if _step_t > 2.0:   # (the host's identity update goes out before the match start)
				if Net.character_of(2) == Net.character_of(1):
					_fail("duplicate survivors in the roster")
				var cp: String = _card_problem(2, "client")   # T-301: the client's card reached the host
				if cp != "":
					_fail("the host doesn't see the client's card: " + cp)
				else:
					_log("the host sees the client's card: [%s] %s" % [Net.identity(2)["tag"], Net.identity(2)["card"]["bg"]])
				_log("client is %s (%s); starting" % [Net.player_name(2), Net.display_name(2)])
				if not Lobbies.start():
					_fail("Lobbies.start() refused")
					_finish()
					return
				_goto("loading")
		"loading":
			if map != null and map.session != null and map.session.begun:
				GameState.god_mode = true
				if GameState.bot_ids.size() != 1 or GameState.bot_ids[0] != 3:
					_fail("expected one bot as pid 3, got %s" % str(GameState.bot_ids))
				var bot: Player = map.players.get(3) as Player
				if bot == null or not bot.is_bot:
					_fail("pid 3 isn't a bot on the host")
				if map.squad == null or map.squad.brains.is_empty():
					_fail("no BotSquad brains on the host")
				_goto("rounds")
			elif _step_t > 90.0:
				_fail("the match never began on the host")
				_finish()
		"rounds":
			if not _sq_sent and _step_t > 1.0:
				_sq_sent = true
				GLBus.board_repaired.emit(&"qa_window", 1)
				GLBus.board_repaired.emit(&"qa_window", 2)   # the client's own board: it counts for the whole squad
				_sq_host_ok = int(ProfileSave.squad_totals.get("sq_boards_80", 0)) >= 2
				_log("host: squad order totals %s" % str(ProfileSave.squad_state()))
				if not _sq_host_ok:
					_fail("the host's Squad Order total didn't count both players' boards (%s)" % str(ProfileSave.squad_state()))
			if not _act2_sent and _map_id == "map04b_kranich" and _step_t > 3.0:
				_act2_sent = true
				_host_act2(map)
			for z: Zombie in map.director.active_zombies():
				z.take_damage(99999.0, &"head", &"m1911", 1, &"bullet")
			if RoundManager.current_round >= 3 and not _medal_sent:
				# T-299: the host's medal path to everyone (Net.send_medal -> _rpc_medal); the client credits its own
				_medal_sent = true
				Net.send_medal(2, "medal_door_crew")
				_log("host: medal_door_crew sent to pid 2 (the judge's own so far: %s)" % str(ProfileSave.profile.get("medals", {})))
			if RoundManager.current_round >= 3:
				_log("round %d reached (2 rounds played)" % RoundManager.current_round)
				_qa_send("social", {})   # T-304: gestures, chalk and quick chat in both directions before the drop
				_goto("social")
			elif _step_t > 120.0:
				_fail("2 rounds never passed (round %d)" % RoundManager.current_round)
				_goto("leave")
		"social":
			# T-304: the host does its own gesture / chat / chalk at 1 s (the client checks it saw them relayed); at 7 s it
			# checks what the client's three asks did here and goes on to the drop / scenario
			for z3: Zombie in map.director.active_zombies():
				z3.take_damage(99999.0, &"head", &"m1911", 1, &"bullet")
			if _step_t > 1.0 and not _social_sent:
				_social_sent = true
				_social_actions("host")
			if _step_t > 7.0:
				_host_social_checks()
				if not _through.is_empty():
					_goto("scenario")
				else:
					_p2_pos = (map.players[2] as Player).global_position
					_qa_send("drop", {})
					_goto("wait_drop")
		"scenario":
			for z2: Zombie in map.director.active_zombies():
				z2.take_damage(99999.0, &"head", &"m1911", 1, &"bullet")
			if not _scen_started:
				_scen_started = true
				if _through.has("flood"):
					var tide: TideController = get_tree().get_first_node_in_group(&"tide") as TideController
					if tide == null:
						_fail("--through=flood: no tide on this map")
					else:
						tide.force_stage(&"spring", 120.0)
						_log("host: spring flood forced")
				if _through.has("hard_truth"):
					var hb: Player = map.players.get(3) as Player
					if hb == null:
						_fail("--through=hard_truth: no bot pid 3")
					else:
						GameState.god_mode = false
						hb.take_hit(99999.0, null)
						GameState.god_mode = true
						if map.session.coop.is_downed(3):
							(map.session.coop.players[3] as Dictionary)["bleed"] = 0.05
							(map.session.coop.players[3] as Dictionary)["reviver"] = 0
						_log("host: the bot (pid 3) is down and bleeding out")
				if _through.has("sail"):
					GameState.set_flag(&"curtain_open", true)
					var sail: Node = get_tree().get_first_node_in_group(&"uboat_sail")
					if sail == null:
						_fail("--through=sail: no boat on this map")
					else:
						sail.call("cast_off")
						_log("host: cast off")
			if _through.has("hard_truth") and not _ht_ok and map.session.hard_truth != null:
				var ht: HardTruth = map.session.hard_truth
				if int(ht.stats["bodies"]) >= 1 and int(ht.stats["rises"]) >= 1 and int(ht.stats["crates"]) >= 1:
					_ht_ok = true
					_log("host: Hard Truth %s" % str(ht.stats))
			if _step_t > 35.0:
				if _through.has("hard_truth") and not _ht_ok:
					_fail("--through=hard_truth: the bot's body never lay / rose / dropped its crate on the host (%s)" % (str(map.session.hard_truth.stats) if map.session.hard_truth != null else "no rule"))
				_p2_pos = (map.players[2] as Player).global_position
				_qa_send("drop", {})
				_goto("wait_drop")
		"wait_drop":
			if _drop_seen:
				var p2: Player = map.players.get(2) as Player
				if p2 == null or not p2.is_bot:
					_fail("the dropped player's body didn't become a bot")
				_check("identity_kept_while_away", _id_matches(_id_of(2), ID_CLIENT2))
				_goto("wait_rejoin")
			elif _step_t > 30.0:
				_fail("the host never saw the client drop")
				_goto("leave")
		"wait_rejoin":
			if _rejoin_seen and map.session != null and map.session._loaded.has(2):
				var p2b: Player = map.players.get(2) as Player
				if p2b == null or p2b.is_bot:
					_fail("the rejoined player is still a bot on the host")
				if Net.peer_of(2) <= 1:
					_fail("pid 2 has no peer after the rejoin")
				_check("identity_kept_after_rejoin", _id_matches(_id_of(2), ID_CLIENT2))
				_check("identity_rejoin_reads_through_net", _id_matches(Net.identity(2), ID_CLIENT2))
				_check("identity_rejoin_name_clean", "" if Net.player_name(2) == "Clienta" else "name '%s'" % Net.player_name(2))
				_notes.append("rejoin took %.1f s" % _step_t)
				_goto("settle")
			elif _step_t > 60.0:
				_fail("the client never rejoined within the grace")
				_goto("leave")
		"settle":
			if _step_t > 4.0:
				_goto("pa_over")   # T-303: a Play Again cycle before the host leaves
		"pa_over":
			if _step_t > 1.0 and map != null:
				_pa_old = map.get_instance_id()
				map._game_over()
				var t0: Dictionary = Net.play_again_tally()
				_check("play_again_opens_on_host", "" if bool(t0.get("open", false)) and int(t0.get("humans", 0)) == 2 else "tally %s" % str(t0))
				_game_over_t = _t
				_goto("report")
		"report":
			# UPDATE 22 (T-305): both peers must reach the After-Action Report with both summaries (before the vote restarts the match)
			var rep: Node = map.get_node_or_null("AfterAction") if map != null else null
			if _step_t > 8.0 or (rep != null and _report_problem(rep) == "" and _step_t > 5.0):   # (a few seconds: the client checks its own copy meanwhile)
				_check("after_action_report_host_both_summaries", "" if rep != null and _report_problem(rep) == "" else "no report with both summaries on the host (%s)" % (_report_problem(rep) if rep != null else "no screen"))
				Lobbies.play_again_vote("again")
				var t1: Dictionary = Net.play_again_tally()
				_check("play_again_waits_for_majority", "" if bool(t1.get("open", false)) and str(t1.get("result", "")) == "" else "tally %s" % str(t1))
				_goto("pa_wait")
		"pa_wait":
			if map != null and map.get_instance_id() != _pa_old and map.session != null and map.session.begun:
				GameState.god_mode = true
				var want: String = LobbyService.normalize_code(_code)
				_check("play_again_same_code", "" if str(Net.lobby.get("code", "")) == want and str(Lobbies.current.get("code", "")) == want
					and Lobbies.state == LobbyService.State.IN_MATCH else "code %s / %s, state %d" % [Net.lobby.get("code", ""), Lobbies.current.get("code", ""), Lobbies.state])
				var squad_bad: PackedStringArray = []
				if Array(Net.human_pids()) != [1, 2]:
					squad_bad.append("humans %s" % str(Net.human_pids()))
				if Net.character_of(2) != &"wren":
					squad_bad.append("pid 2 is %s" % Net.character_of(2))
				if Array(GameState.bot_ids) != [3]:
					squad_bad.append("bots %s" % str(GameState.bot_ids))
				if Net.peer_of(2) <= 1:
					squad_bad.append("pid 2 has no peer")
				_check("play_again_same_squad", "; ".join(squad_bad))
				_check("play_again_both_voted", "" if str(_pa_final.get("result", "")) == "again" and int(_pa_final.get("again", 0)) == 2 else "final %s" % str(_pa_final))
				var rs: Array = ProfileSave.profile.get("recent_squad", [])
				_check("recent_squad_host", "" if not rs.is_empty() and str((rs[0] as Dictionary).get("name", "")) == "Clienta"
					and str((rs[0] as Dictionary).get("survivor", "")) == "wren" else "recent_squad %s" % str(rs))
				_goto("settle2")
			elif _step_t > 100.0:
				_fail("Play Again never restarted the match on the host (vote %s)" % str(Net.play_again_tally()))
				_goto("leave")
		"settle2":
			if _step_t > 3.0:
				_qa_send("host_leaving", {})
				_goto("leave")
		"leave":
			if _step_t > 1.0:
				_log("host leaves the lobby")
				Lobbies.leave()
				_goto("wait_result")
		"wait_result":
			if FileAccess.file_exists(RESULT_FILE):
				var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(RESULT_FILE))
				_client_result = v as Dictionary if v is Dictionary else {"pass": false, "fails": ["unreadable result"]}
				_host_report()
			elif _step_t > 40.0 or (_child_pid > 0 and not OS.is_process_running(_child_pid) and _step_t > 3.0):
				_fail("no result from the client")
				_finish()


## T-156: Act II's host-owned events, each one trigger the session mirrors (the client checks what it saw).
func _host_act2(map: MapRoot) -> void:
	var fc: FlightController = get_tree().get_first_node_in_group(&"flight_controller") as FlightController
	var ww: WingWalk = get_tree().get_first_node_in_group(&"wing_walks") as WingWalk
	if _through.has("wingwalk"):
		if ww == null:
			_fail("no WingWalk on the host")
		else:
			ww.open_now()
			# the host's bot goes out on the deck: bots clip in at once (host state), the client must see it
			var bot: Player = map.players.get(3) as Player
			if bot != null:
				bot.global_position = WingWalk.v3(ww.cfg.get("landing", [-40, 3.45, 44.2]))
				bot.velocity = Vector3.ZERO
			_log("wing walk opened, the bot (pid 3) out on the deck")
	if _through.has("turbulence"):
		if fc == null:
			_fail("no FlightController on the host")
		else:
			fc.bank_now()
			_log("tilt %d fired" % fc.tilts_done)
	_qa_send("act2", {"through": Array(_through)})


## T-156 (client): after the host's events, did they arrive?
func _client_act2(through: Array) -> void:
	var fc: FlightController = get_tree().get_first_node_in_group(&"flight_controller") as FlightController
	var ww: WingWalk = get_tree().get_first_node_in_group(&"wing_walks") as WingWalk
	var map: MapRoot = get_tree().current_scene as MapRoot
	if through.has("turbulence"):
		var rolled: bool = map != null and map.player != null and absf(map.player.ext_roll_deg) > 0.5
		if fc == null or fc.banks_done < 1 or not (fc.banking or rolled):
			_fail("the host's tilt never reached the client (banks %d)" % (fc.banks_done if fc != null else -1))
		else:
			_notes.append("the tilt arrived: banking, the camera rolled %.1f deg" % (map.player.ext_roll_deg if map != null and map.player != null else 0.0))
	if through.has("wingwalk"):
		if ww == null or not ww.is_open:
			_fail("the wing walk never opened on the client")
		elif ww.state_of(3) != WingWalk.ClipState.CLIPPED:
			_fail("the host's clip state for the bot (pid 3) never arrived (%d)" % ww.state_of(3))
		else:
			_notes.append("the wing walk opened and the bot's clip state (CLIPPED) arrived")


func _host_report() -> void:
	for f: Variant in _client_result.get("fails", []):
		_fails.append("client: " + str(f))
	for n: Variant in _client_result.get("notes", []):
		_log("client: " + str(n))
	if not bool(_client_result.get("pass", false)) and (_client_result.get("fails", []) as Array).is_empty():
		_fails.append("client reported FAIL")
	_finish()


# ================================================================== client

func _start_client() -> void:
	GameState.character_id = &"dutch"   # the host's survivor: the roster must hand us another one
	_set_identity(ID_CLIENT, true)   # T-298: before connecting (sent with the hello)
	Lobbies.use_mock(_port, false)
	Lobbies.set_display_name("Clienta")
	Lobbies.lobbies_changed.connect(func(list: Array) -> void:
		if _step == "browse":
			for r: Variant in list:
				if str((r as Dictionary).get("code", "")) == LobbyService.normalize_code(_code):
					_notes.append("the lobby is listed in Browse")
					var hc: Dictionary = LobbyService.host_card(r as Dictionary)   # T-301: the host's card in the row
					if not [str(ID_HOST["tag"]), str(ID_HOST2["tag"])].has(str(hc.get("tag", ""))) or str((hc.get("card", {}) as Dictionary).get("bg", "")) != str(ID_HOST["bg"]) 							or str((hc.get("card", {}) as Dictionary).get("emblem", "")) != str(CARDS["host"]["emblem"]):
						_fail("the Browse row doesn't carry the host's card: %s" % str(hc))
					else:
						_notes.append("the Browse row shows the host's card")
					_goto("join"))
	Lobbies.joined.connect(func(_lobby: Dictionary) -> void:
		_log("joined as player %d (%s)" % [Net.local_player_id(), Net.display_name(Net.local_player_id())]))
	Lobbies.failed.connect(func(reason: String) -> void:
		if _step.begins_with("kicked"):
			_kick_fails.append(reason)   # T-303: expected while the kick's block holds
			_log("join refused: " + reason)
			return
		_fail("lobby failed in '%s': %s" % [_step, reason])
		_client_finish())
	Net.host_left.connect(func(reason: String) -> void: _host_left_msg = reason)
	ProfileSave.medal_awarded.connect(func(pid: int, id: String) -> void: _medals_seen.append([pid, id]))   # T-299
	Lobbies.left.connect(func(reason: String) -> void:
		if reason == Net.HOST_LEFT:
			_host_left_msg = reason
		elif reason.contains("removed you"):   # T-303: kicked
			_kicked = true
			_kick_left_msg = reason)
	_goto("browse")
	Lobbies.start_browsing()


func _client_tick(delta: float) -> void:
	var map: MapRoot = get_tree().current_scene as MapRoot
	if _kicked and _step in ["wait_joined", "pick", "ready", "wait_match"]:
		_kicked = false
		_check("client_kicked_message", "" if _kick_left_msg.contains("removed you") else "left with '%s'" % _kick_left_msg)
		_goto("kicked")
	match _step:
		"kicked":
			if _step_t > 0.5:
				Lobbies.join(_code)   # refused at once: we remember the kick
				_goto("kicked_local")
		"kicked_local":
			if _kick_fails.size() >= 1:
				_check("client_kick_local_memory", "" if _kick_fails[0].contains("removed you from that lobby") else "'%s'" % _kick_fails[0])
				Lobbies._kicked_codes.clear()   # forget it: now the host must refuse the token itself
				Lobbies.join(_code)
				_goto("kicked_host")
			elif _step_t > 5.0:
				_fail("a join by code right after the kick wasn't refused")
				_client_finish()
		"kicked_host":
			if _kick_fails.size() >= 2:
				_check("client_kick_host_refuses", "" if _kick_fails[1].contains("join it again") else "'%s'" % _kick_fails[1])
				_kick_try_t = 0.0
				_goto("kicked_retry")
			elif Lobbies.state == LobbyService.State.IN_LOBBY and Net.local_player_id() != 0:
				_fail("the host let a kicked token straight back in")
				_goto("wait_joined")
			elif _step_t > 30.0:
				_fail("the host never refused the kicked token")
				_client_finish()
		"kicked_retry":
			if Lobbies.state == LobbyService.State.IN_LOBBY and Net.local_player_id() == 2:
				_check("client_rejoined_after_block", "")
				_goto("wait_joined")
			elif Lobbies.state == LobbyService.State.IDLE and _step_t - _kick_try_t > 2.0:
				_kick_try_t = _step_t
				Lobbies.join(_code)
			elif _step_t > 60.0:
				_fail("never got back in after the kick's block (fails %s)" % str(_kick_fails))
				_client_finish()
		"browse":
			if _step_t > 20.0:
				_fail("lobby %s never showed up in Browse" % _code)
				_goto("join")
		"join":
			Lobbies.stop_browsing()
			Lobbies.join(_code)   # typed in lower case: normalised to the 6-letter code
			_goto("wait_joined")
		"wait_joined":
			if Lobbies.state == LobbyService.State.IN_LOBBY and Net.local_player_id() == 2:
				if Net.character_of(2) == &"dutch":
					_fail("got the host's survivor")
				Lobbies.set_character("dutch")   # taken: must be refused
				_goto("pick")
			elif _step_t > 30.0:
				_fail("never got into the lobby")
				_client_finish()
		"pick":
			if _step_t > 1.0:
				if Net.character_of(2) == &"dutch":
					_fail("the host's survivor was handed out twice")
				Lobbies.set_character("wren")
				_goto("ready")
		"ready":
			if _step_t > 1.0:
				var cp: String = _card_problem(1, "host")   # T-301: the host's card reached the client
				if cp != "":
					_fail("the client doesn't see the host's card: " + cp)
				else:
					_notes.append("the client sees the host's card: [%s] %s" % [Net.identity(1)["tag"], Net.identity(1)["card"]["bg"]])
				var own: String = _card_problem(2, "client")
				if own != "":
					_fail("the client's own card didn't come back from the host: " + own)
				if Net.character_of(2) != &"wren":
					_fail("couldn't pick a free survivor (have %s)" % Net.character_of(2))
				# T-298: we see the host's identity, and our own came back from the host sanitized
				_check("identity_client_sees_host", _id_matches(_id_of(1), ID_HOST))
				_check("identity_client_echo_sanitized", _id_matches(_id_of(2), ID_CLIENT))
				_check("identity_client_echo_sanitized_ids", _id_sanitized(_id_of(2)))
				_set_identity(ID_CLIENT2, true)   # a change in the lobby (Customize): sent again, before readying up
				Net.send_identity()
				Lobbies.set_ready(true)
				_goto("wait_match")
		"wait_match":
			if map != null and map.session != null and map.session.begun and map.player != null:
				GameState.god_mode = true
				_check("identity_host_update_reached_client", _id_matches(_id_of(1), ID_HOST2))
				_notes.append("in the match over %s after %.1f s" % ["WebRTC" if Net.is_webrtc() else "ENet", _t])
				_goto("play")
			elif _step_t > 120.0:
				_fail("never got into the match")
				_client_finish()
		"play":
			# the bot (pid 3) is a puppet here, moving with its own gun
			var bot: Player = map.players.get(3) as Player if map != null else null
			if bot != null:
				if bot.is_bot:
					_fail("the bot is simulated on the client")
				if _bot_last != Vector3.INF:
					_bot_moved += bot.global_position.distance_to(_bot_last)
				_bot_last = bot.global_position
				var w: WeaponInstance = bot.weapons.current() if bot.weapons != null else null
				if w != null:
					_bot_gun = String(w.id)
			# T-302: the host's body here wears the HOST's outfit and holds the gun with the HOST's camo
			if not _rb_ok and map != null:
				_rb_last = _host_body_problem(map)
				if _rb_last == "":
					_rb_ok = true
					_check("remote_body_wears_host_outfit_and_camo", "")
			# Jakub (host-only, T-138): a puppet here, fed by the host's player stream
			var jak: Player = map.get_node_or_null("Jakub") as Player if map != null else null
			if jak != null and not _jakub_ok:
				if jak.is_bot:
					_fail("Jakub is simulated on the client")
					_jakub_ok = true
				elif jak.interp != null and not jak.interp.is_empty():
					_jakub_ok = true
					_notes.append("Jakub is a host-fed puppet on the client")
			# the bank online (T-138): a deposit moves our Scrip on the host and lands in our own profile
			if _step_t > 3.0 and _bank_t < 0.0 and Economy.get_scrip(2) >= 100:
				_bank_scrip0 = Economy.get_scrip(2)
				_bank_t = _step_t
				if BankAccount.deposit(2, 100) != 100:
					_fail("the bank refused a client deposit online")
			elif _bank_t > 0.0 and not _bank_ok and BankAccount.balance() >= 100 and Economy.get_scrip(2) <= _bank_scrip0 - 100:
				_bank_ok = true
				_notes.append("bank deposit round-trip %.2f s (balance %d)" % [_step_t - _bank_t, BankAccount.balance()])
			if not _sq_seen and int(ProfileSave.squad_totals.get("sq_boards_80", 0)) >= 2:
				_sq_seen = true
				_notes.append("the host's Squad Order total reached the client (%s)" % str(ProfileSave.squad_state()))
			if _through.has("flood") and not _flood_ok:
				var ct: TideController = get_tree().get_first_node_in_group(&"tide") as TideController
				if ct != null and ct.stage == &"spring" and ct.level > -1.3:
					_flood_ok = true
					_notes.append("the host's spring flood reached the client (level %.2f)" % ct.level)
			if _through.has("hard_truth") and map != null and map.director != null:
				if _ht_person == "":
					_ht_person = String(Net.character_of(3))
				for zz: Zombie in map.director.active_zombies():
					if str(zz.get_meta("person", "")) == _ht_person:
						_saw_body = true
						if zz.is_dormant():
							_saw_dormant = true
				if not _saw_crate and not get_tree().get_nodes_in_group(&"fallen_crates").is_empty():
					_saw_crate = true
					_notes.append("Hard Truth: the bot's death crate reached the client over WebRTC")
			if _through.has("sail") and not _sail_ok:
				var cs: UboatSail = get_tree().get_first_node_in_group(&"uboat_sail") as UboatSail
				if cs != null and cs.state == UboatSail.State.SAILING and cs.sail_t > 0.04:
					_sail_ok = true
					_notes.append("the boat sails on the client from the host's sail_t (%.2f)" % cs.sail_t)
			if _step_t > 200.0:
				_fail("the host never asked us to drop")
				_client_finish()
		"dropped":
			if _step_t > 1.0:
				if not Lobbies.can_rejoin():
					_fail("no rejoin offered after the drop")
					_client_finish()
					return
				_log("rejoining (%.0f s left)" % Lobbies.rejoin_seconds_left())
				Lobbies.rejoin()
				_goto("rejoin_wait")
		"rejoin_wait":
			if map != null and map != _old_map and Net.is_online() and Net.in_match and map.session != null and map.session.begun and map.player != null and not Net.rejoining:
				if Net.local_player_id() != 2:
					_fail("rejoined as pid %d, not 2" % Net.local_player_id())
				if Net.character_of(2) != &"wren":
					_fail("rejoined as %s, not wren" % Net.character_of(2))
				_check("identity_client_after_rejoin_own", _id_matches(_id_of(2), ID_CLIENT2))
				_check("identity_client_after_rejoin_host", _id_matches(_id_of(1), ID_HOST2))
				_notes.append("rejoined as pid %d after %.1f s" % [Net.local_player_id(), _step_t])
				_goto("after_rejoin")
			elif _step_t > 60.0:
				_fail("the rejoin never completed")
				_client_finish()
		"after_rejoin":
			var rep: Node = map.get_node_or_null("AfterAction") if map != null else null
			if rep != null and not _report_ok:
				_report_problem_last = _report_problem(rep)
				if _report_problem_last == "":
					_report_ok = true
					_check("after_action_report_client_both_summaries", "")
			if _go_seen_t < 0.0 and map != null and GameState.phase == GameState.Phase.GAME_OVER:
				_go_seen_t = _t
			if _host_left_msg != "":
				_goto("host_left")
			elif not _pa_voted and map != null and GameState.phase == GameState.Phase.GAME_OVER and bool(Net.play_again.get("open", false)) and (_go_seen_t >= 0.0 and _t - _go_seen_t > 14.0):
				# T-303: the host ended the match; vote "again" on the game-over screen's panel
				var go: AfterAction = null
				for ch: Node in map.get_children():
					if ch is AfterAction:
						go = ch
				_check("client_play_again_panel", "" if go != null and go.play_again != null else "no Play Again panel on the client's game over")
				_pa_voted = true
				_pa_old = map.get_instance_id()
				if go != null and go.play_again != null:
					go.play_again.vote("again")
				else:
					Lobbies.play_again_vote("again")
				_goto("pa_reload")
			elif _step_t > 90.0:
				_fail("the host never ended the match for Play Again")
				_client_finish()
		"pa_reload":
			if _host_left_msg != "":
				_fail("the host left before Play Again restarted")
				_goto("host_left")
			elif map != null and map.get_instance_id() != _pa_old and Net.in_match and map.session != null and map.session.begun and map.player != null:
				GameState.god_mode = true
				_check("client_play_again_same_code", "" if str(Net.lobby.get("code", "")) == LobbyService.normalize_code(_code)
					else "code %s, want %s" % [Net.lobby.get("code", ""), LobbyService.normalize_code(_code)])
				_check("client_play_again_same_pid", "" if Net.local_player_id() == 2 and Net.character_of(2) == &"wren"
					else "pid %d as %s" % [Net.local_player_id(), Net.character_of(Net.local_player_id())])
				var rs2: Array = ProfileSave.profile.get("recent_squad", [])
				_check("recent_squad_client", "" if not rs2.is_empty() and str((rs2[0] as Dictionary).get("name", "")) == "Hosty"
					and str((rs2[0] as Dictionary).get("survivor", "")) == "dutch" else "recent_squad %s" % str(rs2))
				_notes.append("Play Again restarted the match after %.1f s" % _step_t)
				_goto("after_again")
			elif _step_t > 100.0:
				_fail("Play Again never restarted the match on the client")
				_client_finish()
		"after_again":
			if _host_left_msg != "":
				_goto("host_left")
			elif _step_t > 60.0:
				_fail("the host never left")
				_client_finish()
		"host_left":
			if _host_left_msg != Net.HOST_LEFT:
				_fail("host-left message was '%s'" % _host_left_msg)
			else:
				_notes.append("saw '%s'" % _host_left_msg)
			if Net.is_online():
				_fail("still online after the host left")
			_client_finish()


## UPDATE 22 (T-305): "" when the report screen shows both humans' XP reports (pids 1 and 2), else what is missing.
func _report_problem(rep: Node) -> String:
	var shown: Dictionary = rep.get("shown_summaries")
	var net_keys: Array = Net.summaries.keys()
	if not (shown.has(1) and shown.has(2)):
		return "the screen shows summaries for %s, the net set holds %s" % [str(shown.keys()), str(net_keys)]
	if rep.call("column_count") != 2:
		return "%d columns, expected 2" % int(rep.call("column_count"))
	for pid: int in [1, 2]:
		if not (Net.summaries.has(pid) and (Net.summaries[pid] as Dictionary).get("v", 0) == 1):
			return "no trimmed summary from pid %d in the net set" % pid
	return ""


func _client_finish() -> void:
	if _done:
		return
	_done = true
	if not _report_ok:
		_fails.append("the client never reached the After-Action Report with both summaries (%s)" % _report_problem_last)
	if _bot_moved < 0.5:
		_fails.append("the bot puppet never moved on the client (%.2f m)" % _bot_moved)
	if _bot_gun == "":
		_fails.append("the bot puppet never got its gun")
	else:
		_notes.append("bot puppet moved %.1f m, gun %s" % [_bot_moved, _bot_gun])
	if not _jakub_ok and _map_id == MAP_ID:   # (Jakub is Map 0's)
		_fails.append("never saw Jakub as a host-fed puppet")
	if _through.has("flood") and not _flood_ok:
		_fails.append("the spring flood never reached the client")
	if _through.has("sail") and not _sail_ok:
		_fails.append("the boat never sailed on the client")
	if _through.has("hard_truth"):
		if not (_saw_body and _saw_dormant):
			_fails.append("Hard Truth: never saw the bot's body lying (%s: body %s, dormant %s)" % [_ht_person, str(_saw_body), str(_saw_dormant)])
		if not _saw_crate:
			_fails.append("Hard Truth: the death crate never reached the client")
	if not _rb_ok:
		_check("remote_body_wears_host_outfit_and_camo", _rb_last)
	if not _sq_seen:
		_fails.append("the host's Squad Order total never reached the client (%s)" % str(ProfileSave.squad_state()))
	elif _sq_credit < 2:
		_fails.append("the client never credited the Squad Order total to its own profile (progress %d)" % _sq_credit)
	else:
		_notes.append("the client credited the squad total at the match end (progress %d)" % _sq_credit)
	if not _bank_ok:
		_fails.append("the client's bank deposit never round-tripped (balance %d)" % BankAccount.balance())
	# T-299: the host's medal reached the client and the client (its owner) credited it
	if not _medals_seen.has([2, "medal_door_crew"]):
		_fails.append("the host's medal never reached the client (saw %s)" % str(_medals_seen))
	elif int((ProfileSave.profile.get("medals", {}) as Dictionary).get("medal_door_crew", 0)) < 1:
		_fails.append("the client saw its medal but didn't credit it")
	else:
		_notes.append("medals seen on the client: %s" % str(_medals_seen))
	var res: Dictionary = {"pass": _fails.is_empty(), "fails": Array(_fails), "notes": Array(_notes)}
	var f: FileAccess = FileAccess.open(RESULT_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(res))
		f.close()
	_log("RESULT: %s" % ("PASS" if _fails.is_empty() else "FAIL"))
	if Net.is_online():
		Net.leave("")
	get_tree().create_timer(0.5).timeout.connect(func() -> void: get_tree().quit(0 if _fails.is_empty() else 1))


# ================================================================== shared

## T-298: this side's identity in its own profile: squad tag (as typed), calling card, title, the last outfit that
## exists for its survivor (the default when outfits.json has none yet), a camo on the M1911. `junk` adds what the
## host must clean: an unknown outfit for Peg and an unknown weapon.
func _set_identity(want: Dictionary, junk: bool) -> void:
	var p: Dictionary = ProfileSave.profile
	(p["card"] as Dictionary)["tag"] = str(want.get("raw_tag", want["tag"]))
	(p["card"] as Dictionary)["title"] = "title_recruit"
	(p["equipped"] as Dictionary)["calling_card"] = str(want["bg"])
	var s: String = str(want["survivor"])
	(p["outfits"] as Dictionary)[s] = _outfit_for(s)
	p["weapon_cosmetics"] = {"m1911": {"camo": str(want["camo"]), "charm": "", "stamp": ""}}
	if junk:
		(p["outfits"] as Dictionary)["peg"] = "outfit_not_a_real_one"
		(p["weapon_cosmetics"] as Dictionary)["not_a_gun"] = {"camo": "gold", "charm": "", "stamp": ""}
	Net.invalidate_identity()


## T-302 (client): "" when our RemoteBody for the host wears the host's outfit for Dutch and, while the host holds the
## plain M1911, shows the host's camo (ID_HOST2) rather than the one our own profile chose for that gun.
func _host_body_problem(map: MapRoot) -> String:
	var hp: Player = map.players.get(1) as Player
	if hp == null or hp.remote_body == null:
		return "no body for the host"
	var rb: RemoteBody = hp.remote_body
	var want_o: String = _outfit_for(str(ID_HOST2["survivor"]))
	if rb.outfit_id != want_o:
		return "outfit %s, want the host's %s" % [rb.outfit_id, want_o]
	if rb.person != null and rb.person.outfit != want_o:
		return "the modelled body wears %s, want %s" % [rb.person.outfit, want_o]
	if String(rb._weapon_id) != "m1911":
		return "the host holds %s (waiting for the M1911)" % rb._weapon_id
	var mine: String = str(((ProfileSave.profile.get("weapon_cosmetics", {}) as Dictionary).get("m1911", {}) as Dictionary).get("camo", ""))
	if String(rb.camo_id) != str(ID_HOST2["camo"]):
		return "camo %s, want the host's %s (ours is %s)" % [rb.camo_id, ID_HOST2["camo"], mine]
	if String(rb.camo_id) == mine:
		return "the camo is our own profile's"
	_notes.append("the host's body: outfit %s, M1911 camo %s (ours: %s)" % [rb.outfit_id, rb.camo_id, mine])
	return ""


static func _outfit_for(survivor: String) -> String:
	var ids: Array = Cosmetics.outfits_for(survivor)
	return str(ids[ids.size() - 1])


func _id_of(pid: int) -> Dictionary:
	var d: Variant = (Net.roster.get(pid, {}) as Dictionary).get("identity", null)
	return d as Dictionary if d is Dictionary else {}


## "" when `d` carries what `want` set, else what differs.
func _id_matches(d: Dictionary, want: Dictionary) -> String:
	if d.is_empty():
		return "no identity"
	var bad: PackedStringArray = []
	if str(d.get("tag", "")) != str(want["tag"]):
		bad.append("tag %s, want %s" % [d.get("tag", ""), want["tag"]])
	var card: Dictionary = d.get("card", {}) if d.get("card", {}) is Dictionary else {}
	if str(card.get("bg", "")) != str(want["bg"]):
		bad.append("card %s, want %s" % [card.get("bg", ""), want["bg"]])
	if str(card.get("title", "")) != "title_recruit":
		bad.append("title %s" % card.get("title", ""))
	var s: String = str(want["survivor"])
	var outs: Dictionary = d.get("outfits", {}) if d.get("outfits", {}) is Dictionary else {}
	if str(outs.get(s, "")) != _outfit_for(s):
		bad.append("outfit %s for %s, want %s" % [outs.get(s, ""), s, _outfit_for(s)])
	var weps: Dictionary = d.get("weapons", {}) if d.get("weapons", {}) is Dictionary else {}
	var w: Dictionary = weps.get("m1911", {}) if weps.get("m1911", {}) is Dictionary else {}
	if str(w.get("camo", "")) != str(want["camo"]):
		bad.append("m1911 camo %s, want %s" % [w.get("camo", ""), want["camo"]])
	return "; ".join(bad)


## "" when the host cleaned the client's junk: the unknown outfit is the default, the unknown weapon is gone, the tag
## is A-Z 0-9 only, the blob is under the size cap.
func _id_sanitized(d: Dictionary) -> String:
	if d.is_empty():
		return "no identity"
	var bad: PackedStringArray = []
	var outs: Dictionary = d.get("outfits", {}) if d.get("outfits", {}) is Dictionary else {}
	if str(outs.get("peg", "")) != "default":
		bad.append("Peg's unknown outfit kept (%s)" % outs.get("peg", ""))
	var weps: Dictionary = d.get("weapons", {}) if d.get("weapons", {}) is Dictionary else {}
	if weps.has("not_a_gun"):
		bad.append("an unknown weapon kept")
	if PlayerIdentity.clean_tag(str(d.get("tag", ""))) != str(d.get("tag", "")):
		bad.append("tag not clean: %s" % d.get("tag", ""))
	if JSON.stringify(d).length() > PlayerIdentity.SIZE_CAP:
		bad.append("over the size cap")
	return "; ".join(bad)


# ================================================================== gestures, chalk, quick chat (T-304)

## This side's three asks: a gesture and a quick-chat line from its own wheel, and a chalk on a wall it turns to face (the
## first of 16 directions with a world hit within 4 m that ChalkRules accepts). A client's asks go to the host and come
## back relayed to both; the host's own are judged in place and relayed to the client.
func _social_actions(who: String) -> void:
	var soc: SquadSocial = SquadSocial.of(get_tree())
	var map: MapRoot = get_tree().current_scene as MapRoot
	if soc == null or map == null or map.player == null:
		_fail("%s: no SquadSocial on this peer" % who)
		return
	var g: Dictionary = soc.request_gesture("gesture_wave" if who == "client" else "gesture_salute")
	var q: Dictionary = soc.request_quick_chat("qc_on_me" if who == "client" else "qc_follow")
	if not bool(g["ok"]):
		_fail("%s: the gesture ask was refused locally (%s)" % [who, g["reason"]])
	if not bool(q["ok"]):
		_fail("%s: the quick-chat ask was refused locally (%s)" % [who, q["reason"]])
	var body: Player = map.player
	var from: Vector3 = body.camera.global_position
	var cc: Dictionary = SquadSocial.cfg()["chalk"]
	var done: bool = false
	var why: Dictionary = {}
	for i: int in 48:
		var yaw: float = TAU * float(i) / 48.0
		var dir: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
		var h: Dictionary = soc.view_hit(from, dir, 4.8, body)
		if h.is_empty():
			why["open"] = int(why.get("open", 0)) + 1
			continue
		if absf((h["normal"] as Vector3).y) > 0.3:
			why["floor"] = int(why.get("floor", 0)) + 1
			continue
		var verdict: String = ChalkRules.verdict(get_tree(), h["collider"] as Node, h["position"] as Vector3, cc)
		if verdict != "":
			why[verdict] = int(why.get(verdict, 0)) + 1
			continue
		body.rotation.y = atan2(-dir.x, -dir.z)
		var r: Dictionary = soc.request_chalk()
		done = bool(r["ok"])
		if done:
			_log("%s: chalk asked at %s" % [who, str(h["position"])])
			break
		why["refused " + str(r["reason"])] = int(why.get("refused " + str(r["reason"]), 0)) + 1
	if not done:
		_fail("%s: no wall to chalk within reach of the spawn (or the ask was refused): %s" % [who, str(why)])


## "" when `soc` saw `pid` do a gesture, say a line and chalk (and the bodies / marks show it).
func _social_problem(soc: SquadSocial, pid: int, gesture_id: String, line_id: String) -> String:
	var bad: PackedStringArray = []
	var kinds: Dictionary = {}
	for e: Variant in soc.events:
		var ed: Dictionary = e
		if int(ed["pid"]) == pid:
			kinds[str(ed["kind"])] = str(ed["id"])
	if str(kinds.get("gesture", "")) != gesture_id:
		bad.append("gesture %s, want %s" % [kinds.get("gesture", "none"), gesture_id])
	if str(kinds.get("quick_chat", "")) != line_id:
		bad.append("quick chat %s, want %s" % [kinds.get("quick_chat", "none"), line_id])
	if not kinds.has("chalk"):
		bad.append("no chalk")
	elif not (soc.chalks.get(pid) is ChalkMark and is_instance_valid(soc.chalks[pid])):
		bad.append("the chalk decal isn't there")
	return "; ".join(bad)


## Host, 6 s after the asks: the client's three arrived, were judged and relayed (events are logged when shown, and the
## host shows only what it relayed), the client's body played the gesture, the numbers and the ping are in.
func _host_social_checks() -> void:
	var soc: SquadSocial = SquadSocial.of(get_tree())
	if soc == null:
		_fail("no SquadSocial on the host")
		return
	_check("social_client_asks_reached_host_and_were_relayed", _social_problem(soc, 2, "gesture_wave", "qc_on_me"))
	_check("social_host_own_asks_judged", _social_problem(soc, 1, "gesture_salute", "qc_follow"))
	var map: MapRoot = get_tree().current_scene as MapRoot
	var p2: Player = map.players.get(2) as Player if map != null else null
	_check("social_gesture_on_the_clients_body_on_the_host", "" if p2 != null and p2.remote_body != null and soc.events.any(func(e: Dictionary) -> bool: return int(e["pid"]) == 2 and str(e["kind"]) == "gesture") else "no gesture on pid 2's body")
	_check("social_ping_measured_for_the_client", "" if soc.ping_of(2) >= 0 else "no ping for pid 2 (%s)" % str(soc.rtt_ms))
	_check("social_numbers_counted_on_the_host", "" if int(soc.numbers(1)["heads"]) >= 1 else "heads %s" % str(soc.numbers(1)))


## Client, 5 s after its asks: the host's relays reached it (its own back, and the host's three), pid 1's body played the
## gesture, the host's headshots were counted from the relayed kills, the ping came with the state broadcast.
func _client_social_checks() -> void:
	var soc: SquadSocial = SquadSocial.of(get_tree())
	if soc == null:
		_fail("no SquadSocial on the client")
		return
	_check("social_host_relay_reached_the_client_own_back", _social_problem(soc, 2, "gesture_wave", "qc_on_me"))
	_check("social_host_own_actions_reached_the_client", _social_problem(soc, 1, "gesture_salute", "qc_follow"))
	_check("social_numbers_reached_the_client", "" if int(soc.numbers(1)["heads"]) >= 1 else "heads %s" % str(soc.numbers(1)))
	_check("social_ping_reached_the_client", "" if soc.ping_of(2) >= 0 else "no ping for pid 2 (%s)" % str(soc.rtt_ms))
	var rows: Array = CoopHud.board_rows(Net.session, null, soc)
	var me_row: Dictionary = {}
	var host_row: Dictionary = {}
	for r: Dictionary in rows:
		if bool(r.get("you", false)):
			me_row = r
		if int(r["pid"]) == 1:
			host_row = r
	_check("social_scoreboard_row_has_ping_and_host_marker", "" if not me_row.is_empty() and int(me_row["ping"]) >= 0 and bool(host_row.get("host", false)) else "rows %s" % str(rows))


func _check(check_name: String, problem: String) -> void:
	if problem == "":
		_notes.append("CHECK %s: PASS" % check_name)
		_log("CHECK %s: PASS" % check_name)
	else:
		_fail("CHECK %s: FAIL (%s)" % [check_name, problem])

func _qa_send(what: String, data: Dictionary) -> void:
	if Net.is_online():
		rpc("_qa", what, data)


@rpc("any_peer", "call_remote", "reliable")
func _qa(what: String, _data: Dictionary) -> void:
	_log("got '%s'" % what)
	if _role == "client":
		match what:
			"drop":
				_log("dropping the connection (simulated)")
				ProfileSave.finish_match()   # the match ends for this peer: it credits the squad totals to its profile (T-300)
				_sq_credit = ProfileSave.board_progress("squad", "sq_boards_80")
				_old_map = get_tree().current_scene
				Net.leave.call_deferred("")   # as if the link died: LobbyService keeps the session for a rejoin
				_goto("dropped")
			"social":
				_social_actions("client")
				get_tree().create_timer(5.0).timeout.connect(_client_social_checks)
			"host_leaving":
				pass
			"act2":
				var th: Array = _data.get("through", [])
				get_tree().create_timer(1.5).timeout.connect(func() -> void: _client_act2(th))


func _physics_process(delta: float) -> void:
	if _done:
		return
	_t += delta
	_step_t += delta
	if _role == "host":
		if _t > HOST_TIMEOUT:
			_fail("host timeout in step '%s'" % _step)
			_finish()
			return
		_host_tick(delta)
		if _child_pid > 0 and _t > 5.0 and not OS.is_process_running(_child_pid) and _step != "wait_result" and _step != "leave":
			_fail("the client process exited early (step '%s')" % _step)
			_finish()
	else:
		if _t > CLIENT_TIMEOUT:
			_fail("client timeout in step '%s'" % _step)
			_client_finish()
			return
		_client_tick(delta)


func _finish() -> void:
	if _done:
		return
	if _role != "host":
		_client_finish()
		return
	_done = true
	_kill_child()
	var ok: bool = _fails.is_empty()
	if not ok:
		var f: FileAccess = FileAccess.open("user://_qa_webrtc_client.log", FileAccess.READ)
		if f != null:
			print("[webrtc] --- client log ---")
			print(f.get_as_text())
			f.close()
	for n: String in _notes:
		print("[webrtc] " + n)
	for f2: String in _fails:
		print("[webrtc] FAIL: " + f2)
	print("[webrtc] RESULT: %s" % ("PASS" if ok else "FAIL"))
	if Net.is_online():
		Net.leave("")
	get_tree().quit(0 if ok else 1)


func _kill_child() -> void:
	if _child_pid > 0 and OS.is_process_running(_child_pid):
		OS.kill(_child_pid)
	_child_pid = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _role == "host":
			_kill_child()
