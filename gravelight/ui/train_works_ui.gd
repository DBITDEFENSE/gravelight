extends CanvasLayer
## T-637: the works' board of the Express: four upgrades, what the next level does and what it costs. The world goes
## on while it is open; a hit, the way off the platform, Esc / B or crouch closes it. Buying asks the host
## (TrainWorks.buy); the rows follow the levels, whoever in the squad bought them.

var works: TrainWorks
var player: Player

var _scrip: Label
var _note: Label
var _rows: Dictionary = {}   # id -> {"button", "pips", "line", "price"}


func _init() -> void:
	layer = 25


func _ready() -> void:
	GameState.input_blocked = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	_refresh()
	works.changed.connect(_refresh)
	GLBus.scrip_changed.connect(_on_scrip)
	GLBus.player_damaged.connect(_on_damaged)
	AudioDirector.play_2d("ui_open", -6.0, 0.0)
	(_rows["engine"]["button"] as Control).call_deferred(&"grab_focus")


func _exit_tree() -> void:
	GameState.input_blocked = false
	if player != null and is_instance_valid(player) and player.is_local and DisplayServer.get_name() != "headless" \
			and GameState.phase == GameState.Phase.PLAYING:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuKit.apply_theme(root)
	add_child(root)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var mid: CenterContainer = CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(mid)
	var panel: PanelContainer = MenuKit.panel(Vector2(1120, 0))
	mid.add_child(panel)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head: HBoxContainer = HBoxContainer.new()
	v.add_child(head)
	var title: Label = MenuKit.label("TRAIN UPGRADES", 40, MenuKit.PAPER, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_scrip = MenuKit.label("", 26, MenuKit.GOLD)
	_scrip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_scrip)
	v.add_child(MenuKit.label("For the whole squad, for the rest of the match.", 20, MenuKit.DIM.lightened(0.2)))
	for id: String in TrainWorks.IDS:
		v.add_child(_row(id))
	_note = MenuKit.label("", 20, MenuKit.GOLD)
	v.add_child(_note)
	v.add_child(MenuKit.quiet_button("Close", queue_free))


func _row(id: String) -> Control:
	var b: Button = MenuKit.row_button(_buy.bind(id))
	b.name = "Upgrade_" + id
	b.custom_minimum_size = Vector2(0, 92)
	var h: HBoxContainer = MenuKit.row_body(b)
	var left: VBoxContainer = VBoxContainer.new()
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.custom_minimum_size = Vector2(230, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(left)
	left.add_child(MenuKit.label(str(TrainWorks.row_of(works.cfg, id).get("name", id)), 26, MenuKit.PAPER, true))
	var pips: HBoxContainer = HBoxContainer.new()
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips.add_theme_constant_override("separation", 6)
	left.add_child(pips)
	for i: int in TrainWorks.top_level(works.cfg, id):
		var pip: ColorRect = ColorRect.new()
		pip.custom_minimum_size = Vector2(44, 8)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(pip)
	var line: Label = MenuKit.para("", 20, MenuKit.PAPER.darkened(0.1))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(line)
	var price: Label = MenuKit.label("", 26, MenuKit.GOLD)
	price.custom_minimum_size = Vector2(130, 0)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(price)
	_rows[id] = {"button": b, "pips": pips, "line": line, "price": price}
	return b


func _refresh() -> void:
	if player == null or not is_instance_valid(player):
		return
	var have: int = Economy.get_scrip(player.player_id)
	_scrip.text = "ǂ %d" % have
	for id: String in _rows:
		var r: Dictionary = _rows[id]
		var lvl: int = works.level(id)
		var top: int = TrainWorks.top_level(works.cfg, id)
		var lines: Array = TrainWorks.row_of(works.cfg, id).get("lines", [])
		var i: int = 0
		for pip: Node in (r["pips"] as Node).get_children():
			(pip as ColorRect).color = MenuKit.GOLD if i < lvl else Color(1, 1, 1, 0.14)
			i += 1
		var full: bool = lvl >= top
		(r["line"] as Label).text = (str(lines[top - 1]) if full else str(lines[lvl])) if not lines.is_empty() else ""
		var cost: int = TrainWorks.price(works.cfg, id, lvl)
		var pl: Label = r["price"] as Label
		pl.text = "FITTED" if full else "ǂ %d" % cost
		pl.add_theme_color_override("font_color", MenuKit.DIM if full or have < cost else MenuKit.GOLD)


func _on_scrip(_p: int, _t: int, _d: int) -> void:
	_refresh()


func _buy(id: String) -> void:
	match works.refusal(player.player_id, id):
		"":
			_note.text = ""
			works.buy(player.player_id, id)
		"moving":
			_note.text = "Not while the train is moving."
			AudioDirector.play_2d("deny", -4.0)
		"scrip":
			_note.text = "Not enough Scrip."
			AudioDirector.play_2d("deny", -4.0)
		_:
			_note.text = "Nothing left to fit there."


func _on_damaged(p: int, _hp: Variant = null, _max: Variant = null) -> void:
	if player != null and p == player.player_id:
		queue_free()


func _process(_delta: float) -> void:
	if player == null or not is_instance_valid(player) or player.downed or GameState.phase != GameState.Phase.PLAYING:
		queue_free()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"crouch"):
		get_viewport().set_input_as_handled()
		queue_free()
