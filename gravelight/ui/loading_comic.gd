class_name LoadingComic
extends Control
## T-581 (the owner: "a comic book like loading screen where the player can click through and see the story and
## Easter eggs about the map"). The loading card's comic: a map's pages (data/gravelight/loading_comics.json), each a
## panel of art (assets/comics/<map id>/) under one or two caption boxes. The story pages come first, then the pages
## that hint at the map's secrets (marked in violet). Next: a click, Accept, Right. Back: a right click, Left,
## Backspace. Left alone, it turns its own page every `auto_s`. A load is rarely long enough for every page, so the
## next load of the same map opens on the page after the last one read (user://load_times.cfg).
## The map is built under the card in one long frame (LoadPump, T-580), in which nothing is laid out or redrawn:
## only what the renderer takes at once shows. So every page is built and drawn when the card opens, one over the
## other, and a page is turned by its `modulate` alone; the page marks are lit the same way. What the player presses
## comes from the window itself (`Window.window_input`), which goes on reporting while the tree's own input is shut
## during the build.
## T-582 (the owner: "have the players collect pages of the comic as they play"): past its first page a comic is
## found in matches on its map (ComicPages puts a page somewhere every few rounds; ProfileSave keeps the ones picked
## up). The card shows the pages the player has and, while some are still out there, one last page that says so over
## the next missing picture, darkened. `"collect": {"on": false}` in the data shows every page to everyone.

const CFG: String = "res://data/gravelight/loading_comics.json"
const DIR: String = "res://assets/comics/"
const SEEN: String = "user://load_times.cfg"
## The sheet the pages are laid out on (scaled whole into the card), the panel of art on it and the strip under
## the panel, where the card puts the map's name and its bar.
const SHEET: Vector2 = Vector2(1920, 1080)
const PANEL: Rect2 = Rect2(150, 30, 1620, 911)
const STRIP: Rect2 = Rect2(150, 958, 1620, 104)
const BLACK_INK: Color = Color(0.07, 0.065, 0.06)
## A page counts as read once it has been up this long (the next load goes on from the last one read).
const READ_S: float = 2.5

## Tests and tools: the card as it is with no comic, and another folder of art.
static var disabled: bool = false
static var dir_override: String = ""
static var _cfg: Dictionary = {}

var key: String = ""
var pages: Array = []
var page: int = 0
## T-582: how many pages the map's comic has in all (`pages` holds the ones shown).
var total: int = 0
## Tools: how often the player turned a page, and which pages were up.
var turns: int = 0
var shown: Dictionary = {}
## The left of the strip under the panel: the card's own parts go here.
var foot: VBoxContainer = null
var _sheet: Control = null
var _nodes: Array[Control] = []
var _marks: Array[ColorRect] = []
var _idle_s: float = 0.0
var _page_s: float = 0.0
var _read: int = -1
var _auto_s: float = 11.0
var _fade_s: float = 0.22


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GLData.load_json(CFG)
	return _cfg


static func art_dir() -> String:
	return dir_override if dir_override != "" else DIR


static func art_path(map_id: String, p: Dictionary) -> String:
	return art_dir() + map_id + "/" + str(p.get("art", ""))


## The pages of a map's comic that have their picture (a page without one is left out).
static func pages_for(map_id: String) -> Array:
	var out: Array = []
	var c: Dictionary = (cfg().get("comics", {}) as Dictionary).get(map_id, {}) as Dictionary
	for p: Variant in c.get("pages", []) as Array:
		if p is Dictionary and str((p as Dictionary).get("art", "")) != "" and ResourceLoader.exists(art_path(map_id, p)):
			out.append(p)
	return out


static func wanted(map_id: String, is_curtain: bool) -> bool:
	return not disabled and not is_curtain and bool(cfg().get("show", true)) and not pages_for(map_id).is_empty()


## The page a load opens on: the one after the last page read (`last_read` -1: never opened).
static func first_page(last_read: int, count: int) -> int:
	return posmod(last_read + 1, count) if count > 0 else 0


## T-582: the page a load opens on among the pages shown. Never the page that says pages are missing: when that
## would be next (everything found so far has been read), the comic opens at its start again.
static func opens_on(last_read: int, shown: Array) -> int:
	var at: int = first_page(last_read, shown.size())
	if at < shown.size() and bool((shown[at] as Dictionary).get("locked", false)):
		return 0
	return at


static func turned(from: int, by: int, count: int) -> int:
	return posmod(from + by, count) if count > 0 else 0


## T-582: are the pages found in matches (data "collect")?
static func collecting() -> bool:
	return bool((cfg().get("collect", {}) as Dictionary).get("on", false))


## Pure: the numbers (from 0) of the pages a player has: the first `free` and the ones found.
static func open_pages(count: int, found: Array, free: int) -> Array[int]:
	var out: Array[int] = []
	for i: int in count:
		if i < free or found.has(i):
			out.append(i)
	return out


## The pages the card shows for a map. With collecting off: all of them. With it on: the ones the player has and,
## while some are missing, one last page ("locked") that says how many and how to find them.
static func shown_pages(map_id: String, found: Array) -> Array:
	var all: Array = pages_for(map_id)
	if not collecting() or all.is_empty():
		return all
	var c: Dictionary = cfg().get("collect", {})
	var open: Array[int] = open_pages(all.size(), found, int(c.get("free_pages", 1)))
	var out: Array = []
	for i: int in open:
		out.append(all[i])
	var missing: int = all.size() - open.size()
	if missing > 0:
		var next: int = 0
		while open.has(next):
			next += 1
		var first: String = str(c.get("missing_one", "One more page of this comic is out there.")) if missing == 1 \
			else str(c.get("missing_many", "%d more pages of this comic are out there.")) % missing
		out.append({"art": str((all[next] as Dictionary).get("art", "")), "locked": true, "missing": missing,
			"text": [first, str(c.get("missing_how", "A page turns up every few rounds in a match on this map."))]})
	return out


## What an input event asks of the comic: 1 the next page, -1 the page before, 0 nothing.
static func asks(event: InputEvent) -> int:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed:
			return 0
		return 1 if mb.button_index == MOUSE_BUTTON_LEFT else (-1 if mb.button_index == MOUSE_BUTTON_RIGHT else 0)
	if event is InputEventKey and (event as InputEventKey).pressed and not event.is_echo() and (event as InputEventKey).keycode == KEY_BACKSPACE:
		return -1
	if event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"ui_right"):
		return 1
	if event.is_action_pressed(&"ui_left"):
		return -1
	return 0


## The comic for a map, or null when it has none.
static func make(map_id: String) -> LoadingComic:
	var all: Array = pages_for(map_id)
	if all.is_empty():
		return null
	var c: LoadingComic = LoadingComic.new()
	c.name = "Comic"
	c.key = map_id
	c.total = all.size()
	c.pages = shown_pages(map_id, ProfileSave.comic_pages(map_id) if collecting() else [])
	return c


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d: Dictionary = cfg()
	_auto_s = float(d.get("auto_s", 11.0))
	_fade_s = maxf(0.01, float(d.get("fade_s", 0.22)))
	_read = _last_read()
	page = opens_on(_read, pages)
	var from_us: int = Time.get_ticks_usec()
	_build()
	_settle()
	resized.connect(_fit_sheet)
	_fit_sheet()
	print("[loading] comic %s: %d pages, opens on page %d (%d ms)" % [key, pages.size(), page + 1, (Time.get_ticks_usec() - from_us) / 1000])
	var w: Window = get_tree().root
	if not w.window_input.is_connected(_on_input):
		w.window_input.connect(_on_input)


func _exit_tree() -> void:
	var w: Window = get_tree().root
	if w.window_input.is_connected(_on_input):
		w.window_input.disconnect(_on_input)
	_remember()


func _on_input(event: InputEvent) -> void:
	turn(asks(event))


## The player turns `by` pages (past the last page is the first again).
func turn(by: int) -> void:
	if by == 0 or pages.size() < 2:
		return
	_mark_read()
	page = turned(page, by, pages.size())
	_idle_s = 0.0
	_page_s = 0.0
	turns += 1


## Time passes: the comic turns its own page when left alone (it stops on the last), and the page that is up fades
## in over the one before. Called by the card in a frame of the game and in a frame it draws for itself mid-build.
func step(dt: float) -> void:
	_idle_s += dt
	_page_s += dt
	if _auto_s > 0.0 and _idle_s >= _auto_s and page < pages.size() - 1:
		_mark_read()
		page += 1
		_idle_s = 0.0
		_page_s = 0.0
	shown[page] = true
	var by: float = dt / _fade_s
	for i: int in _nodes.size():
		var want: float = 1.0 if i == page else 0.0
		var a: float = _nodes[i].modulate.a
		if a != want:
			_nodes[i].modulate.a = move_toward(a, want, by)
		var lit: float = 1.0 if i == page else 0.3
		if _marks[i].modulate.a != lit:
			_marks[i].modulate.a = lit

func _mark_read() -> void:
	if _page_s >= READ_S and page < pages.size() and not bool((pages[page] as Dictionary).get("locked", false)):
		_read = page


func _settle() -> void:
	for i: int in _nodes.size():
		_nodes[i].modulate.a = 1.0 if i == page else 0.0
		_marks[i].modulate.a = 1.0 if i == page else 0.3
	shown[page] = true


## The sheet keeps its own measure and is scaled whole into the card's box, in the middle of it.
func _fit_sheet() -> void:
	if _sheet == null:
		return
	var k: float = minf(size.x / SHEET.x, size.y / SHEET.y)
	if k <= 0.0:
		return
	_sheet.scale = Vector2(k, k)
	_sheet.position = ((size - SHEET * k) * 0.5).floor()


func _build() -> void:
	_sheet = Control.new()
	_sheet.name = "Sheet"
	_sheet.size = SHEET
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sheet)
	for i: int in pages.size():
		var node: Control = _page(i, pages[i] as Dictionary)
		_sheet.add_child(node)
		_nodes.append(node)
	var strip: HBoxContainer = HBoxContainer.new()
	strip.name = "Strip"
	strip.position = STRIP.position
	strip.size = STRIP.size
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(strip)
	foot = VBoxContainer.new()
	foot.name = "Foot"
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 6)
	strip.add_child(foot)
	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_child(gap)
	var right: VBoxContainer = VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_END
	right.add_theme_constant_override("separation", 10)
	strip.add_child(right)
	if collecting():
		var have: int = 0
		for p: Variant in pages:
			if not bool((p as Dictionary).get("locked", false)):
				have += 1
		var count: Label = MenuKit.label("PAGES FOUND  %d / %d" % [have, total], 15, MenuKit.PAPER.darkened(0.2))
		count.name = "Count"
		count.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 3))
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right.add_child(count)
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Marks"
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	right.add_child(row)
	for i: int in pages.size():
		var m: ColorRect = ColorRect.new()
		m.custom_minimum_size = Vector2(34, 6)
		m.color = MenuKit.VIOLET.lightened(0.1) if bool((pages[i] as Dictionary).get("secret", false)) else MenuKit.PAPER
		if bool((pages[i] as Dictionary).get("locked", false)):
			m.color = Color(0.42, 0.42, 0.48)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(m)
		_marks.append(m)
	var hint: Label = MenuKit.label(str(cfg().get("hint", "CLICK OR SPACE: NEXT   /   RIGHT-CLICK OR BACKSPACE: BACK")), 15, MenuKit.DIM)
	hint.name = "Hint"
	hint.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 3))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(hint)


## One page: the panel of art in a thin paper frame, and its caption boxes at the corners the data names.
func _page(index: int, p: Dictionary) -> Control:
	var node: Control = Control.new()
	node.name = "Page%d" % (index + 1)
	node.size = SHEET
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame: ColorRect = ColorRect.new()
	frame.color = MenuKit.PAPER.darkened(0.12)
	frame.position = PANEL.position - Vector2(4, 4)
	frame.size = PANEL.size + Vector2(8, 8)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(frame)
	var art: TextureRect = TextureRect.new()
	art.name = "Art"
	art.texture = load(art_path(key, p)) as Texture2D
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.position = PANEL.position
	art.size = PANEL.size
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if bool(p.get("locked", false)):
		art.modulate = Color(0.13, 0.13, 0.17)   # a page not found yet: its picture as a shape in the dark
	node.add_child(art)
	var lines: Array = p.get("text", []) as Array
	var spots: Array = p.get("at", []) as Array
	for n: int in lines.size():
		var at: String = str(spots[n]) if n < spots.size() else ("tl" if n == 0 else "br")
		var tag: String = ""
		if n == 0 and bool(p.get("locked", false)):
			tag = str((cfg().get("collect", {}) as Dictionary).get("missing_tag", "MISSING PAGES"))
		elif n == 0 and bool(p.get("secret", false)):
			tag = str(cfg().get("secret_tag", "SECRET"))
		node.add_child(_caption(str(lines[n]), at, tag))
	return node


## A caption box (paper, a black rule, dark type), set by one corner a little over the panel's edge; `tag` is the
## small violet word over it (a secret, the missing pages).
func _caption(text: String, at: String, tag: String) -> Control:
	var box: PanelContainer = PanelContainer.new()
	box.name = "Caption"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = MenuKit.PAPER
	sb.border_color = BLACK_INK
	sb.set_border_width_all(3)
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 13.0
	sb.content_margin_bottom = 15.0
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(5, 6)
	box.add_theme_stylebox_override("panel", sb)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	box.add_child(col)
	if tag != "":
		var head: Label = Label.new()
		head.text = tag
		head.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 5))
		head.add_theme_font_size_override("font_size", 17)
		head.add_theme_color_override("font_color", MenuKit.VIOLET.darkened(0.45))
		col.add_child(head)
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", MenuKit.type_font())
	l.add_theme_font_size_override("font_size", int(cfg().get("caption_px", 25)))
	l.add_theme_color_override("font_color", BLACK_INK)
	l.add_theme_constant_override("line_spacing", 3)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(clampf(float(text.length()) * 8.5, 340.0, float(cfg().get("caption_width", 640))), 0)
	col.add_child(l)
	var out: float = 34.0
	var inset: float = 28.0
	var right: bool = at.ends_with("r")
	var bottom: bool = at.begins_with("b")
	box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	box.anchor_left = 1.0 if right else 0.0
	box.anchor_right = box.anchor_left
	box.anchor_top = 1.0 if bottom else 0.0
	box.anchor_bottom = box.anchor_top
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	var x: float = (PANEL.end.x + out - SHEET.x) if right else (PANEL.position.x - out)
	var y: float = (PANEL.end.y - inset - SHEET.y) if bottom else (PANEL.position.y + inset)
	box.offset_left = x
	box.offset_right = x
	box.offset_top = y
	box.offset_bottom = y
	return box


func _last_read() -> int:
	if DisplayServer.get_name() == "headless":
		return -1
	var f: ConfigFile = ConfigFile.new()
	if f.load(SEEN) != OK:
		return -1
	return int(f.get_value("comic", key, -1))


## The last page read goes on file, so the next load of this map opens on the one after it.
func _remember() -> void:
	_mark_read()
	if key == "" or _read < 0 or DisplayServer.get_name() == "headless":
		return
	var f: ConfigFile = ConfigFile.new()
	f.load(SEEN)
	f.set_value("comic", key, _read)
	f.save(SEEN)
