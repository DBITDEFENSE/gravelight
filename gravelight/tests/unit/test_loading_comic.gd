extends GutTest
## T-581, the loading card's comic (LoadingComic): every page in the data has its picture and its words, a secret
## page gives no code, what a press asks for, how pages turn (by the player, by themselves, past the last), where the
## next load opens, and that only a real load shows a comic (a tool's card and a curtain stay as they were).

const KEY: String = "map00_crossroads"

var _saved_profile: Dictionary = {}
var _saved_path: String = ""


func before_each() -> void:
	_saved_profile = ProfileSave.profile.duplicate(true)
	_saved_path = ProfileSave.path
	ProfileSave.path = "user://_test_loading_comic_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	LoadingComic.disabled = false
	LoadingComic.dir_override = ""


func after_each() -> void:
	for tail: String in ["", ".bak1", ".bak2", ".bak3"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path + tail))
	ProfileSave.path = _saved_path
	ProfileSave.profile = _saved_profile
	LoadingComic.disabled = false
	LoadingComic.dir_override = ""


## Every page of the Inn's comic, as found (T-582: a fresh profile has only the first).
func _find_all() -> void:
	for i: int in LoadingComic.pages_for(KEY).size():
		ProfileSave.add_comic_page(KEY, i)


func test_every_page_has_its_picture_and_its_words() -> void:
	var comics: Dictionary = LoadingComic.cfg().get("comics", {})
	assert_gt(comics.size(), 0, "the data names comics")
	var known: PackedStringArray = MapCards.ids()
	for key: String in comics.keys():
		assert_true(known.has(key), "%s is a map the cards know" % key)
		var pages: Array = (comics[key] as Dictionary).get("pages", [])
		assert_gt(pages.size(), 1, "%s has pages to turn" % key)
		assert_eq(LoadingComic.pages_for(key).size(), pages.size(), "%s: every page has its art file" % key)
		var story_done: bool = false
		for p: Dictionary in pages:
			var lines: Array = p.get("text", [])
			assert_true(lines.size() >= 1 and lines.size() <= 2, "%s %s: one or two captions" % [key, p.get("art", "")])
			for l: Variant in lines:
				assert_true(str(l).strip_edges() != "" and str(l).length() <= 190, "%s %s: a caption that fits its box" % [key, p.get("art", "")])
			for a: Variant in p.get("at", []):
				assert_true(str(a) in ["tl", "tr", "bl", "br"], "%s %s: a corner" % [key, p.get("art", "")])
			if bool(p.get("secret", false)):
				story_done = true
			else:
				assert_false(story_done, "%s: the story pages come before the secrets" % key)
		assert_true(story_done, "%s has a page about its secrets" % key)


## The eggs' codes, numbers and tags stay in the quest data (CLAUDE.md: they change only by the owner's order, and a
## loading screen must not hand them out).
func test_a_secret_page_gives_no_code() -> void:
	var digits: RegEx = RegEx.new()
	digits.compile("[0-9]")
	for key: String in (LoadingComic.cfg().get("comics", {}) as Dictionary).keys():
		for p: Dictionary in LoadingComic.pages_for(key):
			if not bool(p.get("secret", false)):
				continue
			for l: Variant in p.get("text", []):
				assert_null(digits.search(str(l)), "%s %s names no number: %s" % [key, p.get("art", ""), l])


func test_where_a_load_opens_and_how_pages_turn() -> void:
	assert_eq(LoadingComic.first_page(-1, 6), 0, "never opened: the first page")
	assert_eq(LoadingComic.first_page(2, 6), 3, "the page after the last one read")
	assert_eq(LoadingComic.first_page(5, 6), 0, "read to the end: from the start again")
	assert_eq(LoadingComic.first_page(3, 0), 0)
	assert_eq(LoadingComic.turned(5, 1, 6), 0, "past the last page is the first")
	assert_eq(LoadingComic.turned(0, -1, 6), 5, "back from the first is the last")


func test_what_a_press_asks_for() -> void:
	var mb: InputEventMouseButton = InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	assert_eq(LoadingComic.asks(mb), 1, "a click: next")
	mb.pressed = false
	assert_eq(LoadingComic.asks(mb), 0, "letting go asks nothing")
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	assert_eq(LoadingComic.asks(mb), -1, "a right click: back")
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	assert_eq(LoadingComic.asks(mb), 0)
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_BACKSPACE
	key.pressed = true
	assert_eq(LoadingComic.asks(key), -1, "Backspace: back")
	key.echo = true
	assert_eq(LoadingComic.asks(key), 0, "a held key does not leaf through the comic")
	var act: InputEventAction = InputEventAction.new()
	act.action = &"ui_accept"
	act.pressed = true
	assert_eq(LoadingComic.asks(act), 1, "Accept: next")
	act.action = &"ui_right"
	assert_eq(LoadingComic.asks(act), 1)
	act.action = &"ui_left"
	assert_eq(LoadingComic.asks(act), -1)
	act.action = &"ui_up"
	assert_eq(LoadingComic.asks(act), 0)
	assert_eq(LoadingComic.asks(InputEventMouseMotion.new()), 0)


func test_a_comic_turns_by_hand_and_by_itself() -> void:
	_find_all()
	var c: LoadingComic = LoadingComic.make(KEY)
	assert_not_null(c, "the Inn has a comic")
	if c == null:
		return
	add_child_autofree(c)
	var n: int = c.pages.size()
	assert_eq(c.page, 0, "headless: nothing is on file, the first page")
	assert_eq(c._nodes.size(), n, "every page is built when the card opens (nothing can be built mid-build)")
	assert_eq(c._marks.size(), n)
	assert_not_null(c.foot, "the card has a place for the map's name and its bar")
	assert_eq(c._nodes[0].modulate.a, 1.0)
	assert_eq(c._nodes[1].modulate.a, 0.0)
	c.turn(1)
	assert_eq(c.page, 1)
	c.step(1.0)
	assert_eq(c._nodes[1].modulate.a, 1.0, "the page that is up has faded in")
	assert_eq(c._nodes[0].modulate.a, 0.0)
	assert_lt(c._marks[0].modulate.a, c._marks[1].modulate.a, "its mark is the lit one")
	c.turn(-1)
	assert_eq(c.page, 0)
	assert_eq(c.turns, 2)
	c.step(c._auto_s + 0.1)
	assert_eq(c.page, 1, "left alone, it turns its own page")
	assert_eq(c.turns, 2, "which is not the player's turn")
	c.page = n - 1
	c.step(c._auto_s + 0.1)
	assert_eq(c.page, n - 1, "it stops on the last page")
	c.turn(1)
	assert_eq(c.page, 0)
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	get_tree().root.window_input.emit(click)
	assert_eq(c.page, 1, "it listens to the window itself")


func test_only_a_real_load_shows_a_comic() -> void:
	assert_true(LoadingComic.wanted(KEY, false))
	assert_false(LoadingComic.wanted(KEY, true), "never on a curtain")
	assert_false(LoadingComic.wanted("no_such_map", false))
	LoadingComic.disabled = true
	assert_false(LoadingComic.wanted(KEY, false))
	LoadingComic.disabled = false
	LoadingComic.dir_override = "user://_t581_no_such_folder/"
	assert_eq(LoadingComic.pages_for(KEY).size(), 0, "a page without its picture is left out")
	assert_null(LoadingComic.make(KEY))
	LoadingComic.dir_override = ""
	var s: LoadingScreen = (load(LoadingScreen.SCENE) as PackedScene).instantiate() as LoadingScreen
	s.demo_map = KEY
	add_child_autofree(s)
	assert_null(s.comic, "a card with no load behind it is the card it was")
	assert_not_null(s.find_child("Tip", true, false))


func test_the_window_is_asked_between_nodes_only_for_a_comic() -> void:
	assert_eq(LoadPump.input_ms, 0, "no card: the window's events are taken between the build's steps only")
	LoadPump.input_ms = 80
	LoadPump.end()
	assert_eq(LoadPump.input_ms, 0, "the card's wish goes with the card")

# ---- T-582: the pages are collected in matches

func test_pages_are_found_in_reading_order_and_on_due_rounds() -> void:
	assert_eq(ComicPages.next_missing(6, [], 1), 1, "the first page is everyone's: the second is the first to find")
	assert_eq(ComicPages.next_missing(6, [1, 2], 1), 3)
	assert_eq(ComicPages.next_missing(6, [1, 2, 3, 4, 5], 1), -1, "the comic is complete")
	assert_eq(ComicPages.next_missing(3, [], 0), 0)
	assert_false(ComicPages.due(1, 2, 2), "not in the map's first round")
	assert_true(ComicPages.due(2, 2, 2))
	assert_false(ComicPages.due(3, 2, 2))
	assert_true(ComicPages.due(4, 2, 2))
	assert_true(ComicPages.due(5, 5, 0), "a rule of every 0 rounds is every round, not a division by zero")
	assert_false(ComicPages.zone_ok(&"", {}, false), "never outside the map's zones")
	assert_true(ComicPages.zone_ok(&"YARD", {}, false))
	assert_false(ComicPages.zone_ok(&"YARD", {&"INN": true}, true), "not behind a door nobody has opened")
	assert_true(ComicPages.zone_ok(&"INN", {&"INN": true}, true))
	var doors: Array[Vector3] = [Vector3(10, 0, 0), Vector3(0, 0, 20)]
	assert_false(ComicPages.clear_of(Vector3(8, 0, 0), doors, 3.0), "not where the same key would open a door")
	assert_true(ComicPages.clear_of(Vector3(5, 0, 5), doors, 3.0))
	assert_true(ComicPages.clear_of(Vector3(8, 0, 0), [] as Array[Vector3], 3.0))


func test_the_card_shows_what_was_found_and_says_what_is_missing() -> void:
	assert_true(LoadingComic.collecting(), "the data has pages collected in matches")
	var all: Array = LoadingComic.pages_for(KEY)
	var n: int = all.size()
	assert_eq(LoadingComic.open_pages(n, [], 1), [0] as Array[int])
	assert_eq(LoadingComic.open_pages(n, [2, 1], 1), [0, 1, 2] as Array[int])
	var fresh: Array = LoadingComic.shown_pages(KEY, [])
	assert_eq(fresh.size(), 2, "a new player: the first page, and the page that says the rest are out there")
	assert_eq(fresh[0], all[0])
	assert_true(bool((fresh[1] as Dictionary).get("locked", false)))
	assert_eq(int((fresh[1] as Dictionary).get("missing", 0)), n - 1)
	assert_eq(str((fresh[1] as Dictionary).get("art", "")), str((all[1] as Dictionary).get("art", "")), "over the next missing picture")
	assert_string_contains(str((fresh[1] as Dictionary)["text"][0]), str(n - 1))
	var some: Array = LoadingComic.shown_pages(KEY, [1, 2])
	assert_eq(some.size(), 4)
	assert_eq(some[2], all[2])
	assert_true(bool((some[3] as Dictionary).get("locked", false)))
	var last: Array = LoadingComic.shown_pages(KEY, range(1, n - 1))
	assert_false(str((last[last.size() - 1] as Dictionary)["text"][0]).contains("%"), "one page left: its own words")
	var whole: Array = LoadingComic.shown_pages(KEY, range(n))
	assert_eq(whole.size(), n, "every page found: the comic as it is, nothing missing")
	for p: Dictionary in whole:
		assert_false(bool(p.get("locked", false)))
	assert_eq(LoadingComic.opens_on(-1, fresh), 0, "a first load opens on the first page")
	assert_eq(LoadingComic.opens_on(0, fresh), 0, "nothing new since: the start again, not the page that says pages are missing")
	assert_eq(LoadingComic.opens_on(0, some), 1, "a page found since the last load: the comic opens on it")
	assert_eq(LoadingComic.opens_on(2, some), 0)
	assert_eq(LoadingComic.opens_on(n - 1, whole), 0, "a complete comic goes round")
	assert_eq(LoadingComic.opens_on(1, whole), 2)
	var c: LoadingComic = LoadingComic.make(KEY)
	add_child_autofree(c)
	assert_eq(c.total, n)
	assert_eq(c.pages.size(), 2, "a fresh profile")
	assert_string_contains((c.find_child("Count", true, false) as Label).text, "1 / %d" % n)
	c.page = 1
	c._page_s = 99.0
	c._mark_read()
	assert_eq(c._read, -1, "the page that says pages are missing is not a page read")


func test_a_page_picked_up_is_filed_and_kept() -> void:
	assert_eq(ProfileSave.comic_pages(KEY).size(), 0)
	assert_true(ProfileSave.add_comic_page(KEY, 2))
	assert_false(ProfileSave.add_comic_page(KEY, 2), "the same page twice is one page")
	assert_false(ProfileSave.add_comic_page("", 1))
	assert_true(ProfileSave.has_comic_page(KEY, 2))
	assert_false(ProfileSave.has_comic_page("map01_kaltenbrunn", 2), "each map has its own")
	assert_true(FileAccess.file_exists(ProfileSave.path), "saved at once")
	var back: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProfileSave.path))
	ProfileSave.profile = back as Dictionary   # numbers come back from the file as floats
	assert_true(ProfileSave.has_comic_page(KEY, 2))
	assert_eq(ProfileSave.shape_error(ProfileSave.profile), "", "a profile with pages can still be imported")
	var heard: Array = []
	var on_found: Callable = func(k: String, p: int) -> void: heard.append([k, p])
	GLBus.comic_page_found.connect(on_found)
	var pick: ComicPagePickup = ComicPagePickup.new()
	pick.comic_key = KEY
	pick.page = 1
	pick.total = LoadingComic.pages_for(KEY).size()
	add_child_autofree(pick)
	assert_true(pick.net_local(), "a page is personal, like Intel")
	assert_true(pick.can_interact(null))
	assert_string_contains(pick.get_prompt(null), "page of the comic")
	pick.interact(null)
	GLBus.comic_page_found.disconnect(on_found)
	assert_eq(heard, [[KEY, 1]])
	assert_eq(ProfileSave.comic_pages(KEY), [1, 2])
	assert_false(pick.can_interact(null))
	assert_eq(LoadingComic.shown_pages(KEY, ProfileSave.comic_pages(KEY)).size(), 4, "the next loading card has them")


func test_pages_turn_up_only_where_there_is_a_comic_to_find() -> void:
	var m: Node3D = Node3D.new()
	add_child_autofree(m)
	assert_null(ComicPages.attach(null))
	LoadingComic.disabled = true
	assert_null(ComicPages.attach(m), "a tool's run without comics")
	LoadingComic.disabled = false
	assert_null(ComicPages.attach(m), "a map without a comic")
