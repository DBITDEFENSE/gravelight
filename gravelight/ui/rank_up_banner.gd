class_name RankUpBanner
extends CanvasLayer
## UPDATE 22 section 3 (T-299): the rank-up moment in a match. A short stinger (the existing "ui_rank_up" UI sound)
## and a banner across the top third: "RANK 12" with a plain second line (what it is, and the first unlock), held for
## a couple of seconds and faded. Non-modal: every Control ignores the mouse, nothing takes focus or pauses, and it
## sits on a layer above the HUD without covering the crosshair or the HUD's corners. ProfileSave spawns one when the
## match XP crosses a rank (or a Veteran Level); a second rank-up while one shows replaces the text and restarts it.

const LAYER: int = 60
const HOLD_S: float = 2.6
const FADE_S: float = 0.5

var title: String = ""
var line: String = ""
var _box: VBoxContainer = null
var _title: Label = null
var _line: Label = null
var _t: float = 0.0


## Shows (or refreshes) the banner under `root`; returns it. Headless runs build it too (the smokes count it).
static func show_on(root: Node, title_text: String, line_text: String) -> RankUpBanner:
	if root == null:
		return null
	var b: RankUpBanner = root.get_node_or_null("RankUpBanner") as RankUpBanner
	if b == null:
		b = RankUpBanner.new()
		b.name = "RankUpBanner"
		root.add_child(b)
	b.set_text(title_text, line_text)
	AudioDirector.play_2d("ui_rank_up", -2.0, 0.0)
	return b


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	var full: Control = Control.new()
	full.set_anchors_preset(Control.PRESET_FULL_RECT)
	full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(full)
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_box.anchor_top = 0.16
	_box.anchor_bottom = 0.16
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	full.add_child(_box)
	_title = MenuKit.label("", 54, MenuKit.GOLD, true)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuKit.outline(_title, "hud")
	_box.add_child(_title)
	_line = MenuKit.label("", 24, MenuKit.PAPER)
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuKit.outline(_line, "hud")
	_box.add_child(_line)
	_apply()


func set_text(title_text: String, line_text: String) -> void:
	title = title_text
	line = line_text
	_t = 0.0
	_apply()


func _apply() -> void:
	if _title == null:
		return
	_title.text = title
	_line.text = line
	_line.visible = line != ""
	_box.modulate.a = 1.0


func _process(delta: float) -> void:
	_t += delta
	_box.offset_top = maxf(0.0, Hud.stack_bottom - _box.anchor_top * _box.get_viewport_rect().size.y)   # (under a banner, not on it)
	if _t > HOLD_S:
		_box.modulate.a = clampf(1.0 - (_t - HOLD_S) / FADE_S, 0.0, 1.0)
	if _t > HOLD_S + FADE_S:
		queue_free()
