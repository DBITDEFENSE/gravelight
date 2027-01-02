class_name SquadWheel
extends CanvasLayer
## UPDATE 22 section 7 (T-304): the squad's input. Hold `gesture_wheel` (Y) for the 4-slot gesture wheel or
## `quick_chat` (U) for the 8-slot quick-chat wheel, steer with the mouse (look deltas: the mouse stays captured and
## the camera stops turning while a wheel is open) or the right stick, release to send the slot under the pointer
## (nothing from the middle: cancelled); `chalk_mark` (J) chalks the equipped mark on the wall you look at. The
## slots are the profile's lists as they reached your own identity (Net.identity), so what you see is exactly what
## the host will accept. Same pointer maths as the squad command wheel (BotCommandState). The game isn't paused and
## nothing else is blocked: you can still move and shoot while it is open. Drawn only while open.

## True while a wheel is open (Player's stick look and the ping key leave the right stick / the press to it).
static var capturing: bool = false

const KIND_GESTURE: String = "gesture"
const KIND_CHAT: String = "quick_chat"
const KIND_DOG: String = "dog"          # T-644: the gesture key beside your own dog

var social: SquadSocial = null
var state: BotCommandState = null
var kind: String = ""
var ids: Array[StringName] = []
var _canvas: Wheel = null
var _dog: FarmDog = null


func _init() -> void:
	layer = 12


func _ready() -> void:
	_canvas = Wheel.new()
	_canvas.wheel = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.font = MenuKit.type_font()
	add_child(_canvas)
	_canvas.hide()


func _exit_tree() -> void:
	capturing = false


## The slots of a wheel from an identity: gestures (4) or quick-chat lines (8), known ids only.
static func slots_for(wheel_kind: String, identity: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	var max_n: int = PlayerIdentity.GESTURE_SLOTS if wheel_kind == KIND_GESTURE else PlayerIdentity.QUICK_CHAT_MAX
	for v: Variant in identity.get("gestures" if wheel_kind == KIND_GESTURE else "quick_chat", []):
		if out.size() < max_n and Cosmetics.known(wheel_kind, str(v)):
			out.append(StringName(str(v)))
	return out


## The label a slot shows.
static func label_of(wheel_kind: String, id: String) -> String:
	if wheel_kind == KIND_DOG:
		return str(DogTricks.row(id).get("name", id))
	var r: Dictionary = Cosmetics.row(wheel_kind, id)
	return str(r.get("name", r.get("text", id)))


func is_open() -> bool:
	return state != null and state.is_open


func _can_open() -> bool:
	if social == null or GameState.phase != GameState.Phase.PLAYING or GameState.input_blocked or not is_inside_tree() or get_tree().paused:
		return false
	if BotCommandWheel.capturing:
		return false
	var m: MapRoot = social.map as MapRoot
	var body: Player = m.player if m != null else null
	return body != null and not body.spectating


func _input(event: InputEvent) -> void:
	if social == null:
		return
	if InputMap.has_action(&"chalk_mark") and event.is_action_pressed(&"chalk_mark", false, true) and _can_open() and not is_open():
		social.request_chalk()
		return
	for pair: Array in [[&"gesture_wheel", KIND_GESTURE], [&"quick_chat", KIND_CHAT]]:
		var act: StringName = pair[0]
		if not InputMap.has_action(act):
			continue
		if event.is_action_pressed(act, false, true) and not is_open():
			if _can_open():
				_dog = FarmDog.beside((social.map as MapRoot).player) if act == &"gesture_wheel" else null
				open(KIND_DOG if _dog != null else str(pair[1]))
			return
		if is_open() and (kind == str(pair[1]) or kind == KIND_DOG and act == &"gesture_wheel") and event.is_action_released(act, true):
			confirm()
			return
	if is_open() and event is InputEventMouseMotion:
		state.look((event as InputEventMouseMotion).relative)
		get_viewport().set_input_as_handled()   # the camera doesn't turn while picking


func _process(_delta: float) -> void:
	if not is_open():
		return
	if not _can_open():
		close()
		return
	if key_up():   # the release was missed (paused with the key held, the focus lost): the wheel is cancelled
		close()
		return
	var v: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down", 0.2) if InputMap.has_action(&"look_left") else Vector2.ZERO
	state.stick(v)
	_canvas.queue_redraw()


## True when the wheel is open but the key that opened it is no longer held.
func key_up() -> bool:
	var act: StringName = &"gesture_wheel" if kind != KIND_CHAT else &"quick_chat"
	return is_open() and InputMap.has_action(act) and not Input.is_action_pressed(act)


func open(wheel_kind: String) -> bool:
	var list: Array[StringName] = FarmDog.known_ids() if wheel_kind == KIND_DOG else slots_for(wheel_kind, social.my_identity())
	if list.is_empty():
		return false
	kind = wheel_kind
	ids = list
	var wc: Dictionary = SquadSocial.cfg().get("wheel", {})
	state = BotCommandState.new(float(wc.get("radius_px", 150.0)), float(wc.get("deadzone_px", 34.0)), ids)
	state.press()
	capturing = true
	_canvas.show()
	_canvas.queue_redraw()
	AudioDirector.play_2d("ui_click", -8.0, 0.0)
	return true


func close() -> void:
	if state != null:
		state.cancel()
	capturing = false
	if _canvas != null:
		_canvas.hide()


## Sends the slot under the pointer (nothing from the middle).
func confirm() -> void:
	var pick: StringName = state.release() if state != null else &""
	var k: String = kind
	capturing = false
	_canvas.hide()
	if pick == &"" or social == null:
		return
	AudioDirector.play_2d("ui_confirm", -6.0, 0.0)
	if k == KIND_DOG:
		if is_instance_valid(_dog):
			_dog.request_trick(String(pick))
	elif k == KIND_GESTURE:
		social.request_gesture(String(pick))
	else:
		social.request_quick_chat(String(pick))


class Wheel extends Control:
	var wheel: SquadWheel
	var font: Font
	var _labels: Array[String] = []
	var _sig: String = ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if wheel == null or wheel.state == null or not wheel.state.is_open:
			return
		if _sig != wheel.kind + str(wheel.ids):
			_sig = wheel.kind + str(wheel.ids)
			_labels.clear()
			for id: StringName in wheel.ids:
				_labels.append(SquadWheel.label_of(wheel.kind, String(id)).to_upper())
		var c: Vector2 = get_viewport_rect().size * 0.5
		var r: float = float(SquadSocial.cfg().get("wheel", {}).get("radius_px", 150.0)) + 28.0
		var sel: int = wheel.state.selected()
		var n: int = wheel.ids.size()
		var gap: float = 40.0
		draw_circle(c, r + 8.0, Color(0.04, 0.03, 0.02, 0.62))
		for i: int in n:
			var a0: float = -PI * 0.5 + TAU * (float(i) - 0.5) / float(n)
			var a1: float = a0 + TAU / float(n)
			var pts: PackedVector2Array = [c + Vector2(cos(a0), sin(a0)) * gap]
			for k: int in 11:
				var a: float = lerpf(a0, a1, float(k) / 10.0)
				pts.append(c + Vector2(cos(a), sin(a)) * r)
			for k2: int in range(10, -1, -1):
				var a2: float = lerpf(a0, a1, float(k2) / 10.0)
				pts.append(c + Vector2(cos(a2), sin(a2)) * gap)
			draw_colored_polygon(pts, Color(0.62, 0.12, 0.09, 0.85) if i == sel else Color(0.16, 0.14, 0.11, 0.55))
			var mid: float = (a0 + a1) * 0.5
			draw_line(c + Vector2(cos(a0), sin(a0)) * gap, c + Vector2(cos(a0), sin(a0)) * r, Color(0.93, 0.89, 0.8, 0.35), 1.5)
			if font != null and i < _labels.size():
				var fs: int = 16 if n <= 4 else 13
				var label: String = _labels[i]
				var w: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var lp: Vector2 = c + Vector2(cos(mid), sin(mid)) * (r * 0.68) + Vector2(-w * 0.5, fs * 0.35)
				if absf(cos(mid)) > 0.7 and n <= 4:
					lp.x = c.x + 54.0 if cos(mid) > 0.0 else c.x - 54.0 - w
				draw_string_outline(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
				draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.93, 0.8) if i == sel else Color(0.93, 0.89, 0.8, 0.9))
		draw_arc(c, r, 0.0, TAU, 64, Color(0.93, 0.89, 0.8, 0.5), 2.0)
		draw_arc(c, gap, 0.0, TAU, 32, Color(0.93, 0.89, 0.8, 0.5), 2.0)
		if font != null:
			var t: String = {SquadWheel.KIND_GESTURE: "GESTURES", SquadWheel.KIND_DOG: str(FarmDog.table()["name"]).to_upper()}.get(wheel.kind, "QUICK CHAT")
			var tw: float = font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_string(font, c + Vector2(-tw * 0.5, 5.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.93, 0.89, 0.8, 0.8))
		var pv: Vector2 = wheel.state.pointer / maxf(1.0, wheel.state.radius) * (r - 12.0)
		draw_circle(c + pv, 6.0, Color(0.95, 0.86, 0.55, 0.95))
