extends GutTest
## T-581, the loading card's comic (LoadingComic): every page in the data has its picture and its words, a secret
## page gives no code, what a press asks for, how pages turn (by the player, by themselves, past the last), where the
## next load opens, and that only a real load shows a comic (a tool's card and a curtain stay as they were).

const KEY: String = "map00_crossroads"


func before_each() -> void:
	LoadingComic.disabled = false
	LoadingComic.dir_override = ""


func after_each() -> void:
	LoadingComic.disabled = false
	LoadingComic.dir_override = ""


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
