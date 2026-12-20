class_name VoiceHud
extends CanvasLayer
## T-564: who is talking, at the right edge in the lobby and in the match: a small microphone and the name, in the
## player's colour. Your own row shows while you send, so an open microphone is never a surprise. Draws only on a change.

const ROW_H: float = 34.0
const ROW_W: float = 250.0

var _canvas: Control = null
var _font: Font = null


func _init() -> void:
	layer = 12


func _ready() -> void:
	_font = MenuKit.mono_font()
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_rows)
	add_child(_canvas)
	VoiceChat.changed.connect(_canvas.queue_redraw)


## [{text, color, muted}] top to bottom.
static func rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Net.is_online():
		return out
	var me: int = Net.local_player_id()
	if VoiceChat.self_muted and VoiceChat.mode() == "open" and VoiceChat.allowed():
		out.append({"text": "Your mic is muted", "color": MenuKit.DIM, "muted": true})
	for pid: int in VoiceChat.talkers():
		if pid > 0:
			out.append({"text": "You" if pid == me else Net.label_name(pid), "color": Net.player_color(pid), "muted": false})
	return out


func _draw_rows() -> void:
	var vp: Vector2 = _canvas.get_viewport_rect().size
	var at: Vector2 = Vector2(vp.x - MenuKit.hud_margin(vp).x - ROW_W, vp.y * 0.47)
	for r: Dictionary in rows():
		var col: Color = r["color"]
		_canvas.draw_rect(Rect2(at, Vector2(ROW_W, ROW_H - 4.0)), Color(0.02, 0.02, 0.04, 0.62))
		_canvas.draw_rect(Rect2(at, Vector2(3.0, ROW_H - 4.0)), col)
		_microphone(at + Vector2(20.0, 14.0), col, bool(r["muted"]))
		_canvas.draw_string(_font, at + Vector2(38.0, 21.0), str(r["text"]), HORIZONTAL_ALIGNMENT_LEFT, ROW_W - 46.0, 17, MenuKit.PAPER)
		at.y += ROW_H


func _microphone(c: Vector2, col: Color, muted: bool) -> void:
	_canvas.draw_line(c + Vector2(0.0, -5.0), c + Vector2(0.0, 1.0), col, 6.0)
	_canvas.draw_circle(c + Vector2(0.0, -5.0), 3.0, col)
	_canvas.draw_circle(c + Vector2(0.0, 1.0), 3.0, col)
	_canvas.draw_arc(c + Vector2(0.0, 1.0), 6.0, 0.0, PI, 10, col, 1.5)
	_canvas.draw_line(c + Vector2(0.0, 7.0), c + Vector2(0.0, 10.0), col, 1.5)
	if muted:
		_canvas.draw_line(c + Vector2(-8.0, 9.0), c + Vector2(8.0, -9.0), CoopHud.DOWN_COL, 2.0)
