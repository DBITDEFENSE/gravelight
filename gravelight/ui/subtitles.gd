extends CanvasLayer
## One timed caption at a time, including voices outside the VO mixer (inn, radio, quest).

const NAMES: Dictionary = {
	&"OPR": "THE OPERATOR", &"FAS": "FASBENDER (RADIO)", &"REI": "REINHOLT", &"LSL": "LIESL",
	&"DUT": "DUTCH", &"PEG": "PEG", &"DEA": "DEACON", &"WRN": "WREN", &"JAK": "JAKUB",
	&"UBR": "U-BOAT RADIO",   # T-154: Totenhafen's radios, German traffic subtitled
	# T-191 (UPDATE 11): the LAZARUS speakers; Russian, Church Slavonic and German spoken, the English `text` shown
	&"SER": "FATHER SERAFIM", &"VOL": "VOLKOV", &"BRG": "THE BRIGADE", &"SVR": "SOVIET RADIO", &"RTN": "THE RETURNED",
	&"CND": "THE CONDUCTOR",   # T-584: the Express's conductor (front_conductor.gd)
}
const COLORS: Dictionary = {
	&"OPR": Color(1.0, 0.78, 0.35), &"FAS": Color(0.62, 0.9, 0.62), &"REI": Color(0.72, 0.5, 1.0),
	&"LSL": Color(1.0, 0.7, 0.78), &"DUT": Color(0.55, 0.7, 0.9), &"PEG": Color(0.86, 0.22, 0.25),
	&"DEA": Color(0.85, 0.68, 0.3), &"WRN": Color(1.0, 1.0, 1.0), &"JAK": Color(0.72, 0.8, 0.62),
	&"SER": Color(0.93, 0.89, 0.8), &"VOL": Color(0.78, 0.74, 0.7), &"BRG": Color(0.8, 0.45, 0.4),
	&"SVR": Color(0.7, 0.78, 0.7), &"RTN": Color(0.72, 0.8, 0.9), &"CND": Color(0.56, 0.84, 0.8),
}
const CHUNK_CHARS: int = 84
const MIN_CHUNK_SECONDS: float = 1.2

var _label: RichTextLabel
var _row: Dictionary = {}
var _pending: Array[Dictionary] = []
var _recent: Dictionary = {}
var _clock := 0.0
var _box: VBoxContainer


func _init() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_box = VBoxContainer.new()
	# Centered strip above the prompt area (ui.json hud: subtitle_width wide, subtitle_bottom up from the bottom).
	var sw: float = float(MenuKit.hud("subtitle_width", 980.0))
	var sb: float = float(MenuKit.hud("subtitle_bottom", 200.0))
	var sh: float = float(MenuKit.hud("subtitle_height", 130.0))
	_box.anchor_left = 0.5
	_box.anchor_right = 0.5
	_box.anchor_top = 1.0
	_box.anchor_bottom = 1.0
	_box.offset_left = -sw * 0.5
	_box.offset_right = sw * 0.5
	_box.offset_top = -(sb + sh)
	_box.offset_bottom = -sb
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_box.alignment = BoxContainer.ALIGNMENT_END
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuKit.apply_theme(_box)
	add_child(_box)
	var font: Font = MenuKit.font("body_bold")   # the readable body face, bold, for the words
	var name_font: Font = MenuKit.type_font()
	var l: RichTextLabel = RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(sw, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("normal_font", font)
	l.add_theme_font_override("bold_font", name_font)   # the speaker's name in the typewriter
	l.add_theme_font_size_override("normal_font_size", MenuKit.size("hud_subtitle"))
	l.add_theme_font_size_override("bold_font_size", MenuKit.size("hud_subtitle"))
	MenuKit.outline(l, "subtitle")
	l.visible = false
	_box.add_child(l)
	_label = l
	GLBus.vo_line_started.connect(_on_line)


## Splits text at word boundaries into chunks of at most `max_chars`.
## T-218: a chunk ends at a sentence or clause end ("." "!" "?" ";" ":" ",") when one falls in its last 55 %, so a
## line no longer stops on "Keep the lamps lit and"; otherwise at the last word that fits.
static func chunk(text: String, max_chars: int) -> PackedStringArray:
	var out: PackedStringArray = []
	var cur: String = ""
	for word: String in text.split(" ", false):
		if cur.length() + word.length() + 1 > max_chars and cur != "":
			var cut: int = _clause_end(cur, int(max_chars * 0.45))
			if cut > 0:
				out.append(cur.left(cut))
				cur = cur.substr(cut).strip_edges() + " " + word
			else:
				out.append(cur)
				cur = word
		else:
			cur = word if cur == "" else cur + " " + word
	if cur != "":
		out.append(cur)
	return out


## The length of `s` up to and including its last sentence / clause end at or after `min_at`, or 0 (strongest
## stop first: a full stop beats a comma).
static func _clause_end(s: String, min_at: int) -> int:
	for marks: PackedStringArray in [PackedStringArray([". ", "! ", "? ", "... "]), PackedStringArray(["; ", ": ", " - "]), PackedStringArray([", "])]:
		var best: int = -1
		for m: String in marks:
			var at: int = s.rfind(m)
			if at >= min_at:
				best = maxi(best, at + m.length() - 1)
		if best > 0:
			return best
	return 0


func busy() -> bool:
	return not _row.is_empty()


func clear_lines() -> void:
	_pending.clear()
	_recent.clear()
	_clock = 0.0
	_row.clear()
	_label.hide()


func _on_line(id: StringName, speaker: StringName, text: String, duration: float) -> void:
	if not bool(GLSettings.values.get("subtitles", true)):
		return
	var chunks := chunk(text, CHUNK_CHARS)
	if chunks.is_empty():
		return
	# Exchange parts can share an id. Distinguish them by speaker and spoken words.
	var key := str(speaker) + "\n" + text.strip_edges()
	if _recent.has(key):
		return
	_recent[key] = INF
	var times: PackedFloat32Array = []
	var total: int = maxi(1, text.length())
	for c: String in chunks:
		times.append(maxf(MIN_CHUNK_SECONDS, duration * float(c.length()) / float(total)))
	var row := {"key": key, "label": _label, "chunks": chunks}
	row["times"] = times
	row["i"] = 0
	row["t"] = times[0] if times.size() > 0 else duration
	row["speaker"] = speaker
	row["slip"] = String(id).begins_with("op.slip")
	_pending.append(row)
	if _row.is_empty():
		_next()


func _next() -> void:
	if not _row.is_empty():
		# During the opening, remember the whole sequence. Later combat calls may recur.
		_recent[_row.key] = maxf(60.0, _clock + 3.0)
	_row = {}
	if not _pending.is_empty():
		_row = _pending.pop_front()
		_show(_row)


func _show(row: Dictionary) -> void:
	var l: RichTextLabel = row["label"]
	var chunks: PackedStringArray = row["chunks"]
	var i: int = int(row["i"])
	if i >= chunks.size():
		l.visible = false
		return
	var spk: StringName = row["speaker"]
	var col: Color = COLORS.get(spk, Color(0.9, 0.9, 0.9))
	var name_str: String = str(NAMES.get(spk, String(spk)))
	var body_col: String = "c07dff" if bool(row.get("slip", false)) else "ece6d6"   # a slip: Darkmatter violet
	l.text = "[center][b][color=#%s]%s:[/color][/b] [color=#%s]%s[/color][/center]" % [col.to_html(false), name_str, body_col, chunks[i].replace("[", "[lb]")]
	_style(l)
	l.visible = true


## T-218 (Settings > Accessibility): the subtitle size and the band behind the words.
func _style(l: RichTextLabel) -> void:
	var fs: int = roundi(float(MenuKit.size("hud_subtitle")) * size_scale(str(GLSettings.values.get("subtitle_size", "normal"))))
	l.add_theme_font_size_override("normal_font_size", fs)
	l.add_theme_font_size_override("bold_font_size", fs)
	var a: float = back_alpha(str(GLSettings.values.get("subtitle_back", "off")))
	if a <= 0.0:
		l.remove_theme_stylebox_override("normal")
		return
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.02, 0.03, a)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 6
	sb.content_margin_bottom = 8
	l.add_theme_stylebox_override("normal", sb)


## Pure: the font scale of a subtitle_size setting.
static func size_scale(mode: String) -> float:
	match mode:
		"large":
			return 1.2
		"largest":
			return 1.4
	return 1.0


## Pure: the band's opacity for a subtitle_back setting (0 = none).
static func back_alpha(mode: String) -> float:
	match mode:
		"light":
			return 0.45
		"dark":
			return 0.78
	return 0.0


func _process(delta: float) -> void:
	if not bool(GLSettings.values.get("subtitles", true)):
		if not _row.is_empty():
			clear_lines()
		return
	_clock += delta
	for key: String in _recent.keys():
		if float(_recent[key]) <= _clock:
			_recent.erase(key)
	if _row.is_empty():
		return
	_row.t -= delta
	if _row.t <= 0.0:
		_row.i += 1
		if _row.i < _row.times.size():
			_row.t = _row.times[_row.i]
			_show(_row)
		else:
			_label.hide()
			_next()


## T-184: during a cutscene the lines sit in the bottom letterbox bar (`bar_px` high), over the frame's black, and
## come back to the HUD strip when it ends. CinemaOverlay calls it with the bars.
func cinema(on: bool, bar_px: float) -> void:
	if _box == null:
		return
	var sb: float = float(MenuKit.hud("subtitle_bottom", 200.0))
	var sh: float = float(MenuKit.hud("subtitle_height", 130.0))
	layer = 31 if on else 15
	if on:
		_box.offset_bottom = -maxf(6.0, bar_px * 0.5 - MenuKit.px(30))
		_box.offset_top = _box.offset_bottom - sh
	else:
		_box.offset_top = -(sb + sh)
		_box.offset_bottom = -sb
