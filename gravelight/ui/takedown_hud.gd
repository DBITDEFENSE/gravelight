class_name TakedownHud
extends Control
## UPDATE 27 section 1 (T-361): the takedowns on the HUD, small and clear:
##   - the combo meter: "x2", "x3" ... with the move's name under it, low-centre under the crosshair, from
##     chain.meter_shows_from links, held while the chain runs and meter_hold_s after the last kill, then faded;
##   - the key prompt over the body the key would take now ("[4] Takedown", the bound key read from the InputMap),
##     with the takedown_prompt setting on.
## T-362 (section 2): the open highlight (corner brackets round the body the key would take, a small diamond over the
## other open bodies in range: shape and brightness, a light line on a dark outline, never hue alone; only bodies in
## sight, never through walls; the takedown_prompt setting turns it off with the prompt), the meter's pop and its
## rising note per link, the reward flash at x3 / x5 / x8 with its chime, and the squad's bark on a chain.
## Reads the local player's Takedowns.State; numbers in takedowns.json "hud" (T-362's takedown_fx.json meter / prompt
## blocks override them when present, and T-362 adds the highlight on the body). Wired with one line in Hud._ready:
##   root.add_child(TakedownHud.new())

## How often the prompt looks for a target (s): target_for casts a sight ray per candidate.
const PROBE_S: float = 0.05
const EPS: float = 0.0001

var player: Player = null
var _target: Zombie = null
var _probe_t: float = 0.0
var _key_text: String = ""
var _marks: Array[Zombie] = []     # T-362: the other open bodies in sight (the diamonds)
var _mark_t: float = 0.0
var _pulse_t: float = 0.0
var _pop_t: float = 0.0            # the meter's pop after a link (s left)
var _reward_text: String = ""
var _reward_t: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	name = "TakedownHud"
	GLBus.takedown_chain.connect(_on_chain)
	GLBus.takedown_reward.connect(_on_reward)


func _fx() -> Dictionary:
	return GLData.table("takedown_fx")


## T-362: a link: the meter pops and rings a note that rises per link (the local mover's), and a bark now and then
## (anyone's, through GLVO's own chance and cooldown).
func _on_chain(pid: int, count: int) -> void:
	var B: Dictionary = _fx().get("barks", {}) as Dictionary
	if count >= int(B.get("min_links", 3)):
		GLVO.say_as(pid, str(B.get("category", "TAKEDOWN_CHAIN")))   # (GLVO: GRAVELIGHT's voices; VOManager is the other game's)
	var p: Player = _local()
	if p == null or pid != p.player_id:
		return
	_pop_t = float(_cfg().get("pop_s", 0.18))
	if count < int(Takedowns.sec("chain").get("meter_shows_from", 2)):
		return
	var S: Dictionary = _fx().get("sounds", {}) as Dictionary
	var ap: AudioStreamPlayer = AudioDirector.play_2d(str(S.get("meter_key", "takedown_meter")), float(S.get("meter_db", -8.0)), 0.0)
	if ap != null:
		ap.pitch_scale = meter_pitch(count, float(S.get("meter_step", 0.06)), float(S.get("meter_max_pitch", 1.6)))


## Pure: the meter note's pitch at `count` links (1 at two links, up by `step` per link, capped).
static func meter_pitch(count: int, step: float, max_pitch: float) -> float:
	return clampf(1.0 + step * float(maxi(0, count - 2)), 1.0, max_pitch)


func _on_reward(pid: int, kind: StringName) -> void:
	var p: Player = _local()
	if p == null or pid != p.player_id:
		return
	var H: Dictionary = _cfg()
	_reward_text = str((H.get("rewards", {}) as Dictionary).get(String(kind), String(kind).capitalize()))
	_reward_t = float(H.get("reward_s", 1.4))
	var S: Dictionary = _fx().get("sounds", {}) as Dictionary
	AudioDirector.play_2d(str(S.get("reward_key", "takedown_reward")), float(S.get("reward_db", -6.0)), 0.0)


func _cfg() -> Dictionary:
	var c: Dictionary = (Takedowns.sec("hud") as Dictionary).duplicate()
	var fx: Dictionary = GLData.table("takedown_fx")
	c.merge(fx.get("meter", {}) as Dictionary, true)
	c.merge(fx.get("prompt", {}) as Dictionary, true)
	return c


func _local() -> Player:
	if player != null and is_instance_valid(player):
		return player
	var h: Node = get_parent()
	while h != null and not (h is Hud):
		h = h.get_parent()
	if h is Hud and (h as Hud).player != null:
		player = (h as Hud).player
		return player
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.is_local and not p.is_bot:
			player = p
			return p
	return null


## The key the takedown action is bound to, for the prompt ("4"); the melee key's hold when none.
static func key_text() -> String:
	if not InputMap.has_action(&"takedown"):
		return "Hold Melee"
	for e: InputEvent in InputMap.action_get_events(&"takedown"):
		if e is InputEventKey:
			var k: InputEventKey = e as InputEventKey
			var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
			return OS.get_keycode_string(code)
	return "Hold Melee"


## Pure: how strong the meter shows `since` seconds after the last kill (1 while the chain runs, then a fade).
static func meter_alpha(active: bool, window_left: float, since: float, hold_s: float, fade_s: float) -> float:
	if active or window_left > 0.0:
		return 1.0
	if since <= hold_s:
		return 1.0
	return clampf(1.0 - (since - hold_s) / maxf(EPS, fade_s), 0.0, 1.0)


func _process(delta: float) -> void:
	_pop_t = maxf(0.0, _pop_t - delta)
	_reward_t = maxf(0.0, _reward_t - delta)
	_pulse_t += delta
	_mark_t -= delta
	if _mark_t <= 0.0:
		_mark_t = float((_fx().get("highlight", {}) as Dictionary).get("probe_s", 0.1))
		_marks = open_marks(_local(), _target)
	_probe_t -= delta
	if _probe_t <= 0.0:
		_probe_t = PROBE_S
		var p: Player = _local()
		_target = null
		if p != null and bool(GLSettings.values.get("takedown_prompt", true)) and (Takedowns.enabled() or Net.is_client()) and p.is_alive():
			var st: Takedowns.State = Takedowns.state(p)
			if not st.active and st.cooldown_left <= 0.0:
				_target = Takedowns.target_for(p)
		if _key_text == "":
			_key_text = key_text()
	queue_redraw()


func _draw() -> void:
	var p: Player = _local()
	if p == null or not p.has_meta(Takedowns.META) and _target == null and _marks.is_empty():
		return
	var H: Dictionary = _cfg()
	var font: Font = get_theme_default_font()
	if p.has_meta(Takedowns.META):
		var st: Takedowns.State = Takedowns.state(p)
		var shows: int = int(Takedowns.sec("chain").get("meter_shows_from", 2))
		var n: int = st.chain
		var since: float = (st.clock if st.self_ticked else Takedowns.now_s()) - st.last_kill_clock
		var a: float = meter_alpha(st.active, st.window_left, since, float(H.get("meter_hold_s", 1.4)), float(H.get("meter_fade_s", 0.4)))
		if n <= 0:
			n = _last_chain
		else:
			_last_chain = n
		if n >= shows and a > 0.0:
			var col: Color = Color(str(H.get("meter_color", "#f0e6c8")))
			var acc: Color = Color(str(H.get("meter_accent", "#e8a33c")))
			col.a *= a
			acc.a *= a
			var y: float = size.y * float(H.get("meter_y_frac", 0.62))
			var pop: float = 1.0 + (float(H.get("pop_scale", 1.35)) - 1.0) * (_pop_t / maxf(EPS, float(H.get("pop_s", 0.18))))
			var big: int = int(round(float(H.get("meter_font_px", 30)) * pop))
			var small: int = int(H.get("meter_name_px", 15))
			var txt: String = "x%d" % n
			var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
			draw_string_outline(font, Vector2(size.x * 0.5 - w * 0.5, y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big, 4, Color(0, 0, 0, 0.7 * a))
			draw_string(font, Vector2(size.x * 0.5 - w * 0.5, y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big, acc)
			var nm: String = st.last_name
			if nm != "":
				var w2: float = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
				draw_string_outline(font, Vector2(size.x * 0.5 - w2 * 0.5, y + float(small) + 4.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, small, 3, Color(0, 0, 0, 0.7 * a))
				draw_string(font, Vector2(size.x * 0.5 - w2 * 0.5, y + float(small) + 4.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, small, col)
		elif a <= 0.0:
			_last_chain = 0
		if _reward_t > 0.0 and _reward_text != "":
			var rpx: int = int(H.get("reward_px", 17))
			var ra: float = clampf(_reward_t / maxf(EPS, float(H.get("meter_fade_s", 0.4))), 0.0, 1.0)
			var rc: Color = Color(str(H.get("reward_color", "#ffffff")))
			rc.a *= ra
			var ry: float = size.y * float(H.get("meter_y_frac", 0.62)) - float(H.get("meter_font_px", 30)) - 6.0
			var rw: float = font.get_string_size(_reward_text, HORIZONTAL_ALIGNMENT_LEFT, -1, rpx).x
			draw_string_outline(font, Vector2(size.x * 0.5 - rw * 0.5, ry), _reward_text, HORIZONTAL_ALIGNMENT_LEFT, -1, rpx, 4, Color(0, 0, 0, 0.75 * ra))
			draw_string(font, Vector2(size.x * 0.5 - rw * 0.5, ry), _reward_text, HORIZONTAL_ALIGNMENT_LEFT, -1, rpx, rc)
	var hcam: Camera3D = get_viewport().get_camera_3d()
	if hcam != null and bool(GLSettings.values.get("takedown_prompt", true)):
		var HL: Dictionary = _fx().get("highlight", {}) as Dictionary
		for mz: Zombie in _marks:
			if is_instance_valid(mz) and mz.is_active():
				_draw_diamond(hcam, mz, HL)
		if _target != null and is_instance_valid(_target) and _target.is_active():
			_draw_brackets(hcam, _target, HL)
	if _target != null and is_instance_valid(_target) and _target.is_active():
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam == null:
			return
		var top: Vector3 = _target.global_position + Vector3.UP * float(H.get("prompt_h_m", 1.9))
		if cam.is_position_behind(top):
			return
		var at: Vector2 = cam.unproject_position(top)
		var px: int = int(H.get("prompt_font_px", 15))
		var label: String = "[%s] Takedown" % _key_text
		var sz: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
		var box: Rect2 = Rect2(at - Vector2(sz.x * 0.5 + 6.0, sz.y + 2.0), Vector2(sz.x + 12.0, sz.y + 6.0))
		draw_rect(box, Color(str(H.get("prompt_back", "#000000aa"))))
		draw_string(font, Vector2(box.position.x + 6.0, box.position.y + sz.y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(str(H.get("prompt_color", "#f0e6c8"))))


var _last_chain: int = 0


## T-362: the open bodies to mark (not the key's own target): open to `p` now, within highlight.range_m, in sight
## (Takedowns' own line of sight: never through a wall), nearest first, at most highlight.max_marks. Empty with the
## takedown_prompt setting off, while a move runs, or for a dead player.
static func open_marks(p: Player, skip: Zombie) -> Array[Zombie]:
	var out: Array[Zombie] = []
	if p == null or not is_instance_valid(p) or not bool(GLSettings.values.get("takedown_prompt", true)) or not p.is_alive():
		return out
	if not (Takedowns.enabled() or Net.is_client()) or Takedowns.state(p).active:
		return out
	var HL: Dictionary = (GLData.table("takedown_fx").get("highlight", {}) as Dictionary)
	var range_m: float = float(HL.get("range_m", 6.0))
	var pairs: Array = []
	for o: Variant in Takedowns._director_zombies(p):
		var z: Zombie = (o if is_instance_valid(o) else null) as Zombie
		if z == null or not is_instance_valid(z) or z == skip or Takedowns.open_reason(z, p) == &"":
			continue
		var d: float = z.global_position.distance_to(p.global_position)
		if d > range_m or not Takedowns._sees(p, z):
			continue
		pairs.append([d, z])
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for pr: Array in pairs:
		if out.size() >= int(HL.get("max_marks", 4)):
			break
		out.append(pr[1] as Zombie)
	return out


## The brackets round the key's body: four corners of the box from bracket_h_m on the body, bracket_w_m wide, a light
## line over a dark outline, pulsing in brightness.
func _draw_brackets(cam: Camera3D, z: Zombie, HL: Dictionary) -> void:
	var hh: Array = HL.get("bracket_h_m", [0.9, 1.85]) as Array
	var lo: Vector3 = z.global_position + Vector3.UP * float(hh[0])
	var hi: Vector3 = z.global_position + Vector3.UP * float(hh[1])
	if cam.is_position_behind(lo) or cam.is_position_behind(hi):
		return
	var a: Vector2 = cam.unproject_position(hi)
	var b: Vector2 = cam.unproject_position(lo)
	var hpx: float = absf(b.y - a.y)
	var half_w: float = hpx * float(HL.get("bracket_w_m", 0.62)) / maxf(EPS, float(hh[1]) - float(hh[0])) * 0.5
	var r: Rect2 = Rect2(Vector2(a.x - half_w, a.y), Vector2(half_w * 2.0, hpx))
	var ln: float = minf(r.size.x, r.size.y) * float(HL.get("bracket_len_frac", 0.28))
	var pulse: float = 1.0 - float(HL.get("pulse_amp", 0.22)) * (0.5 + 0.5 * sin(_pulse_t * TAU * float(HL.get("pulse_hz", 1.6))))
	var col: Color = Color(str(HL.get("color", "#fff4d6")))
	col.a *= pulse
	var out: Color = Color(str(HL.get("outline", "#000000c0")))
	for pass_i: int in 2:
		var c: Color = out if pass_i == 0 else col
		var w: float = float(HL.get("outline_px", 4.0)) if pass_i == 0 else float(HL.get("line_px", 2.0))
		for corner: Vector2 in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
			var sx: float = 1.0 if corner.x <= r.position.x + EPS else -1.0
			var sy: float = 1.0 if corner.y <= r.position.y + EPS else -1.0
			draw_line(corner, corner + Vector2(ln * sx, 0.0), c, w)
			draw_line(corner, corner + Vector2(0.0, ln * sy), c, w)


## A target crossing the camera plane can project far enough away for
## neighbouring corners to collapse to the same screen coordinate.
static func diamond_visible(c: Vector2, radius: float, viewport: Rect2) -> bool:
	return c.is_finite() and is_finite(radius) and radius > 0.0 and viewport.grow(radius).has_point(c)


## The small diamond over another open body.
func _draw_diamond(cam: Camera3D, z: Zombie, HL: Dictionary) -> void:
	var top: Vector3 = z.global_position + Vector3.UP * float(HL.get("diamond_h_m", 1.95))
	if cam.is_position_behind(top):
		return
	var c: Vector2 = cam.unproject_position(top)
	var s: float = float(HL.get("diamond_px", 7.0))
	var o: float = float(HL.get("outline_px", 4.0)) * 0.5
	if s <= 0.0 or not diamond_visible(c, s + o, get_viewport_rect()):
		return
	var pts: PackedVector2Array = PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)])
	var big: PackedVector2Array = PackedVector2Array([c + Vector2(0, -s - o), c + Vector2(s + o, 0), c + Vector2(0, s + o), c + Vector2(-s - o, 0)])
	draw_colored_polygon(big, Color(str(HL.get("outline", "#000000c0"))))
	draw_colored_polygon(pts, Color(str(HL.get("color", "#fff4d6"))))
