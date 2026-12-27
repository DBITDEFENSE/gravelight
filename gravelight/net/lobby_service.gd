class_name LobbyService
extends Node
## Online lobbies (UPDATE 09 section 2b, docs/U09_CONTRACTS.md C3, DECISIONS T-138). The autoload `Lobbies`.
##
## A lobby is one row in Supabase (`supabase/migrations/0001_lobbies.sql`): its 6-letter join code, the map,
## public or private, the host's display name, the player list the host keeps current, the bots toggle. Players
## find a lobby (Quick Match, Browse, Join by code), then Net connects them peer to peer over WebRTC through the
## lobby's signaling channel; from there the lobby itself (survivor pick without duplicates, ready check, the
## host starting) is Net's roster, the same as the LAN lobby. The host heartbeats the row every
## `lobby_heartbeat_s` (20 s); a row without one for `lobby_expire_s` (120 s) is swept.
##
## Backends: SupabaseLobbyBackend (REST + the public anon key) or MockLobbyService (the same rules in memory or
## in a local relay; selected by online.json "backend": "mock" or the --mock-online[=port] flag; the smokes call
## use_mock()). Signaling follows the backend: SupabaseSignaling or MockSignaling.
##
## Failures: no answer within `connect_timeout_s` (15) -> failed("Couldn't connect ... (timed out ...)") and back
## to the list; the host leaving -> left("The host left the match.") for everyone; a dropped client keeps its
## session token for `rejoin_grace_s` (60) and rejoin() puts it back into the running match as the same player.
##
## UPDATE 22 section 6 (T-303): the host's settings (lobby tags, Classic Rules, Easter Egg Mode, the map vote, a
## starting round where the map allows one) live in Net.lobby and reach every client through Net.share_lobby; only
## the tags also go into the lobby row (the `tags` column when the table has it, else the host's player entry), so
## Find a Game shows them and Quick Match can filter on one. Kick (Net.kick, a 30 s block for the kicked token),
## Play Again (play_again_vote), recent squadmates (profile.recent_squad, after every online match) and the share
## line (share_code) are here too; the rules are LobbyRules'.

signal lobbies_changed(list: Array)
signal joined(lobby: Dictionary)
signal left(reason: String)
signal failed(reason: String)
signal match_starting(scene: String, seed_value: int)
## Any change the lobby screens should redraw for (state, roster, lobby settings).
signal changed

enum State { IDLE, CREATING, SEARCHING, JOINING, IN_LOBBY, IN_MATCH }

const CODE_ALPHABET: String = "ABCDEFGHJKLMNPQRSTUVWXYZ"   # no I / O (they read as 1 / 0)
const DEFAULT_MAP: String = "map00_crossroads"
const BROWSE_REFRESH_S: float = 5.0
const PUSH_DEBOUNCE_S: float = 0.5
const SWEEP_EVERY_S: float = 30.0
const LEFT_BY_USER: String = "left"

var state: State = State.IDLE
var is_host: bool = false
## The lobby we are in (host: the row we created; client: the row we joined, kept current by the host's shares).
var current: Dictionary = {}
## The last Browse list.
var lobbies: Array = []
var backend: Node = null
var backend_kind: String = "supabase"
var mock_server: MockSignalServer = null
var mock_port: int = 0
var last_reason: String = ""
var _cfg: Dictionary = {}
var _host_token: String = ""
var _hb_t: float = 0.0
var _browse_t: float = -1.0
var _push_t: float = -1.0
var _sweep_t: float = 999.0
var _leaving: bool = false
var _retry_create: int = 0
## T-303: this process's session token, the same for every join (so a kick's block holds against a quick rejoin).
var _client_token: String = ""
## T-303 (client): code -> unix time we may join it again (the host kicked us).
var _kicked_codes: Dictionary = {}
## T-303: the last invite line share_code() copied (tests read it; headless has no clipboard).
var last_invite: String = ""
## T-303: the match (Net.match_seed) whose squad went into profile.recent_squad last.
var _recorded_seed: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg = GLData.table("online")
	var mock: bool = str(_cfg.get("backend", "supabase")) == "mock"
	var port: int = 0
	var serve: bool = false
	for a: String in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a == "--mock-online":
			mock = true
		elif a.begins_with("--mock-online="):
			mock = true
			port = int(a.get_slice("=", 1))
		elif a.begins_with("--mock-online-serve="):
			mock = true
			serve = true
			port = int(a.get_slice("=", 1))
	if mock:
		use_mock(port, serve)
	else:
		use_supabase()
	Net.my_name = display_name()
	Net.joined.connect(_on_net_joined)
	Net.join_failed.connect(_on_net_failed)
	Net.disconnected.connect(_on_net_disconnected)
	Net.roster_changed.connect(_on_roster_changed)
	Net.match_started.connect(_on_match_started)
	Net.kicked.connect(_on_kicked)   # T-303
	GLBus.game_over.connect(func(_stats: Dictionary) -> void: record_recent_squad())   # T-303: after every online match


func cfg() -> Dictionary:
	return _cfg


# ================================================================== backends

func use_supabase() -> void:
	_set_backend(SupabaseLobbyBackend.new(str(_cfg.get("supabase_url", "")), str(_cfg.get("supabase_anon_key", ""))), "supabase")
	mock_port = 0
	Net.signaling_factory = func() -> NetSignaling:
		return SupabaseSignaling.new(str(_cfg.get("supabase_url", "")), str(_cfg.get("supabase_anon_key", "")))
	Net.ice_override = {}


## The mock backend. `port` 0: the lobby table in this process and no signaling (unit tests); `port` > 0: the
## table and the signaling relay of a MockSignalServer on 127.0.0.1:<port>, started here when `serve`.
## Local WebRTC needs no STUN: ICE uses the host candidates only (nothing leaves the machine).
func use_mock(port: int = 0, serve: bool = false) -> Error:
	if mock_server != null:
		mock_server.queue_free()
		mock_server = null
	var err: Error = OK
	if serve and port > 0:
		mock_server = MockSignalServer.new()
		mock_server.name = "MockSignalServer"
		add_child(mock_server)
		err = mock_server.listen(port)
	mock_port = port
	_set_backend(MockLobbyService.new(port), "mock")
	Net.signaling_factory = func() -> NetSignaling: return MockSignaling.new(mock_port)
	Net.ice_override = {"iceServers": []}
	return err


func _set_backend(b: Node, kind: String) -> void:
	if backend != null and is_instance_valid(backend):
		backend.queue_free()
	backend = b
	backend.name = "Backend"
	backend_kind = kind
	add_child(backend)


func _call(fn: String, args: Dictionary, cb: Callable) -> void:
	backend.call("request", fn, args, cb)


## T-303: whether the lobby table takes the `tags` column (0003_lobby_tags.sql applied; the mock always does).
func backend_has_tags() -> bool:
	return backend != null and backend.has_method("supports_tags") and bool(backend.call("supports_tags"))


# ================================================================== helpers (static: the unit tests use them)

static func make_code(n: int = 6, rng: RandomNumberGenerator = null) -> String:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var out: String = ""
	for i: int in n:
		out += CODE_ALPHABET[rng.randi_range(0, CODE_ALPHABET.length() - 1)]
	return out


## What a player typed, as a code: letters only, upper case ("abc-def" -> "ABCDEF"). Validity: is_valid_code.
static func normalize_code(text: String) -> String:
	var out: String = ""
	for ch: String in text.to_upper():
		if ch >= "A" and ch <= "Z":
			out += ch
	return out


static func is_valid_code(code: String) -> bool:
	return MockLobbyBackend.is_valid_code(code)


static func make_token() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


## "" when the row is a valid lobby (the SQL constraints), else why not.
static func validate_lobby(row: Dictionary) -> String:
	return MockLobbyBackend.validate_row(row)


static func map_scene(map_id: String) -> String:
	for m: Array in MenuCharacter.MAPS + MenuCharacter.FRONTS:
		if str(m[0]) == map_id:
			return str(m[2])
	return ""


static func map_name(map_id: String) -> String:
	for m: Array in MenuCharacter.MAPS + MenuCharacter.FRONTS:
		if str(m[0]) == map_id:
			return str(m[1])
	return map_id


## T-558: the maps the lobby's lists offer (Host a Game, the room's Map selector, the LAN list, the vote's pool). While
## the host's joined map is on (MenuCharacter.joined_on), Crossroads Inn and Kaltenbrunn start it, so the two One Front
## rows would only repeat them: they are left out. Off, both are listed as before.
## T-583 (the owner: "make sure the map makes sense after One Front"): while joined, those places are listed as what
## they are, places to start the one map ("One Front: start at Kaltenbrunn"); the ids stay the places' own.
static func map_rows(joined: bool) -> Array:
	if not joined:
		return MenuCharacter.MAPS + MenuCharacter.FRONTS
	var out: Array = []
	for m: Array in MenuCharacter.MAPS:
		var row: Array = m.duplicate()
		if MenuCharacter.start_id(str(m[0]), true) != str(m[0]):
			row[1] = "One Front: start at " + str(m[1])
		out.append(row)
	return out


## A player-facing sentence for a backend error key.
static func friendly(e: String) -> String:
	match e:
		MockLobbyBackend.ERR_NOT_FOUND:
			return "No lobby with that code (it may have closed or expired)."
		MockLobbyBackend.ERR_FULL:
			return "That lobby is full."
		MockLobbyBackend.ERR_CLOSED:
			return "That match has already started."
		MockLobbyBackend.ERR_RATE:
			return "Too many lobbies in a minute. Wait a moment and try again."
		MockLobbyBackend.ERR_ONE_OPEN:
			return "You already have an open lobby."
		"server_full":
			return "The lobby service is full right now. Try again later."
		"network":
			return "Couldn't reach the lobby service. Check your connection."
		"not_configured":
			return "Online play isn't set up in this build (no lobby service)."
	return "The lobby service said no (%s)." % e


## Quick Match's pick: the open public lobby (for `map_id`, if given) with the fewest players that still has room;
## ties go to the newest. {} = none (create one instead). T-303: `tag` ("" = any) keeps only lobbies with that tag.
static func pick_quick_match(rows: Array, map_id: String = "", tag: String = "") -> Dictionary:
	var best: Dictionary = {}
	for v: Variant in rows:
		if not (v is Dictionary):
			continue
		var r: Dictionary = v
		if str(r.get("status", "open")) != "open" or not bool(r.get("is_public", true)):
			continue
		if map_id != "" and str(r.get("map_id", "")) != map_id:
			continue
		if not LobbyRules.row_has_tag(r, tag):
			continue
		var n: int = (r.get("players", []) as Array).size()
		if n >= int(r.get("max_players", 4)):
			continue
		if best.is_empty() or n < (best.get("players", []) as Array).size():
			best = r
	return best


# ================================================================== display name

func display_name() -> String:
	return Net.clean_name(str(ProfileSave.profile.get("display_name", "Player")))


func has_display_name() -> bool:
	return ProfileSave.profile.has("display_name")


func set_display_name(n: String) -> void:
	ProfileSave.profile["display_name"] = Net.clean_name(n)
	ProfileSave.save_profile()
	Net.my_name = display_name()
	if Net.roster.has(Net.local_player_id()):
		(Net.roster[Net.local_player_id()] as Dictionary)["name"] = Net.my_name


# ================================================================== the API (C3)

## Host a new lobby. Returns its join code at once; `joined(lobby)` follows when the row is stored and the WebRTC
## lobby is open (or `failed(reason)`). On the rare code clash a new code is drawn: use the code in `joined`.
## T-303: `settings` = the host's lobby settings (tags, classic, egg_mode, vote_on, start_round); missing keys come
## from default_settings() (the host's own Classic Rules / Egg Mode, no tags, no vote).
func create(map_id: String, is_public: bool, host_display_name: String = "", max_players: int = 0, fill: bool = false,
		settings: Dictionary = {}) -> String:
	if state != State.IDLE:
		leave()
	if host_display_name != "":
		set_display_name(host_display_name)
	var mp: int = clampi(max_players if max_players > 0 else int(_cfg.get("max_players", 4)), 1, 4)
	var row: Dictionary = {"code": make_code(int(_cfg.get("join_code_len", 6))), "map_id": map_id if map_id != "" else DEFAULT_MAP,
		"is_public": is_public, "host_name": display_name(), "fill_bots": fill, "max_players": mp,
		"players": [{"name": display_name(), "character": String(GameState.character_id), "ready": true, "pid": 1,
			"card": PlayerIdentity.lobby_card(PlayerIdentity.sanitize(PlayerIdentity.build_local()))}]}   # T-301: the browser shows the host's card
	var st: Dictionary = default_settings()
	st.merge(clean_settings(settings, str(row["map_id"])), true)
	if is_public:
		st["cheats"] = false   # T-357: Cheats (the tuning panel online) only in a private lobby
	(row["players"] as Array)[0]["tags"] = st["tags"]   # T-303: every table version keeps the host's entry as sent
	if backend_has_tags():
		row["tags"] = st["tags"]
	_host_token = make_token()
	_set_state(State.CREATING)
	_call("create", {"row": row, "host_token": _host_token}, _on_created.bind(row, st))
	return str(row["code"])


## T-303: the settings a new lobby starts with: no tags, the host's own Classic Rules and Easter Egg Mode, no vote.
static func default_settings() -> Dictionary:
	return {"tags": [], "classic": bool(GLSettings.values.get("classic_rules", false)),
		"egg_mode": EggMode.mode_of(GLSettings.values), "vote_on": false, "start_round": 0,
		"cheats": false, "feel": shipped_feel_name()}


## T-357: the host's feel preset as a lobby setting: the host's own `feel_preset` when it is a shipped one (Heavy,
## Classic), else the shipped default. A saved (user) preset never travels: the other players do not have the file.
static func shipped_feel_name() -> String:
	var own: String = str(GLSettings.values.get("feel_preset", ""))
	return own if GLFeel.is_shipped(own) else GLFeel.default_preset()


## T-303: only the known settings, each of the right kind (tags: known ids; egg_mode: a known mode; start_round:
## one the map's data lists, else 0).
static func clean_settings(d: Dictionary, map_id: String) -> Dictionary:
	var out: Dictionary = {}
	if d.has("tags"):
		out["tags"] = LobbyRules.clean_tags(d["tags"])
	if d.has("classic"):
		out["classic"] = bool(d["classic"])
	if d.has("egg_mode") and EggMode.MODES.has(str(d["egg_mode"])):
		out["egg_mode"] = str(d["egg_mode"])
	if d.has("vote_on"):
		out["vote_on"] = bool(d["vote_on"])
	if d.has("cheats"):
		out["cheats"] = bool(d["cheats"])   # create() clears it for a public lobby
	if d.has("feel") and GLFeel.is_shipped(str(d["feel"])):
		out["feel"] = str(d["feel"])
	if d.has("start_round"):
		out["start_round"] = int(d["start_round"]) if LobbyRules.start_rounds(map_id).has(int(d["start_round"])) else 0
	return out


func _on_created(ok: bool, _result: Variant, e: String, row: Dictionary, st: Dictionary = {}) -> void:
	if state != State.CREATING:
		return
	if not ok:
		if e == MockLobbyBackend.ERR_DUPLICATE and _retry_create < 3:
			_retry_create += 1
			row["code"] = make_code(int(_cfg.get("join_code_len", 6)))
			_call("create", {"row": row, "host_token": _host_token}, _on_created.bind(row, st))
			return
		_retry_create = 0
		_fail(friendly(e))
		return
	_retry_create = 0
	Net.my_name = display_name()
	row = row.duplicate(true)
	row.merge(st, true)   # T-303: the settings ride in Net.lobby (never in the row the backend stores)
	if bool(row.get("vote_on", false)):
		row["vote"] = {"maps": vote_maps(str(row["map_id"])), "votes": {}}
	var err: Error = Net.host_online(row)
	if err != OK:
		_call("close", {"code": row["code"], "host_token": _host_token}, func(_a: bool, _b: Variant, _c: String) -> void: pass)
		_fail(Net.last_error)
		return
	current = row.duplicate(true)
	current["status"] = "open"
	is_host = true
	_hb_t = 0.0
	_set_state(State.IN_LOBBY)
	joined.emit(current)


## The Browse list (cached; refreshed in the background: `lobbies_changed` follows).
func list() -> Array[Dictionary]:
	refresh()
	var out: Array[Dictionary] = []
	for v: Variant in lobbies:
		out.append(v as Dictionary)
	return out


func refresh() -> void:
	if backend_kind == "supabase" and _sweep_t >= SWEEP_EVERY_S:
		_sweep_t = 0.0
		_call("sweep", {}, func(_a: bool, _b: Variant, _c: String) -> void: pass)
	_call("list", {}, func(ok: bool, result: Variant, _e: String) -> void:
		if ok and result is Array:
			lobbies = (result as Array).filter(func(r: Variant) -> bool: return r is Dictionary and validate_lobby(r as Dictionary) == "")
			lobbies_changed.emit(lobbies)
			changed.emit())


## Refresh the Browse list now and every 5 s until stop_browsing().
func start_browsing() -> void:
	_browse_t = 0.0
	refresh()


func stop_browsing() -> void:
	_browse_t = -1.0


## Join a lobby by its code. `joined(lobby)` once connected and welcomed, `failed(reason)` otherwise.
## A code we dropped out of within the grace rejoins the running match instead.
func join(code: String) -> void:
	var c: String = normalize_code(code)
	if not is_valid_code(c):
		_fail("A join code is %d letters." % int(_cfg.get("join_code_len", 6)), false)
		return
	if state != State.IDLE and state != State.SEARCHING:
		leave()
	if can_rejoin() and str(_session().get("code", "")) == c:
		rejoin()
		return
	var blocked: float = kicked_seconds_left(c)
	if blocked > 0.0:   # T-303: the host removed us a moment ago (the host checks the token too)
		_fail(LobbyRules.kicked_message(blocked))
		return
	_set_state(State.JOINING)
	var token: String = client_token()
	_call("join", {"code": c, "player": {"name": display_name(), "character": String(GameState.character_id)}},
		func(ok: bool, result: Variant, e: String) -> void:
			if state != State.JOINING:
				return
			if not ok or not (result is Dictionary):
				if e in [MockLobbyBackend.ERR_CLOSED,MockLobbyBackend.ERR_FULL]:
					_try_reserve(c,token,e)
				else:
					_fail(friendly(e if e != "" else MockLobbyBackend.ERR_NOT_FOUND))
				return
			_connect_client(result as Dictionary, token))


# A playing lobby stays out of Quick Match. Only a host-advertised opening
# can be requested via its exact code. Net rechecks the seat on arrival.
static func offers_reserve(row: Dictionary) -> bool:
	if row.get("status","") != "playing" or row.get("map_id","") not in ["front_inn", "front_valley", "front_harbour"] or not row.get("fill_bots",false):
		return false
	for entry: Variant in row.get("players",[]):
		if entry is Dictionary and entry.get("pid",0) == 1 and entry.get("reserve",false):
			return true
	return false


func _try_reserve(code: String, token: String, reason: String) -> void:
	_call("get", {"code":code}, func(ok: bool, row: Variant, _e: String) -> void:
		if state != State.JOINING:
			return
		if ok and row is Dictionary and offers_reserve(row):
			_connect_client(row,token)
		else:
			_fail(friendly(reason)))


## Quick Match: the open public lobby (for `map_id`, if given) with the fewest players, else a new public one.
## T-303: `tag` ("" = any) only matches lobbies with that tag; a new lobby made for it carries the tag.
func quick_match(map_id: String = "", tag: String = "") -> void:
	if state != State.IDLE:
		leave()
	_set_state(State.SEARCHING)
	_call("list", {}, func(ok: bool, result: Variant, _e: String) -> void:
		if state != State.SEARCHING:
			return
		var pick: Dictionary = pick_quick_match(result as Array if ok and result is Array else [], map_id, tag)
		if pick.is_empty():
			_set_state(State.IDLE)
			create(map_id if map_id != "" else DEFAULT_MAP, true, "", 0, true, {"tags": [tag] if tag != "" else []})
		else:
			join(str(pick["code"])))


## True when a dropped session can still go back in (same code, within rejoin_grace_s of the drop).
func can_rejoin() -> bool:
	return rejoin_seconds_left() > 0.0


func rejoin_seconds_left() -> float:
	var s: Dictionary = _session()
	if s.is_empty() or float(s.get("dropped_at", 0.0)) <= 0.0:
		return 0.0
	return maxf(0.0, float(_cfg.get("rejoin_grace_s", 60)) - (Time.get_unix_time_from_system() - float(s["dropped_at"])))


func rejoin_code() -> String:
	return str(_session().get("code", ""))


## Back into the match we dropped out of (same token -> same pid and body). False when there is nothing to rejoin.
func rejoin() -> bool:
	if not can_rejoin():
		return false
	var s: Dictionary = _session()
	if state != State.IDLE:
		_leaving = true
		Net.leave("")
		_leaving = false
	_set_state(State.JOINING)
	_call("get", {"code": str(s["code"])}, func(ok: bool, result: Variant, e: String) -> void:
		if state != State.JOINING:
			return
		if not ok or not (result is Dictionary):
			_clear_session()
			_fail(friendly(e if e != "" else MockLobbyBackend.ERR_NOT_FOUND))
			return
		_connect_client(result as Dictionary, str(s["token"])))
	return true


func _connect_client(row: Dictionary, token: String) -> void:
	Net.my_name = display_name()
	var err: Error = Net.join_online(row, token)
	if err != OK:
		_fail(Net.last_error)
		return
	current = row.duplicate(true)
	is_host = false
	_save_session(str(row.get("code", "")), token, 0.0)


## Host: refresh the row (the player list, status, settings) and its heartbeat. Runs every lobby_heartbeat_s.
func heartbeat() -> void:
	if not is_host or _host_token == "" or current.is_empty():
		return
	_hb_t = 0.0
	_push_t = -1.0
	var full: bool = Net.player_ids().size() >= Net.max_slots()
	var status: String = "playing" if Net.in_match else "open"
	var patch: Dictionary = {"players": roster_rows(), "status": status if not (full and status == "open") else "starting",
		"fill_bots": Net.fill_bots, "map_id": str(current.get("map_id", DEFAULT_MAP)), "is_public": bool(current.get("is_public", true))}
	if backend_has_tags():
		patch["tags"] = LobbyRules.clean_tags(current.get("tags", []))   # T-303 (the host's entry carries them too)
	_call("update", {"code": current["code"], "host_token": _host_token, "patch": patch}, func(ok: bool, result: Variant, _e: String) -> void:
		if ok and result is Dictionary and is_host:
			current.merge(result as Dictionary, true))


## The roster as lobby-row players: [{name, character, ready, pid, card}] (bots included once the match has them;
## card: PlayerIdentity.lobby_card, T-301).
func roster_rows() -> Array:
	var out: Array = []
	for pid: int in Net.player_ids():
		var r: Dictionary = Net.roster[pid]
		out.append({"name": Net.player_name(pid), "character": str(r.get("character", "")), "ready": bool(r.get("ready", false)) or bool(r.get("bot", false)), "pid": pid,
			"card": PlayerIdentity.lobby_card(Net.identity(pid))})
		if pid == 1:
			if Net.front_open_slot() != 0:
				(out[out.size() - 1] as Dictionary)["reserve"] = true
			(out[out.size() - 1] as Dictionary)["tags"] = LobbyRules.clean_tags(current.get("tags", []))   # T-303
	return out


## T-301: the host's card from a lobby row (the browser), sanitized; the default card when the row has none.
static func host_card(row: Dictionary) -> Dictionary:
	for v: Variant in row.get("players", []):
		if v is Dictionary and int((v as Dictionary).get("pid", 0)) == 1:
			var c: Variant = (v as Dictionary).get("card", null)
			if c is Dictionary:
				var d: Dictionary = PlayerIdentity.sanitize(c)
				return d if not d.is_empty() else PlayerIdentity.default_identity()
	return PlayerIdentity.default_identity()


func set_ready(is_ready: bool) -> void:
	Net.set_ready(is_ready)


func set_character(character: String) -> void:
	Net.set_character(character)


## Host: bots take the empty slots at the start (and a dropped player's slot) when on.
func set_fill_bots(on: bool) -> void:
	if not is_host:
		return
	current["fill_bots"] = on
	Net.share_lobby({"fill_bots": on})
	_queue_push()


func set_map(map_id: String) -> void:
	if not is_host or map_scene(map_id) == "":
		return
	current["map_id"] = map_id
	var d: Dictionary = {"map_id": map_id}
	if bool(current.get("vote_on", false)):
		d["vote"] = {"maps": vote_maps(map_id), "votes": {}}   # T-303: a new host pick, a new vote
	if not LobbyRules.start_rounds(map_id).has(int(current.get("start_round", 0))):
		current["start_round"] = 0
		d["start_round"] = 0
	Net.share_lobby(d)
	_queue_push()


# ================================================================== T-303: the host's settings

## Host: the lobby tags (known ids only, at most tags_max): Find a Game shows them, Quick Match filters on them.
func set_tags(tags: Array) -> void:
	if not is_host:
		return
	current["tags"] = LobbyRules.clean_tags(tags)
	Net.share_lobby({"tags": current["tags"]})
	_queue_push()


func toggle_tag(tag: String, on: bool) -> void:
	var t: Array = LobbyRules.clean_tags(current.get("tags", []))
	if on and not t.has(tag):
		t.append(tag)
	elif not on:
		t.erase(tag)
	set_tags(t)


## Host: Classic Rules for everyone's match (each peer's own setting comes back in the lobby).
func set_classic(on: bool) -> void:
	if is_host:
		current["classic"] = on
		Net.share_lobby({"classic": on})


## Host (T-357): Cheats for everyone in this private lobby: the tuning panel (F1) works in its match, and every player
## sees "CHEATS" in the lobby line. Refused while the lobby is public.
func set_cheats(on: bool) -> void:
	if not is_host or (on and bool(current.get("is_public", true))):
		return
	current["cheats"] = on
	Net.share_lobby({"cheats": on})


## Host (T-357): the shipped feel preset every peer plays in this lobby's matches.
func set_feel(preset: String) -> void:
	if is_host and GLFeel.is_shipped(preset):
		current["feel"] = preset
		Net.share_lobby({"feel": preset})


## Host: Easter Egg Mode for everyone's match ("off" / "sparse" / "none": practice, no progress, as in solo).
func set_egg_mode(mode: String) -> void:
	if is_host and EggMode.MODES.has(mode):
		current["egg_mode"] = mode
		Net.share_lobby({"egg_mode": mode})


## Host: a starting round the map's data allows (LobbyRules.start_rounds; 0 = from the first round).
func set_start_round(r: int) -> void:
	if is_host:
		current["start_round"] = r if LobbyRules.start_rounds(str(current.get("map_id", ""))).has(r) else 0
		Net.share_lobby({"start_round": current["start_round"]})


## Host: the map vote on (vote_maps maps, the host's pick first; ties go to the host's pick) or off.
func set_map_vote(on: bool) -> void:
	if not is_host:
		return
	current["vote_on"] = on
	var d: Dictionary = {"vote_on": on}
	d["vote"] = {"maps": vote_maps(str(current.get("map_id", DEFAULT_MAP))), "votes": {}} if on else {}
	Net.share_lobby(d)


## The vote's maps: `host_map` first, then others the host has unlocked, drawn per lobby code (stable while it's open).
## T-558: while joined a lobby on a joined map votes for its place, so no two choices load the same map.
func vote_maps(host_map: String) -> Array:
	var joined: bool = MenuCharacter.joined_on()
	var pool: Array = []
	for m: Array in map_rows(joined):
		if str(m[2]) != "" and ProfileSave.is_map_unlocked(StringName(m[0])):
			pool.append(str(m[0]))
	var first: String = MenuCharacter.place_of(host_map) if joined else host_map
	return LobbyRules.vote_choices(first, pool, int(LobbyRules.cfg().get("vote_maps", 3)), hash(str(current.get("code", ""))))


## Host: removes a player from the lobby; their session token can't join again for kick_block_s.
func kick(pid: int) -> bool:
	return is_host and Net.kick(pid)


## Client: the host kicked us from `code` a moment ago -> seconds before a join by code is worth trying.
func kicked_seconds_left(code: String) -> float:
	if not _kicked_codes.has(code):
		return 0.0
	return maxf(0.0, float(_kicked_codes[code]) - Time.get_unix_time_from_system())


func _on_kicked(seconds: float) -> void:
	var code: String = str(current.get("code", Net.lobby.get("code", "")))
	if code != "":
		_kicked_codes[code] = Time.get_unix_time_from_system() + seconds


## This process's session token (one for every join: a kick's block can't be dodged by joining again at once).
func client_token() -> String:
	if _client_token == "":
		_client_token = make_token()
	return _client_token


## The invite line for this lobby's code, copied to the clipboard (where the platform has one). Returns the line.
func share_code() -> String:
	var code: String = str(Net.lobby.get("code", current.get("code", "")))
	if code == "":
		return ""
	last_invite = LobbyRules.invite_line(code)
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(last_invite)
	return last_invite


## A Play Again ballot (Net.play_again_vote); "leave" also takes this player out of the match and the lobby.
func play_again_vote(choice: String) -> void:
	Net.play_again_vote(choice)
	if choice == "leave":
		get_tree().create_timer(0.3, true, false, true).timeout.connect(leave)   # (the ballot goes out first)


## T-303: the other humans of this online match into profile.recent_squad (newest first, recent_squad_max), once per
## match: name, squad tag, a card snapshot, survivor, map, date. Bots and companions never count.
func record_recent_squad() -> void:
	if not Net.is_online() or Net.match_seed == _recorded_seed or not Net.in_match:
		return
	_recorded_seed = Net.match_seed
	var map_id: String = str(Net.lobby.get("map_id", current.get("map_id", "")))
	var date: String = Time.get_date_string_from_system()
	var entries: Array = []
	for pid: int in Net.human_pids():
		if pid == Net.local_player_id():
			continue
		var r: Dictionary = Net.roster[pid]
		entries.append(LobbyRules.mate_entry(str(r.get("name", "")), Net.identity(pid), String(Net.character_of(pid)), map_id, date))
	if entries.is_empty():
		return
	var old: Array = ProfileSave.profile.get("recent_squad", []) if ProfileSave.profile.get("recent_squad", []) is Array else []
	ProfileSave.profile["recent_squad"] = LobbyRules.record_recent(old, entries, int(LobbyRules.cfg().get("recent_squad_max", 20)))
	ProfileSave.save_profile()


## True when a lobby's host name is a recent squadmate's (best effort: display names are not accounts).
func is_recent_squadmate(host_name: String) -> bool:
	var l: Variant = ProfileSave.profile.get("recent_squad", [])
	return l is Array and LobbyRules.is_recent_name(l as Array, host_name)


func set_public(on: bool) -> void:
	if not is_host:
		return
	current["is_public"] = on
	var d: Dictionary = {"is_public": on}
	if on and bool(current.get("cheats", false)):
		current["cheats"] = false   # T-357: a public lobby has no Cheats
		d["cheats"] = false
	Net.share_lobby(d)
	_queue_push()


## Leave the lobby (or the match). The host closes the row: everyone else gets "The host left the match.".
func leave() -> void:
	if state == State.IN_MATCH:
		record_recent_squad()   # T-303: leaving mid-match still counts as playing together
	_leaving = true
	if is_host and _host_token != "" and not current.is_empty():
		_call("close", {"code": current["code"], "host_token": _host_token}, func(_a: bool, _b: Variant, _c: String) -> void: pass)
	var was: State = state
	if Net.is_online():
		Net.leave("")
	_clear_session()
	_host_token = ""
	is_host = false
	current = {}
	_leaving = false
	_set_state(State.IDLE)
	if was != State.IDLE:
		left.emit(LEFT_BY_USER)


## Host: everyone into the lobby's map (or the campaign). Needs everyone ready.
func start(campaign: bool = false) -> bool:
	if not is_host or state != State.IN_LOBBY or not Net.all_ready():
		return false
	if not campaign and bool(Net.lobby.get("vote_on", false)):
		var won: String = Net.vote_result()   # T-303: the map vote decides (ties: the host's pick)
		if won != "" and won != str(current.get("map_id", "")):
			current["map_id"] = won
			Net.share_lobby({"map_id": won})
	if not campaign:
		# T-558: the host's joined-map setting: the Inn and Kaltenbrunn start the joined map. The row names it while the
		# match runs, which the reserve seats (offers_reserve) and a rejoin read; Play Again replays the same scene. The
		# place is kept: back in the lobby the lobby names it again (_restore_place).
		var here: String = str(current.get("map_id", DEFAULT_MAP))
		var sid: String = MenuCharacter.start_id(here, MenuCharacter.joined_on())
		if sid != here:
			current["place_id"] = here
			current["map_id"] = sid
			Net.share_lobby({"map_id": sid})
	var scene: String = Campaign.scene_for(Campaign.first_map()) if campaign else map_scene(str(current.get("map_id", DEFAULT_MAP)))
	if scene == "":
		return false
	Net.start_match(scene, campaign)
	heartbeat()   # the row says "playing": Browse and Quick Match skip it, join refuses it
	return true


# ================================================================== reacting to Net

func _on_net_joined() -> void:
	if state == State.JOINING:
		_set_state(State.IN_LOBBY)
		joined.emit(current)


func _on_net_failed(reason: String) -> void:
	if state == State.JOINING:
		_fail(reason)


func _on_net_disconnected(reason: String) -> void:
	if _leaving or state == State.IDLE or state == State.CREATING or state == State.SEARCHING:
		return
	if state == State.JOINING:
		return   # join_failed follows (Net emits it right after leave)
	var in_match: bool = state == State.IN_MATCH
	if is_host:
		_call("close", {"code": current.get("code", ""), "host_token": _host_token}, func(_a: bool, _b: Variant, _c: String) -> void: pass)
	if not is_host and in_match and reason != Net.HOST_LEFT:
		var s: Dictionary = _session()
		if not s.is_empty():
			_save_session(str(s["code"]), str(s["token"]), Time.get_unix_time_from_system())   # the grace starts now
	else:
		_clear_session()
	is_host = false
	_host_token = ""
	last_reason = reason
	_set_state(State.IDLE)
	left.emit(reason)


func _on_roster_changed() -> void:
	if is_host:
		_queue_push()
	if not is_host and not Net.lobby.is_empty() and not current.is_empty():
		current.merge(Net.lobby, true)
	changed.emit()


func _on_match_started(scene: String, seed_value: int) -> void:
	if state == State.IN_LOBBY or state == State.JOINING or state == State.IN_MATCH:
		_set_state(State.IN_MATCH)
		match_starting.emit(scene, seed_value)


func _queue_push() -> void:
	if _push_t < 0.0:
		_push_t = PUSH_DEBOUNCE_S


func _process(delta: float) -> void:
	_sweep_t += delta
	if _browse_t >= 0.0:
		_browse_t += delta
		if _browse_t >= BROWSE_REFRESH_S:
			_browse_t = 0.0
			refresh()
	if state == State.IN_MATCH and Net.is_online() and not Net.in_match:
		_restore_place()   # (before the state change, so the lobby room is built with the place)
		_set_state(State.IN_LOBBY)   # the host took everyone back to the lobby
		_queue_push()
	if not is_host:
		return
	# T-558: the guests' lobby room names what Start loads (MenuLobby._room_head): the host shares its joined-map rule
	# whenever it differs from what the lobby says (a new lobby; a setting changed in the pause menu during a match)
	if state == State.IN_LOBBY and Net.is_online() and bool(Net.lobby.get("joined", false)) != MenuCharacter.joined_on():
		Net.share_lobby({"joined": MenuCharacter.joined_on()})
	_hb_t += delta
	if _hb_t >= float(_cfg.get("lobby_heartbeat_s", 20)):
		heartbeat()
	if _push_t >= 0.0:
		_push_t -= delta
		if _push_t < 0.0:
			heartbeat()


## T-558 (host): back in the lobby after a match that start() turned into the joined map, the lobby names the place
## again. The next Start then applies the host's setting afresh (a host who switched it off gets the separate map),
## and Quick Match for that place finds the lobby. The row kept the joined id only while the match ran.
func _restore_place() -> void:
	if not is_host or not current.has("place_id"):
		return
	var place: String = str(current["place_id"])
	current.erase("place_id")
	if place != "" and place != str(current.get("map_id", "")):
		current["map_id"] = place
		Net.share_lobby({"map_id": place})


func _set_state(s: State) -> void:
	state = s
	changed.emit()


func _fail(reason: String, reset: bool = true) -> void:
	last_reason = reason
	if reset:
		if Net.is_online() and state != State.IN_MATCH:
			_leaving = true
			Net.leave("")
			_leaving = false
		current = {}
		is_host = false
		_set_state(State.IDLE)
	failed.emit(reason)


# ================================================================== the rejoin session (kept in the profile)

func _session() -> Dictionary:
	var s: Variant = ProfileSave.profile.get("online_session", {})
	return s as Dictionary if s is Dictionary else {}


func _save_session(code: String, token: String, dropped_at: float) -> void:
	ProfileSave.profile["online_session"] = {"code": code, "token": token, "dropped_at": dropped_at}
	ProfileSave.save_profile()


func _clear_session() -> void:
	if ProfileSave.profile.has("online_session"):
		ProfileSave.profile.erase("online_session")
		ProfileSave.save_profile()
