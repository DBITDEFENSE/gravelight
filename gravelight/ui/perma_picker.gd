extends CanvasLayer
## T-635: the card before round 1: PICK TWO PERKS. Every perk with its level, how far the level is and the tier it
## starts at; the two you take are yours for the whole match (PermaPerks gives them out). The two you played with last
## are marked when it opens and START has the focus, so a returning player is one press away from the match.
## Mouse, keys or a controller. Co-op: the clock says when round 1 stops waiting; then the marked ones are taken.

const COLUMNS: int = 5
const TILE: Vector2 = Vector2(312, 142)

var owner_node: Node = null   # PermaPerks
var count: int = 2
var marked: Array = []
var fallback: Array = []

var _tiles: Dictionary = {}   # perk id -> Tile
var _title: Label
var _clock: Label
var _start: Button
var _name: Label
var _tier: Label
var _desc: Label
var _next: Label
var _done: bool = false
var _shown: String = ""


func _init() -> void:
	layer = 26


func _ready() -> void:
	marked = PermaPerks.clean(marked, count)
	GameState.input_blocked = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	_refresh()
	AudioDirector.play_2d("ui_open", -6.0, 0.0)
	var first: Control = _start if marked.size() >= count else _tiles.values()[0] as Control
	first.call_deferred(&"grab_focus")
	show_perk(str(marked[0]) if not marked.is_empty() else str(_tiles.keys()[0]))


func _exit_tree() -> void:
	GameState.input_blocked = false
	if DisplayServer.get_name() != "headless" and GameState.phase == GameState.Phase.PLAYING:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## The perks in the order of the card: the highest level first, then the data's order.
static func order() -> Array:
	var ids: Array = (GLData.table("perks")["perks"] as Dictionary).keys()
	var rows: Array = []
	for i: int in ids.size():
		rows.append([-PermaPerks.points(StringName(str(ids[i]))), i, str(ids[i])])
	rows.sort()
	return rows.map(func(r: Array) -> String: return str(r[2]))


func _build() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuKit.apply_theme(root)
	add_child(root)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.015, 0.012, 0.02, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	var mid: CenterContainer = CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(mid)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	mid.add_child(v)
	# ---- the head: what to do, and the clock in co-op
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	v.add_child(head)
	var words: VBoxContainer = VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	head.add_child(words)
	_title = MenuKit.label("", 48, MenuKit.PAPER, true)
	words.add_child(_title)
	words.add_child(MenuKit.label("Free, and yours for the whole match: going down doesn't take them. They level up as you use them.", 20, MenuKit.DIM.lightened(0.2)))
	_clock = MenuKit.label("", 26, MenuKit.GOLD)
	_clock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_clock)
	# ---- the perks
	var grid: GridContainer = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for id: String in order():
		var t: Tile = Tile.new()
		t.setup(id)
		t.pressed.connect(toggle.bind(id))
		t.focus_entered.connect(show_perk.bind(id))
		t.mouse_entered.connect(show_perk.bind(id))
		grid.add_child(t)
		_tiles[id] = t
	# ---- what the one under the pointer does, and START
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 24)
	v.add_child(foot)
	var info: PanelContainer = MenuKit.card("m")
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(0, 168)
	foot.add_child(info)
	var iv: VBoxContainer = VBoxContainer.new()
	iv.add_theme_constant_override("separation", 4)
	info.add_child(iv)
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 16)
	iv.add_child(line)
	_name = MenuKit.label("", 28, MenuKit.PAPER, true)
	line.add_child(_name)
	_tier = MenuKit.label("", 20, MenuKit.GOLD)
	_tier.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_tier)
	_desc = MenuKit.para("", 20, MenuKit.PAPER.darkened(0.08))
	_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	iv.add_child(_desc)
	_next = MenuKit.label("", 18, MenuKit.VIOLET.lightened(0.25))
	iv.add_child(_next)
	_start = MenuKit.primary("START", take)
	_start.name = "Start"
	_start.size_flags_vertical = Control.SIZE_SHRINK_END
	foot.add_child(_start)


func _refresh() -> void:
	for id: String in _tiles:
		(_tiles[id] as Tile).set_mark(marked.find(id) + 1)
	var open: int = count - marked.size()
	var words: Dictionary = {1: "ONE", 2: "TWO", 3: "THREE"}
	_title.text = "PICK %s PERKS" % str(words.get(count, count)) if count > 1 else "PICK A PERK"
	_start.disabled = open > 0
	_start.text = "START" if open <= 0 else "PICK %d MORE" % open


## Takes the perk, or puts it back. With every place taken the one picked first makes room.
func toggle(id: String) -> void:
	if _done:
		return
	if marked.has(id):
		marked.erase(id)
	else:
		if marked.size() >= count:
			marked.pop_front()
		marked.append(id)
	_refresh()
	show_perk(id)
	if marked.size() >= count and MenuKit.using_pad():
		_start.grab_focus()


func show_perk(id: String) -> void:
	_shown = id
	var pk: StringName = StringName(id)
	var tier: int = PermaPerks.start_tier(pk)
	var lvl: int = PermaPerks.level(pk)
	_name.text = PerkManager.display_name(pk)
	_tier.text = "LEVEL %d   ·   STARTS AT TIER %s" % [lvl, roman(tier)]
	_desc.text = blurb(pk, tier)
	var up: int = PermaPerks.next_tier_level(lvl)
	if up == 0:
		_next.text = "As high as it goes: it starts every match at tier %s." % roman(tier)
	else:
		var need: int = int(PermaPerks.thresholds()[up - 1]) - PermaPerks.points(pk)
		_next.text = "Level %d starts it at tier %s: %d points to go. A kill with it is %d, a round with it %d." % [up, roman(PermaPerks.tier_for(up)), need,
			int((PerkManager.upgrades_cfg().get("mastery", {}) as Dictionary).get("per_kill", 1)), int((PerkManager.upgrades_cfg().get("mastery", {}) as Dictionary).get("per_round", 20))]


## What the perk does, and what each tier up to its starting one adds.
static func blurb(perk_id: StringName, tier: int) -> String:
	var s: String = str(PerkManager.perk_data(perk_id).get("desc", ""))
	for t: int in range(2, tier + 1):
		var more: String = str(PerkManager.tier_data(perk_id, t).get("desc", "")).trim_prefix("Permanent. ")
		if more != "":
			s += "  %s: %s" % [roman(t), more]
	return s


static func roman(tier: int) -> String:
	return ["I", "I", "II", "III", "IV", "V"][clampi(tier, 0, 5)]


## START, or the clock: the marked perks, filled up from what the player last used.
func take() -> void:
	if _done:
		return
	_done = true
	if owner_node != null:
		owner_node.call(&"choose", PermaPerks.filled(marked, count, fallback))
	queue_free()


func _process(_delta: float) -> void:
	var p: PermaPerks = owner_node as PermaPerks
	if p == null or GameState.phase != GameState.Phase.PLAYING:
		return
	_clock.text = "ROUND 1 IN %d" % maxi(0, ceili(p.left)) if Net.is_online() else ""
	GameState.input_blocked = true   # (a cutscene or a menu that closes over the card clears it)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()   # nothing behind the card opens


## One perk: the cap at its starting tier, its name, its level and how far the level is.
class Tile extends Button:
	var perk_id: String = ""
	var _mark: Label
	var _level: Label

	func setup(id: String) -> void:
		perk_id = id
		name = "Perk_" + id
		custom_minimum_size = TILE
		focus_mode = Control.FOCUS_ALL
		pressed.connect(func() -> void: AudioDirector.play_2d("ui_click", 0.0, 0.0))
		MenuMotion.feedback(self)
		var pk: StringName = StringName(id)
		var pr: Dictionary = PermaPerks.progress(PermaPerks.points(pk))
		var tier: int = PermaPerks.start_tier(pk)
		var h: HBoxContainer = HBoxContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14.0
		h.offset_right = -12.0
		h.offset_top = 10.0
		h.offset_bottom = -10.0
		h.add_theme_constant_override("separation", 14)
		add_child(h)
		var cap: PerkCap = PerkCap.new()
		cap.custom_minimum_size = Vector2(78, 78)
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cap.perk_id = pk
		cap.tier = tier
		cap.font = MenuKit.stamp_font()
		h.add_child(cap)
		var v: VBoxContainer = VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		v.add_theme_constant_override("separation", 4)
		h.add_child(v)
		var n: Label = MenuKit.label(PerkManager.display_name(pk), 21, MenuKit.PAPER, true)
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		n.custom_minimum_size = Vector2(TILE.x - 130.0, 0)
		v.add_child(n)
		_level = MenuKit.label("Level %d" % int(pr["level"]) + ("   ·   tier %s" % (load("res://gravelight/ui/perma_picker.gd") as GDScript).call(&"roman", tier) if tier > 1 else ""),
			17, MenuKit.GOLD if tier > 1 else MenuKit.DIM.lightened(0.2))
		v.add_child(_level)
		var bar: ProgressBar = MenuKit.bar(float(pr["frac"]), 150.0, MenuKit.GOLD if int(pr["span"]) == 0 else MenuKit.VIOLET)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size = Vector2(0, 7)
		v.add_child(bar)
		_mark = MenuKit.label("", 18, Color(0.06, 0.05, 0.04), true)
		_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_mark.add_theme_constant_override("outline_size", 0)
		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.bg_color = MenuKit.GOLD
		box.set_content_margin_all(2)
		box.content_margin_left = 9.0
		box.content_margin_right = 9.0
		_mark.add_theme_stylebox_override("normal", box)
		_mark.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_mark.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_mark.hide()
		add_child(_mark)

	## 0: not taken; 1, 2, ...: the place it holds.
	func set_mark(place: int) -> void:
		_mark.visible = place > 0
		_mark.text = "PICKED"
		if place > 0:
			MenuKit.mark_chosen(self)
		else:
			remove_meta(&"chosen")
			remove_theme_stylebox_override(&"normal")
