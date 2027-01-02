extends Node
## Online co-op (M7): ENet through Godot's high-level multiplayer API, host-authoritative (D-064).
##
## Offline (the default) is the solo game, untouched: no peer, no NetMatch node, and every `is_*` check
## below is a plain enum compare, so solo play has no network overhead or behaviour change.
##
## Lobby: host_game() / join_game() / leave(). Peers map to player ids 1..4 (the host is always 1), each
## with a unique character. The host picks the map; start_match() sends everyone into it with one match seed.
##
## In a match every RPC goes through this autoload (its node path exists on every peer from boot, so nothing
## arrives "too early" for a scene that is still loading) and is handed to `session`, the map's NetMatch,
## which owns player, zombie, world and manager replication.
## Clients send inputs/requests (their own movement, shot rays and hits, interact requests); the host runs
## RoundManager, ZombieDirector, Economy, PowerupManager, PerkManager, CrateManager and QuestManager.
##
## Transports (UPDATE 09 section 2a, T-138): ENet (host_game / join_game, direct IP: LAN and dev) or WebRTC
## (host_online / join_online: peer to peer through a lobby's signaling channel, no ports opened; RtcTransport).
## Both end as a MultiplayerPeer under the same rpcs, so nothing above this file knows which one is in use.
## Online extras (both transports): bots fill empty slots when `fill_bots` is on (roster rows with "bot": true and
## peer 0, simulated on the host), a client that drops comes back within `rejoin_grace_s` with its session
## token to the same pid and body (its slot is a bot meanwhile when fill_bots is on), and the host leaving ends the
## match for everyone with "The host left the match." (no host migration).

signal roster_changed
## UPDATE 22 (T-305): the set of After-Action summaries changed (a peer's arrived).
signal summaries_changed
signal joined
signal join_failed(reason: String)
signal disconnected(reason: String)
signal console_reply(text: String)
## Every peer, when a match (or a rejoin into one) begins loading.
signal match_started(scene: String, seed_value: int)
## Client: the host ended the session (closed the game, left, or the connection to it died).
signal host_left(reason: String)
## Host: a client dropped mid-match (`as_bot`: its slot is a bot until it returns) / came back.
signal player_dropped(pid: int, as_bot: bool)
signal player_rejoined(pid: int)
## UPDATE 22 section 6 (T-303), every peer: the Play Again vote opened, a vote came in, or it closed. `tally`:
## {open, again, lobby, leave, voted, humans, result ("" while open, "again" / "lobby"), seconds_left, votes}.
signal play_again_changed(tally: Dictionary)
## T-303, client: the host removed us from the lobby (`seconds`: how long that host refuses our token).
signal kicked(seconds: float)

enum Mode { OFFLINE, HOST, CLIENT }
enum Transport { ENET, WEBRTC }

const HOST_LEFT: String = "The host left the match."
const LOST_HOST: String = "Lost the connection to the host."

const CHARACTERS: PackedStringArray = ["dutch", "peg", "deacon", "wren"]
const DISPLAY: Dictionary = {"dutch": "Dutch", "peg": "Peg", "deacon": "Deacon", "wren": "Wren", "jakub": "Jakub",
	"trudi": "Trudi", "ammer": "Gustl", "petersen": "Petersen", "jette": "Jette"}   # T-135

var mode: Mode = Mode.OFFLINE
var transport: Transport = Transport.ENET
var local_pid: int = 1
## pid -> {"peer": int, "character": String, "ready": bool, "egg_slot": bool, "name": String, "bot": bool,
## "away": bool}. Bots have peer 0; "away" marks a dropped human inside its rejoin grace.
var roster: Dictionary = {}
## The lobby this session belongs to (LobbyService's row: code, map_id, max_players ...); {} for ENet / offline.
var lobby: Dictionary = {}
## Host: empty slots (up to `slots`) become bots at the match start, and a dropped client's slot becomes a bot.
var fill_bots: bool = false
## Players a match holds (humans + bots), the lobby's max_players; 0 = net.json max_players.
var slots: int = 0
## This peer's display name (shown in the roster and the lobby list).
var my_name: String = "Player"
## UPDATE 22: the local identity, cached for offline reads (Net.identity).
var _local_identity: Dictionary = {}
## UPDATE 22 (T-298): the identities Net.identity() had to build (bots, companions, a human who sent none yet), by
## "pid:survivor". Building one reads two data files and sanitizes; the HUD asks every frame. Cleared whenever the
## roster changes, the profile is saved, or send_identity() runs.
var _identity_cache: Dictionary = {}
## Client: the token that proves "I was here" when rejoining after a drop (LobbyService keeps it).
var session_token: String = ""
## Makes the WebRTC signaling channel for a lobby (LobbyService sets it: Supabase or the mock relay).
var signaling_factory: Callable = Callable()
## ICE servers for WebRTC; {} = from online.json (stun list + optional turn).
var ice_override: Dictionary = {}
## Client: true while loading back into a running match after a drop.
var rejoining: bool = false
# Only original AI slots can be offered for late entry. A departed human
# keeps their slot closed to strangers even after the grace period expires.
var _front_reserves: Array[int] = []
## The main menu reads this once: open the online lobby screen (after the host left / a drop).
var reopen_lobby: bool = false
var _rtc: RtcTransport = null
var _tokens: Dictionary = {}      # host: session token -> pid
var _dropped: Dictionary = {}     # host: pid -> {"token": String, "until": msec, "bot": bool}
var _host_bye: bool = false       # client: the host announced it is leaving
var _lingering: Array[MultiplayerPeer] = []   # peers of a session just left, polled until they close
const LINGER_S: float = 0.6
var session: NetMatch = null
var match_seed: int = 0
var map_scene: String = ""
var in_match: bool = false
## UPDATE 22 (T-305): pid -> that peer's trimmed After-Action summary (AfterAction.trim_summary); cleared when a match starts.
var summaries: Dictionary = {}
var last_error: String = ""
## True while a client applies something the host sent (a puppet call must not be forwarded back).
var applying: bool = false
var _peer_pid: Dictionary = {}    # peer id -> pid
## T-303 (host): kicked session tokens -> the msec (Time.get_ticks_msec + kick_clock_offset_ms) they may join again.
var _kick_blocks: Dictionary = {}
## T-303: added to the kick clock (the smokes and tests step time instead of waiting 30 s).
var kick_clock_offset_ms: int = 0
## T-303 (host): hellos refused because the token was kicked a moment ago (smoke_webrtc reads it).
var kick_refusals: int = 0
## T-303, every peer: the Play Again vote at the match end: {"open": bool, "votes": {pid: choice}, "result": String,
## "left_ms": int (host: the msec it closes)}. {} when there is none.
var play_again: Dictionary = {}
## T-303 (host): what the last start_match started, so Play Again restarts the same setup.
var _last_setup: Dictionary = {}
## T-303: this player's own Classic Rules / Easter Egg Mode while a lobby's settings apply to the match ({} = none).
var _rules_saved: Dictionary = {}
var _feel_saved: Dictionary = {}   # T-357: the player's own feel values while a lobby's preset plays
var _connect_left: float = -1.0
var _cfg: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg = GLData.table("net")
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	roster_changed.connect(invalidate_identity)   # UPDATE 22 (T-298): Net.identity()'s cache follows the roster


func cfg() -> Dictionary:
	return _cfg


# ================================================================== queries (cheap: called from hot paths)

func is_online() -> bool:
	return mode != Mode.OFFLINE


func is_host() -> bool:
	return mode == Mode.HOST


func is_client() -> bool:
	return mode == Mode.CLIENT


## The host and offline play own the simulation; a client only mirrors it.
func is_authority() -> bool:
	return mode != Mode.CLIENT


## Host with a live session: authority-side code should replicate what it does.
func replicating() -> bool:
	return mode == Mode.HOST and session != null


## Host: run `method(args)` on `node` on every client too (world presentation, D-067). No-op otherwise.
func mirror(node: Node, method: StringName, args: Array = []) -> void:
	if mode == Mode.HOST and session != null:
		session.world_call(node, method, args)


## Host: play a 3D sound for everyone (the host plays its own copy as usual).
func sfx_all(key: String, pos: Vector3, db: float = 0.0) -> void:
	if mode == Mode.HOST and session != null:
		session.sfx_all(key, pos, db)


func local_player_id() -> int:
	return local_pid


func is_local_player(pid: int) -> bool:
	return pid == local_pid


func player_ids() -> Array[int]:
	var out: Array[int] = []
	for pid: Variant in roster.keys():
		out.append(int(pid))
	out.sort()
	return out


func peer_of(pid: int) -> int:
	return int((roster.get(pid, {}) as Dictionary).get("peer", 0))


func pid_of_peer(peer: int) -> int:
	return int(_peer_pid.get(peer, 0))


func character_of(pid: int) -> StringName:
	if not is_online():
		return GameState.character_of(pid)   # solo with AI teammates: each bot plays its own survivor

	if roster.has(pid):
		return StringName(str((roster[pid] as Dictionary).get("character", "dutch")))
	# T-297: Jakub and the map companions are no roster players; their bodies register their survivor in
	# GameState.characters on every peer. Before, they fell through to "dutch" online (two Dutches on the scoreboard).
	return StringName(GameState.characters.get(pid, &"dutch"))


func display_name(pid: int) -> String:
	return str(DISPLAY.get(String(character_of(pid)), "Player %d" % pid))


## T-297: the name players read for a pid on the HUD, the scoreboard and the nameplates. A human shows their username
## (the lobby name online, the profile's name for you in solo); bots and companions keep their survivor's name.
func label_name(pid: int) -> String:
	if is_online():
		var r: Dictionary = roster.get(pid, {})
		if not r.is_empty() and not bool(r.get("bot", false)):
			var n: String = str(r.get("name", "")).strip_edges()
			if n != "":
				return n
	elif pid == local_player_id() and not GameState.is_bot(pid) and ProfileSave.profile.has("display_name"):
		return clean_name(str(ProfileSave.profile["display_name"]))
	return display_name(pid)


## The person behind a pid: their lobby display name ("Bot" for a bot), else the survivor's name.
func player_name(pid: int) -> String:
	var r: Dictionary = roster.get(pid, {})
	if bool(r.get("bot", false)):
		return "Bot (%s)" % display_name(pid)
	var n: String = str(r.get("name", ""))
	return n if n != "" else display_name(pid)


func is_bot_pid(pid: int) -> bool:
	return bool((roster.get(pid, {}) as Dictionary).get("bot", false))


func bot_pids() -> Array[int]:
	var out: Array[int] = []
	for pid: int in player_ids():
		if is_bot_pid(pid):
			out.append(pid)
	return out


func human_pids() -> Array[int]:
	var out: Array[int] = []
	for pid: int in player_ids():
		if not is_bot_pid(pid):
			out.append(pid)
	return out


func max_slots() -> int:
	var cap: int = int(_cfg.get("max_players", 4))
	return clampi(slots, 1, cap) if slots > 0 else cap


func is_webrtc() -> bool:
	return mode != Mode.OFFLINE and transport == Transport.WEBRTC


func player_color(pid: int) -> Color:
	var cols: Array = _cfg.get("player_colors", [])
	if cols.is_empty():
		return Color.WHITE
	return Color(str(cols[clampi(pid - 1, 0, cols.size() - 1)]))


func all_ready() -> bool:
	for pid: Variant in roster.keys():
		var r: Dictionary = roster[pid]
		if not bool(r.get("ready", false)) and not bool(r.get("bot", false)):
			return false
	return true


# ================================================================== lobby

## Hosts on `port`. `bind_ip` "*" listens on every interface (LAN play); tests pass "127.0.0.1".
func host_game(port: int = -1, bind_ip: String = "*") -> Error:
	leave("")
	if port <= 0:
		port = int(_cfg.get("port", 24785))
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_ip)
	var err: Error = peer.create_server(port, maxi(1, int(_cfg.get("max_players", 4)) - 1))
	if err != OK:
		last_error = "Couldn't host on port %d (%s)." % [port, error_string(err)]
		return err
	multiplayer.multiplayer_peer = peer
	transport = Transport.ENET
	_become_host()
	return OK


## Host bookkeeping shared by both transports: pid 1, the host's roster row.
func _become_host() -> void:
	mode = Mode.HOST
	local_pid = 1
	_peer_pid = {1: 1}
	_tokens.clear()
	_dropped.clear()
	roster = {1: {"peer": 1, "character": String(GameState.character_id), "ready": true, "egg_slot": _egg_slot(),
		"kits": Muster.profile_kits(), "name": my_name,   # the Muster (T-079): every survivor's sidearm and Field Habits
		"identity": PlayerIdentity.sanitize(PlayerIdentity.build_local())}}   # UPDATE 22 (T-297)
	last_error = ""
	roster_changed.emit()


func join_game(ip: String, port: int = -1) -> Error:
	leave("")
	if port <= 0:
		port = int(_cfg.get("port", 24785))
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(ip.strip_edges(), port)
	if err != OK:
		last_error = "Couldn't connect to %s:%d (%s)." % [ip, port, error_string(err)]
		return err
	multiplayer.multiplayer_peer = peer
	transport = Transport.ENET
	mode = Mode.CLIENT
	local_pid = 0
	roster.clear()
	last_error = ""
	_connect_left = float(_cfg.get("connect_timeout_seconds", 8.0))
	return OK


## Hosts a lobby over WebRTC (T-138). `lobby_row` is LobbyService's row (code, map_id, max_players, fill_bots).
## The game is reachable as soon as the signaling channel is joined; clients connect peer to peer.
func host_online(lobby_row: Dictionary) -> Error:
	leave("")
	if not RtcTransport.available():
		last_error = "Online play needs WebRTC, which this build doesn't have (addons/webrtc missing)."
		return ERR_UNAVAILABLE
	var sig: NetSignaling = _make_signaling()
	if sig == null:
		last_error = "No lobby service is configured."
		return ERR_UNCONFIGURED
	_rtc = RtcTransport.new()
	_rtc.name = "Rtc"
	_rtc.ice = _ice()
	add_child(_rtc)
	var err: Error = _rtc.start_host(sig, str(lobby_row.get("code", "")))
	if err != OK:
		last_error = "Couldn't open the lobby channel (%s)." % error_string(err)
		_drop_rtc()
		return err
	multiplayer.multiplayer_peer = _rtc.peer
	transport = Transport.WEBRTC
	lobby = lobby_row.duplicate(true)
	fill_bots = bool(lobby.get("fill_bots", false))
	slots = int(lobby.get("max_players", 0))
	_become_host()
	return OK


## Joins a lobby over WebRTC (T-138): the signaling handshake, then the usual hello / welcome. `token` is the
## session token (a rejoin within the grace gets the old pid back). Fails with join_failed after the timeout.
func join_online(lobby_row: Dictionary, token: String = "") -> Error:
	leave("")
	if not RtcTransport.available():
		last_error = "Online play needs WebRTC, which this build doesn't have (addons/webrtc missing)."
		return ERR_UNAVAILABLE
	var sig: NetSignaling = _make_signaling()
	if sig == null:
		last_error = "No lobby service is configured."
		return ERR_UNCONFIGURED
	_rtc = RtcTransport.new()
	_rtc.name = "Rtc"
	_rtc.ice = _ice()
	add_child(_rtc)
	_rtc.client_peer_ready.connect(func(p: WebRTCMultiplayerPeer) -> void: multiplayer.multiplayer_peer = p)
	_rtc.setup_failed.connect(_on_rtc_failed)
	_rtc.host_gone.connect(_on_rtc_host_gone)
	var err: Error = _rtc.start_client(sig, str(lobby_row.get("code", "")), {"name": my_name})
	if err != OK:
		last_error = "Couldn't open the lobby channel (%s)." % error_string(err)
		_drop_rtc()
		return err
	transport = Transport.WEBRTC
	mode = Mode.CLIENT
	local_pid = 0
	roster.clear()
	lobby = lobby_row.duplicate(true)
	session_token = token
	last_error = ""
	_connect_left = float(GLData.table("online").get("connect_timeout_s", 15.0))
	return OK


func _make_signaling() -> NetSignaling:
	if signaling_factory.is_valid():
		return signaling_factory.call() as NetSignaling
	var o: Dictionary = GLData.table("online")
	if str(o.get("supabase_url", "")) == "":
		return null
	return SupabaseSignaling.new(str(o["supabase_url"]), str(o.get("supabase_anon_key", "")))


func _ice() -> Dictionary:
	if not ice_override.is_empty():
		return ice_override
	return RtcTransport.ice_config(GLData.table("online"))


## Keeps a closed session's peer polled for a moment (its last reliable messages still go out), then closes it.
func _linger_close(peer: MultiplayerPeer, rtc: RtcTransport) -> void:
	_lingering.append(peer)
	if rtc != null and is_instance_valid(rtc):
		rtc.say_bye()
	get_tree().create_timer(LINGER_S, true, false, true).timeout.connect(func() -> void:
		_lingering.erase(peer)
		if rtc != null and is_instance_valid(rtc):
			rtc.close()
			rtc.queue_free()
		peer.close())


func _drop_rtc() -> void:
	if _rtc != null and is_instance_valid(_rtc):
		_rtc.close()
		_rtc.queue_free()
	_rtc = null


func _on_rtc_failed(reason: String) -> void:
	print("[net] the connection could not be set up: %s" % reason)
	if is_client() and local_pid == 0:
		leave(reason)
		join_failed.emit(reason)


func _on_rtc_host_gone(reason: String) -> void:
	if not is_client():
		return
	if local_pid == 0:
		leave(reason)
		join_failed.emit(reason)
	else:
		_host_bye = true
		_on_server_disconnected()


## Closes the connection and returns to offline play. `reason` is shown by the main menu.
func leave(reason: String = "") -> void:
	var was_online: bool = mode != Mode.OFFLINE
	if session != null and is_instance_valid(session):
		session.shutdown()
	session = null
	var old_peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if old_peer != null and not (old_peer is OfflineMultiplayerPeer):
		var has_peers: bool = multiplayer.get_peers().size() > 0
		if mode == Mode.HOST and has_peers:
			_rpc_bye.rpc(HOST_LEFT)   # the clients learn the host left (not "lost the connection")
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		if has_peers:
			_linger_close(old_peer, _rtc)   # let the goodbye (and the WebRTC close) go out before closing
		else:
			if _rtc != null and is_instance_valid(_rtc):
				_rtc.close()
				_rtc.queue_free()
			old_peer.close()
		_rtc = null
	_drop_rtc()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	mode = Mode.OFFLINE
	transport = Transport.ENET
	local_pid = 1
	roster.clear()
	_peer_pid.clear()
	_tokens.clear()
	_dropped.clear()
	_front_reserves.clear()
	in_match = false
	rejoining = false
	_connect_left = -1.0
	lobby = {}
	fill_bots = false
	slots = 0
	_kick_blocks.clear()
	play_again = {}
	_last_setup = {}
	restore_own_rules()   # T-303: the lobby's Classic Rules / Egg Mode were for its matches only
	GameState.player_ids = [1]
	GameState.characters = {}
	GameState.bot_ids = []
	if reason != "":
		last_error = reason
	if was_online:
		disconnected.emit(reason)


func set_character(character: String) -> void:
	if not CHARACTERS.has(character):
		return
	if is_host():
		_apply_character(1, character)
	elif is_client():
		_rpc_req_character.rpc_id(1, character)


func set_ready(is_ready: bool) -> void:
	if is_host():
		(roster[1] as Dictionary)["ready"] = true
		_broadcast_roster()
	elif is_client():
		_rpc_req_ready.rpc_id(1, is_ready)


## Host: send everyone into `scene` (res:// path of a map scene). `campaign` starts the campaign chain (T-033).
func start_match(scene: String, campaign: bool = false) -> void:
	if not is_host() or scene == "":
		return
	match_seed = randi()
	_last_setup = {"scene": scene, "campaign": campaign}   # T-303: Play Again restarts this
	_front_reserves.clear()
	if fill_bots:
		fill_bot_slots()
		if MapPacks.map_id_of(scene) in ["front_inn", "front_valley", "front_harbour"]:
			_front_reserves = bot_pids()
	_rpc_start.rpc(scene, match_seed, campaign)
	_begin_match(scene, match_seed, campaign)


## Host: every empty slot (up to max_slots) gets a bot row, each with a survivor nobody has (T-138). The roster
## goes out before the match start (same reliable channel), so every peer spawns the same players.
func fill_bot_slots() -> void:
	if not is_host():
		return
	for pid: int in range(2, max_slots() + 1):
		if roster.has(pid):
			continue
		var ch: String = _free_character("")
		roster[pid] = {"peer": 0, "character": ch, "ready": true, "egg_slot": false, "bot": true,
			"name": "Bot", "identity": PlayerIdentity.bot_identity(pid, ch)}   # UPDATE 22: bots show a card too
	_broadcast_roster()


## Host: takes the bots out of the lobby again (back in the lobby, or fill_bots switched off).
func clear_bot_slots() -> void:
	if not is_host():
		return
	var changed: bool = false
	for pid: int in bot_pids():
		roster.erase(pid)
		changed = true
	if changed:
		_broadcast_roster()


## Host: the squad exfils to the next campaign map (T-033). `payload` is Campaign.snapshot(): every player's
## kit, the round and the schedules; each peer stores it and restores what it owns when the map loads.
func travel(scene: String, payload: Dictionary) -> void:
	if not is_host() or scene == "":
		return
	match_seed = int(payload.get("seed", randi()))   # (T-622: a world one comes back to keeps its own)
	_rpc_travel.rpc(scene, match_seed, payload)
	Campaign.carry = payload
	_begin_match(scene, match_seed, true)


## Host: everyone back to the lobby (main menu opens it while online).
func return_to_lobby() -> void:
	if not is_host():
		return
	_rpc_to_lobby.rpc()
	_to_lobby()


func _begin_match(scene: String, seed_value: int, campaign: bool = false) -> void:
	summaries = {}
	map_scene = scene
	match_seed = seed_value
	in_match = true
	play_again = {}   # T-303: a new match, no vote
	apply_lobby_rules()   # T-303: the host's Classic Rules / Easter Egg Mode for everyone in this match
	apply_lobby_feel()   # T-357: the host's shipped feel preset for everyone in this match
	Campaign.active = campaign
	if not campaign:
		Campaign.carry = {}
	var ids: Array[int] = player_ids()
	GameState.player_ids = ids
	var chars: Dictionary = {}
	for pid: int in ids:
		chars[pid] = character_of(pid)
	GameState.characters = chars
	GameState.character_id = character_of(local_pid)
	QuestManager.pending_seed = seed_value
	if not await MapPacks.ensure(scene):   # T-139: the browser build fetches the map's pack first (desktop: at once)
		leave("Couldn't download the map.")
		return
	get_tree().paused = false
	match_started.emit(scene, seed_value)
	# UPDATE 10 s6 (T-162): the loading card for online matches and travel too (the map's art, a tip, the transition's lore line)
	# instead of a bare scene change; LoadingScreen reuses the exfil cutscene's preload (Campaign.preload_next) when there is one
	var from_id: String = str(Campaign.carry.get("from", "")) if campaign else ""
	var to_id: String = str(Campaign.carry.get("to", "")) if campaign else ""
	LoadingScreen.go(get_tree(), scene, to_id, LoadingScreen.transition_line(from_id, to_id, str(Campaign.carry.get("by", "")) if campaign else ""))


func _to_lobby() -> void:
	summaries = {}
	in_match = false
	rejoining = false
	play_again = {}
	restore_own_rules()
	if is_host():
		_clear_map_votes()
		_dropped.clear()
		for pid: int in bot_pids():
			roster.erase(pid)   # bots are added again at the next start
		for pid2: Variant in roster.keys():
			var r: Dictionary = roster[pid2]
			if bool(r.get("away", false)):
				roster.erase(pid2)   # dropped and never came back
		_broadcast_roster()
	for pid: Variant in roster.keys():
		if int(pid) != 1:
			(roster[pid] as Dictionary)["ready"] = false
	get_tree().paused = false
	get_tree().change_scene_to_file("res://gravelight/ui/main_menu.tscn")


func _egg_slot() -> bool:
	var eggs: Dictionary = ProfileSave.profile.get("egg_rewards", {})
	return bool(eggs.get("map01_requiem", false)) or bool(eggs.get("map01_perk_slot_5", false))


func _apply_character(pid: int, character: String) -> void:
	if not roster.has(pid):
		return
	for other: Variant in roster.keys():
		if int(other) != pid and str((roster[other] as Dictionary)["character"]) == character:
			return   # taken: each survivor once
	(roster[pid] as Dictionary)["character"] = character
	if pid == local_pid:
		GameState.character_id = StringName(character)
	_broadcast_roster()


func _free_character(wanted: String) -> String:
	var taken: Dictionary = {}
	for pid: Variant in roster.keys():
		taken[str((roster[pid] as Dictionary)["character"])] = true
	if CHARACTERS.has(wanted) and not taken.has(wanted):
		return wanted
	for c: String in CHARACTERS:
		if not taken.has(c):
			return c
	return "dutch"


func _broadcast_roster() -> void:
	if is_host():
		_rpc_roster.rpc(roster)
	roster_changed.emit()


func _process(delta: float) -> void:
	for lp: MultiplayerPeer in _lingering:
		lp.poll()
	if _connect_left > 0.0:
		_connect_left -= delta
		if _connect_left <= 0.0 and is_client() and local_pid == 0:
			var msg: String = "No answer from the host (timed out)."
			if transport == Transport.WEBRTC:
				msg = "Couldn't connect to that lobby (timed out after %d s)." % int(GLData.table("online").get("connect_timeout_s", 15))
			print("[net] client: %s" % msg)
			leave(msg)
			join_failed.emit(msg)
	if is_host() and bool(play_again.get("open", false)) and Time.get_ticks_msec() > int(play_again.get("left_ms", 0)):
		_check_play_again(true)   # T-303: time's up: Back to lobby unless a majority said otherwise
	if is_host() and not _dropped.is_empty():
		var now: int = Time.get_ticks_msec()
		for pid: Variant in _dropped.keys():
			if now > int((_dropped[pid] as Dictionary)["until"]):
				_expire_drop(int(pid))


func _front_transport(peer: int, loading: bool) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or not multiplayer.get_peers().has(peer):
		return
	var remote := enet.get_peer(peer)
	if remote == null:
		return
	var bounds: Array = _cfg["enet_loading" if loading else "enet_live"]
	if loading:
		remote.set_timeout(int(bounds[0]),int(bounds[1]),int(bounds[2]))
		return
	# Loading can block a guest's ENet poll for longer than the live
	# minimum. Drain outstanding reliable packets before shortening the
	# timeout, and never apply a timer from a previous connection.
	get_tree().create_timer(float(_cfg["enet_drain_s"]),true,false,true).timeout.connect(func() -> void:
		if enet != multiplayer.multiplayer_peer or not multiplayer.get_peers().has(peer):
			return
		if enet.get_peer(peer) == remote:
			remote.set_timeout(int(bounds[0]),int(bounds[1]),int(bounds[2])))


func _on_peer_connected(peer: int) -> void:
	print("[net] %s: connected to a %s" % ["host" if is_host() else "client", "player" if is_host() else "host" if peer == 1 else "player"])
	if is_host() and in_match and not GameState.world_links.is_empty():
		_front_transport(peer,true)


func _on_peer_disconnected(peer: int) -> void:
	if is_client() and peer == 1:
		_on_server_disconnected()   # WebRTC: the host's connection closed
		return
	if not is_host():
		return
	if _rtc != null:
		_rtc.forget_peer(peer)
	var pid: int = pid_of_peer(peer)
	print("[net] host: player %d's connection closed%s" % [pid, " in a match" if in_match else ""])
	_peer_pid.erase(peer)
	if pid == 0 or not roster.has(pid):
		return
	if in_match:
		_drop_player(pid)
		return
	roster.erase(pid)
	if session != null:
		session.on_player_left(pid)
	_broadcast_roster()


## Host: a client dropped mid-match. Its pid is held for rejoin_grace_s; meanwhile a bot plays the slot when
## fill_bots is on, else the body steps out of the match (hidden, untouchable) until it returns or the grace ends.
func _drop_player(pid: int) -> void:
	var r: Dictionary = roster[pid]
	var token: String = ""
	for t: Variant in _tokens.keys():
		if int(_tokens[t]) == pid:
			token = str(t)
	var grace_ms: int = int(float(GLData.table("online").get("rejoin_grace_s", 60)) * 1000.0)
	r["peer"] = 0
	r["away"] = true
	r["bot"] = fill_bots
	_dropped[pid] = {"token": token, "until": Time.get_ticks_msec() + grace_ms, "bot": fill_bots}
	if session != null:
		session.on_player_dropped(pid, fill_bots)
	player_dropped.emit(pid, fill_bots)
	_broadcast_roster()
	if bool(play_again.get("open", false)):
		_check_play_again(false)   # T-303: a voter who left no longer counts


## Host: the grace ran out. A bot keeps the slot (fill_bots); otherwise the player leaves the match for good.
func _expire_drop(pid: int) -> void:
	var d: Dictionary = _dropped.get(pid, {})
	_dropped.erase(pid)
	_tokens.erase(str(d.get("token", "")))
	if not roster.has(pid):
		return
	if bool(d.get("bot", false)):
		(roster[pid] as Dictionary)["away"] = false
		(roster[pid] as Dictionary)["name"] = "Bot"
		(roster[pid] as Dictionary)["identity"] = PlayerIdentity.bot_identity(pid, String(character_of(pid)))   # T-298: the player is gone for good
	else:
		roster.erase(pid)
		if session != null:
			session.on_player_left(pid)
	_broadcast_roster()


## Host: the pid a rejoining token may take back (0 = none: unknown, expired, or not dropped).
func rejoin_pid(token: String) -> int:
	if token == "" or not _tokens.has(token):
		return 0
	var pid: int = int(_tokens[token])
	return pid if _dropped.has(pid) else 0


func _on_connected() -> void:
	_rpc_hello.rpc_id(1, String(GameState.character_id), _egg_slot(), session_token, my_name)
	_rpc_kits.rpc_id(1, Muster.profile_kits())   # after the hello (same reliable channel, so in order)
	_rpc_identity.rpc_id(1, PlayerIdentity.build_local())   # UPDATE 22 (T-297): card, rank, outfits, camos ...


## The Muster (T-079): sends this peer's loadouts (one per survivor, from the profile) to the host again after
## they were edited in the lobby. The host keeps them in the roster and shares them with everyone.
func send_kits() -> void:
	if is_host():
		if roster.has(1):
			(roster[1] as Dictionary)["kits"] = Muster.profile_kits()
			_broadcast_roster()
	elif is_client():
		_rpc_kits.rpc_id(1, Muster.profile_kits())


## UPDATE 22 (T-297, MULTIPLAYER_PROGRESSION.md section 5): sends this peer's identity again after it changed in
## the lobby (Customize, the card editor). The host sanitizes it, keeps it in the roster and shares it.
func send_identity() -> void:
	invalidate_identity()
	if is_host():
		if roster.has(1):
			(roster[1] as Dictionary)["identity"] = PlayerIdentity.sanitize(PlayerIdentity.build_local())
			_broadcast_roster()
	elif is_client():
		_rpc_identity.rpc_id(1, PlayerIdentity.build_local())


## Everyone's way to read a player's identity (UPDATE 22): online, the sanitized roster copy; offline, the local
## profile for you and the bot set for bots and companions. Never read ProfileSave for another player.
## Cheap enough for every frame (T-298): online a roster lookup; anything that has to be built (a bot's card, the
## default, the local profile's offline) is cached until the roster changes or the profile is saved. The returned
## dictionary is shared: read it, never change it.
func identity(pid: int) -> Dictionary:
	if is_online():
		var r: Dictionary = roster.get(pid, {})
		var d: Variant = r.get("identity", null)
		if d is Dictionary and not (d as Dictionary).is_empty():
			return d
		if bool(r.get("bot", false)) or r.is_empty():
			return _cached_bot_identity(pid)
		if not _identity_cache.has("default"):
			_identity_cache["default"] = PlayerIdentity.default_identity()
		return _identity_cache["default"]
	if pid == local_player_id() and not GameState.is_bot(pid):
		if _local_identity.is_empty():
			_local_identity = PlayerIdentity.sanitize(PlayerIdentity.build_local())
		return _local_identity
	return _cached_bot_identity(pid)


func _cached_bot_identity(pid: int) -> Dictionary:
	var survivor: String = String(character_of(pid))
	var key: String = "%d:%s" % [pid, survivor]
	if not _identity_cache.has(key):
		_identity_cache[key] = PlayerIdentity.bot_identity(pid, survivor)
	return _identity_cache[key]


## The identity caches (the local one for offline reads, the built ones); cleared on send_identity(), on every
## roster change and whenever the profile is saved.
func invalidate_identity() -> void:
	_local_identity = {}
	_identity_cache.clear()


## UPDATE 22 (T-299): the host's (or solo) MedalJudge awarded medal `medal_id` to player `pid`: every client hears it
## (_rpc_medal) and this peer too. Each peer emits ProfileSave.medal_awarded (the feed); the owner credits it.
func send_medal(pid: int, medal_id: String) -> void:
	if not is_authority():
		return
	if replicating():
		_rpc_medal.rpc(pid, medal_id)
	ProfileSave.receive_medal(pid, medal_id)


## UPDATE 22 (T-305): this peer's own After-Action summary (ProfileSave.last_summary), trimmed. A client sends it to the
## host (which shares the set); the host stores and shares it; offline it just fills the local set.
func send_summary(summary: Dictionary) -> void:
	var clean: Dictionary = AfterAction.trim_summary(summary)
	if is_client():
		_rpc_summary.rpc_id(1, clean)
		return
	summaries[local_pid] = clean
	summaries_changed.emit()
	if replicating():
		_rpc_summaries.rpc(summaries)


## Host: a peer's summary (size-capped, then trimmed), stored under its pid and shared with everyone.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_summary(d: Dictionary) -> void:
	if not is_host() or not in_match:
		return
	var pid: int = _sender_pid()
	if not roster.has(pid) or is_bot_pid(pid):
		return
	if JSON.stringify(d).length() > int(AfterAction.cfg().get("summary_max_bytes", 8192)):
		return
	summaries[pid] = AfterAction.trim_summary(d)
	summaries_changed.emit()
	_rpc_summaries.rpc(summaries)


## Client: the host's shared set of summaries (trimmed again here; the screen trusts the numbers, as rank is trusted).
@rpc("authority", "call_remote", "reliable")
func _rpc_summaries(set: Dictionary) -> void:
	if not _from_host():
		return
	var clean: Dictionary = AfterAction.trim_set(set)
	var mine: Variant = summaries.get(local_pid, null)
	summaries = clean
	if mine != null and not summaries.has(local_pid):
		summaries[local_pid] = mine
	summaries_changed.emit()


func _on_connection_failed() -> void:
	var msg: String = "Couldn't reach the host."
	leave(msg)
	join_failed.emit(msg)


func _on_server_disconnected() -> void:
	# Closing the native ENet peer while poll() is delivering the signal
	# can invalidate the remainder of its event queue.
	if is_client():
		_finish_disconnect.call_deferred(multiplayer.multiplayer_peer)


func _finish_disconnect(original: MultiplayerPeer) -> void:
	if not is_client() or multiplayer.multiplayer_peer != original:
		return
	var in_game: bool = in_match
	var was_webrtc: bool = transport == Transport.WEBRTC
	# The host said goodbye (rpc or signaling "bye"): it left. Otherwise our own link may have died: the lobby
	# screen offers a rejoin within the grace (LobbyService keeps the token).
	var reason: String = HOST_LEFT if (_host_bye or not in_game) else LOST_HOST
	_host_bye = false
	leave(reason)
	host_left.emit(reason)
	reopen_lobby = was_webrtc or in_game
	if in_game:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://gravelight/ui/main_menu.tscn")


func _sender_pid() -> int:
	return pid_of_peer(multiplayer.get_remote_sender_id())


func _from_host() -> bool:
	return is_client() and multiplayer.get_remote_sender_id() == 1


# ================================================================== lobby RPCs

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(character: String, egg_slot: bool, token: String = "", pname: String = "") -> void:
	if not is_host():
		return
	var peer: int = multiplayer.get_remote_sender_id()
	pname = PlayerIdentity.clean_name(pname)   # UPDATE 22: printable, 24 chars, word-filtered
	var blocked: float = join_block_left(token)
	if blocked > 0.0:   # T-303: kicked a moment ago
		kick_refusals += 1
		_rpc_reject.rpc_id(peer, LobbyRules.kicked_message(blocked))
		return
	if in_match:
		var back: int = rejoin_pid(token)
		if _peer_pid.has(peer):
			return
		if back != 0:
			_rejoin_peer(peer, back, pname)
		elif not _tokens.has(token) and front_open_slot() != 0:
			var slot := front_open_slot()
			_front_reserves.erase(slot)
			if not token.is_empty():
				_tokens[token] = slot
			var entrant: Dictionary = roster[slot]
			entrant.erase("identity")
			entrant["name"] = pname
			entrant["egg_slot"] = egg_slot
			_rejoin_peer(peer,slot,pname)
		else:
			_rpc_reject.rpc_id(peer, "That game has already started.")
		return
	var pid: int = 0
	for cand: int in range(2, max_slots() + 1):
		if not roster.has(cand):
			pid = cand
			break
	if pid == 0:
		_rpc_reject.rpc_id(peer, "That game is full.")
		return
	_peer_pid[peer] = pid
	if token != "":
		_tokens[token] = pid
	roster[pid] = {"peer": peer, "character": _free_character(character), "ready": false, "egg_slot": egg_slot,
		"name": pname}
	_rpc_welcome.rpc_id(peer, pid)
	if not lobby.is_empty():
		_rpc_lobby.rpc_id(peer, lobby)
	_broadcast_roster()


## Host: a dropped client is back within the grace (T-138): same pid, same survivor, same body. Its bot (if any)
## hands the body back; the client loads the running match and the session resyncs it (NetMatch.resync_peer).
func front_open_slot() -> int:
	if not is_host() or not in_match or not fill_bots or _front_reserves.is_empty():
		return 0
	if not is_instance_valid(session) or not session.begun or GameState.world_links.is_empty() or GameState.phase != GameState.Phase.PLAYING:
		return 0
	for pid in _front_reserves:
		if not is_bot_pid(pid) or _dropped.has(pid) or peer_of(pid) != 0:
			continue
		var p: Player = (session.players.get(pid) if is_instance_valid(session.players.get(pid)) else null) as Player
		if not is_instance_valid(p) or not p.is_bot or not p.is_alive() or p.downed or p.spectating:
			continue
		# A carried reserve is safe only on a moving surface service that
		# already lists its seat. Keep every other transport's vacancy rule.
		if p.carry != null or GameState.front_passenger(pid):
			if is_instance_valid(p.carry) and p.carry.is_in_group(&"front_train") and not p.carry.raid.rules.is_empty() and p.carry.state == &"ride" and pid in p.carry.riders:
				return pid
			continue
		return pid
	return 0


func _rejoin_peer(peer: int, pid: int, pname: String) -> void:
	pname = PlayerIdentity.clean_name(pname) if pname != "" else ""   # UPDATE 22 (T-298): word-filtered here too
	var d: Dictionary = _dropped.get(pid, {})
	_dropped.erase(pid)
	_peer_pid[peer] = pid
	var r: Dictionary = roster[pid]
	r["peer"] = peer
	r["away"] = false
	r["bot"] = false
	r["ready"] = true
	if pname != "":
		r["name"] = pname
	if session != null:
		session.on_player_returning(pid, bool(d.get("bot", false)))
	_rpc_welcome.rpc_id(peer, pid)
	if not lobby.is_empty():
		_rpc_lobby.rpc_id(peer, lobby)
	_broadcast_roster()
	_rpc_rejoin.rpc_id(peer, map_scene, match_seed, Campaign.active)
	player_rejoined.emit(pid)


## Host: lobby settings (map_id, is_public, fill_bots, max_players) changed; every client's lobby screen follows.
func share_lobby(d: Dictionary) -> void:
	if not is_host():
		return
	lobby.merge(d, true)
	fill_bots = bool(lobby.get("fill_bots", fill_bots))
	slots = int(lobby.get("max_players", slots))
	_rpc_lobby.rpc(lobby)
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_lobby(d: Dictionary) -> void:
	lobby = d
	fill_bots = bool(d.get("fill_bots", false))
	slots = int(d.get("max_players", 0))
	roster_changed.emit()


## A display name as the lobby shows it: trimmed, at most 24 characters, never empty.
static func clean_name(n: String) -> String:
	var s: String = n.strip_edges().left(24)
	return s if s != "" else "Player"


# ================================================================== T-303: lobby settings, kick, map vote, Play Again
# UPDATE 22 section 6. The host's lobby settings ride in `lobby` (shared with _rpc_lobby): tags, classic, egg_mode,
# vote_on, vote {maps, votes}, start_round. The rules themselves are LobbyRules' pure functions.

func _now_ms() -> int:
	return Time.get_ticks_msec() + kick_clock_offset_ms


func _token_of(pid: int) -> String:
	for t: Variant in _tokens.keys():
		if int(_tokens[t]) == pid:
			return str(t)
	return ""


## Host: seconds a session token is still refused after a kick (0 = welcome).
func join_block_left(token: String) -> float:
	return LobbyRules.block_left_s(_kick_blocks, token, _now_ms())


## Host: removes `pid` from the lobby (not in a match, never the host or a bot) and refuses its session token for
## kick_block_s (30 s). The kicked client hears it first (_rpc_kicked), then its connection is closed.
func kick(pid: int) -> bool:
	if not is_host() or in_match or pid == 1 or not roster.has(pid) or is_bot_pid(pid):
		return false
	var peer: int = peer_of(pid)
	var token: String = _token_of(pid)
	var block_s: float = float(LobbyRules.cfg().get("kick_block_s", 30))
	if token != "":
		_kick_blocks[token] = _now_ms() + int(block_s * 1000.0)
		_tokens.erase(token)
	roster.erase(pid)
	_peer_pid.erase(peer)
	if peer > 1 and multiplayer.get_peers().has(peer):
		_rpc_kicked.rpc_id(peer, block_s)
		var mp: MultiplayerPeer = multiplayer.multiplayer_peer
		get_tree().create_timer(0.5, true, false, true).timeout.connect(func() -> void:
			if multiplayer.multiplayer_peer == mp and mp != null and multiplayer.get_peers().has(peer):
				mp.disconnect_peer(peer))
	_broadcast_roster()
	return true


## Client <- host: we were kicked. LobbyService remembers the code (a join by code says so at once); then we leave.
@rpc("authority", "call_remote", "reliable")
func _rpc_kicked(seconds: float) -> void:
	if not _from_host():
		return
	kicked.emit(seconds)
	leave("The host removed you from the lobby.")


## A map-vote ballot (every human, in the lobby, while the host's vote is on): `map_id` must be one of the vote's maps.
func map_vote(map_id: String) -> void:
	if is_host():
		_apply_map_vote(1, map_id)
	elif is_client():
		_rpc_map_vote.rpc_id(1, map_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_map_vote(map_id: String) -> void:
	if is_host():
		_apply_map_vote(_sender_pid(), map_id)


func _apply_map_vote(pid: int, map_id: String) -> void:
	if not is_host() or in_match or not roster.has(pid) or is_bot_pid(pid) or not bool(lobby.get("vote_on", false)):
		return
	var v: Dictionary = (lobby.get("vote", {}) as Dictionary).duplicate(true) if lobby.get("vote", {}) is Dictionary else {}
	if not (v.get("maps", []) as Array).has(map_id):
		return
	var votes: Dictionary = v.get("votes", {}) if v.get("votes", {}) is Dictionary else {}
	votes[pid] = map_id
	v["votes"] = votes
	share_lobby({"vote": v})


## The map the vote picks now (the lobby's map when the vote is off): most votes, ties to the host's pick.
func vote_result() -> String:
	var map_id: String = str(lobby.get("map_id", ""))
	if not bool(lobby.get("vote_on", false)):
		return map_id
	var v: Dictionary = lobby.get("vote", {}) if lobby.get("vote", {}) is Dictionary else {}
	var votes: Dictionary = v.get("votes", {}) if v.get("votes", {}) is Dictionary else {}
	var host_pick: String = str(votes.get(1, map_id))
	return LobbyRules.vote_winner(v.get("maps", []) as Array, votes, Array(human_pids()), host_pick)


## This player's ballot in the map vote ("" = none yet).
func my_map_vote() -> String:
	var v: Dictionary = lobby.get("vote", {}) if lobby.get("vote", {}) is Dictionary else {}
	var votes: Dictionary = v.get("votes", {}) if v.get("votes", {}) is Dictionary else {}
	return str(votes.get(local_pid, ""))


func _clear_map_votes() -> void:
	if bool(lobby.get("vote_on", false)) and lobby.get("vote", {}) is Dictionary:
		var v: Dictionary = (lobby["vote"] as Dictionary).duplicate(true)
		v["votes"] = {}
		share_lobby({"vote": v})


## The humans who are here (not dropped): the ones a vote counts.
func present_humans() -> Array:
	var out: Array = []
	for pid: int in human_pids():
		if not bool((roster[pid] as Dictionary).get("away", false)):
			out.append(pid)
	return out


## Host, at the match end (MapRoot's game over, online): opens the Play Again vote for every peer.
func play_again_open() -> void:
	if not is_host() or not in_match:
		return
	var secs: float = float(LobbyRules.cfg().get("play_again_s", 45))
	play_again = {"open": true, "votes": {}, "result": "", "left_ms": Time.get_ticks_msec() + int(secs * 1000.0)}
	_share_play_again()


## A Play Again ballot from this player: "again" (the same setup, squad and code), "lobby" (Back to lobby) or
## "leave" (LobbyService.play_again_vote also takes this player out). Ignored when no vote is open.
func play_again_vote(choice: String) -> void:
	if not LobbyRules.CHOICES.has(choice) or not bool(play_again.get("open", false)):
		return
	if is_host():
		_apply_play_again(1, choice)
	elif is_client():
		_rpc_pa_vote.rpc_id(1, choice)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_pa_vote(choice: String) -> void:
	if is_host():
		_apply_play_again(_sender_pid(), choice)


func _apply_play_again(pid: int, choice: String) -> void:
	if not bool(play_again.get("open", false)) or not roster.has(pid) or is_bot_pid(pid) or not LobbyRules.CHOICES.has(choice):
		return
	(play_again["votes"] as Dictionary)[pid] = choice
	_share_play_again()
	_check_play_again(false)


## Host: has the squad decided? "again" restarts the same setup (same squad, same lobby code), "lobby" takes
## everyone back to the lobby (return_to_lobby).
func _check_play_again(timed_out: bool) -> void:
	if not is_host() or not bool(play_again.get("open", false)):
		return
	var votes: Dictionary = play_again.get("votes", {})
	var res: String = LobbyRules.play_again_result(votes, present_humans(), str(votes.get(1, "")), timed_out)
	if res == "":
		return
	play_again["open"] = false
	play_again["result"] = res
	_share_play_again()
	if res == "again":
		play_again_restart.call_deferred()
	else:
		return_to_lobby.call_deferred()


## Host: the same setup again (Play Again): the map or campaign of the last start, the same squad (bots keep their
## slots), the same lobby and code.
func play_again_restart() -> void:
	if not is_host():
		return
	var scene: String = str(_last_setup.get("scene", map_scene))
	var campaign: bool = bool(_last_setup.get("campaign", false))
	if campaign:
		scene = Campaign.scene_for(Campaign.first_map())
	start_match(scene, campaign)


func _share_play_again() -> void:
	if is_host() and multiplayer.get_peers().size() > 0:
		_rpc_play_again.rpc(play_again)
	play_again_changed.emit(play_again_tally())


@rpc("authority", "call_remote", "reliable")
func _rpc_play_again(d: Dictionary) -> void:
	if not _from_host():
		return
	play_again = d
	play_again_changed.emit(play_again_tally())


## The Play Again vote as the screens show it (see the play_again_changed signal).
func play_again_tally() -> Dictionary:
	var votes: Dictionary = play_again.get("votes", {}) if play_again.get("votes", {}) is Dictionary else {}
	var t: Dictionary = LobbyRules.play_again_tally(votes, present_humans())
	t["open"] = bool(play_again.get("open", false))
	t["result"] = str(play_again.get("result", ""))
	t["votes"] = votes
	t["mine"] = str(votes.get(local_pid, ""))
	t["seconds_left"] = maxf(0.0, float(int(play_again.get("left_ms", 0)) - Time.get_ticks_msec()) / 1000.0) if is_host() else -1.0
	return t


## Every peer at a match start: the host's Classic Rules and Easter Egg Mode (lobby "classic" / "egg_mode") apply to
## this match; the player's own settings come back in the lobby (restore_own_rules). Offline / no lobby: nothing.
func apply_lobby_rules() -> void:
	if not is_online() or not (lobby.has("classic") or lobby.has("egg_mode")):
		return
	if _rules_saved.is_empty():
		_rules_saved = {"classic_rules": bool(GLSettings.values.get("classic_rules", false)),
			"egg_mode": str(GLSettings.values.get("egg_mode", "off"))}
	if lobby.has("classic"):
		GLSettings.values["classic_rules"] = bool(lobby["classic"])
	if lobby.has("egg_mode") and EggMode.MODES.has(str(lobby["egg_mode"])):
		GLSettings.values["egg_mode"] = str(lobby["egg_mode"])


## T-357: every peer at an online match start plays the host's SHIPPED feel preset (the lobby's `feel`; the shipped
## default when the lobby has none): never a user preset, never live edits left over from the menu. With the host's
## Cheats on, the tuning panel may change values from here. restore_own_rules puts the player's own values back.
func apply_lobby_feel() -> void:
	if not is_online():
		return
	if _feel_saved.is_empty():
		_feel_saved = {"set": GLFeel.diff(), "label": GLFeel.current()}
	var want: String = str(lobby.get("feel", ""))
	GLFeel.apply_preset(want if GLFeel.is_shipped(want) else GLFeel.default_preset())


func restore_own_rules() -> void:
	if not _feel_saved.is_empty():
		GLFeel.apply_set(_feel_saved.get("set", {}) as Dictionary, str(_feel_saved.get("label", "custom")))
		_feel_saved = {}
	if _rules_saved.is_empty():
		return
	var changed: bool = false
	for k: Variant in _rules_saved.keys():
		changed = changed or GLSettings.values.get(k) != _rules_saved[k]
		GLSettings.values[k] = _rules_saved[k]
	_rules_saved = {}
	if changed:
		GLSettings.save_settings()   # (in case a settings save in the match wrote the lobby's values)


## Host -> client: the host is leaving (sent just before the connection closes).
@rpc("authority", "call_remote", "reliable")
func _rpc_bye(_reason: String) -> void:
	_host_bye = true
	_on_server_disconnected()


## Host -> a rejoining client: load the running match (the roster already holds our pid).
@rpc("authority", "call_remote", "reliable")
func _rpc_rejoin(scene: String, seed_value: int, campaign: bool) -> void:
	rejoining = true
	if MapPacks.map_id_of(scene) in ["front_inn", "front_valley", "front_harbour"]:
		_front_transport(1,true)
	_begin_match(scene, seed_value, campaign)


## Host -> a rejoining client, once its map is loaded: where its body is and what it carries.
@rpc("authority", "call_remote", "reliable")
func _rpc_resync(d: Dictionary) -> void:
	if session != null:
		session.on_resync(d)
		if not GameState.world_links.is_empty():
			_front_transport(1,false)
		rejoining = false


@rpc("authority", "call_remote", "reliable")
func _rpc_reject(reason: String) -> void:
	leave(reason)
	join_failed.emit(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(pid: int) -> void:
	local_pid = pid
	_connect_left = -1.0
	joined.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_roster(r: Dictionary) -> void:
	roster.clear()
	for k: Variant in r.keys():
		roster[int(k)] = r[k]
	if roster.has(local_pid):
		GameState.character_id = StringName(str((roster[local_pid] as Dictionary)["character"]))
	roster_changed.emit()


## Host: a peer's identity (UPDATE 22, T-297): sanitized (unknown ids -> defaults, over 4 KB -> ignored) and shared.
## Lobby only, like the kits; a rejoin keeps the roster entry, so the identity comes back with the pid.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_identity(d: Dictionary) -> void:
	if not is_host() or in_match:
		return
	var pid: int = _sender_pid()
	if not roster.has(pid):
		return
	var clean: Dictionary = PlayerIdentity.sanitize_peer(d)   # T-298: (and no "bot" flag from a human)
	if clean.is_empty():
		return   # over the size cap: keep what we had
	(roster[pid] as Dictionary)["identity"] = clean
	_broadcast_roster()


## Host: a peer's Muster loadouts (T-079), checked (known sidearms and habits, at most the slot cap) and shared.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_kits(kits: Dictionary) -> void:
	if not is_host() or in_match:
		return
	var pid: int = _sender_pid()
	if roster.has(pid):
		(roster[pid] as Dictionary)["kits"] = Muster.sanitize_kits(kits)
		_broadcast_roster()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_character(character: String) -> void:
	if is_host() and not in_match:
		_apply_character(_sender_pid(), character)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_req_ready(is_ready: bool) -> void:
	var pid: int = _sender_pid()
	if is_host() and roster.has(pid) and not in_match:
		(roster[pid] as Dictionary)["ready"] = is_ready
		_broadcast_roster()


@rpc("authority", "call_remote", "reliable")
func _rpc_start(scene: String, seed_value: int, campaign: bool = false) -> void:
	_begin_match(scene, seed_value, campaign)


## Campaign exfil (T-033): the host's payload for the next map, then the same scene change as a match start.
@rpc("authority", "call_remote", "reliable")
func _rpc_travel(scene: String, seed_value: int, payload: Dictionary) -> void:
	Campaign.carry = payload
	Campaign.prepare_state(payload)
	_begin_match(scene, seed_value, true)


@rpc("authority", "call_remote", "reliable")
func _rpc_to_lobby() -> void:
	_to_lobby()


# ================================================================== match RPCs (handed to the session)
# Client -> host. The host checks the sender maps to a player; the session validates the content.

@rpc("any_peer", "call_remote", "reliable")
func _rpc_loaded() -> void:
	if is_host() and session != null:
		if not GameState.world_links.is_empty():
			_front_transport(multiplayer.get_remote_sender_id(),false)
		session.on_client_loaded(_sender_pid())


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _rpc_pstate(data: PackedByteArray) -> void:
	if is_host() and session != null:
		session.on_player_state(_sender_pid(), data)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_inv(inv: Dictionary) -> void:
	if is_host() and session != null:
		session.on_inventory(_sender_pid(), inv)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_fire(data: Array) -> void:
	if is_host() and session != null:
		session.on_fire(_sender_pid(), data)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hit(net_id: int, dmg: float, limb: StringName, weapon_id: StringName, kind: StringName, piercing: bool, origin: Vector3, dir: Vector3) -> void:
	if is_host() and session != null:
		session.on_hit(_sender_pid(), net_id, dmg, limb, weapon_id, kind, piercing, origin, dir)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_zfx(net_id: int, effect: StringName, a: float, b: float) -> void:
	if is_host() and session != null:
		session.on_zombie_effect(_sender_pid(), net_id, effect, a, b)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_shot(path: String, weapon_id: StringName, upgraded: bool) -> void:
	if is_host() and session != null:
		session.on_shootable(_sender_pid(), path, weapon_id, upgraded)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_interact(path: String, inv: Dictionary) -> void:
	if is_host() and session != null:
		session.on_interact(_sender_pid(), path, inv)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hold(path: String, active: bool) -> void:
	if is_host() and session != null:
		session.on_hold(_sender_pid(), path, active)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_pev(ev: StringName, args: Array) -> void:
	if is_host() and session != null:
		session.on_player_event(_sender_pid(), ev, args)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_fx(kind: StringName, args: Array) -> void:
	if is_host() and session != null:
		session.on_fx(_sender_pid(), kind, args)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_quest(op: StringName, args: Array) -> void:
	if is_host() and session != null:
		session.on_quest_request(_sender_pid(), op, args)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_console(text: String) -> void:
	if not is_host():
		return
	var reply: String = GLConsole.run(text)
	_rpc_console_reply.rpc_id(multiplayer.get_remote_sender_id(), reply)


# Host -> clients.

@rpc("authority", "call_remote", "reliable")
func _rpc_begin() -> void:
	if session != null:
		session.on_begin()


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rpc_players(data: PackedByteArray) -> void:
	if session != null and not rejoining:
		session.on_players(data)


@rpc("authority", "call_remote", "reliable")
func _rpc_inv_of(pid: int, inv: Dictionary) -> void:
	if session != null:
		session.on_inventory_of(pid, inv)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_fire_of(pid: int, data: Array) -> void:
	if session != null:
		session.on_fire_of(pid, data)


@rpc("authority", "call_remote", "reliable")
func _rpc_op(op: StringName, args: Array) -> void:
	if session != null:
		session.on_op(op, args)


@rpc("authority", "call_remote", "reliable")
func _rpc_event(signal_name: StringName, args: Array) -> void:
	if session != null:
		session.on_event(signal_name, args)


@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _rpc_state(d: Dictionary) -> void:
	if session != null and not rejoining:
		session.on_state(d)


@rpc("authority", "call_remote", "unreliable_ordered", 4)
func _rpc_zsnap(data: PackedByteArray) -> void:
	if session != null and not rejoining:
		session.on_zombie_snapshot(data)


@rpc("authority", "call_remote", "reliable")
func _rpc_zev(net_id: int, ev: StringName, args: Array) -> void:
	if session != null:
		session.on_zombie_event(net_id, ev, args)


## T-142: relief-squad soldiers (NetMatch._send_soldiers / on_soldier_*). The snapshot shares the zombie snapshot's
## channel 4 (RtcTransport declares channels 1-4 only).
@rpc("authority", "call_remote", "unreliable_ordered", 4)
func _rpc_ssnap(data: PackedByteArray) -> void:
	if session != null and not rejoining:
		session.on_soldier_snapshot(data)


@rpc("authority", "call_remote", "reliable")
func _rpc_sev(net_id: int, ev: StringName, args: Array) -> void:
	if session != null:
		session.on_soldier_event(net_id, ev, args)


@rpc("authority", "call_remote", "reliable")
func _rpc_world(path: String, ev: StringName, args: Array) -> void:
	if session != null:
		session.on_world_event(path, ev, args)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_sfx(key: String, pos: Vector3, db: float) -> void:
	if session != null:
		AudioDirector.play_3d(key, pos, db)


@rpc("authority", "call_remote", "reliable")
func _rpc_vo(line_id: StringName) -> void:
	if session != null:
		GLVO.play_local(line_id)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_fx_of(kind: StringName, args: Array) -> void:
	if session != null:
		session.on_fx_of(kind, args)


@rpc("authority", "call_remote", "reliable")
func _rpc_game_over(stats: Dictionary, elapsed: float) -> void:
	if session != null:
		session.on_game_over(stats, elapsed)


## UPDATE 22 (T-304): the host's round-trip measurement for the Scoreboard's ping column. The host pings each client
## every couple of seconds; the client answers at once with the same stamp; the host keeps the difference.
@rpc("authority", "call_remote", "reliable")
func _rpc_rtt_ping(stamp_ms: int) -> void:
	if _from_host():
		_rpc_rtt_pong.rpc_id(1, stamp_ms)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_rtt_pong(stamp_ms: int) -> void:
	if not is_host() or session == null:
		return
	var pid: int = _sender_pid()
	var soc: SquadSocial = SquadSocial.of(get_tree())
	if pid > 0 and soc != null:
		soc.on_rtt(pid, Time.get_ticks_msec() - stamp_ms)


## UPDATE 22 (T-299): a medal from the host's MedalJudge (Net.send_medal). Only the host may send it.
@rpc("authority", "call_remote", "reliable")
func _rpc_medal(pid: int, medal_id: String) -> void:
	if not _from_host():
		return
	ProfileSave.receive_medal(pid, medal_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_console_reply(text: String) -> void:
	console_reply.emit(text)
	GLConsole.print_line(text)


# ================================================================== the bank online (C3, T-138)

## Client -> host: move Scrip for a deposit / withdrawal at a bank counter (the balance is the client's own).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_bank_req(op: String, amount: int) -> void:
	if not is_host():
		return
	var pid: int = _sender_pid()
	if pid == 0:
		return
	var moved: int = BankAccount.host_move_for(pid, op, amount)
	_rpc_bank_state.rpc_id(multiplayer.get_remote_sender_id(), op, amount, moved)


## Host -> that client: how much Scrip actually moved.
@rpc("authority", "call_remote", "reliable")
func _rpc_bank_state(op: String, asked: int, moved: int) -> void:
	BankAccount.on_host_reply(op, asked, moved)
