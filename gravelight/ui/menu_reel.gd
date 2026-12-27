class_name MenuReel
extends Control
## T-583 (the owner: "the background video and clips are old, make one similar to Black Ops 1 zombies, have videos
## of the rockets, the boss zombies"): what plays behind the main menu. A reel of short silent clips in the look of
## a 1940s newsreel (assets/video/menu/reel_NN.ogv: the rockets, the bosses, the dead at the Inn), one after another
## in a shuffled order with a cross-fade, under a film layer drawn here (grain, flicker, a wandering scratch).
## It takes the place of the live 3D scene (MenuScene) wherever it can play: a desktop build with a window and the
## clips on disk, so the menu also opens without building that scene. A browser build, a headless run, a checkout
## without the folder, or "show": false in data/gravelight/menu_reel.json keeps the live scene.
## The clips are Ogg Theora with every frame a keyframe (LoadingClips says why), 1280 x 720, 24 fps, no sound.
## The flicker follows the Camera Sway comfort setting like the menu's dread (DreadFx.picture_k).

const DIR: String = "res://assets/video/menu/"
const CFG: String = "res://data/gravelight/menu_reel.json"
const EXT: String = "ogv"
const PROBE_MAX: int = 24

## Tools and tests: no reel at all, or another folder.
static var disabled: bool = false
static var dir_override: String = ""
static var _cfg: Dictionary = {}

var files: PackedStringArray = []
var order: Array[int] = []
## Tools: the place in `order` of the clip that plays now, and how many clips have started.
var at: int = -1
var started: int = 0
var _players: Array[VideoStreamPlayer] = []
var _front: int = 0
var _clip_t: float = 0.0
var _clip_s: float = 6.0
var _fade_s: float = 0.8
var _film: ColorRect = null
var _t: float = 0.0
static var _shader: Shader = null


static func cfg() -> Dictionary:
	if _cfg.is_empty() and FileAccess.file_exists(CFG):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG))
		if d is Dictionary:
			_cfg = d
	return _cfg


static func clip_dir() -> String:
	return dir_override if dir_override != "" else DIR


## The reel's clips, sorted by name ([] when the folder is missing or empty).
static func clips() -> PackedStringArray:
	var dir: String = clip_dir()
	var names: PackedStringArray = []
	var da: DirAccess = DirAccess.open(dir)
	if da != null:
		names = da.get_files()
	var out: PackedStringArray = LoadingClips.filter_clips(names, dir)
	if out.is_empty():   # an exported pack: the files load by name even where the folder does not list
		for i: int in range(1, PROBE_MAX + 1):
			var p: String = dir.path_join("reel_%02d.%s" % [i, EXT])
			if FileAccess.file_exists(p):
				out.append(p)
	return out


## Does the reel play behind the menu (pure)? Not in a browser, not without a window, not when switched off, not
## without clips.
static func wanted(show: bool, is_web: bool, is_headless: bool, off: bool, count: int) -> bool:
	return show and not is_web and not is_headless and not off and count > 0


static func want() -> bool:
	return wanted(bool(cfg().get("show", true)), OS.has_feature("web"), DisplayServer.get_name() == "headless", disabled, clips().size())


## The order `count` clips play in (pure): every clip once, shuffled by `roll`, never opening on `avoid` (the clip
## the last pass ended on) when there is another.
static func shuffled(count: int, roll: int, avoid: int = -1) -> Array[int]:
	var out: Array[int] = []
	for i: int in count:
		out.append(i)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = roll
	for i: int in range(count - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var keep: int = out[i]
		out[i] = out[j]
		out[j] = keep
	if count > 1 and out[0] == avoid:
		out.append(out.pop_front())
	return out


## Where a `picture` sits so that it covers `view` with its shape kept (pure): centred, cut at the long sides.
static func cover(view: Vector2, picture: Vector2) -> Rect2:
	if picture.x <= 0.0 or picture.y <= 0.0:
		return Rect2(Vector2.ZERO, view)
	var k: float = maxf(view.x / picture.x, view.y / picture.y)
	var s: Vector2 = picture * k
	return Rect2((view - s) * 0.5, s)


static func film_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = """
shader_type canvas_item;
uniform float t = 0.0;
uniform float grain = 0.12;
uniform float flicker = 0.07;
uniform float scratch = 0.3;
uniform float amount = 1.0;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	float frame = floor(t * 18.0);
	// grain: one speck to a 2 px cell, new on every film frame
	float g = hash(floor(FRAGCOORD.xy * 0.5) + vec2(frame * 37.0, frame * 11.0));
	float ga = grain * abs(g - 0.5) * 2.0;
	vec3 gc = vec3(step(0.5, g));
	// the lamp: the whole frame a little lighter or darker from one film frame to the next
	float f = flicker * amount * (hash(vec2(frame, 1.0)) - 0.5) * 2.0;
	// a scratch that stands for a third of a second, then is somewhere else or gone
	float span = floor(t * 3.0);
	float sx = hash(vec2(span, 3.0));
	float on = step(0.7, hash(vec2(span, 9.0)));
	float line = on * smoothstep(0.0012, 0.0, abs(UV.x - sx)) * step(0.25, hash(vec2(floor(UV.y * 36.0), frame)));
	float la = clamp(line * scratch + max(f, 0.0), 0.0, 1.0);
	float da = clamp(max(-f, 0.0), 0.0, 1.0);
	// dark veil, then grain, then light, as one layer
	float a1 = da + ga * (1.0 - da);
	vec3 c1 = (gc * ga) / max(a1, 0.0001);
	float a2 = la + a1 * (1.0 - la);
	vec3 c2 = (vec3(1.0) * la + c1 * a1 * (1.0 - la)) / max(a2, 0.0001);
	COLOR = vec4(c2, a2);
}
"""
	return _shader


func _ready() -> void:
	name = "MenuReel"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d: Dictionary = cfg()
	_clip_s = float(d.get("clip_s", 6.0))
	_fade_s = clampf(float(d.get("fade_s", 0.8)), 0.05, 3.0)
	var black: ColorRect = ColorRect.new()
	black.name = "Black"
	black.color = Color.BLACK
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	for i: int in 2:
		var v: VideoStreamPlayer = VideoStreamPlayer.new()
		v.name = "Clip%d" % i
		v.expand = true
		v.volume_db = -80.0
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.modulate.a = 0.0
		v.finished.connect(_on_finished.bind(i))
		add_child(v)
		_players.append(v)
	var veil: ColorRect = ColorRect.new()   # the footage a little under the menu's own light
	veil.name = "Veil"
	veil.color = Color(0.0, 0.0, 0.0, clampf(float(d.get("dim", 0.1)), 0.0, 0.9))
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)
	_film = ColorRect.new()
	_film.name = "Film"
	_film.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_film.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = film_shader()
	m.set_shader_parameter("grain", float(d.get("grain", 0.12)))
	m.set_shader_parameter("flicker", float(d.get("flicker", 0.07)))
	m.set_shader_parameter("scratch", float(d.get("scratch", 0.3)))
	_film.material = m
	add_child(_film)
	resized.connect(_fit)
	files = clips()
	_next()


## The clip after this one starts on the other player and fades in over it.
func _next() -> void:
	if files.is_empty():
		return
	for _try: int in files.size():   # a file that will not open is passed over
		at += 1
		if at >= order.size():
			order = shuffled(files.size(), randi(), order[order.size() - 1] if not order.is_empty() else -1)
			at = 0
		var s: VideoStream = LoadingClips.open(files[order[at]])
		if s == null:
			continue
		_front = 1 - _front
		var v: VideoStreamPlayer = _players[_front]
		v.stream = s
		v.play()
		move_child(v, 2)   # over the other clip, under the veil and the film
		_clip_t = 0.0
		started += 1
		_fit()
		return


func _on_finished(i: int) -> void:
	if i == _front:
		_next()


func _fit() -> void:
	for v: VideoStreamPlayer in _players:
		var tex: Texture2D = v.get_video_texture()
		var pic: Vector2 = Vector2(tex.get_size()) if tex != null and tex.get_width() > 1 else Vector2(16.0, 9.0)
		var r: Rect2 = cover(size, pic)
		v.position = r.position
		v.size = r.size


func _process(delta: float) -> void:
	_t += delta
	(_film.material as ShaderMaterial).set_shader_parameter("t", _t)
	(_film.material as ShaderMaterial).set_shader_parameter("amount", DreadFx.picture_k())
	if started == 0:
		return
	_clip_t += delta
	var step: float = delta / _fade_s
	var front: VideoStreamPlayer = _players[_front]
	var back: VideoStreamPlayer = _players[1 - _front]
	front.modulate.a = move_toward(front.modulate.a, 1.0, step)
	if front.modulate.a >= 1.0 and back.modulate.a > 0.0:
		back.modulate.a = 0.0
		back.stop()
	var length: float = front.get_stream_length()
	if length < 1.0:
		length = _clip_s
	if _clip_t >= length - _fade_s and files.size() > 1:
		_next()
