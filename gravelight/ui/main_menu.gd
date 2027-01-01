extends Control
## The CLAUDE ZOMBIES main menu (UPDATE 09 section 7, DECISIONS T-144) over the live Crossroads Inn scene.
## T-583 (the owner: "improve all the menus, condense things"): the first column is PLAY, ARMORY, EXTRAS, SETTINGS,
## QUIT. PLAY > SOLO, CO-OP, CAMPAIGN, FRIENDS. ARMORY > LOADOUT, CUSTOMIZE, STORE, COLLECTION. EXTRAS > CUTSCENES,
## CHARACTERS, STATS, CHALLENGES, PRACTICE (the shooting range and the single drills), CREDITS. Behind it plays the
## reel (MenuReel) when its clips are there; the live scene below is what a build without them shows.
##   (as first built) a column of large letter-spaced buttons behind a thin violet rule:
##     PLAY      > SOLO (character, then the map cards), CO-OP (the lobby screens, menu_lobby.gd), CAMPAIGN
##     LOADOUT (MenuMuster), CUSTOMIZE (MenuCustomize: the Player Card, UPDATE 22 T-301), COLLECTION (MenuArchive)
##     EXTRAS    > CUTSCENES, CHARACTERS (MenuDossiers), STATS (MenuStats), CHALLENGES, CREDITS, SHOOTING RANGE
##     SETTINGS, QUIT (desktop only)
## T-267 (the owner: "what the heck is muster?"): the links carry the names every shooter uses, and the line under
## the column (LINK_HINTS) says in plain words what the focused one opens.
## Columns change with a short cross-fade and slide (MenuMotion); every page (MenuScreen) opens over the scene with a
## darker shade. Keyboard and controller: up / down wrap, accept, Esc / pad B goes back a column.
## While an online connection is open (back from a match) the lobby opens straight away.
## T-243 (the owner: "make the menu better and more scary"): MenuDread over the scene (a blood-rimmed vignette on a
## heartbeat, the dread beats' dim), the focused link lit in dried blood and throbbing with that heartbeat, a blood
## rule, and the tagline typing out a new line every TAGLINE_S seconds (the first line is the one it always had).
## The scene's Watcher and its beats (MenuScene) pause while a page is open.
## T-397 (the owner: "make the ... main menus look better"; the lead: calmer and clearer, one accent per screen):
## PLAY is the biggest thing in the column and the column has room for nine rows; dried blood is only the focused
## link's plate (the rule is the brand's violet again, the tagline is dim paper, the rank bar is gold); who you are
## sits top right on a dark plate (your Player Card, your rank, and the places kept for the Store's wallet and the
## friends strip: MenuKit.slot_store() / slot_friends()); the keys for the device in hand are MenuKit.key_hints.

const TEST_RANGE: String = "res://gravelight/maps/test_range/test_range.tscn"
const FrontPractice := preload("res://gravelight/ui/front_practice.gd")
const COL_X: float = 112.0
const COL_Y: float = 372.0
const WORDMARK_H: float = 184.0     # T-218: was 140; the lockup now starts on the column's rule
const WORDMARK_PAD: float = 0.048   # the empty strip left of the letters in claude_zombies.png (99 of 2048 px)
const BLOOD: Color = Color(0.66, 0.07, 0.05)
const TAG_COL: Color = Color(0.7, 0.67, 0.6)   # T-397: dim paper (it was a second red beside the focus plate)
const LINK_GAP: float = 2.0
const HINT_W: float = 620.0
const TOP_Y: float = 44.0
const FOOT_UP: float = 78.0         # the key hints' line above the bottom edge
const TAGLINE_S: float = 9.0
const TYPE_CPS: float = 30.0
const TAGLINES: PackedStringArray = [
	"Silesia, winter 1944. The dead are keeping count.",
	"Every round is a signature. They are collecting.",
	"The fence will not hold. It never has.",
	"Something at the treeline has learned your name.",
	"Read the fine print. They already have.",
	"Keep the fire lit. They hate what it shows them.",
]

## T-267: what each link opens, shown under the column while it has the focus (keyed by the link's label).
const LINK_HINTS: Dictionary = {
	"Play": "Start a match: on your own, with friends, or the story campaign.",
	"Armory": "Your starting kit, your Player Card, the Canteen store and everything you have found.",
	"Practice": "The shooting range and single drills: a bell boss, a tank, the express, the aircraft. No progress is saved.",
	"One Front": "Drive, board the express or fly between the Inn and Kaltenbrunn.",
	"Train & road test": "Start at the station or on the freight road. Practice only.",
	"Bell boss gallery": "Practice a single duel at its altar. No profile progress.",
	"Joined map - start at the Inn": "Choose your survivor and squad. Begin a regular match at Crossroads Inn.",
	"Joined map - start at Kaltenbrunn": "Choose your survivor and squad. Begin a regular match at the minehead.",
	"Classic maps & co-op": "Solo, Co-op and the Campaign, with the Inn and Kaltenbrunn as separate maps.",
	"All play modes": "Back to Solo, Co-op and the Campaign.",
	"Tank test": "Face a heavy tank with a Panzerschreck. Practice only.",
	"Air travel test": "Take the controls or ride in a gunner seat. Practice only.",
	"Main menu": "All game modes, your loadout, settings and extras.",
	"Loadout": "Choose your starting pistol, your two perma perks and your starting bonuses.",
	"Customize": "Your Player Card: calling card, emblem, title, squad tag and showcase. What your squad sees.",
	"Friends": "Your friend code, who is online and what they are playing. Join a friend's lobby or invite them to yours.",
	"Store": "The Canteen: spend the Coupons you earn by playing on new camos, outfits, kill stamps and chalk marks. Nothing costs money.",
	"Collection": "The documents, recordings and photographs you have found, and the cutscenes.",
	"Extras": "Cutscenes, character files, your stats, challenges, practice and credits.",
	"Settings": "Controls, sound, video, gameplay and accessibility.",
	"Quit": "Leave the game.",
	"Solo": "Survive the rounds on your own, or with up to three bots.",
	"Co-op": "Up to four players online or on your network. Host a game or join one.",
	"Campaign": "The story: the maps in order, with their cutscenes. Solo, or with a squad from Co-op.",
	"Cutscenes": "Watch any cutscene again.",
	"Characters": "The four survivors: who they are, and the pages their levels unlock.",
	"Stats": "Your rank, career numbers, achievements and weapon camos.",
	"Challenges": "Goals that pay XP and unlock calling cards and emblems.",
	"Credits": "Who made this, and whose work it stands on.",
	"Shooting Range": "Pause and open Settings to try weapons, change abilities and spawn zombies. No progress is saved.",
	"Quit to Desktop": "Close the game.",
	"Back": "",
}
## T-558, T-565: added to Solo's line while its Crossroads Inn, Kaltenbrunn and Totenhafen start the joined map
## (MenuCharacter.joined_on).
const JOINED_SOLO_HINT: String = "Crossroads Inn, Kaltenbrunn and Totenhafen are one map, joined by the express, the roads, the ropeway and the airfields."

var scene: MenuScene = null
## T-583: the reel behind the menu (null where the live scene plays instead).
var reel: MenuReel = null
var column: String = "main"
var _shortcuts := not OS.has_feature("web") and "--one-front" in OS.get_cmdline_user_args()
var _top: VBoxContainer
var _col_holder: Control
var _col: HBoxContainer = null
var _links: VBoxContainer = null
var _foot: VBoxContainer
var _strip: Control = null       # T-397: who you are, top right (card, rank, the Store's and the friends' places)
var _version: Label = null
var _screen: MenuScreen = null
var _last_focus: Dictionary = {}     # column -> link name
var dread: MenuDread = null
var _tag: Label = null
var _tag_i: int = 0
var _tag_t: float = 0.0


func _ready() -> void:
	GLSettings.activate()
	# T-203 (the owner): the menu opens straight away; the prologue plays at the first campaign start, never here
	Game.set_mode(Game.Mode.GRAVELIGHT)
	get_tree().paused = false
	GameState.phase = GameState.Phase.MENU
	GameState.bot_count = 0   # only Play (MenuCharacter) sends bots into a match (T-031)
	GameState.bot_ai_mode = "off"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	MenuKit.apply_theme(self)
	AudioDirector.stop_all_music()
	AudioDirector.play_music("music_menu")
	get_window().title = Game.GAME_MODE_NAME + " — " + Game.GAME_TITLE
	# T-583: the reel plays behind the menu wherever it can (a desktop window, the clips on disk); the live scene is
	# built only where it cannot, so the menu no longer waits for that scene to be made
	if MenuReel.want():
		reel = MenuReel.new()
		add_child(reel)
	else:
		scene = MenuScene.new()
		add_child(scene)
	dread = MenuDread.new()
	dread.scene = scene
	add_child(dread)
	_build_shade()
	_top = VBoxContainer.new()
	_top.name = "Masthead"
	_top.add_theme_constant_override("separation", 2)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top)
	var wm: TextureRect = MenuKit.wordmark(WORDMARK_H) as TextureRect   # CLAUDE ZOMBIES (T-140)
	wm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT   # T-218: left-aligned on the rule, not centred over the tagline
	_top.add_child(wm)
	var tc: Label = Label.new()
	tc.text = Game.GAME_TITLE.to_upper()
	tc.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 8))
	tc.add_theme_font_size_override("font_size", 22)
	tc.add_theme_color_override("font_color", MenuKit.PAPER.darkened(0.15))
	MenuKit.outline(tc, "menu")
	_top.add_child(tc)
	var tag: Label = MenuKit.para(TAGLINES[0], 20, TAG_COL)
	tag.autowrap_mode = TextServer.AUTOWRAP_OFF
	tag.name = "Tagline"
	_top.add_child(tag)
	_tag = tag
	for l: Label in [tc, tag]:   # the lines start where the letters of the wordmark start
		var inset: StyleBoxEmpty = StyleBoxEmpty.new()
		inset.content_margin_left = WORDMARK_H * 2048.0 / 940.0 * WORDMARK_PAD
		l.add_theme_stylebox_override("normal", inset)
	_version = MenuKit.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 15, MenuKit.DIM.darkened(0.15))
	_version.name = "Version"
	_version.add_theme_font_override("font", MenuKit.mono_font())
	_version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_version)
	_col_holder = Control.new()
	_col_holder.name = "ColumnHolder"
	_col_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_col_holder)
	_foot = VBoxContainer.new()
	_foot.name = "Footer"
	_foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_foot)
	_build_footer()
	_strip = _build_strip()
	add_child(_strip)
	resized.connect(_layout)
	# T-404: the panel is placed from its width; the friends line grows after the first heartbeat ("3 friends online
	# · 1 request"), so it is placed again whenever that width changes (connected here, once: _layout adds nothing)
	_strip.minimum_size_changed.connect(_layout)
	_layout()
	if _shortcuts:   # T-558: Play.bat's column offers the joined starts; its "Classic maps & co-op" stays separate maps
		MenuCharacter.classic_session = true
	show_column("One Front" if _shortcuts else "main", false)
	var guard: Control = Control.new()   # swallow clicks for a moment (T-025)
	guard.set_anchors_preset(Control.PRESET_FULL_RECT)
	guard.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(guard)
	get_tree().create_timer(0.35).timeout.connect(guard.queue_free)
	var reopen: bool = Net.reopen_lobby   # T-138: back from an online match (host left / dropped): the lobby says why
	if MenuLobby.consume_open_request():   # T-145: the dev launcher's "Online lobby" (--open=online): Play > Online at once
		show_column("play", false)
		reopen = true
	if (Net.is_online() or reopen) and _screen == null:
		open_screen.call_deferred(MenuLobby)
	elif CinemaTheatre.open_gallery and _screen == null:   # T-194: back from a replay: the Archive's gallery again
		CinemaTheatre.open_gallery = false
		(func() -> void:
			var a: MenuArchive = MenuArchive.new()
			a.gallery = true
			_screen = a
			_show_screen(a)).call_deferred()
	# T-396 (UPDATE 30, T-398): an invite from a friend shows as a toast over the menus; taking one (or Join on the
	# Friends page) brings the Co-op screen up, which is already joining by then. (Once, here: these two lines first
	# landed in _layout, which runs at every display change, so each run added another toast and a connect error.)
	add_child(InviteToast.new())
	if not Friends.join_started.is_connected(_on_friend_join):
		Friends.join_started.connect(_on_friend_join)


## The left side darkens toward the column (readable over the scene), with a soft vignette at the foot.
func _build_shade() -> void:
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(0.02, 0.0, 0.0, 0.88))
	grad.set_color(1, Color(0.02, 0.0, 0.0, 0.0))
	var gt: GradientTexture2D = GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_to = Vector2(0.62, 0.0)
	var tr: TextureRect = TextureRect.new()
	tr.name = "Shade"
	tr.texture = gt
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
	var g2: Gradient = Gradient.new()
	g2.set_color(0, Color(0.0, 0.0, 0.02, 0.0))
	g2.set_color(1, Color(0.0, 0.0, 0.02, 0.55))
	var gt2: GradientTexture2D = GradientTexture2D.new()
	gt2.gradient = g2
	gt2.fill_from = Vector2(0.0, 0.62)
	gt2.fill_to = Vector2(0.0, 1.0)
	var foot: TextureRect = TextureRect.new()
	foot.name = "FootShade"
	foot.texture = gt2
	foot.set_anchors_preset(Control.PRESET_FULL_RECT)
	foot.stretch_mode = TextureRect.STRETCH_SCALE
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(foot)


## T-100: inside the centred 16:9 frame on ultrawide; everything is laid out for 1920 x 1080 and the canvas_items
## stretch scales it (1280 x 720 browser windows included).
func _layout() -> void:
	var vp: Vector2 = get_viewport_rect().size
	var inset: float = MenuKit.frame_inset(vp)
	_top.position = Vector2(COL_X + inset - WORDMARK_H * 2048.0 / 940.0 * WORDMARK_PAD, TOP_Y)   # letters on the rule
	_col_holder.position = Vector2(COL_X + inset, COL_Y)
	_foot.position = Vector2(COL_X + inset, vp.y - FOOT_UP)
	if _strip != null:
		_strip.position = Vector2(vp.x - inset - COL_X * 0.5 - _strip.get_combined_minimum_size().x, TOP_Y)
	if _version != null:
		_version.position = Vector2(vp.x - inset - COL_X * 0.5 - _version.get_combined_minimum_size().x, vp.y - 52.0)


func _build_footer() -> void:
	_foot.add_child(MenuKit.key_hints())
	if Net.last_error != "" and not Net.reopen_lobby:
		_foot.add_child(MenuKit.para(Net.last_error, MenuKit.size("body"), MenuKit.INK.lightened(0.35)))
		Net.last_error = ""


## T-397: who you are, top right, on a dark plate so it reads over the sky: the card your squad sees, your rank and
## the way to the next one, then the places kept for the Store's wallet balance and the friends strip (empty until
## those sections fill them; `MenuKit.show_slots` labels them in the frames).
func _build_strip() -> Control:
	var plate: PanelContainer = MenuKit.plate("m")
	plate.name = "PlayerStrip"
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", MenuKit.gap("s"))
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(v)
	var card: PlayerCardView = PlayerCardView.new(PlayerIdentity.sanitize(PlayerIdentity.build_local()), Lobbies.display_name(), PlayerCard.Size.SMALL)
	card.name = "MyCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(card)
	var line: HBoxContainer = HBoxContainer.new()
	line.name = "Rank"
	line.add_theme_constant_override("separation", MenuKit.gap("m"))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(line)
	var p: int = ProfileSave.prestige()
	var rank: Label = MenuKit.text("body_large", ("Prestige %d   ·   " % p if p > 0 else "") + "Rank %d" % ProfileSave.rank(), MenuKit.PAPER)
	rank.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 1))
	line.add_child(rank)
	var bar: ProgressBar = MenuKit.bar(ProfileSave.rank_progress(), 0.0, MenuKit.GOLD.darkened(0.15))
	bar.name = "RankBar"
	bar.custom_minimum_size = Vector2(0, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.tooltip_text = "The way to rank %d." % (ProfileSave.rank() + 1)
	line.add_child(bar)
	var wallet: Control = MenuKit.slot_store()   # T-396: the Store's balance (T-399), a label: it takes no focus
	wallet.add_child(WalletBadge.new())
	v.add_child(wallet)
	var friends: Control = MenuKit.slot_friends()   # T-396: who is online (T-398); pressing it opens the Friends page
	var strip: FriendsStrip = FriendsStrip.new(true)
	strip.open_requested.connect(open_screen.bind(MenuFriends))
	friends.add_child(strip)
	v.add_child(friends)
	return plate


## The footer's keys for the device in hand (pure, unit-tested; the line itself is MenuKit.key_hints).
static func hint_text(pad: bool) -> String:
	return MenuKit.hint_text(pad)


func _process(delta: float) -> void:
	_type_tagline(delta)
	_throb_focus()


## The tagline: holds TAGLINE_S, then the next line types in (pure timing in tagline_text, tested).
func _type_tagline(delta: float) -> void:
	if _tag == null:
		return
	_tag_t += delta
	if _tag_t >= TAGLINE_S:
		_tag_t = 0.0
		_tag_i = (_tag_i + 1) % TAGLINES.size()
	_tag.text = tagline_text(_tag_i, _tag_t)


## Line `i` as it reads `t` s after it started typing (line 0 is whole from the first frame).
static func tagline_text(i: int, t: float) -> String:
	var line: String = TAGLINES[posmod(i, TAGLINES.size())]
	if i == 0 and t < TAGLINE_S:
		return line
	return line.substr(0, clampi(int(t * TYPE_CPS), 0, line.length()))


## The focused link's dried-blood plate swells with the heartbeat.
func _throb_focus() -> void:
	if _links == null or dread == null:
		return
	var f: Control = get_viewport().gui_get_focus_owner()
	if f == null or not _links.is_ancestor_of(f) or not f.has_meta("link_box"):
		return
	var sb: StyleBoxFlat = f.get_meta("link_box") as StyleBoxFlat
	var k: float = DreadFx.picture_k()
	sb.bg_color.a = 0.13 + 0.07 * dread.pulse * k
	sb.shadow_color.a = 0.16 + 0.2 * dread.pulse * k


## A link's plate in dried blood instead of the Marke violet (the tween in MenuKit.menu_link moves only the alphas).
static func bleed_link(b: Button) -> void:
	var sb: StyleBoxFlat = b.get_meta("link_box") as StyleBoxFlat
	if sb == null:
		return
	sb.bg_color = Color(BLOOD.r, BLOOD.g, BLOOD.b, sb.bg_color.a)
	sb.shadow_color = Color(BLOOD.r, BLOOD.g, BLOOD.b, sb.shadow_color.a)
	sb.border_color = Color(BLOOD.r * 1.3, BLOOD.g * 1.3, BLOOD.b * 1.3, sb.border_color.a)


func _unlock_name(item_id: String) -> String:
	for u: Dictionary in ProfileSave.unlock_rows():
		if str(u["id"]) == item_id:
			return str(u["name"])
	return item_id.replace("card_", "").replace("_", " ").capitalize()


# ================================================================== columns

## T-203: Extras > Cutscenes: the Archive's cutscene gallery (every LAZARUS cutscene and campaign hop, to rewatch).
func _open_cutscenes() -> void:
	if _screen != null and is_instance_valid(_screen) and not _screen.get("_closing"):
		return
	var a: MenuArchive = MenuArchive.new()
	a.gallery = true
	_screen = a
	_show_screen(a)


## [label, Callable] rows of a column.
func column_rows(which: String) -> Array:
	match which:
		"One Front":
			# T-558: only a Play.bat session keeps Solo and Co-op on the separate maps (MenuCharacter.classic_session);
			# from the launcher the same row leads to a Play column whose Solo and Co-op start the joined map
			return [["Joined map - start at the Inn", _open_front.bind("front_inn")],
				["Joined map - start at Kaltenbrunn", _open_front.bind("front_valley")],
				["Classic maps & co-op" if _shortcuts else "All play modes", show_column.bind("play")],
				["Joined map - start at Totenhafen", _open_front.bind("front_harbour")],   # T-565
				["Train & road test", show_column.bind("Train & road test")],
				["Bell boss gallery", show_column.bind("Bell boss gallery")],
				["Tank test", show_column.bind("Tank test")],
				["Air travel test", show_column.bind("Air travel test")],
				["Main menu", show_column.bind("main")],
				["Quit", show_column.bind("quit")]]
		"Bell boss gallery", "Tank test", "Air travel test", "Train & road test":
			var options := []
			for entry: Array in FrontPractice.LESSONS[which]:
				options.append([entry[0], FrontPractice.launch.bind(get_tree(), entry[1])])
			options.append(["Back", show_column.bind(lessons_home())])
			return options
		"play":
			# T-583: the joined map is Solo's and Co-op's own first map now (MenuCharacter's page), so it has no row of
			# its own here; Friends sits with the modes it serves
			return [["Solo", open_screen.bind(MenuCharacter)], ["Co-op", open_screen.bind(MenuLobby)],
				["Campaign", _open_campaign], ["Friends", open_screen.bind(MenuFriends)], ["Back", show_column.bind("main", true)]]
		"armory":
			return [["Loadout", open_screen.bind(MenuMuster)], ["Customize", open_screen.bind(MenuCustomize)],
				["Store", open_screen.bind(MenuStore)], ["Collection", open_screen.bind(MenuArchive)], ["Back", show_column.bind("main", true)]]
		"extras":
			return [["Cutscenes", _open_cutscenes], ["Characters", open_screen.bind(MenuDossiers)], ["Stats", open_screen.bind(MenuStats)],
				["Challenges", open_screen.bind(MenuChallenges)], ["Practice", show_column.bind("practice", true)],
				["Credits", open_screen.bind(MenuCredits)], ["Back", show_column.bind("main", true)]]
		"practice":
			var drills: Array = [["Shooting Range", func() -> void: get_tree().change_scene_to_file(TEST_RANGE)]]
			if not OS.has_feature("web"):
				for lesson: String in ["Bell boss gallery", "Tank test", "Train & road test", "Air travel test"]:
					drills.append([lesson, show_column.bind(lesson)])
			drills.append(["Back", show_column.bind("extras", true)])
			return drills
		"quit":
			var rows: Array = []
			if not OS.has_feature("web"):
				rows.append(["Quit to Desktop", func() -> void: get_tree().quit()])
			rows.append(["Back", show_column.bind("main", true)])
			return rows
	# T-583 (the owner: "improve all the menus, condense things"): five rows where there were nine. Friends is in the
	# Play column (and on the plate top right); Loadout, Customize, the Store and the Collection are the Armory.
	var main_rows: Array = [["Play", show_column.bind("play", true)], ["Armory", show_column.bind("armory", true)],
		["Extras", show_column.bind("extras", true)],
		["Settings", open_screen.bind(MenuSettings)]]
	if not OS.has_feature("web"):
		main_rows.append(["Quit", show_column.bind("quit", true)])
	return main_rows


## T-583: the column a practice lesson's list goes back to: Play.bat's own column in its session, else Extras > Practice.
func lessons_home() -> String:
	return "One Front" if _shortcuts else "practice"


func show_column(which: String, animate: bool = true) -> void:
	var old: HBoxContainer = _col
	var going_in: bool = which != "main"
	if old != null and _links != null:
		var f: Control = get_viewport().gui_get_focus_owner()
		if f != null and _links.is_ancestor_of(f):
			_last_focus[column] = str(f.name)
		old.name = "OldColumn"
		MenuKit.transition_out(old, old.queue_free, -1.0 if going_in else 1.0)
	column = which
	_col = HBoxContainer.new()
	_col.name = "Column"
	_col.add_theme_constant_override("separation", 22)
	_col_holder.add_child(_col)
	_links = VBoxContainer.new()
	_links.name = "Links"
	_links.add_theme_constant_override("separation", int(LINK_GAP))
	var rows: Array = column_rows(which)
	if which == "main" and MenuKit.show_slots:   # frames only: where the Friends and Store links would stand
		rows = rows.duplicate()
		rows.insert(1, ["Friends", Callable(), true])
		rows.insert(mini(5, rows.size()), ["Store", Callable(), true])
	# T-397: PLAY is the biggest thing in the main column; the rest step down so nine rows fit above the key hints
	var first_px: int = int(MenuKit.menu("main_link_first", 54)) if which == "main" else int(MenuKit.menu("sub_link", 34))
	var size_px: int = int(MenuKit.menu("main_link", 34)) if which == "main" else int(MenuKit.menu("sub_link", 34))
	var col_h: float = first_px * 1.55 + (rows.size() - 1) * (size_px * 1.55 + LINK_GAP)
	var rule: ColorRect = MenuKit.rule(col_h)   # the brand's violet: dried blood is only the focused link
	_col.add_child(rule)
	_col.add_child(_links)
	if which != "main":
		var crumb: Label = MenuKit.label(which.to_upper(), 20, MenuKit.VIOLET.lightened(0.2))
		crumb.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 6))
		crumb.name = "Crumb"
		crumb.position = Vector2(26.0, -34.0)
		crumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_col_holder.add_child(crumb)   # beside the column, not in it (the HBox would line it up)
		_col.tree_exiting.connect(crumb.queue_free)
	# T-267: the plain line for the focused link, under the column
	var hint: Label = MenuKit.para("", 19, MenuKit.PAPER.darkened(0.2))
	hint.name = "LinkHint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(HINT_W, 0.0)
	hint.position = Vector2(26.0, col_h + MenuKit.gap("l"))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col_holder.add_child(hint)
	_col.tree_exiting.connect(hint.queue_free)
	for r: Array in rows:
		var b: Button = MenuKit.menu_link(str(r[0]), r[1] as Callable, first_px if _links.get_child_count() == 0 else size_px)
		bleed_link(b)
		b.focus_entered.connect(_show_hint.bind(hint, str(r[0])))
		if str(r[0]) == "Back":
			b.add_theme_color_override("font_color", MenuKit.DIM)
		if r.size() > 2:   # a place kept (MenuKit.show_slots): seen, never focused
			b.text += "   (place kept)"
			b.disabled = true
			b.focus_mode = Control.FOCUS_NONE
			b.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_theme_color_override("font_disabled_color", MenuKit.VIOLET.lightened(0.2))
		_links.add_child(b)
	_wire_focus()
	if animate:
		AudioDirector.play_2d("ui_whoosh", 0.0, 0.03)
		MenuKit.transition_in(_col, 1.0 if going_in else -1.0)
	_focus_column()


## T-267: the focused link's plain line fades in under the column.
func _show_hint(hint: Label, label_text: String) -> void:
	if not is_instance_valid(hint):
		return
	hint.text = str(LINK_HINTS.get(label_text, ""))
	if label_text == "Solo" and MenuCharacter.joined_on():
		hint.text += " " + JOINED_SOLO_HINT
	for entry: Array in FrontPractice.LESSONS.get(column, []):
		if entry[0] == label_text:
			hint.text = str(entry[2]) + "   /   Practice only"
	hint.modulate.a = 0.0
	MenuMotion.fade(hint, 1.0, 0.12)


## Up / down wrap round the column (keyboard and pad).
func _wire_focus() -> void:
	var ring: Array[Control] = []
	for c: Node in _links.get_children():
		if (c as Control).focus_mode == Control.FOCUS_ALL:
			ring.append(c as Control)
	var n: int = ring.size()
	for i: int in n:
		var b: Control = ring[i]
		b.focus_neighbor_top = b.get_path_to(ring[posmod(i - 1, n)])
		b.focus_neighbor_bottom = b.get_path_to(ring[posmod(i + 1, n)])
		b.focus_neighbor_left = b.get_path()
		b.focus_neighbor_right = b.get_path()


func _focus_column() -> void:
	if _links == null or _links.get_child_count() == 0:
		return
	MenuKit.quiet()
	var want: String = str(_last_focus.get(column, ""))
	var target: Control = _links.get_child(0) as Control
	if want != "" and _links.has_node(want):
		target = _links.get_node(want) as Control
	target.grab_focus.call_deferred()


func link(label_text: String) -> Button:
	if _links == null:
		return null
	for c: Node in _links.get_children():
		if (c as Button).text == label_text.to_upper():
			return c as Button
	return null


# ================================================================== pages

func open_screen(screen_script: GDScript) -> MenuScreen:
	if _screen != null and is_instance_valid(_screen) and not _screen.get("_closing"):
		return null
	_screen = screen_script.new() as MenuScreen
	return _show_screen(_screen)


func _open_front(map_id: String) -> void:
	if is_instance_valid(_screen):
		return
	var page := MenuCharacter.new()
	page.start_on_front = map_id
	_screen = page
	_show_screen(page)


func _open_campaign() -> void:
	if _screen != null and is_instance_valid(_screen) and not _screen.get("_closing"):
		return
	var mc: MenuCharacter = MenuCharacter.new()
	mc.campaign_only = true
	_screen = mc
	_show_screen(mc)


func _show_screen(s: MenuScreen) -> MenuScreen:
	var f: Control = get_viewport().gui_get_focus_owner()
	if f != null and _links != null and _links.is_ancestor_of(f):
		_last_focus[column] = str(f.name)
	AudioDirector.play_2d("ui_whoosh", 0.0, 0.03)
	_col_holder.visible = false
	MenuMotion.fade(_top, 0.0, 0.0)   # (also ends a fade-in still running from the page before)
	_top.modulate.a = 0.0
	_foot.visible = false
	_strip.visible = false
	if scene != null:
		scene.dread_enabled = false   # no beats over a page
	add_child(s)
	s.closed.connect(_on_closed)
	return s


func _exit_tree() -> void:
	AudioDirector.stop_music()   # leaving for a map (or quitting): the menu theme ends with the menu


func _on_closed() -> void:
	_screen = null
	if scene != null:
		scene.dread_enabled = true
	_col_holder.visible = true
	_foot.visible = true
	_strip.visible = true
	MenuMotion.fade(_top, 1.0)
	MenuKit.transition_in(_col, -1.0)
	_focus_column()


func _unhandled_input(event: InputEvent) -> void:
	if _screen != null and is_instance_valid(_screen):
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		AudioDirector.play_2d("ui_back", 0.0, 0.0)
		if FrontPractice.LESSONS.has(column):
			show_column(lessons_home())
		elif column == "practice":
			show_column("extras", true)
		elif column != "main" or not OS.has_feature("web"):
			show_column("quit" if column == "main" else "main", true)


## T-398: a join by way of a friend has started (Friends.join_started): show the Co-op screen, whatever page is open.
func _on_friend_join(_code: String) -> void:
	if _screen is MenuLobby:
		return
	if _screen != null and is_instance_valid(_screen):
		_screen.close()
	open_screen(MenuLobby)
