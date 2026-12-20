class_name MenuLobby
extends MenuScreen
## The co-op lobby screens (UPDATE 09 section 2b, C3/C7, T-138). Online play goes through the `Lobbies` service
## (Supabase lobbies + WebRTC, no ports opened); the old direct-IP host / join is the "LAN (direct IP)" page.
##
## Pages (each is one `_build_*` method so the menu restyle can reuse the logic):
##   name      the display name, asked once (kept in the profile)
##   home      the four ways in as tiles (Host a Game, Join with a Code, Quick Match, Find a Game), Rejoin after a
##             drop, and LAN / change name as small print
##   create    map, public / private, players (2-4), bots fill empty slots
##   browse    the public lobbies (refreshed every 5 s): each row is its Join button
##   join      type a 6-letter code
##   busy      creating / searching / connecting (Cancel)
##   room      the join code, the squad (each survivor once), the ready check, the host's settings; Ready / Start
##             pinned in the page's footer
##   lan       direct IP host / join (ENet), then the same room
## T-397 (the owner: "make the multiplayer menus ... look better"): the pages were rebuilt on MenuKit's pieces
## (tile, row_button, chip, card, notice, primary); what each button does, and the calls it makes, are unchanged.
## Controller-navigable like every MenuKit page.
## UPDATE 22 section 6 (T-303): the room shows the squad standing in 3D (SquadLineup, the page's side panel: each
## survivor in their outfit with their Loadout pistol and camo, their card above, Ready raises the pistol and ticks
## the card), the host's settings panel (map, bots, public, Classic Rules, Easter Egg Mode, a starting round where
## the map allows one, the map vote, lobby tags), the map vote, Kick, and Copy invite (the code with a short line).
## Find a Game shows each lobby's tags and marks a lobby hosted by a recent squadmate's name; Quick Match can look
## for one tag. The rows and the lineup redraw on every roster change (Loadout and identity changes included).

## UPDATE 09 section 8 (T-145), dev launcher only. `--open=online` (or `open_request = "online"`, set in-process)
## makes the main menu open this screen at once; `--auto-host` creates a public lobby as soon as the screen is up and
## `--auto-join` goes to Browse. Each fires once per process, and only when the flag is given: normal play, the smokes
## and the tests never pass them.
static var open_request: String = ""
static var _auto_done: bool = false

var _page: String = "home"
var _status: String = ""
var _code_field: LineEdit
var _name_field: LineEdit
var _ip: LineEdit
var _create_map: String = LobbyService.DEFAULT_MAP
var _create_public: bool = true
var _create_slots: int = 4
var _create_bots: bool = true
var _create_tags: Array = []
var _qm_tag: String = ""            # T-303: Quick Match looks for this tag ("" = any)
var _lineup: SquadLineup = null     # T-303: the squad in 3D (the side panel, shown on the room page)
var _you: VBoxContainer = null      # T-397: the side panel of the other pages: the card your squad will see
var _label_w: float = float(MenuKit.menu("lobby_label_w", 250))
var _seats_w: float = float(MenuKit.menu("seats_w", 110))
var _code_w: float = float(MenuKit.menu("code_w", 380))
var _empty_slot_h: float = float(MenuKit.menu("empty_slot_h", 44))
var _survivor_w: float = float(MenuKit.menu("survivor_w", 150))
var _chips_w: float = float(MenuKit.menu("chips_w", 430))
var _dirty: bool = false


## "online" when the lobby should open at once: the in-process request or `--open=online` in `args`.
static func open_mode(args: Array = []) -> String:
	if open_request != "":
		return open_request
	return "online" if args.has("--open=online") else ""


static func consume_open_request() -> bool:
	var m: String = open_mode(Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args()))
	open_request = ""
	return m == "online"


## "host", "join" or "" from the launch flags (`--auto-host` / `--auto-join`).
static func auto_mode(args: Array) -> String:
	if args.has("--auto-host"):
		return "host"
	if args.has("--auto-join"):
		return "join"
	return ""


func _init() -> void:
	super._init("Co-op")   # T-144: PLAY > ONLINE, T-267: reads CO-OP (LAN stays a page inside it)
	subtitle = "Up to four players. Host a game or join one: online with a code, or on your own network."


func _ready() -> void:
	if Net.last_error != "":
		_status = Net.last_error
		Net.last_error = ""
	if Lobbies.last_reason != "" and Lobbies.last_reason != LobbyService.LEFT_BY_USER:
		_status = Lobbies.last_reason
	Net.reopen_lobby = false
	super._ready()
	for pair: Array in _links():
		(pair[0] as Signal).connect(pair[1] as Callable)
	if not _auto_done:
		var auto: String = auto_mode(Array(OS.get_cmdline_user_args()) + Array(OS.get_cmdline_args()))
		if auto != "":
			_auto_done = true
			_run_auto.call_deferred(auto)


func _run_auto(auto: String) -> void:
	if not Lobbies.has_display_name():
		Lobbies.set_display_name("Host test" if auto == "host" else "Guest test")
	if auto == "host":
		_create()
	else:
		_go("browse")


func _links() -> Array:
	return [[Net.roster_changed, _queue_rebuild], [Net.join_failed, _on_failed], [Net.disconnected, _on_disconnected],
		[Lobbies.changed, _queue_rebuild], [Lobbies.lobbies_changed, _on_list], [Lobbies.joined, _on_joined],
		[Lobbies.failed, _on_failed], [Lobbies.left, _on_left], [Net.joined, _queue_rebuild]]


func _exit_tree() -> void:
	Lobbies.stop_browsing()
	for pair: Array in _links():
		var sig: Signal = pair[0]
		if sig.is_connected(pair[1] as Callable):
			sig.disconnect(pair[1] as Callable)


## T-303: the side panel: the squad in 3D on the room page (SquadLineup); on every other page who you are (your
## Player Card), so the list on the left never sits beside a blank half screen. T-397: a place is kept on both for
## the friends strip (MenuKit.slot_friends()).
func build_side() -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.name = "Side"
	col.add_theme_constant_override("separation", MenuKit.gap("m"))
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL   # (as wide as what it holds: the list takes the rest)
	_lineup = SquadLineup.new()
	_lineup.visible = false
	_lineup.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_lineup)
	_you = VBoxContainer.new()
	_you.name = "You"
	_you.add_theme_constant_override("separation", MenuKit.gap("s"))
	_you.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_you)
	var friends: Control = MenuKit.slot_friends()   # T-396: who is online (T-398), under your card or the squad
	var strip: FriendsStrip = FriendsStrip.new(true)
	strip.open_requested.connect(func() -> void: open_over(MenuFriends.new()))   # T-404: the focus comes back when it closes
	friends.add_child(strip)
	col.add_child(friends)
	return col


## The "you" panel beside the Co-op pages: the card the others will see, and the name on it.
func _fill_you() -> void:
	if _you == null:
		return
	for c: Node in _you.get_children():
		_you.remove_child(c)
		c.queue_free()
	if not Lobbies.has_display_name():
		return
	_you.add_child(MenuKit.heading("What your squad sees"))
	var card: PlayerCardView = PlayerCardView.new(PlayerIdentity.sanitize(PlayerIdentity.build_local()), Lobbies.display_name(), PlayerCard.Size.MEDIUM)
	card.name = "MyCard"
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_you.add_child(card)
	# (one line each, cut if ever too long: a wrapping label outside the scroll reports a huge height before it knows
	# its width, and the page, anchored to the screen, then stays taller than the screen)
	for line: String in ["Your Player Card. Change it in Customize on the main menu.", "Your name is changed here, under Change name."]:
		_you.add_child(MenuKit.one_line(MenuKit.text("body", line, MenuKit.DIM.lightened(0.12))))


func build() -> void:
	if Net.is_online() and not (Net.is_client() and Net.local_player_id() == 0):
		_page = "room"
	elif Lobbies.state in [LobbyService.State.CREATING, LobbyService.State.SEARCHING, LobbyService.State.JOINING] \
			or (Net.is_client() and Net.local_player_id() == 0):
		_page = "busy"
	elif _page == "room" or _page == "busy":
		_page = "home"
	if not Lobbies.has_display_name() and _page == "home":
		_page = "name"
	if _status != "":
		content.add_child(_status_notice())
	match _page:
		"name":
			_build_name()
		"create":
			_build_create()
		"browse":
			_build_browse()
		"join":
			_build_join()
		"busy":
			_build_busy()
		"room":
			_build_room()
		"lan":
			_build_lan()
		_:
			_build_home()
	if _lineup != null:
		_lineup.visible = _page == "room"
		if _page == "room":
			_lineup.sync(SquadLineup.rows_from_net(), Net.max_slots())
		else:
			_lineup.sync([], Net.max_slots())
	if _you != null:
		_you.visible = _page != "room"
		if _you.visible:
			_fill_you()
	if side != null:
		side.visible = _page != "browse"   # the list of public games is the page: it takes the whole width


## T-397: what went wrong, and under it what to do next (LobbyRules has no say here: the words are the service's;
## the next step depends on the page the player is thrown back to). "Copied: ..." is good news and reads as such.
func _status_notice() -> Control:
	if _status.begins_with("Copied"):
		return MenuKit.notice(_status, "ok")
	return MenuKit.notice(_status, "error", next_step(_status))


## The plain next step for a failure line (pure, tested): what the player can do now. The lines are the lobby
## service's and Net's own (LobbyService.friendly, Net.last_error, the reasons of a drop); none is left without one.
static func next_step(reason: String) -> String:
	var r: String = reason.to_lower()
	if r.contains("removed you") or r.contains("kicked"):
		return "You can join another game, or host your own."
	if r.contains("host left"):
		return "Host a new game, or join another one."
	if r.contains("download the map"):
		return "Try joining again. If it fails again, ask the host to pick another map."
	if r.contains("couldn't host on port"):
		return "Another copy of the game may be using that port. Close it and try again."
	if r.contains("isn't set up") or r.contains("configured") or r.contains("webrtc"):
		return "Online lobbies are off in this build. Local Network (LAN) still works."
	if r.contains("reach the lobby service"):
		return "Try again in a minute. Players on your own network can use Local Network (LAN) meanwhile."
	if r.contains("service is full") or r.contains("too many"):
		return "Wait a minute, then try again."
	if r.contains("lost the connection") or r.contains("the host") or r.contains("couldn't connect") or r.contains("timed out"):
		return "Try joining again with the same code or address. If it keeps failing, ask the host to open a new game."
	if r.contains("already have an open lobby"):
		return "Wait a moment for the old one to close, then host again."
	if r.contains("already started"):
		return "Ask the host for the code of their next game, or use Quick Match."
	if r.contains("full"):
		return "Pick another game in Find a Game, or host your own and share the code."
	if r.contains("code"):
		return "Check the six letters with the host and type them again, or ask them for a new code."
	return "Try again, or host a game of your own."


## T-264: MenuScreen.rebuild keeps the focus's place while the lobby page is the same (the list refreshes every 5 s).
func page_key() -> String:
	return _page


func _go(page: String) -> void:
	_page = page
	_status = ""
	if page == "browse":
		Lobbies.start_browsing()
	else:
		Lobbies.stop_browsing()
	rebuild()


## A sub-page's own heading (the panel's title stays "Co-op": this says where in it the player is).
func _page_head(text: String, line: String = "") -> void:
	var t: Label = MenuKit.text("heading", text)
	t.name = "PageHead"
	content.add_child(t)
	if line != "":
		content.add_child(MenuKit.para(line, MenuKit.size("body"), MenuKit.DIM.lightened(0.12)))


## The end of a sub-page: its one action, and the way back beside it.
func _page_actions(primary: Button, back_to: String = "home") -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Actions"
	row.add_theme_constant_override("separation", MenuKit.gap("l"))
	var top: Control = Control.new()
	top.custom_minimum_size = Vector2(0, MenuKit.gap("s"))
	content.add_child(top)
	content.add_child(row)
	if primary != null:
		row.add_child(primary)
	if back_to != "":
		var back: Button = MenuKit.quiet_button("Back", _go.bind(back_to), "ui_back")
		back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(back)
	MenuKit.wire_row(row)


# ================================================================== pages

func _build_name() -> void:
	_page_head("Your name", "What should the others call you? No account: just a name, kept on this PC.")
	_name_field = _line_edit(Lobbies.display_name() if Lobbies.has_display_name() else "", "your name", 24)
	_name_field.text_submitted.connect(func(_t: String) -> void: _save_name())
	content.add_child(MenuKit.row("Display name", _name_field, _label_w))
	if MenuKit.wants_pad_keys():   # T-264: a controller types the name here (or OK with it empty: "Player")
		content.add_child(MenuKit.pad_keys(_name_field, "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"))
	_page_actions(MenuKit.primary("OK", _save_name), "home" if Lobbies.has_display_name() else "")


## T-397: the four ways in are the biggest things on the page, the two a player with a friend takes first on top;
## everything else is small print under them.
func _build_home() -> void:
	if Lobbies.can_rejoin():
		var rj: Button = MenuKit.tile("Rejoin the match", "You dropped out of %s. %d s left to get back in." % [Lobbies.rejoin_code(), int(Lobbies.rejoin_seconds_left())],
			_rejoin, "ui_confirm")
		rj.name = "Rejoin"
		content.add_child(rj)
	var grid: GridContainer = GridContainer.new()
	grid.name = "Paths"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", MenuKit.gap("m"))
	grid.add_theme_constant_override("v_separation", MenuKit.gap("m"))
	content.add_child(grid)
	var host: Button = MenuKit.tile("Host a Game", "Open a lobby and give your friends its 6-letter code.", _go.bind("create"))
	host.name = "HostGame"
	grid.add_child(host)
	var join: Button = MenuKit.tile("Join with a Code", "A friend is hosting: type the code they sent you.", _go.bind("join"))
	join.name = "JoinCode"
	grid.add_child(join)
	var qm: Button = MenuKit.tile("Quick Match", "Straight into an open public game" + (" tagged %s." % LobbyRules.tag_name(_qm_tag) if _qm_tag != "" else "."),
		_quick, "ui_confirm")
	qm.name = "QuickMatch"
	grid.add_child(qm)
	var find: Button = MenuKit.tile("Find a Game", "The list of public games, to pick one yourself.", _go.bind("browse"))
	find.name = "FindGame"
	grid.add_child(find)
	var tag_names: PackedStringArray = ["Any game"]
	var tag_ids: Array = [""]
	for id: String in LobbyRules.tag_ids():
		tag_ids.append(id)
		tag_names.append(LobbyRules.tag_name(id))
	content.add_child(MenuKit.row("Quick Match looks for", MenuKit.options(tag_names, maxi(0, tag_ids.find(_qm_tag)), func(i: int) -> void:
		_qm_tag = str(tag_ids[i])
		rebuild()), _label_w))   # T-303: lobby tags as a Quick Match filter
	var small: HBoxContainer = HBoxContainer.new()
	small.name = "Small"
	small.add_theme_constant_override("separation", MenuKit.gap("l"))
	content.add_child(small)
	small.add_child(MenuKit.quiet_button("Local Network (LAN)", _go.bind("lan")))
	small.add_child(MenuKit.quiet_button("Change name (%s)" % Lobbies.display_name(), _go.bind("name")))
	MenuKit.wire_row(small)
	if Lobbies.backend_kind == "mock":
		content.add_child(MenuKit.para("(local test lobbies: the mock lobby service on port %d)" % Lobbies.mock_port, MenuKit.size("caption"), MenuKit.DIM))


func _build_create() -> void:
	_page_head("Host a Game", "You get a 6-letter code to give your friends. Everything here can be changed in the lobby.")
	var names: PackedStringArray = []
	var ids: Array[String] = []
	var sel: int = 0
	var joined: bool = MenuCharacter.joined_on()   # T-558: while joined the Inn and Kaltenbrunn start the joined map
	var want: String = MenuCharacter.place_of(_create_map) if joined else _create_map
	for m: Array in LobbyService.map_rows(joined):
		if not ProfileSave.is_map_unlocked(StringName(m[0])) or str(m[2]) == "":
			continue
		if str(m[0]) == want:
			sel = ids.size()
		ids.append(str(m[0]))
		names.append(str(m[1]))
	if ids.is_empty():
		ids.append(LobbyService.DEFAULT_MAP)
		names.append(LobbyService.map_name(LobbyService.DEFAULT_MAP))
	_create_map = ids[sel]
	content.add_child(MenuKit.row("Map", MenuKit.options(names, sel, func(i: int) -> void: _create_map = ids[i]), _label_w))
	content.add_child(MenuKit.row("Players", MenuKit.options(PackedStringArray(["2", "3", "4"]), _create_slots - 2,
		func(i: int) -> void: _create_slots = i + 2), _label_w))
	content.add_child(_switch("Public", _create_public, func(on: bool) -> void: _create_public = on,
		"Anyone can find it in Find a Game and Quick Match. Off: only players with the code get in."))
	content.add_child(_switch("Bots fill empty slots", _create_bots, func(on: bool) -> void: _create_bots = on))
	_build_tag_checks(_create_tags, func(id: String, on: bool) -> void:
		if on and not _create_tags.has(id):
			_create_tags.append(id)
		elif not on:
			_create_tags.erase(id))
	_page_actions(MenuKit.primary("Host", _create))


## A switch laid out like the rows round it (label column, the switch in the control column), with its plain line
## as the tooltip and, where given, under it.
func _switch(text: String, on: bool, cb: Callable, help: String = "", node_name: String = "") -> Control:
	var r: HBoxContainer = MenuKit.switch_row(text, on, cb)
	(r.get_child(0) as Control).custom_minimum_size.x = _label_w
	var sw: CheckButton = r.find_child("Switch", true, false) as CheckButton
	if sw != null and node_name != "":
		sw.name = node_name
	if help == "":
		return r
	if sw != null:
		sw.tooltip_text = help
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(r)
	box.add_child(MenuKit.help(help))
	return box


func _build_browse() -> void:
	var open_rows: Array = []
	for v: Variant in Lobbies.lobbies:
		if v is Dictionary and str((v as Dictionary).get("status", "open")) == "open":
			open_rows.append(v)
	var head: HBoxContainer = HBoxContainer.new()
	head.name = "BrowseHead"
	head.add_theme_constant_override("separation", MenuKit.gap("l"))
	content.add_child(head)
	var t: Label = MenuKit.text("heading", "Find a Game")
	t.name = "PageHead"
	head.add_child(t)
	var count: Label = MenuKit.text("body", browse_count_text(open_rows.size()), MenuKit.DIM.lightened(0.12))
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(count)
	for v: Variant in open_rows:
		content.add_child(_lobby_row(v as Dictionary))
	if open_rows.is_empty():
		content.add_child(MenuKit.empty_state("No open games right now", "Host one and share its code, or let Quick Match open a game that others can find."))
		var acts: HBoxContainer = HBoxContainer.new()
		acts.name = "EmptyActions"
		acts.alignment = BoxContainer.ALIGNMENT_CENTER
		acts.add_theme_constant_override("separation", MenuKit.gap("l"))
		content.add_child(acts)
		acts.add_child(MenuKit.primary("Host a Game", _go.bind("create"), "ui_click"))
		var qm: Button = MenuKit.button("Quick Match", _quick, MenuKit.size("button"), "ui_confirm")
		qm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		acts.add_child(qm)
		MenuKit.wire_row(acts)
	var foot: HBoxContainer = HBoxContainer.new()
	foot.name = "Actions"
	foot.add_theme_constant_override("separation", MenuKit.gap("l"))
	content.add_child(foot)
	foot.add_child(MenuKit.button("Refresh", Lobbies.refresh, MenuKit.size("body_large")))
	foot.add_child(MenuKit.quiet_button("Back", _go.bind("home"), "ui_back"))
	MenuKit.wire_row(foot)


## "12 public games, refreshed every 5 s" (pure, tested).
static func browse_count_text(n: int) -> String:
	if n <= 0:
		return "refreshed every %d s" % int(LobbyService.BROWSE_REFRESH_S)
	return "%d public game%s, refreshed every %d s" % [n, "" if n == 1 else "s", int(LobbyService.BROWSE_REFRESH_S)]


## One public game: the whole row is the Join button. The host's card, who hosts and where, what kind of game it is,
## and how full it is, each in its own column so thirty rows read down like a table.
func _lobby_row(r: Dictionary) -> Button:
	var n: int = (r.get("players", []) as Array).size()
	var mp: int = int(r.get("max_players", 4))
	var host_name: String = str(r.get("host_name", "?"))
	var mate: bool = Lobbies.is_recent_squadmate(host_name)
	var full: bool = n >= mp
	var b: Button = MenuKit.row_button(Lobbies.join.bind(str(r.get("code", ""))), "ui_confirm")
	b.name = "Lobby_" + str(r.get("code", ""))
	b.disabled = full
	b.set_meta("row_text", lobby_row_text(r, mate))   # what the row says, in one line (screen readers, tests)
	if mate:
		b.tooltip_text = "Hosted by someone named like a recent squadmate. Names aren't accounts: it may be someone else."
	var line: HBoxContainer = MenuKit.row_body(b)
	var hc: PlayerCardView = PlayerCardView.new(LobbyService.host_card(r), host_name, PlayerCard.Size.SMALL)   # T-301
	hc.name = "HostCard"
	hc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if full:
		hc.modulate.a = 0.45
	line.add_child(hc)
	var mid: VBoxContainer = VBoxContainer.new()
	mid.name = "Where"
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_theme_constant_override("separation", MenuKit.gap("xs"))
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(mid)
	var host_l: Label = MenuKit.one_line(MenuKit.text("button", host_name, MenuKit.DIM if full else MenuKit.PAPER))
	host_l.name = "Host"
	mid.add_child(host_l)
	var map_l: Label = MenuKit.one_line(MenuKit.text("body_large", LobbyService.map_name(str(r.get("map_id", ""))), MenuKit.DIM if full else MenuKit.PAPER.darkened(0.18)))
	map_l.name = "Map"
	mid.add_child(map_l)
	var chips: HFlowContainer = HFlowContainer.new()   # a column of its own, so thirty rows read down like a table
	chips.name = "Chips"
	chips.alignment = FlowContainer.ALIGNMENT_END
	chips.custom_minimum_size = Vector2(_chips_w, 0)
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips.add_theme_constant_override("h_separation", MenuKit.gap("s"))
	chips.add_theme_constant_override("v_separation", MenuKit.gap("xs"))
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(chips)
	if mate:
		chips.add_child(MenuKit.chip("Played with you before", MenuKit.GOLD))
	for tag: Variant in LobbyRules.row_tags(r):   # T-303
		chips.add_child(MenuKit.chip(LobbyRules.tag_name(str(tag)), MenuKit.VIOLET.lightened(0.25)))
	if bool(r.get("fill_bots", false)):
		chips.add_child(MenuKit.chip("Bots fill in", MenuKit.DIM))
	var right: VBoxContainer = VBoxContainer.new()
	right.name = "Seats"
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.custom_minimum_size = Vector2(_seats_w, 0)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(right)
	var seats: Label = MenuKit.text("subheading", "%d / %d" % [n, mp], MenuKit.DIM if full else MenuKit.PAPER)
	seats.add_theme_font_override("font", MenuKit.mono_font())
	seats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(seats)
	var act: Label = MenuKit.text("caption", "FULL" if full else "JOIN", MenuKit.DIM if full else MenuKit.PAPER.darkened(0.2))
	act.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 3))
	act.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(act)
	return b


## A public game in one line: "Peg · Crossroads Inn · 1/4 · bots · Casual" (pure, tested; the row shows the same
## facts in columns).
static func lobby_row_text(r: Dictionary, mate: bool = false) -> String:
	var n: int = (r.get("players", []) as Array).size()
	var text: String = "%s   ·   %s   ·   %d/%d%s" % [str(r.get("host_name", "?")), LobbyService.map_name(str(r.get("map_id", ""))),
		n, int(r.get("max_players", 4)), "   ·   bots" if bool(r.get("fill_bots", false)) else ""]
	var tags: Array = LobbyRules.row_tags(r)
	if not tags.is_empty():
		text += "   ·   " + LobbyRules.tags_text(tags)
	return ("Played with you before   ·   " if mate else "") + text


func _build_join() -> void:
	_page_head("Join with a Code", "Type the 6-letter code the host sees at the top of their lobby.")
	_code_field = _line_edit("", "······", 6)   # (letters here read as a code already typed)
	_code_field.name = "CodeField"
	_code_field.add_theme_font_override("font", MenuKit.spaced(MenuKit.font("mono_bold"), 6))
	_code_field.add_theme_font_size_override("font_size", MenuKit.size("title_small"))
	_code_field.custom_minimum_size = Vector2(_code_w, 72)
	_code_field.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_code_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_field.text_submitted.connect(func(_t: String) -> void: _join_code())
	_code_field.text_changed.connect(func(t: String) -> void:   # the codes are capitals: show them as they will be read
		var up: String = t.to_upper()
		if up != t:
			var at: int = _code_field.caret_column
			_code_field.text = up
			_code_field.caret_column = at)
	content.add_child(_code_field)
	if MenuKit.wants_pad_keys():   # T-264: the code's own letters (no I / O), typed with a controller
		content.add_child(MenuKit.pad_keys(_code_field, LobbyService.CODE_ALPHABET, 12))
	_page_actions(MenuKit.primary("Join", _join_code))


func _build_busy() -> void:
	var what: String = "Connecting"
	var line: String = "Reaching the host. This takes a few seconds."
	match Lobbies.state:
		LobbyService.State.CREATING:
			what = "Setting up your game"
			line = "Getting a code from the lobby service."
		LobbyService.State.SEARCHING:
			what = "Looking for a game"
			line = "If no open game fits, one is opened for you and others can join it."
	var air: Control = Control.new()
	air.custom_minimum_size = Vector2(0, MenuKit.gap("xxl"))
	content.add_child(air)
	var t: Label = MenuKit.text("title_small", what + "...", MenuKit.PAPER)
	t.name = "Busy"
	content.add_child(t)
	content.add_child(MenuKit.para(line, MenuKit.size("body_large"), MenuKit.DIM.lightened(0.12)))
	var acts: HBoxContainer = HBoxContainer.new()
	acts.name = "Actions"
	content.add_child(acts)
	acts.add_child(MenuKit.button("Cancel", _cancel, MenuKit.size("button"), "ui_back"))


## The squad, the survivor pick (each once), the ready check; the host's settings and Start. Both transports.
## T-397: who is here and who is ready lead the page; the one thing to press now (Ready, Start) is pinned under the
## list in the page's footer with the reason it is greyed, so no one scrolls past the settings to find it.
func _build_room() -> void:
	var host: bool = Net.is_host()
	var online: bool = Net.is_webrtc()
	content.add_child(_room_head(host, online))
	_build_squad()
	var seated: int = 0
	for pid0: int in Net.player_ids():
		if not Net.is_bot_pid(pid0):
			seated += 1
	if online and seated < Net.max_slots():   # T-396: invite a friend to this lobby (T-398); only an online lobby has a code to invite to, and only one with a free seat has room
		var invites: FriendsInviteList = FriendsInviteList.new()
		invites.open_requested.connect(func() -> void: open_over(MenuFriends.new()))
		content.add_child(invites)
	if bool(Net.lobby.get("vote_on", false)):
		_build_map_vote()
	_build_survivor_pick()
	if host:
		_build_host_controls(online)
	_build_room_footer(host, online)


## The strip over the room: the code to give a friend (big, spaced, with Copy invite beside it), the map, and what
## the host set as chips. On a LAN game: how the others get in.
func _room_head(host: bool, online: bool) -> Control:
	var card: PanelContainer = MenuKit.card()
	card.name = "RoomHead"
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", MenuKit.gap("xl"))
	card.add_child(line)
	if online:
		var code: String = str(Net.lobby.get("code", Lobbies.current.get("code", "")))
		var cv: VBoxContainer = VBoxContainer.new()
		cv.add_theme_constant_override("separation", 0)
		line.add_child(cv)
		cv.add_child(MenuKit.heading("Join code"))
		var cl: Label = MenuKit.text("title", code, MenuKit.GOLD)
		cl.name = "Code"
		cl.add_theme_font_override("font", MenuKit.spaced(MenuKit.font("mono_bold"), 8))
		cv.add_child(cl)
		var share: Button = MenuKit.button("Copy invite", _share, MenuKit.size("body_large"))   # T-303: the code with a short invite line
		share.name = "ShareCode"
		share.tooltip_text = LobbyRules.invite_line(code)
		share.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(share)
	var info: VBoxContainer = VBoxContainer.new()
	info.name = "Info"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_theme_constant_override("separation", MenuKit.gap("s"))
	line.add_child(info)
	if online:
		# T-558: what Start loads: the joined map for the Inn and Kaltenbrunn while the host's setting is on (the host
		# shares it as "joined", LobbyService._process), as the host's own footer says
		var joined: bool = MenuCharacter.joined_on() if host else bool(Net.lobby.get("joined", false))
		var shown: String = MenuCharacter.start_id(str(Net.lobby.get("map_id", LobbyService.DEFAULT_MAP)), joined)
		var map_l: Label = MenuKit.one_line(MenuKit.text("subheading", LobbyService.map_name(shown)))
		map_l.name = "Map"
		info.add_child(map_l)
		var chips: HFlowContainer = HFlowContainer.new()
		chips.name = "Chips"
		chips.add_theme_constant_override("h_separation", MenuKit.gap("s"))
		chips.add_theme_constant_override("v_separation", MenuKit.gap("xs"))
		info.add_child(chips)
		chips.add_child(MenuKit.chip("Public" if bool(Net.lobby.get("is_public", true)) else "Private", MenuKit.PAPER.darkened(0.2)))
		for part: String in settings_parts():
			chips.add_child(MenuKit.chip(part, MenuKit.INK.lightened(0.45) if part.begins_with("CHEATS") else MenuKit.VIOLET.lightened(0.25)))
	elif host:
		info.add_child(MenuKit.text("subheading", "You're hosting on your network", MenuKit.GOLD))
		var addrs: PackedStringArray = _lan_addresses()
		if not addrs.is_empty():
			info.add_child(MenuKit.para("Others join with: %s  (port %d)" % [", ".join(addrs), _port()], MenuKit.size("body_large")))
	else:
		info.add_child(MenuKit.text("subheading", "Joined", MenuKit.GOLD))
		info.add_child(MenuKit.para("The host picks the map.", MenuKit.size("body_large")))
	return card


func _build_squad() -> void:
	var humans: int = 0
	for pid0: int in Net.player_ids():
		if not Net.is_bot_pid(pid0):
			humans += 1
	var h: Label = MenuKit.heading("Squad   %d / %d" % [humans, Net.max_slots()])
	h.name = "SquadHead"
	content.add_child(h)
	for pid: int in range(1, Net.max_slots() + 1):
		content.add_child(_slot_row(pid))
	var voice: Label = MenuKit.text("body", VoiceChat.hint(), MenuKit.DIM.lightened(0.12))   # T-564
	voice.name = "VoiceHint"
	voice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(voice)


## One seat of the squad: the player's card, their name with HOST / YOU beside it, their survivor and sidearm under
## it, and at the right edge whether they are ready (the host may remove them). An empty seat says what fills it.
func _slot_row(pid: int) -> Control:
	var box: PanelContainer = MenuKit.card("s")
	box.name = "Slot%d" % pid
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", MenuKit.gap("l"))
	box.add_child(line)
	if not Net.roster.has(pid):
		box.modulate.a = 0.6
		var ph: Control = Control.new()
		ph.custom_minimum_size = Vector2(PlayerCard.size_px(PlayerCard.Size.SMALL).x, _empty_slot_h)
		line.add_child(ph)
		var el: Label = MenuKit.text("body_large", "Open seat" + ("   ·   a bot takes it when the match starts" if Net.fill_bots else ""), MenuKit.DIM)
		el.add_theme_font_override("font", MenuKit.type_font())
		el.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(el)
		return box
	var r: Dictionary = Net.roster[pid]
	# T-301: each slot row leads with the player's card (small), read through Net.identity
	var card: PlayerCardView = PlayerCardView.new(Net.identity(pid), Net.label_name(pid), PlayerCard.Size.SMALL)
	card.name = "Card"
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(card)
	var who: VBoxContainer = VBoxContainer.new()
	who.name = "Who"
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who.add_theme_constant_override("separation", MenuKit.gap("xs"))
	line.add_child(who)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", MenuKit.gap("s"))
	who.add_child(top)
	var nm: Label = MenuKit.one_line(MenuKit.text("button", Net.player_name(pid), Net.player_color(pid)))
	nm.name = "Name"
	top.add_child(nm)
	if pid == 1:
		top.add_child(MenuKit.chip("Host", MenuKit.GOLD))
	if pid == Net.local_player_id():
		top.add_child(MenuKit.chip("You", MenuKit.PAPER))
	var sub: String = Net.display_name(pid)
	var pk: Dictionary = ((r.get("kits", {}) as Dictionary).get(String(Net.character_of(pid)), {}) as Dictionary)
	if not pk.is_empty():
		sub += "   ·   " + Muster.pistol_name(str(pk.get("pistol", "m1911")))
	var sl: Label = MenuKit.one_line(MenuKit.text("body", sub, MenuKit.DIM.lightened(0.12)))
	sl.name = "Kit"
	who.add_child(sl)
	var is_ready: bool = bool(r.get("ready", false)) or bool(r.get("bot", false))
	var rc: Control = MenuKit.chip("Ready" if is_ready else "Not ready", MenuKit.READY if is_ready else MenuKit.DIM, is_ready)
	rc.name = "Ready"
	rc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(rc)
	if VoiceChat.talks_to(pid):   # T-564
		var quiet: bool = VoiceChat.is_muted(pid)
		var mute: Button = MenuKit.button("Unmute" if quiet else "Mute", func() -> void:
			VoiceChat.set_muted(pid, not quiet)
			_queue_rebuild(), MenuKit.size("body"))
		mute.name = "Mute"
		mute.tooltip_text = "Voice chat: %s %s. They are not told." % ["hear" if quiet else "stop hearing", Net.player_name(pid)]
		mute.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(mute)
	if Net.is_host() and pid != 1 and not bool(r.get("bot", false)) and not Net.in_match:
		var kick: Button = MenuKit.button("Kick", _kick.bind(pid), MenuKit.size("body"))   # T-303: the host can remove a player (30 s rejoin block)
		kick.name = "Kick"
		kick.tooltip_text = "Remove %s from the lobby (they can't rejoin for %d s)." % [Net.player_name(pid), int(LobbyRules.cfg().get("kick_block_s", 30))]
		kick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(kick)
	return box


func _build_survivor_pick() -> void:
	content.add_child(MenuKit.heading("Your character"))
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Survivors"
	row.add_theme_constant_override("separation", MenuKit.gap("s"))
	content.add_child(row)
	var taken: Dictionary = {}
	for pid2: int in Net.player_ids():
		if pid2 != Net.local_player_id():
			taken[str((Net.roster[pid2] as Dictionary)["character"])] = true
	var mine: String = String(Net.character_of(Net.local_player_id()))
	for c: Array in MenuCharacter.CHARACTERS:
		var id: String = c[0]
		var b: Button = MenuKit.button(str(Net.DISPLAY[id]), Lobbies.set_character.bind(id), MenuKit.size("body_large"))
		b.name = "Survivor_" + id
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.disabled = taken.has(id)
		b.custom_minimum_size = Vector2(_survivor_w, 0)
		if id == mine:
			MenuKit.mark_chosen(b)
		elif taken.has(id):
			b.tooltip_text = "Taken by a squadmate."
		row.add_child(b)
	MenuKit.wire_row(row)
	var mk: Dictionary = Muster.loadout_for(mine, ProfileSave.profile)
	var lo: Button = MenuKit.button("Loadout:  " + Muster.summary(mk), _open_muster.bind(mine), MenuKit.size("body_large"))   # T-079
	lo.name = "Loadout"
	lo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	content.add_child(lo)


## The host's part of the room's list: the settings panel online; on a LAN game the maps to start (one button each).
func _build_host_controls(online: bool) -> void:
	if online:
		_build_host_settings()
		return
	var all_ready: bool = Net.all_ready()
	content.add_child(MenuKit.heading("Start a map"))
	for m: Array in LobbyService.map_rows(MenuCharacter.joined_on()):   # T-558: no repeats of the joined starts
		var id2: StringName = StringName(m[0])
		var open: bool = ProfileSave.is_map_unlocked(id2) and str(m[2]) != ""
		var b2: Button = MenuKit.button(str(m[1]) + ("" if open else "   [locked]"), _start_lan.bind(str(m[0])), MenuKit.size("button"), "ui_confirm")
		b2.disabled = not open or not all_ready
		content.add_child(b2)


## Who the squad is still waiting for ("" when everyone is ready): "Waiting for Peg and Wren" (pure given the names).
static func waiting_text(names: PackedStringArray) -> String:
	if names.is_empty():
		return ""
	if names.size() == 1:
		return "Waiting for %s to be ready" % names[0]
	return "Waiting for %s and %s to be ready" % [", ".join(names.slice(0, names.size() - 1)), names[names.size() - 1]]


func _not_ready_names() -> PackedStringArray:
	var out: PackedStringArray = []
	for pid: int in Net.player_ids():
		var r: Dictionary = Net.roster[pid]
		if not bool(r.get("ready", false)) and not bool(r.get("bot", false)):
			out.append(Net.player_name(pid))
	return out


## T-397: the room's pinned row: Ready for a guest, Start for the host (greyed with the reason beside it), the
## campaign's start, and the way out at the far end.
func _build_room_footer(host: bool, online: bool) -> void:
	var all_ready: bool = Net.all_ready()
	var waiting: String = waiting_text(_not_ready_names())
	var main: Button = null
	var note: String = ""
	if not host:
		var me: Dictionary = Net.roster.get(Net.local_player_id(), {})
		var ready_now: bool = bool(me.get("ready", false))
		main = MenuKit.primary("Ready", Lobbies.set_ready.bind(true))
		if ready_now:   # nothing to press now: taking it back is an ordinary button of the same size, not the filled one
			var size_was: Vector2 = main.custom_minimum_size
			main.free()
			main = MenuKit.button("Not ready", Lobbies.set_ready.bind(false), MenuKit.size("subheading"), "ui_confirm")
			main.alignment = HORIZONTAL_ALIGNMENT_CENTER
			main.custom_minimum_size = size_was
			main.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		main.name = "ReadyButton"
		note = ("You're ready. " + (waiting + "." if waiting != "" else "The host can start.")) if ready_now else "Press Ready when your character and loadout are set."
	elif online:
		var vote: bool = bool(Net.lobby.get("vote_on", false))
		var start_map: String = Net.vote_result() if vote else str(Net.lobby.get("map_id", LobbyService.DEFAULT_MAP))
		main = MenuKit.primary("Start", Lobbies.start.bind(false))
		main.name = "StartButton"
		main.disabled = not all_ready
		main.set_meta("map_id", start_map)
		# T-558: the name of what Start loads (the joined map for the Inn and Kaltenbrunn while the setting is on)
		note = (LobbyService.map_name(MenuCharacter.start_id(start_map, MenuCharacter.joined_on())) + ("  (the vote's pick)" if vote else "")) if all_ready else waiting + "."
	else:
		note = "Pick a map in the list to start." if all_ready else waiting + "."
	if main != null:
		footer.add_child(main)
		if not main.disabled:
			focus_target = main if _built_key != "room" else null   # arriving in the room: the thing to press now
	var nl: Label = MenuKit.one_line(MenuKit.text("body_large", note, MenuKit.PAPER if all_ready else MenuKit.DIM.lightened(0.2)))
	nl.name = "RoomNote"
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(nl)
	if host:
		# The campaign chain for the whole squad (T-033): the host drives every exfil, every peer follows.
		var camp: Button = MenuKit.button("Start the campaign", _start_campaign, MenuKit.size("body_large"), "ui_confirm")
		camp.name = "CampaignButton"
		camp.tooltip_text = "Campaign   ·   Crossroads Inn  >  Kaltenbrunn  >  Totenhafen"
		camp.disabled = not all_ready
		camp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		footer.add_child(camp)
	var leave: Button = MenuKit.quiet_button("Leave the game" if not host else "Close the game", _leave, "ui_back")
	leave.name = "LeaveButton"
	leave.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(leave)
	MenuKit.wire_row(footer)


## T-303: the host's settings panel (online): map, bots, public, Classic Rules, Easter Egg Mode, a starting round
## (only where the map's data lists some), the map vote, the lobby tags. Every change reaches the clients at once.
func _build_host_settings() -> void:
	content.add_child(MenuKit.section("Lobby settings"))
	var names: PackedStringArray = []
	var ids: Array[String] = []
	var cur: String = str(Net.lobby.get("map_id", LobbyService.DEFAULT_MAP))
	var sel: int = 0
	var joined: bool = MenuCharacter.joined_on()   # T-558: while joined a lobby on a joined map shows its place
	var want: String = MenuCharacter.place_of(cur) if joined else cur
	for m: Array in LobbyService.map_rows(joined):
		if not ProfileSave.is_map_unlocked(StringName(m[0])) or str(m[2]) == "":
			continue
		if str(m[0]) == want:
			sel = ids.size()
		ids.append(str(m[0]))
		names.append(str(m[1]))
	if not ids.is_empty():
		content.add_child(MenuKit.row("Map", MenuKit.options(names, sel, func(i: int) -> void: Lobbies.set_map(ids[i])), _label_w))
	var rounds: Array = LobbyRules.start_rounds(cur)
	if not rounds.is_empty():   # only where the map's data allows a starting round (none does yet: hidden)
		var rn: PackedStringArray = ["Round 1"]
		var rv: Array = [0]
		for r: Variant in rounds:
			rv.append(int(r))
			rn.append("Round %d" % int(r))
		content.add_child(MenuKit.row("Starting round", MenuKit.options(rn, maxi(0, rv.find(int(Net.lobby.get("start_round", 0)))),
			func(i: int) -> void: Lobbies.set_start_round(int(rv[i]))), _label_w))
	var pub: bool = bool(Net.lobby.get("is_public", true))
	content.add_child(_switch("Bots fill empty slots", Net.fill_bots, Lobbies.set_fill_bots))
	content.add_child(_switch("Public", pub, Lobbies.set_public, "Shown in Find a Game and Quick Match."))
	content.add_child(_switch("Classic Rules", bool(Net.lobby.get("classic", false)), Lobbies.set_classic, "For everyone in the match."))
	var cheats: Control = _switch("Cheats", bool(Net.lobby.get("cheats", false)) and not pub, Lobbies.set_cheats,
		"The tuning panel (F1) for everyone, private lobbies only. Matches with Cheats on give no progress.", "Cheats")
	var cheats_box: CheckButton = cheats.find_child("Cheats", true, false) as CheckButton
	if cheats_box != null:
		cheats_box.disabled = pub   # T-357: greyed and cleared while the lobby is public
	content.add_child(cheats)
	var fnames: PackedStringArray = []
	var flabels: PackedStringArray = []
	for fp: String in GLFeel.presets():
		if GLFeel.is_shipped(fp):
			fnames.append(fp)
			flabels.append(GLFeel.preset_label(fp))
	var fcur: int = maxi(0, fnames.find(str(Net.lobby.get("feel", GLFeel.default_preset()))))
	content.add_child(MenuKit.row("Feel preset", MenuKit.options(flabels, fcur, func(i: int) -> void: Lobbies.set_feel(fnames[i])), _label_w))
	var em: int = maxi(0, EggMode.MODES.find(str(Net.lobby.get("egg_mode", "off"))))
	content.add_child(MenuKit.row("Easter Egg Mode", MenuKit.options(EggMode.MODE_LABELS, em, func(i: int) -> void: Lobbies.set_egg_mode(EggMode.MODES[i])), _label_w))
	content.add_child(_switch("Map vote", bool(Net.lobby.get("vote_on", false)), Lobbies.set_map_vote, "Three maps; ties go to your pick."))
	_build_tag_checks(LobbyRules.clean_tags(Net.lobby.get("tags", [])), Lobbies.toggle_tag)


## T-303: one check per lobby tag (Casual, High Round, Egg Hunt, Campaign Run).
func _build_tag_checks(on_tags: Array, cb: Callable) -> void:
	var row: HFlowContainer = HFlowContainer.new()
	row.name = "Tags"
	row.add_theme_constant_override("h_separation", MenuKit.gap("xl"))
	var l: Label = MenuKit.label("Lobby tags", MenuKit.size("body_large"))
	var inset: StyleBoxEmpty = StyleBoxEmpty.new()
	inset.content_margin_left = MenuKit.ROW_INSET
	l.add_theme_stylebox_override("normal", inset)
	content.add_child(l)
	content.add_child(row)
	for id: String in LobbyRules.tag_ids():
		var c: Control = MenuKit.check(LobbyRules.tag_name(id), on_tags.has(id), func(on: bool) -> void: cb.call(id, on))
		c.name = "Tag_" + id
		c.tooltip_text = LobbyRules.tag_hint(id)
		row.add_child(c)


## T-303: what the host set, for everyone (tags, Classic Rules, Easter Egg Mode, the vote), one entry each.
static func settings_parts() -> PackedStringArray:
	var parts: PackedStringArray = []
	for tag: Variant in LobbyRules.clean_tags(Net.lobby.get("tags", [])):
		parts.append(LobbyRules.tag_name(str(tag)))
	if bool(Net.lobby.get("classic", false)):
		parts.append("Classic Rules")
	if bool(Net.lobby.get("cheats", false)) and not bool(Net.lobby.get("is_public", true)):
		parts.append("CHEATS (tuning panel on, no progress)")   # T-357: shown to every player
	var fp2: String = str(Net.lobby.get("feel", ""))
	if GLFeel.is_shipped(fp2) and fp2 != GLFeel.default_preset():
		parts.append("Feel: %s" % GLFeel.preset_label(fp2))
	var em: String = str(Net.lobby.get("egg_mode", "off"))
	if em != "off" and EggMode.MODES.has(em):
		parts.append("Easter Egg Mode: %s (practice, no progress)" % EggMode.MODE_LABELS[EggMode.MODES.find(em)])
	if int(Net.lobby.get("start_round", 0)) > 0:
		parts.append("Starting round %d" % int(Net.lobby.get("start_round", 0)))
	return parts


## The same as one line (the old header's text; kept for anything that reads it).
func _settings_line() -> String:
	return "   ·   ".join(settings_parts())


## T-303: the map vote: the host's pick and two more; each human taps one; ties go to the host's pick.
func _build_map_vote() -> void:
	var v: Dictionary = Net.lobby.get("vote", {}) if Net.lobby.get("vote", {}) is Dictionary else {}
	var maps: Array = v.get("maps", [])
	var votes: Dictionary = v.get("votes", {}) if v.get("votes", {}) is Dictionary else {}
	var tally: Dictionary = LobbyRules.vote_tally(maps, votes, Array(Net.human_pids()))
	var mine: String = Net.my_map_vote()
	var lead: String = Net.vote_result()
	content.add_child(MenuKit.heading("Map vote   ·   leading: %s" % LobbyService.map_name(lead)))
	var row: HFlowContainer = HFlowContainer.new()   # (three long map names do not fit on one line)
	row.name = "MapVote"
	row.add_theme_constant_override("h_separation", MenuKit.gap("s"))
	row.add_theme_constant_override("v_separation", MenuKit.gap("s"))
	content.add_child(row)
	for m: Variant in maps:
		var id: String = str(m)
		var n: int = int(tally.get(id, 0))
		var b: Button = MenuKit.button("%s  (%d)" % [LobbyService.map_name(id), n], Net.map_vote.bind(id), MenuKit.size("body_large"))
		b.name = "Vote_" + id
		if mine == id:
			MenuKit.mark_chosen(b)
		row.add_child(b)


## The direct-IP lobby (ENet): host or join by address. Port %d UDP must be reachable (LAN, or a forwarded port).
func _build_lan() -> void:
	_page_head("Local Network (LAN)", "Up to four players on one network. One hosts; the others join with the address shown in the host's lobby "
		+ "(same PC: 127.0.0.1). Port %d (UDP)." % _port())
	var hb: Button = MenuKit.tile("Host on this network", "Open the lobby here; the others type this PC's address.", _host_lan, "ui_confirm")
	hb.name = "HostLan"
	content.add_child(hb)
	_ip = _line_edit(str(GLSettings.values.get("last_join_ip", "127.0.0.1")), "host address, e.g. 192.168.1.20", 64)
	_ip.text_submitted.connect(func(_t: String) -> void: _join_lan())
	content.add_child(MenuKit.row("Join address", _ip, _label_w))
	if MenuKit.wants_pad_keys():   # T-264: an IPv4 address (and :port) typed with a controller
		content.add_child(MenuKit.pad_keys(_ip, "1234567890.:", 12))
	_page_actions(MenuKit.primary("Join", _join_lan))


# ================================================================== actions

func _line_edit(text: String, placeholder: String, max_len: int) -> LineEdit:
	var e: LineEdit = LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.max_length = max_len
	e.add_theme_font_override("font", MenuKit.type_font())
	e.add_theme_font_size_override("font_size", 22)
	e.custom_minimum_size = Vector2(360, 44)
	e.focus_mode = Control.FOCUS_ALL
	return e


func _save_name() -> void:
	Lobbies.set_display_name(_name_field.text if _name_field != null else "")
	_go("home")


func _quick() -> void:
	_status = ""
	Lobbies.quick_match("", _qm_tag)
	rebuild()


func _create() -> void:
	_status = ""
	Lobbies.create(_create_map, _create_public, "", _create_slots, _create_bots, {"tags": _create_tags.duplicate()})
	rebuild()


func _share() -> void:
	var line: String = Lobbies.share_code()
	if line != "":
		_status = "Copied: " + line
		rebuild()


func _kick(pid: int) -> void:
	Lobbies.kick(pid)


func _join_code() -> void:
	_status = ""
	Lobbies.join(_code_field.text if _code_field != null else "")
	rebuild()


func _rejoin() -> void:
	_status = ""
	Lobbies.rejoin()
	rebuild()


func _cancel() -> void:
	Lobbies.leave()
	_go("home")


func _leave() -> void:
	if Net.is_webrtc() or Lobbies.state != LobbyService.State.IDLE:
		Lobbies.leave()
	else:
		Net.leave("")
	_status = ""
	_page = "home"
	rebuild()


func _start_campaign() -> void:
	if Net.is_webrtc():
		Lobbies.start(true)
	else:
		Net.start_match(Campaign.scene_for(Campaign.first_map()), true)


## T-558: the scene a LAN list button starts for its map id: the host's joined-map setting turns the Inn and
## Kaltenbrunn into the joined map ("" = not built).
static func lan_scene(map_id: String) -> String:
	return MenuCharacter.scene_of(MenuCharacter.start_id(map_id, MenuCharacter.joined_on()))


func _start_lan(map_id: String) -> void:
	Net.start_match(lan_scene(map_id))


func _host_lan() -> void:
	_status = ""
	if Net.host_game() != OK:
		_status = Net.last_error
	rebuild()


func _join_lan() -> void:
	var text: String = _ip.text.strip_edges() if _ip != null else "127.0.0.1"
	if text == "":
		text = "127.0.0.1"
	var port: int = -1
	if text.count(":") == 1:
		port = int(text.get_slice(":", 1))
		text = text.get_slice(":", 0)
	GLSettings.values["last_join_ip"] = _ip.text.strip_edges() if _ip != null else text
	GLSettings.save_settings()
	_status = ""
	if Net.join_game(text, port) != OK:
		_status = Net.last_error
	rebuild()


func _open_muster(c: String) -> void:
	var m: MenuMuster = MenuMuster.new(c)
	open_over(m)   # T-404: the Loadout had the same gap: the focus comes back to its button after the rebuild
	m.closed.connect(func() -> void:
		Net.send_kits()   # the host (and through it everyone) sees the new kit
		_queue_rebuild())


func _port() -> int:
	return int(Net.cfg().get("port", 24785))


static func _lan_addresses() -> PackedStringArray:
	var out: PackedStringArray = []
	for a: String in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	return out


# ================================================================== events

## Many signals can fire in one frame (roster + lobby + state): one rebuild at the end of it.
func _queue_rebuild(_a: Variant = null) -> void:
	if _dirty or not is_inside_tree():
		return
	_dirty = true
	(func() -> void:
		_dirty = false
		if is_inside_tree() and not (_page in ["name", "join", "lan", "create"] and not Net.is_online() and Lobbies.state == LobbyService.State.IDLE):
			rebuild()).call_deferred()


func _on_list(_list: Array) -> void:
	if _page == "browse":
		_queue_rebuild()


func _on_joined(_lobby: Dictionary) -> void:
	_status = ""
	_page = "room"
	_queue_rebuild()


func _on_failed(reason: String) -> void:
	_status = reason
	if _page == "busy" or _page == "room":
		_page = "home"
	_queue_rebuild()


func _on_left(reason: String) -> void:
	if reason != LobbyService.LEFT_BY_USER and reason != "":
		_status = reason
	_page = "home"
	_queue_rebuild()


func _on_disconnected(reason: String) -> void:
	if reason != "":
		_status = reason
	_queue_rebuild()


## Backing out of the page leaves the lobby (nothing is left listening).
func close() -> void:
	if Net.is_online() and not Net.in_match:
		if Net.is_webrtc() or Lobbies.state != LobbyService.State.IDLE:
			Lobbies.leave()
		else:
			Net.leave("")
	super.close()
