class_name LoadingScreen
extends Control
## Shown while a map loads (UPDATE 09 section 7, DECISIONS T-144): the map's preview art full screen under a dark
## grade, its act and name, the date line, one lore line for the map and one tip (data/gravelight/tips.json), and a
## thin violet bar with the loader's progress. `LoadingScreen.go(tree, scene)` swaps to this screen and loads the
## map on a thread (ResourceLoader.load_threaded_request); MapPacks.ensure (the web build's pack fetcher, contract C4,
## T-139) runs first, its progress on the same bar (desktop: it returns at once). The screen stays at least MIN_SHOW_S so it can be read.
## Opened with no pending load (shots, tests) it just shows `demo_map`.
## T-267: a Solo / Co-op load (not the Campaign, not a curtain, not the browser) plays one clip from
## assets/video/loading/*.ogv behind the text (LoadingClips: muted, looping, covering the screen, over the map's art
## and under the dark grade); the match then starts when the map has loaded AND the clip has played through once (LoadingClips.min_show_s),
## through a short fade to black. Accept (Enter / pad A) skips the rest of that minimum once the map is in. With no
## clip file the screen is exactly what it was: no video node, MIN_SHOW_S, a straight cut.
## T-580 (the owner: "build the maps behind loading screen"): the card no longer leaves before the map is built. Its
## parts sit on a layer of their own (LAYER, above the map's HUD); when the map has loaded the card gives up the
## scene's place, stays in the tree, and the map is built under it while the clip goes on playing: the build's steps
## call LoadPump.tick(), which draws a frame of this card between them (`pump`). The build starts early by the time it
## took last time on this machine (LoadingClips.may_build), so the card lifts about when the clip has played through, not a
## whole build later. The map lifts the card itself once it has drawn its first frames (MapRoot._cover_arrival, `lift`).
## T-581 (the owner: "a comic book like loading screen where the player can click through"): a real load of a map
## that has a comic (LoadingComic) shows its pages in place of the clip: the map's name and the bar sit in the strip
## under the panel, the build starts as soon as the map is in, and the pages go on turning while it is built.

const SCENE: String = "res://gravelight/ui/loading_screen.tscn"
const TIPS_JSON: String = "res://data/gravelight/tips.json"
const MIN_SHOW_S: float = 1.2
## T-580: the card's own canvas layer during a real load (MapRoot's arrival cover is 110, the HUD below that), and
## the share of the bar the loader's progress fills (the build fills the rest).
const LAYER: int = 120
const LOADED_AT: float = 0.25
## The bar's fill is cut by a shader value, which the renderer takes at once: a Control's size or scale waits for a redraw.
const FILL_SHADER: String = "shader_type canvas_item;\nuniform float fill = 0.0;\nvoid fragment() {\n\tCOLOR.a *= step(UV.x, fill);\n}\n"

## T-580: the card has gone (after its fade to black).
signal lifted

static var pending: Dictionary = {}
static var _tips: Dictionary = {}

var demo_map: String = "map00_crossroads"
var map_id: String = ""
var scene_path: String = ""
var tip: String = ""
var lore: String = ""
var progress: float = 0.0
## T-267: how long the screen had been up when the map was in and it left (the smoke's load-time measure), and when
## the loader first reported the map loaded.
var load_s: float = -1.0
var loaded_at_s: float = -1.0
## The last load that finished: {map, loaded_at, left_at, clip} (smoke_match_start reads it after the screen is gone).
static var last: Dictionary = {}
var _t: float = 0.0
var _requested: bool = false
var _done: bool = false
var _bar: ProgressBar
var _status: Label
## T-267: the clip (null = the plain screen), its path, the frame that fades it in and the black it leaves through.
var video: VideoStreamPlayer = null
var clip_path: String = ""
var _video_box: Control = null
var _video_lit: bool = false
var _skip_min: bool = false
var _clip_s: float = 0.0   # the clip's length once the stream reports it
var _leaving: bool = false
## T-580: where the card's parts hang (this node, or the box on the card's own layer in a real load), the bar's fill
## (a scaled rect: it moves in a frame the card draws by itself, where a ProgressBar's redraw waits), the map built
## under the card and the times of that build.
var _card: Control = null
var _fill: ColorRect = null
var _handed: bool = false
var _map: Node = null
var _build_from_us: int = 0
var _built_us: int = 0
var _built_frames: int = 0
var _expect_s: float = 0.0
var _lifting: bool = false
var _lifted: bool = false
## T-580: the map's scene once it has loaded, the scenes it mounts (asked for on a thread after it) and what the card
## holds for the renderer's first use.
var _ps: PackedScene = null
var _mounts: PackedStringArray = []
var _mounts_asked: bool = false
var _mounts_in: PackedStringArray = []   # (those already taken from the loader: asking it about one again is an error)
var _held: Array = []
var _eye: SubViewport = null
## T-580: the card's layer and the size its parts were laid out at when the build began (see `_hold_in_place`).
var _layer: CanvasLayer = null
var _laid: Vector2 = Vector2.ZERO
## T-581: the map's comic (null: the clip, or the plain card), and whether the card's line was given to it (a
## transition's line, T-157: it is shown with a comic too; a map's own lore line is not, the comic tells that).
var comic: LoadingComic = null
var _line_given: bool = false


## Swap to the loading screen and load `scene_path` behind it (map_id from MapCards when not given).
static func go(tree: SceneTree, scene: String, id: String = "", lore_override: String = "") -> void:
	if scene == "":
		return
	pending = {"scene": scene, "map_id": id if id != "" else MapCards.id_for_scene(scene), "lore": lore_override}
	tree.change_scene_to_file(SCENE)


## U10 §3 (T-157): the line for a transition (tips.json transition_lines "<from prefix>><to prefix>", e.g.
## "map04b>map04c" for the Kranich's crash), "" when it has none (the map's own lore line then).
## `by` = how they went when a pair of maps has more than one way (T-622: "<from>><to>@gate", the Moon Gate).
static func transition_line(from_id: String, to_id: String, by: String = "") -> String:
	if from_id == "" or to_id == "":
		return ""
	var key: String = "%s>%s" % [from_id.get_slice("_", 0), to_id.get_slice("_", 0)]
	var all: Dictionary = cfg().get("transition_lines", {})
	var l: Array = all.get("%s@%s" % [key, by], all.get(key, [])) as Array
	return str(l[randi() % l.size()]) if not l.is_empty() else ""


static func cfg() -> Dictionary:
	if _tips.is_empty():
		_tips = GLData.load_json(TIPS_JSON)
	return _tips


static func tips() -> Array:
	return cfg().get("tips", []) as Array


## One tip; `pick` < 0 = random.
static func pick_tip(pick: int = -1) -> String:
	var t: Array = tips()
	if t.is_empty():
		return ""
	return str(t[posmod(pick, t.size()) if pick >= 0 else randi() % t.size()])


static func lore_lines(id: String) -> Array:
	return (cfg().get("lore_lines", {}) as Dictionary).get(id, []) as Array


static func lore_line(id: String, pick: int = -1) -> String:
	var l: Array = lore_lines(id)
	if l.is_empty():
		return ""
	return str(l[posmod(pick, l.size()) if pick >= 0 else randi() % l.size()])


func _ready() -> void:
	if get_parent() is Control:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:   # the scene root, or under a CanvasLayer / a plain Node (tools, tests): sized to the viewport
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		get_viewport().size_changed.connect(_fit)
		_fit()
	MenuKit.apply_theme(self)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var lore_override: String = ""
	if not pending.is_empty():
		scene_path = str(pending.get("scene", ""))
		map_id = str(pending.get("map_id", ""))
		lore_override = str(pending.get("lore", ""))
		pending = {}
	if map_id == "":
		map_id = demo_map
	_card = self
	if scene_path != "" and curtain_s <= 0.0 and get_parent() == get_tree().root:
		# T-580: a real load. The map is built under this card, so its parts go on a layer above the map's HUD
		var layer: CanvasLayer = CanvasLayer.new()
		layer.name = "Card"
		layer.layer = LAYER
		add_child(layer)
		_layer = layer
		_card = Control.new()
		_card.name = "Box"
		_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_card)
		_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		MenuKit.apply_theme(_card)
		_expect_s = LoadPump.expected_s(scene_path)
		_open_eye()
	tip = pick_tip()
	_line_given = lore_override != ""
	lore = lore_override if lore_override != "" else lore_line(lore_key if lore_key != "" else MapCards.district_of(map_id))   # T-558: a joined start reads its district's lines
	_build()
	if curtain_s > 0.0:
		_curtain_run()
	elif scene_path != "":
		_begin.call_deferred()


# ---- UPDATE 10 (T-158): transitions as events ----
# preload_scene: an exfil cutscene starts the next act loading on a thread while it plays (ExfilPoint), so the card
# that follows only waits for what is left; `_begin` reuses that request instead of asking again.
# curtain: the same card dropped over a scene as a curtain (the endings: the act's art, its name, a lore line keyed
# `lore_key`, `status` in place of the bar) for `curtain_s` seconds, then it lifts and frees itself.

static var preloaded: String = ""

var lore_key: String = ""
var curtain_s: float = 0.0
var curtain_status: String = ""


## Starts loading `path` on a thread now (an exfil cutscene's start). Safe to call twice.
static func preload_scene(path: String) -> bool:
	if path == "" or preloaded == path or not ResourceLoader.exists(path):
		return preloaded == path
	# Sub-threads off: with them on the engine raced on the big maps ("Parameter t is null" in test_transitions).
	if ResourceLoader.load_threaded_request(path, "PackedScene", false) != OK:
		return false
	preloaded = path
	return true


## Drops the card for `id` over `parent` as a curtain (CanvasLayer `layer`) for `seconds`, lore from `lore_key`.
static func curtain(parent: Node, id: String, lore_key_: String, seconds: float, status: String = "", layer: int = 40) -> CanvasLayer:
	var cl: CanvasLayer = CanvasLayer.new()
	cl.layer = layer
	cl.name = "Curtain"
	parent.add_child(cl)
	var ls: LoadingScreen = (load(SCENE) as PackedScene).instantiate() as LoadingScreen
	ls.map_id = id
	ls.lore_key = lore_key_
	ls.curtain_s = maxf(0.2, seconds)
	ls.curtain_status = status
	cl.add_child(ls)
	return cl


func _curtain_run() -> void:
	_done = true
	if _status != null:
		_status.text = curtain_status
	if _bar != null:
		_bar.visible = false
	modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, minf(0.8, curtain_s * 0.25))
	tw.tween_interval(curtain_s)
	tw.tween_property(self, "modulate:a", 0.0, 1.2)
	tw.tween_callback(func() -> void:
		var p: Node = get_parent()
		if p is CanvasLayer:
			p.queue_free()
		else:
			queue_free())


func _fit() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size


func _build() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.01, 0.012, 0.02)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.add_child(bg)
	var art: TextureRect = TextureRect.new()
	art.name = "Art"
	art.texture = MapCards.preview(map_id)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.modulate = Color(0.78, 0.78, 0.82)
	_card.add_child(art)
	if _card != self and LoadingComic.wanted(MapCards.district_of(map_id), curtain_s > 0.0):
		comic = LoadingComic.make(MapCards.district_of(map_id))
	if comic != null:
		_build_comic(art)
		return
	_build_video()
	var g: Gradient = Gradient.new()
	g.set_color(0, Color(0.0, 0.0, 0.02, 0.15))
	g.set_color(1, Color(0.0, 0.0, 0.02, 0.92))
	var gt: GradientTexture2D = GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.0, 0.35)
	gt.fill_to = Vector2(0.0, 1.0)
	var grade: TextureRect = TextureRect.new()
	grade.texture = gt
	grade.stretch_mode = TextureRect.STRETCH_SCALE
	grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.add_child(grade)
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 96 if side in ["left", "right"] else 72)
	_card.add_child(margin)
	var col: VBoxContainer = VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)
	var r: Dictionary = MapCards.row(map_id)
	var kick: Label = MenuKit.label(str(r.get("kicker", Game.GAME_MODE_NAME)), 22, MenuKit.VIOLET.lightened(0.2))
	kick.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 6))
	col.add_child(kick)
	var title: Label = MenuKit.text("display", str(r.get("name", map_id)).to_upper(), MenuKit.PAPER, "stamp")
	title.name = "MapName"
	col.add_child(title)
	col.add_child(MenuKit.label(str(r.get("date", "")), 24, MenuKit.DIM.lightened(0.15)))
	if lore != "":
		var lo: Label = MenuKit.para(lore, 24, MenuKit.PAPER.darkened(0.08))
		lo.name = "Lore"
		lo.custom_minimum_size = Vector2(1100, 0)
		lo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(lo)
	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	col.add_child(gap)
	var tip_row: HBoxContainer = HBoxContainer.new()
	tip_row.add_theme_constant_override("separation", 18)
	col.add_child(tip_row)
	tip_row.add_child(MenuKit.rule(52.0))
	var tip_col: VBoxContainer = VBoxContainer.new()
	tip_row.add_child(tip_col)
	var tl: Label = MenuKit.label("TIP", 18, MenuKit.VIOLET.lightened(0.2))
	tl.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 5))
	tip_col.add_child(tl)
	var tp: Label = MenuKit.para(tip, 22, MenuKit.PAPER.darkened(0.1))
	tp.name = "Tip"
	tp.custom_minimum_size = Vector2(1100, 0)
	tip_col.add_child(tp)
	col.add_child(_bar_row(900.0))


## The status word and the bar. In a real load the bar's fill is a rect cut by a shader value (FILL_SHADER).
func _bar_row(width: float) -> HBoxContainer:
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 20)
	_status = MenuKit.label("LOADING", 20, MenuKit.DIM)
	_status.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 4))
	_status.custom_minimum_size = Vector2(180, 0)
	foot.add_child(_status)
	_bar = MenuKit.bar(0.0, width, MenuKit.VIOLET)
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.custom_minimum_size = Vector2(width, 4)
	foot.add_child(_bar)
	if _card != self:
		_fill = ColorRect.new()
		_fill.name = "Fill"
		_fill.color = MenuKit.VIOLET
		_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cut: Shader = Shader.new()
		cut.code = FILL_SHADER
		var fm: ShaderMaterial = ShaderMaterial.new()
		fm.shader = cut
		_fill.material = fm
		_bar.add_child(_fill)
		_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return foot


## T-581: the card with a comic. The map's picture goes dark behind the pages; the map's name and the bar sit in
## the strip under the panel. No clip plays: the comic is what the wait shows.
func _build_comic(art: TextureRect) -> void:
	art.modulate = Color(0.16, 0.16, 0.2)
	_card.add_child(comic)
	var r: Dictionary = MapCards.row(map_id)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	comic.foot.add_child(head)
	var title: Label = MenuKit.label(str(r.get("name", map_id)).to_upper(), 30, MenuKit.PAPER, true)
	title.name = "MapName"
	head.add_child(title)
	var kick: Label = MenuKit.label(str(r.get("kicker", Game.GAME_MODE_NAME)), 16, MenuKit.VIOLET.lightened(0.2))
	kick.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 5))
	kick.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(kick)
	if _line_given and lore != "":
		var lo: Label = MenuKit.label(lore, 18, MenuKit.PAPER.darkened(0.1))
		lo.name = "Lore"
		lo.add_theme_font_override("font", MenuKit.body_font())
		lo.clip_text = true
		lo.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lo.custom_minimum_size = Vector2(980, 0)
		comic.foot.add_child(lo)
	comic.foot.add_child(_bar_row(560.0))


## T-267: the clip, when one is wanted and found: full screen (cover), over the art and under the grade and the text.
func _build_video() -> void:
	clip_path = LoadingClips.choose(Campaign.active, MapCards.district_of(map_id), curtain_s > 0.0)   # T-558: a joined start plays its district's clips
	var stream: VideoStream = LoadingClips.open(clip_path)
	if stream == null:
		clip_path = ""
		return
	_video_box = Control.new()
	_video_box.name = "Video"
	_video_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_video_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video_box.clip_contents = true
	_video_box.modulate = Color(0.86, 0.86, 0.9, 0.0)
	_card.add_child(_video_box)
	var cover: AspectRatioContainer = AspectRatioContainer.new()
	cover.name = "Cover"
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.stretch_mode = AspectRatioContainer.STRETCH_COVER
	cover.ratio = 16.0 / 9.0
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video_box.add_child(cover)
	video = VideoStreamPlayer.new()
	video.name = "Clip"
	video.stream = stream
	video.expand = true
	video.loop = true
	video.volume_db = -80.0   # silent: the menu's music has ended and the map brings its own
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(video)
	video.finished.connect(func() -> void:   # a stream that does not loop by itself
		if is_instance_valid(video) and not _leaving:
			video.play())
	video.play()
	print("[loading] clip %s" % clip_path.get_file())


## The clip fades in once it has a picture (its real aspect is known then), so a slow first frame is never a black
## flash over the art.
func _tick_video() -> void:
	if video == null or _video_lit:
		return
	var tex: Texture2D = video.get_video_texture()
	if not video.is_playing() or tex == null or tex.get_width() <= 0 or video.stream_position <= 0.0:
		return
	_video_lit = true
	(video.get_parent() as AspectRatioContainer).ratio = float(tex.get_width()) / float(maxi(1, tex.get_height()))
	create_tween().tween_property(_video_box, "modulate:a", 1.0, MenuMotion.duration(LoadingClips.FADE_IN_S, false))


## The match starts. T-580: in a real load the map is built under this card (`_hand_over`). A card with no layer
## of its own (a tool's) swaps as it always did: straight away without a clip, through a short fade to black with one.
func _leave(ps: PackedScene) -> void:
	if _leaving:
		return
	_leaving = true
	if _card != self and ps != null:
		_hand_over(ps)
		return
	if video == null:
		get_tree().change_scene_to_packed.call_deferred(ps)
		return
	var tw: Tween = _to_black()
	tw.tween_callback(func() -> void:
		if is_instance_valid(video):
			video.stop()
		get_tree().change_scene_to_packed(ps))


func _to_black() -> Tween:
	var black: ColorRect = ColorRect.new()
	black.name = "FadeOut"
	black.color = Color(0, 0, 0, 1)
	black.modulate.a = 0.0
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(black)
	var tw: Tween = create_tween()
	tw.tween_property(black, "modulate:a", 1.0, LoadingClips.FADE_OUT_S)
	return tw


## T-580: the map takes the scene's place and is built under this card. The card stays in the tree (it is no longer
## the scene), LoadPump draws its frames between the build's steps, and `_under_way` follows the map from there.
func _hand_over(ps: PackedScene) -> void:
	var tree: SceneTree = get_tree()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_from_us = Time.get_ticks_usec()
	# The map changes how the window's content is fitted in the middle of its build (GLSettings.apply_aspect: on a
	# wide screen the canvas grows sideways), and the card's parts are only laid out and redrawn in a frame of the
	# game. So the box keeps the size it has now, and is held in the middle of what the window shows until it lifts.
	_laid = _card.size
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.position = Vector2.ZERO
	_card.size = _laid
	LoadPump.begin(self)
	LoadPump.input_ms = int(LoadingComic.cfg().get("input_ms", 80)) if comic != null else 0
	if tree.current_scene == self:
		tree.current_scene = null   # so the scene change frees nothing: the card goes when the map lifts it
	if tree.change_scene_to_packed(ps) != OK:   # (the map enters the tree at the end of this frame)
		LoadPump.end(self)
		push_warning("LoadingScreen: %s could not be built under the card, loading it directly" % scene_path)
		tree.current_scene = self
		tree.change_scene_to_file(scene_path)
		return
	LoadPump.tick(&"instantiate")
	_handed = true


## T-580: the card's eye (LoadPump has the reason): a camera that sees half a metre of nothing, far under the map, in a
## viewport of a few pixels with no lamp shadows and a plain environment. It goes with the card.
func _open_eye() -> void:
	if DisplayServer.get_name() == "headless" or _eye != null:
		return
	var d: Dictionary = LoadPump.cfg()
	var sv: SubViewport = SubViewport.new()
	_eye = sv
	sv.name = "Eye"
	sv.size = Vector2i.ONE * int(d.get("eye_px", 16))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.positional_shadow_atlas_size = 0
	add_child(sv)
	var eye: Camera3D = Camera3D.new()
	eye.near = 0.05
	eye.far = maxf(0.1, float(d.get("eye_reach_m", 0.5)))
	var plain: Environment = Environment.new()
	plain.background_mode = Environment.BG_COLOR
	eye.environment = plain
	sv.add_child(eye)
	var at: Array = d.get("eye_at", [0, -5000, 0])
	eye.position = Vector3(float(at[0]), float(at[1]), float(at[2]))
	eye.make_current()


## T-580: what the renderer is slow to take the first time is handed to it now, while the card's clip is still
## fading in, not in the middle of the map's build: one modelled person (PeopleBodies.first_use). Held out of the
## tree until the card goes.
func _first_uses() -> void:
	if _eye == null:
		return
	var body: Node3D = PeopleBodies.first_use()
	if body != null:
		_held.append(body)


func _let_go() -> void:
	for n: Variant in _held:
		if n is Node and is_instance_valid(n) and not (n as Node).is_inside_tree():
			(n as Node).free()
	_held.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_let_go()


## A frame of the card drawn in the middle of the build (LoadPump): the clip moves on by the real time that has
## passed, and the bar. No tween, timer or redraw runs here, so only what the renderer takes at once is touched.
func pump(step_s: float) -> void:
	_hold_in_place()
	if video != null and is_instance_valid(video) and video.is_inside_tree():
		# the player moves a clip on by the game's frame time, which stands still here: its speed is set so that this
		# one step is the time that has really passed (after a long gap the clip goes on from where it was: no jump)
		var each: float = video.get_process_delta_time()
		var passed: float = minf(step_s, float(LoadPump.cfg().get("clip_skip_ms", 250.0)) * 0.001)
		video.speed_scale = passed / each if each > 0.00001 else 1.0
		video.notification(NOTIFICATION_INTERNAL_PROCESS)
		video.speed_scale = 1.0
		if _video_box.modulate.a < 1.0:   # the fade-in's tween stands still in these frames
			var tex: Texture2D = video.get_video_texture()
			if tex != null and tex.get_width() > 0 and video.stream_position > 0.0:
				_video_lit = true
				_video_box.modulate.a = 1.0
	if comic != null and is_instance_valid(comic):
		comic.step(step_s)
	_show_progress()


func _hold_in_place() -> void:
	if _layer != null and _laid != Vector2.ZERO:
		_layer.offset = ((get_tree().root.get_visible_rect().size - _laid) * 0.5).floor()


## The bar: the loader's progress up to `LOADED_AT`, then the build's, by the time it took last time on this machine.
func _show_progress() -> void:
	if _fill == null:
		return
	var f: float = progress * LOADED_AT
	if _build_from_us > 0:
		var built_s: float = float(Time.get_ticks_usec() - _build_from_us) * 0.000001
		var whole: float = _expect_s / maxf(0.1, float(LoadPump.cfg().get("expect_share", 0.9))) if _expect_s > 0.0 else 0.0
		# a build not seen before on this machine creeps towards the end instead of claiming a share of it
		var share: float = minf(built_s / whole, 1.0) if whole > 0.0 else 1.0 - 1.0 / (1.0 + built_s / 12.0)
		f = LOADED_AT + (1.0 - LOADED_AT) * (1.0 if _built_us > 0 else minf(share, 0.985))
	_set_fill(f)


func _set_fill(f: float) -> void:
	if _fill != null:
		(_fill.material as ShaderMaterial).set_shader_parameter(&"fill", clampf(f, 0.0, 1.0))


## T-580: every frame once the map has the scene's place. The map lifts the card itself when it has drawn its first
## frames (MapRoot._cover_arrival); a map with no cover (headless), one that is gone again, or one that never asks,
## is not waited for.
func _under_way() -> void:
	var tree: SceneTree = get_tree()
	if _built_us == 0:
		_map = tree.current_scene
		_built_us = Time.get_ticks_usec()
		var s: float = float(_built_us - _build_from_us) * 0.000001
		last["built_s"] = s
		print("[loading] %s built under the card in %.2f s (%d frames drawn, longest gap %d ms at %s)" % [map_id, s,
			int(LoadPump.stats.get("frames", 0)), int(LoadPump.stats.get("longest_us", 0)) / 1000, str(LoadPump.stats.get("longest_at", ""))])
	_built_frames += 1
	_hold_in_place()
	_show_progress()
	if _lifting:
		return
	var waited_s: float = float(Time.get_ticks_usec() - _built_us) * 0.000001
	if not is_instance_valid(_map) or tree.current_scene != _map:
		_drop()
	elif (not _map.has_node(^"ArrivalFade") and _built_frames > 2) or waited_s > float(LoadPump.cfg().get("lift_timeout_s", 12.0)):
		lift()


## The card goes: through a short fade to black when it played a clip, then it frees itself. MapRoot awaits this under
## its own black cover, which it then fades out.
func lift() -> void:
	if _lifted:
		return
	if _lifting:
		await lifted
		return
	_lifting = true
	if (video != null or comic != null) and is_inside_tree():
		var tw: Tween = _to_black()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_ignore_time_scale(true)
		await tw.finished
	_drop()


func _drop() -> void:
	if _lifted:
		return
	_lifted = true
	_lifting = true
	LoadPump.end(self)
	if _build_from_us > 0 and _built_us > 0 and (video != null or comic != null) and not _skip_min:
		LoadPump.remember(scene_path, float(Time.get_ticks_usec() - _build_from_us) * 0.000001)
	last["lifted_at"] = _t
	if comic != null and is_instance_valid(comic):
		last["comic_page"] = comic.page
		last["comic_turns"] = comic.turns
	_let_go()
	if is_instance_valid(video):
		video.stop()
	lifted.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if video != null and event.is_action_pressed(&"ui_accept"):
		_skip_min = true   # the player cuts the clip short; the match still waits for the map


func _begin() -> void:
	# T-139 (contract C4): the browser build fetches the map's packs first; its progress drives this bar
	if MapPacks.pending():
		_status.text = "FETCHING"
		MapPacks.progress.connect(_on_pack_progress)
	var ok: bool = await MapPacks.ensure(scene_path)
	if MapPacks.progress.is_connected(_on_pack_progress):
		MapPacks.progress.disconnect(_on_pack_progress)
	if not ok:
		_status.text = "THE MAP COULD NOT BE FETCHED"
		_done = true
		await get_tree().create_timer(3.0).timeout
		if is_inside_tree():
			get_tree().change_scene_to_file("res://gravelight/ui/main_menu.tscn")
		return
	if not is_inside_tree():
		return
	# T-158 / T-157: the exfil cutscene already started this load (LoadingScreen.preload_scene, via Campaign.preload_next)
	if preloaded == scene_path or Campaign.preloading == scene_path:
		preloaded = ""
		Campaign.preloading = ""
		_status.text = "LOADING"
		_requested = true
		return
	var err: int = ResourceLoader.load_threaded_request(scene_path, "PackedScene", false)
	if err != OK:
		push_warning("LoadingScreen: threaded load refused (%d), loading %s directly" % [err, scene_path])
		_done = true
		get_tree().change_scene_to_file(scene_path)
		return
	_status.text = "LOADING"
	_requested = true
	if _card != self:
		for path: String in LoadPump.known_mounts(scene_path):   # T-580: what this map mounted last time, beside it
			if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path, "PackedScene", false) == OK:
				_mounts.append(path)
	_first_uses()


func _on_pack_progress(_pack: String, fraction: float, _bytes: int, _total: int) -> void:
	if _bar != null:
		_bar.value = fraction
	_set_fill(fraction * LOADED_AT)


## T-580: the map's own scene is in. A real load then asks for the scenes the map mounts while it is built
## (MapRoot.mounted_scenes), on the same kind of thread, and holds them until the card goes: true when they are in too.
func _mounts_loaded() -> bool:
	if not _mounts_asked:
		_mounts_asked = true
		_ps = ResourceLoader.load_threaded_get(scene_path) as PackedScene
		var found: PackedStringArray = MapRoot.mounted_scenes(_ps)
		for path: String in found:
			if not _mounts.has(path) and ResourceLoader.load_threaded_request(path, "PackedScene", false) == OK:
				_mounts.append(path)
		LoadPump.remember_mounts(scene_path, found)
	for path: String in _mounts:
		if _mounts_in.has(path):
			continue
		var st: int = ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
		_mounts_in.append(path)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			_held.append(ResourceLoader.load_threaded_get(path))
	return true


func _process(delta: float) -> void:
	_t += delta
	_tick_video()
	if comic != null:
		comic.step(delta)
	if _status != null and not _done:
		_status.text = _status.text.rstrip(".") + ".".repeat(int(_t * 2.0) % 4)
	if _handed:
		_under_way()
		return
	if not _requested or _done:
		return
	var prog: Array = []
	var st: int = ResourceLoader.THREAD_LOAD_LOADED if _ps != null else ResourceLoader.load_threaded_get_status(scene_path, prog)   # (taken: the request is gone)
	if not prog.is_empty():
		progress = float(prog[0])
		_bar.value = progress if _fill == null else 0.0
		_show_progress()
	var loaded: bool = st == ResourceLoader.THREAD_LOAD_LOADED
	if loaded and _card != self:
		loaded = _mounts_loaded()
	if loaded and loaded_at_s < 0.0:
		loaded_at_s = _t
		print("[loading] %s loaded after %.2f s%s%s" % [map_id, _t, " (clip playing)" if video != null else "",
			", with the %d scenes it mounts" % _mounts.size() if not _mounts.is_empty() else ""])
	if video != null and _clip_s <= 0.0:
		_clip_s = video.get_stream_length()
	# T-580: a card that stays up through the build starts it early by what the build is expected to take
	if LoadingClips.may_build(loaded, _t, video != null and not _skip_min, MIN_SHOW_S, _clip_s, _expect_s if _card != self else 0.0):
		_done = true
		load_s = _t
		last = {"map": map_id, "loaded_at": loaded_at_s, "left_at": _t, "clip": clip_path, "clip_s": _clip_s, "skipped": _skip_min, "expected_s": _expect_s, "comic": comic.key if comic != null else ""}
		var ps: PackedScene = _ps if _ps != null else ResourceLoader.load_threaded_get(scene_path) as PackedScene
		progress = 1.0
		_bar.value = 1.0 if _fill == null else 0.0
		_show_progress()
		_leave(ps)
	elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_done = true
		push_warning("LoadingScreen: threaded load failed for %s, loading it directly" % scene_path)
		get_tree().change_scene_to_file.call_deferred(scene_path)
