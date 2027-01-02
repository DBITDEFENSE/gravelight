class_name Hud
extends CanvasLayer
## Minimal classic HUD. Bottom-left: the round as a red ink stamp over the perk caps. Bottom-right: Scrip (with
## floating +numbers), the gun and its ammo. Center: crosshair, hit marker, context prompt with a hold bar. Red
## vignette when hurt. T-096: everything hangs on the grid in data/gravelight/ui.json ("hud": margins with a safe
## area, offsets), uses the kit's bundled fonts and scale (MenuKit) and a dark outline + drop shadow so it reads on
## snow and in the dark; the theme is applied at the root.

const INK: Color = Color(0.62, 0.09, 0.08)
const PAPER: Color = Color(0.93, 0.89, 0.8)
const SCRIP_COL: Color = Color(0.95, 0.86, 0.55)
const Feedback := preload("res://gravelight/ui/combat_feedback.gd")

var _round_light: Feedback.RoundLight
var _hit_rank := 0
var _slips: Array[Label] = [null, null]
var _slip_tweens: Array[Tween] = [null, null]
var _slip_totals: Array[int] = [0, 0]
var _slip_times: Array[int] = [-1000, -1000]

var player: Player
var _stamp_panel: PanelContainer
var _stamp_label: Label
var _vitals: VBoxContainer
var _objective: Label
var _objective_tick := 0.0
var _suggested_part: Node3D
var _left_label: Label
var _health_bar: ProgressBar
var _health_value: Label
var _bike_meter: VBoxContainer
var _bike_value: Label
var _bike_bar: ProgressBar
var _act_label: Label = null
var _scrip_label: Label
var _scrip_anchor: Control
var _ammo_label: Label
var _weapon_label: Label
var _nade_label: Label
var _rocket_label: Label   # T-294: Rocket Man's rocket jump (charges, the key, the recharge)
var _prompt: Label
var _hold_bar: ProgressBar
var _crosshair: Crosshair
var _hitmarker: HitMarker
var _scope: ScopeOverlay
var _vignette: TextureRect
var _banner: Label
var _debug_label: Label
var _br: VBoxContainer
var _show_fps: bool = false
var _zombie_markers: ZombieMarkers
var _denied_t: float = 0.0
var _minimap: Minimap   # Update 04 section 2 (T-065): top-left, the zone stamped under it
var _toasts: int = 0     # T-078: bonus toasts on screen (they stack above the Scrip)
static var air_top: float = 28.0      # where the AIR gauge starts, and
static var stack_bottom: float = 0.0  # the lowest edge of what stands top centre: weapon bar, boss bars, AIR, the suit's line, banner (T-626)
var _air_box: VBoxContainer = null   # UPDATE 07 Map 4 Act IV (T-112): the AIR gauge, top centre, while the suit breathes from it
var _air_bar: ProgressBar = null
var _air_label: Label = null
var _visor: TextureRect = null       # the suit's visor rim in vacuum
var _tint: ColorRect = null          # the Retained state's violet (T-113)
var _layout_vp: Vector2 = Vector2(-1, -1)
var _bar: WeaponBar = null           # T-356: the weapon bar across the top (setting weapon_bar)
var _bar_mode: String = ""


func _init() -> void:
	layer = 10
	add_to_group(&"hud")


func setup(p: Player) -> void:
	player = p
	player.prompt_denied.connect(func() -> void: _denied_t = 0.5)


## The round stamp's screen rect (tests, the perk row sits over it).
func stamp_rect() -> Rect2:
	return _stamp_panel.get_rect() if _stamp_panel != null else Rect2()


func _ready() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuKit.apply_theme(root)
	add_child(root)
	_round_light = Feedback.RoundLight.new()
	root.add_child(_round_light)
	root.add_child(ShieldHud.new())   # UPDATE 25 (T-355): the body shield's health arc and the shove cooldown, round the crosshair
	root.add_child(TakedownHud.new())   # UPDATE 27 (T-361): the combo meter and the takedown key prompt
	# vignette
	_vignette = TextureRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(0.5, 0.0, 0.0, 0.0))
	grad.set_color(1, Color(0.45, 0.0, 0.0, 0.95))
	grad.add_point(0.55, Color(0.5, 0.0, 0.0, 0.0))
	var gt: GradientTexture2D = GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.05, 1.05)
	gt.width = 256
	gt.height = 256
	_vignette.texture = gt
	_vignette.modulate.a = 0.0
	root.add_child(_vignette)
	# the visor rim (vacuum): a cold ring at the edge of the view, over the vignette
	_visor = TextureRect.new()
	_visor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_visor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visor.stretch_mode = TextureRect.STRETCH_SCALE
	var vg: Gradient = Gradient.new()
	vg.set_color(0, Color(0.55, 0.7, 0.9, 0.0))
	vg.set_color(1, Color(0.35, 0.5, 0.7, 0.85))
	vg.add_point(0.62, Color(0.55, 0.7, 0.9, 0.0))
	var vt: GradientTexture2D = GradientTexture2D.new()
	vt.gradient = vg
	vt.fill = GradientTexture2D.FILL_RADIAL
	vt.fill_from = Vector2(0.5, 0.5)
	vt.fill_to = Vector2(0.98, 0.98)
	vt.width = 256
	vt.height = 256
	_visor.texture = vt
	_visor.modulate.a = 0.0
	root.add_child(_visor)
	_tint = ColorRect.new()
	_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.color = Color(0.45, 0.2, 0.7, 0.0)
	root.add_child(_tint)
	# the AIR gauge: top centre, only while the suit is breathing from it or refilling
	_air_box = VBoxContainer.new()
	_air_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_air_box.anchor_left = 0.5
	_air_box.anchor_right = 0.5
	_air_box.anchor_top = 0.0
	_air_box.anchor_bottom = 0.0
	_air_box.offset_left = -110
	_air_box.offset_right = 110
	_air_box.offset_top = 28
	_air_box.visible = false
	root.add_child(_air_box)
	_air_label = Label.new()
	_air_label.text = "AIR"
	_air_label.add_theme_font_override("font", MenuKit.stamp_font())
	_air_label.add_theme_font_size_override("font_size", MenuKit.size("hud_nade"))
	_air_label.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
	MenuKit.outline(_air_label, "stamp")
	_air_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_air_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_air_box.add_child(_air_label)
	_air_bar = ProgressBar.new()
	_air_bar.min_value = 0.0
	_air_bar.max_value = 1.0
	_air_bar.value = 1.0
	_air_bar.show_percentage = false
	_air_bar.custom_minimum_size = Vector2(220, 10)
	_air_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var abg: StyleBoxFlat = StyleBoxFlat.new()
	abg.bg_color = Color(0.05, 0.08, 0.12, 0.7)
	abg.border_color = Color(0.6, 0.75, 0.9, 0.8)
	abg.set_border_width_all(1)
	_air_bar.add_theme_stylebox_override("background", abg)
	var afg: StyleBoxFlat = StyleBoxFlat.new()
	afg.bg_color = Color(0.55, 0.8, 1.0, 0.95)
	_air_bar.add_theme_stylebox_override("fill", afg)
	_air_box.add_child(_air_bar)
	GLIcons.install()   # T-433: the map icons (minimap and pause map) draw from the one icon set
	_minimap = Minimap.new()
	_minimap.game = "gravelight"
	root.add_child(_minimap)
	_bar = WeaponBar.new()   # T-356: after the minimap: it reads Minimap.layout_rect and publishes WeaponBar.layout_bottom
	_bar.hud = self
	root.add_child(_bar)
	# round stamp (bottom-left): the red rubber stamp, a hair off square
	_stamp_panel = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = INK
	sb.set_border_width_all(int(MenuKit.hud("stamp_border", 5)))
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 0
	sb.content_margin_bottom = 2
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(1, 2)
	_stamp_panel.add_theme_stylebox_override("panel", sb)
	_stamp_panel.rotation = deg_to_rad(-5.0)
	_stamp_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp_label = Label.new()
	_stamp_label.add_theme_font_override("font", MenuKit.stamp_font())
	_stamp_label.add_theme_font_size_override("font_size", MenuKit.size("hud_stamp"))
	_stamp_label.add_theme_color_override("font_color", INK)
	MenuKit.outline(_stamp_label, "stamp")
	_stamp_label.text = ""
	_stamp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# the digits fill the box: a clipped holder the height of the numerals, the label's line gap hidden above
	var fs: float = float(MenuKit.size("hud_stamp"))
	var holder: Control = Control.new()
	holder.custom_minimum_size = Vector2(fs * 0.72, fs * 0.8)
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stamp_label.offset_top = -fs * 0.27
	_stamp_label.offset_bottom = fs * 0.1
	holder.add_child(_stamp_label)
	_stamp_panel.add_child(holder)
	_stamp_panel.visible = false
	root.add_child(_stamp_panel)
	# the act line under the stamp on Map 4's acts ("ACT I · 7"; UPDATE 07), placed under the panel each round
	_act_label = Label.new()
	_act_label.add_theme_font_override("font", MenuKit.stamp_font())
	_act_label.add_theme_font_size_override("font_size", maxi(12, int(fs * 0.3)))
	_act_label.add_theme_color_override("font_color", INK)
	MenuKit.outline(_act_label, "stamp")
	_act_label.visible = false
	_act_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_act_label.rotation = deg_to_rad(-5.0)
	root.add_child(_act_label)
	_build_vitals(root)
	# bottom-right column: Scrip, the gun, ammo, grenades (counters in the mono face so digits line up)
	_br = VBoxContainer.new()
	_br.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_br.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_br.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_br.alignment = BoxContainer.ALIGNMENT_END
	_br.add_theme_constant_override("separation", 0)
	_br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_br)
	_scrip_anchor = Control.new()
	_scrip_anchor.custom_minimum_size = Vector2(0, 0)
	_scrip_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_br.add_child(_scrip_anchor)
	_scrip_label = _label(_br, "ǂ 500", MenuKit.size("hud_scrip"), SCRIP_COL, MenuKit.font("mono_bold"))
	_weapon_label = _label(_br, "", MenuKit.size("hud_weapon"), PAPER, MenuKit.type_font())
	_ammo_label = _label(_br, "", MenuKit.size("hud_ammo"), PAPER, MenuKit.font("mono_bold"))
	_nade_label = _label(_br, "", MenuKit.size("hud_nade"), PAPER, MenuKit.mono_font())
	_rocket_label = _label(_br, "", MenuKit.size("hud_nade"), Color(1.0, 0.68, 0.36), MenuKit.mono_font())
	_rocket_label.visible = false
	for l: Label in [_scrip_label, _weapon_label, _ammo_label, _nade_label, _rocket_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# center
	_scope = ScopeOverlay.new()
	_scope.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope.visible = false
	root.add_child(_scope)
	_crosshair = Crosshair.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	root.add_child(_crosshair)
	_hitmarker = HitMarker.new()
	_hitmarker.set_anchors_preset(Control.PRESET_CENTER)
	root.add_child(_hitmarker)
	_prompt = _label(root, "", MenuKit.size("hud_prompt"), PAPER, MenuKit.type_font())
	_anchor_wide(_prompt, 0.5, float(MenuKit.hud("prompt_y", 110.0)), 40.0)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	MenuKit.outline(_prompt, "prompt")
	_hold_bar = ProgressBar.new()
	_hold_bar.show_percentage = false
	_hold_bar.anchor_left = 0.5
	_hold_bar.anchor_right = 0.5
	_hold_bar.anchor_top = 0.5
	_hold_bar.anchor_bottom = 0.5
	var hbw: float = float(MenuKit.hud("hold_bar_w", 220.0)) * 0.5
	var hby: float = float(MenuKit.hud("hold_bar_y", 150.0))
	_hold_bar.offset_left = -hbw
	_hold_bar.offset_right = hbw
	_hold_bar.offset_top = hby
	_hold_bar.offset_bottom = hby + 6.0
	_hold_bar.max_value = 1.0
	_hold_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = PAPER
	_hold_bar.add_theme_stylebox_override("fill", fill)
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	_hold_bar.add_theme_stylebox_override("background", bg)
	root.add_child(_hold_bar)
	# banner (map intro / round messages)
	_banner = _label(root, "", MenuKit.size("hud_banner"), PAPER, MenuKit.type_font())
	_anchor_wide(_banner, 0.0, float(MenuKit.hud("banner_y", 140.0)), 120.0)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	MenuKit.outline(_banner, "banner")
	_banner.modulate.a = 0.0
	# debug overlay
	_zombie_markers = ZombieMarkers.new()
	_zombie_markers.set_anchors_preset(Control.PRESET_FULL_RECT)
	_zombie_markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zombie_markers.hide()
	root.add_child(_zombie_markers)
	_debug_label = _label(root, "", MenuKit.size("hud_debug"), Color(0.7, 1.0, 0.7), MenuKit.mono_font())
	_debug_label.position = Vector2(16, 12)
	GLBus.round_started.connect(_on_round_started)
	GLBus.round_ended.connect(_on_round_ended)
	GLBus.scrip_changed.connect(_on_scrip_changed)
	GLBus.bonus_awarded.connect(_on_bonus_awarded)
	GLBus.enemy_hit_feedback.connect(_on_hit_feedback)
	GLBus.marke_hit.connect(_on_marke_hit)
	GLBus.dev_overlay_toggled.connect(_on_overlay)
	_layout()


## Full-width strip at a vertical anchor (0 = top, 0.5 = middle) with a pixel offset and height.
static func _anchor_wide(c: Control, anchor_y: float, offset_y: float, height: float) -> void:
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = anchor_y
	c.anchor_bottom = anchor_y
	c.offset_left = 40.0
	c.offset_right = -40.0
	c.offset_top = offset_y
	c.offset_bottom = offset_y + height


func _label(parent: Control, text: String, size: int, color: Color, font: Font) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	MenuKit.outline(l, "hud")
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## A label's font colour, set only when it changes: every add_theme_color_override re-themes the label, which
## the HUD did twice a frame (T-070).
static func _font_color(l: Label, c: Color) -> void:
	if not l.has_theme_color_override("font_color") or l.get_theme_color("font_color") != c:
		l.add_theme_color_override("font_color", c)


const JET_AREAS := {
	&"ho_nose_gear": "Inn grounds", &"ho_main_gear": "Airfield apron",
	&"ho_engine_l": "Hangars", &"ho_engine_r": "Runway", &"ho_canopy": "Control area"
}


func _objective_text() -> String:
	var part: Node3D
	var best := INF
	for candidate: Node3D in get_tree().get_nodes_in_group(&"objective_parts"):
		if not candidate.is_visible_in_tree() or candidate.is_queued_for_deletion():
			continue
		if candidate is BuildablePart and not candidate.is_live():
			continue
		if candidate is Interactable and not candidate.can_interact(player):
			continue
		if candidate is LfPage and candidate.read_by_anyone:
			continue
		if candidate is WingChest and (candidate.wonder_part == &"" or candidate.state != WingChest.State.OPEN):
			continue
		var score := player.global_position.distance_to(candidate.global_position)
		# Keep a stable suggestion between neighboring areas. No bearing or range on screen.
		if is_instance_valid(_suggested_part) and candidate == _suggested_part:
			score -= 2.0
		if score < best:
			best = score
			part = candidate
	_suggested_part = part
	if part == null:
		return ""
	var area := String(ZoneVolume.zone_at(get_tree(), part.global_position)).replace("_", " ").capitalize()
	var title := ""
	if part is BuildablePart:
		title = BuildablePart.NAMES.get(part.part_id, "the part")
		area = JET_AREAS.get(part.part_id, area)
	elif part is QuestPickup:
		title = part.label
	elif part is QuestNote:
		title = {"file": "the file", "tag": "the crew tag", "model": "the glider model"}.get(part.kind, "the radio note")
	elif part is BoatKey:
		title = "the ignition key"
	elif part is LfPage:
		title = "the logbook page"
	elif part is WingChest:
		title = "the wingtip part"
	else:
		return ""
	if area.is_empty():
		area = GameState.map_display_name
	return "Find %s   /   %s" % [title, area]


func _build_vitals(root: Control) -> void:
	_objective = _label(root, "", 24, SCRIP_COL, MenuKit.type_font())
	_objective.hide()
	_vitals = VBoxContainer.new()
	_vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vitals.add_theme_constant_override("separation", 5)
	root.add_child(_vitals)
	_left_label = _label(_vitals, "", 28, SCRIP_COL, MenuKit.font("mono_bold"))
	_health_value = _label(_vitals, "", 24, PAPER, MenuKit.font("mono_bold"))
	_health_bar = _meter_bar(_vitals, "Health")
	_bike_meter = VBoxContainer.new()
	_bike_meter.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bike_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bike_meter.add_theme_constant_override("separation", 5)
	_bike_meter.hide()
	root.add_child(_bike_meter)
	_bike_value = _label(_bike_meter, "", 24, SCRIP_COL, MenuKit.font("mono_bold"))
	_bike_bar = _meter_bar(_bike_meter, "KradHealth")


static func _meter_bar(parent: Control, node_name: String) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = node_name
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	bar.custom_minimum_size = Vector2(208, 15)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.07, 0.045, 0.035, 0.85)
	track.set_border_width_all(2)
	track.border_color = PAPER.darkened(0.34)
	track.set_content_margin_all(3)
	bar.add_theme_stylebox_override("background", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = PAPER
	bar.add_theme_stylebox_override("fill", fill)
	parent.add_child(bar)
	return bar


func _update_bike_meter() -> void:
	var bike := (player.carry if is_instance_valid(player.carry) else null) as Motorcycle
	_bike_meter.visible = is_instance_valid(bike) and not player.downed and not player.spectating
	if not _bike_meter.visible:
		return
	var fraction := clampf(bike.health / maxf(bike.max_health, 1.0), 0.0, 1.0)
	_bike_bar.value = fraction
	_bike_bar.modulate = Color(1.0, 0.28, 0.22) if fraction < 0.25 else SCRIP_COL
	_font_color(_bike_value, Color(1, 0.42, 0.32) if fraction < 0.25 else SCRIP_COL)
	_bike_value.text = "KRAD %d / %d" % [ceili(maxf(0, bike.health)), ceili(bike.max_health)]
	# Keep both tracks aligned along the bottom, clear of the perks above the stamp.
	_bike_meter.position = _vitals.get_rect().end + Vector2(24, -_bike_meter.size.y)


func _update_remaining() -> void:
	_left_label.visible = _stamp_panel.visible
	if not _left_label.visible:
		return
	var remaining := RoundManager.remaining()
	# A scripted arrival or an objective can keep a wave open with no
	# live bodies. Don't invent a zombie or announce an early clear.
	if RoundManager.state != RoundManager.State.ROUND:
		_left_label.text = "0 LEFT"
	elif remaining == 0:
		_left_label.text = "HOLD" if RoundManager.is_held() else "INCOMING"
	else:
		_left_label.text = "%d LEFT" % remaining


func _update_vitals(m: Vector2, vp: Vector2) -> void:
	_update_remaining()
	var fraction := clampf(player.health_fraction(), 0.0, 1.0)
	_health_bar.value = fraction
	var low := fraction < 0.25
	_health_bar.modulate = Color(1.0, 0.28, 0.22) if low else Color.WHITE
	_font_color(_health_value, Color(1, 0.42, 0.32) if low else PAPER)
	_health_value.text = "HP  %d / %d" % [ceili(maxf(0, player.hp)), ceili(player.max_hp)]
	var left := _stamp_panel.size.x + 28.0 if _stamp_panel.visible else 0.0
	_vitals.position = Vector2(m.x + left, vp.y - m.y - _vitals.size.y - 10.0)
	_update_bike_meter()


## T-122: the digit box was one numeral wide with clipping on, so round 10 and up lost digits. It now fits the
## number (one numeral's width at least), and the panel shrinks back to it.
func _fit_stamp() -> void:
	var holder: Control = _stamp_label.get_parent() as Control
	if holder == null:
		return
	var fs: int = MenuKit.size("hud_stamp")
	var font: Font = _stamp_label.get_theme_font("font")
	var w: float = fs * 0.72
	if font != null:
		w = maxf(w, font.get_string_size(_stamp_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 0.08)
	holder.custom_minimum_size.x = w
	_stamp_panel.reset_size()
	_stamp_panel.pivot_offset = _stamp_panel.size * 0.5


## The grid: margins (with the safe area) from ui.json; the stamp sits in the bottom-left corner, the counters in
## the bottom-right one, the prompt strip inside the side margins.
func _layout() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var m: Vector2 = MenuKit.hud_margin(vp)
	_layout_vp = vp
	# the counters' column: pinned by its bottom-right corner (offsets, not position: the box has a size by now)
	_br.offset_right = -m.x
	_br.offset_bottom = -m.y
	_br.offset_left = -m.x - maxf(_br.size.x, _br.get_combined_minimum_size().x)
	_br.offset_top = -m.y - maxf(_br.size.y, _br.get_combined_minimum_size().y)
	_prompt.offset_left = m.x
	_prompt.offset_right = -m.x
	_banner.offset_left = m.x
	_banner.offset_right = -m.x
	_stamp_panel.position = Vector2(m.x, vp.y - _stamp_panel.size.y - m.y - 8.0)


func _process(delta: float) -> void:
	if player == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if vp != _layout_vp:
		_layout()
	var m: Vector2 = MenuKit.hud_margin(vp)
	_stamp_panel.position = Vector2(m.x, vp.y - _stamp_panel.size.y - m.y - 8.0)
	_update_vitals(m, vp)
	_objective_tick -= delta
	if _objective_tick <= 0.0:
		_objective_tick = 0.25
		_objective.text = _objective_text()
		_objective.reset_size()
	var deep := GameState.map_id == &"map00_crossroads" and player.global_position.y < -6.0
	_objective.visible = not _objective.text.is_empty() and not deep and not GameState.input_blocked \
			and player.carry == null and not player.downed and is_instance_valid(_suggested_part) \
			and _suggested_part.is_visible_in_tree()
	_objective.position = Vector2(m.x, minf(_vitals.position.y, _stamp_panel.position.y) - _objective.size.y - 14)
	var source := _bar.source()
	var w: WeaponInstance = source.weapons.current() if source != null else null
	if WeaponBar.mode() != _bar_mode:   # T-356: the corner readout only in "corner" mode (live switch)
		_bar_mode = WeaponBar.mode()
		for cl: Label in [_weapon_label, _nade_label]:
			cl.visible = _bar_mode == "corner"
		_layout()
	_ammo_label.visible = _bar_mode != "off" and w != null
	if w != null:
		_weapon_label.text = w.display_name()
		_ammo_label.text = "%d / %d" % [w.mag, w.reserve]
		var low: bool = w.mag <= int(ceil(w.mag_size() * 0.25))
		_font_color(_ammo_label, INK.lightened(0.25) if low else PAPER)
	var cook: float = player.weapons.cook_left()
	var nades: String = "◆ ".repeat(player.weapons.grenades).strip_edges()
	if player.weapons.tactical_id != &"":
		nades = "♫x%d   %s" % [player.weapons.tactical_count, nades]
	if cook >= 0.0 and GameState.has_trait(&"peg"):
		nades = "COOK %.1f   %s" % [cook, nades]
	_nade_label.text = nades
	var rj: String = RocketJump.hud_text(player.rj_charges, player.rj_max, player.rj_cd, GLSettings.using_pad)
	_rocket_label.visible = rj != ""
	_rocket_label.text = rj
	# prompt
	_denied_t = maxf(0.0, _denied_t - delta)
	_prompt.text = player.prompt_text
	_font_color(_prompt, INK.lightened(0.3) if _denied_t > 0.0 else PAPER)
	_hold_bar.visible = player.interact_progress > 0.02 and player.prompt_text != ""
	_hold_bar.value = player.interact_progress
	# crosshair
	_crosshair.spread = player.weapons.spread_deg()
	_crosshair.fov = player.camera.fov if player.camera != null else 80.0
	_crosshair.speed = Vector2(player.velocity.x, player.velocity.z).length()
	_crosshair.target_alpha = 0.0 if (player.weapons.ads_t >= 0.5 or player.sprinting or player.mantling) else 1.0
	_crosshair.visible = not player.downed and not player.carry_sight   # T-278: the driven tank draws its own sight
	_scope.visible = player.weapons.scoped() and not player.downed
	# vignette: hurt + low health pulse
	var hurt: float = 1.0 - player.health_fraction()
	var pulse: float = 0.0
	if player.health_fraction() < 0.55:
		pulse = (sin(Time.get_ticks_msec() * 0.008) * 0.5 + 0.5) * 0.25
	_vignette.modulate.a = lerpf(_vignette.modulate.a, clampf(hurt * 1.1 + pulse, 0.0, 1.0), clampf(delta * 8.0, 0.0, 1.0))
	_update_air(delta)
	if _tint != null:
		_tint.color.a = lerpf(_tint.color.a, 0.16 if GameState.retained else 0.0, clampf(delta * 2.0, 0.0, 1.0))
	# debug
	var lines: PackedStringArray = []
	if _show_fps:
		lines.append("FPS %d" % Engine.get_frames_per_second())
	if _zombie_markers.visible:
		var live: int = _zombie_markers.refresh(get_tree().get_first_node_in_group(&"director") as ZombieDirector)
		lines.append("Zombies alive %d  queued %d  round %d" % [live, RoundManager.to_spawn, RoundManager.current_round])
	if GameState.god_mode:
		lines.append("GOD MODE")
	_debug_label.text = "\n".join(lines)
	_debug_label.position = Vector2(m.x, 12) if Minimap.layout_bottom <= 0.0 else Vector2(m.x, Minimap.layout_bottom + 10.0)   # under the minimap


## The AIR gauge and the visor rim (T-112): shown while the player breathes from the suit or the gauge refills.
func _update_air(delta: float) -> void:
	if _air_box == null or _visor == null:
		return
	var vac: bool = bool(player.get("in_vacuum"))
	var frac: float = float(player.call("air_fraction")) if player.has_method("air_fraction") else 1.0
	_visor.modulate.a = lerpf(_visor.modulate.a, 1.0 if vac else 0.0, clampf(delta * 4.0, 0.0, 1.0))
	# top centre, from the top: the weapon bar (T-356), the bosses' bars, the gauge, the suit's own line, a banner
	air_top = maxf(WeaponBar.clear_y(28.0), BossHud.bars_bottom + 10.0)
	_air_box.offset_top = air_top
	var show: bool = vac or frac < 0.999
	var under: float = maxf(float(MenuKit.hud("banner_y", 140.0)), air_top + 84.0 if show else BossHud.bars_bottom + 10.0)
	_banner.offset_top = under
	_banner.offset_bottom = under + 120.0
	stack_bottom = under + 46.0 if _banner.modulate.a > 0.02 else (under if show else 0.0)
	if show != _air_box.visible:
		_air_box.visible = show
	if not show:
		return
	_air_bar.value = frac
	var fill: StyleBoxFlat = _air_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill != null:
		var low: bool = frac < 0.3
		var blink: float = (sin(Time.get_ticks_msec() * 0.012) * 0.5 + 0.5) if low else 1.0
		fill.bg_color = Color(1.0, 0.35, 0.25, 0.6 + 0.4 * blink) if low else Color(0.55, 0.8, 1.0, 0.95)
	_air_label.text = "AIR  %d" % int(ceil(frac * float(player.get("air_max")))) if vac else "AIR"


func show_banner(text: String, hold: float = 3.0) -> void:
	_banner.text = text
	var tw: Tween = create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.8)
	tw.tween_interval(hold)
	tw.tween_property(_banner, "modulate:a", 0.0, 1.2)


func _on_round_ended(_round_number: int) -> void:
	_left_label.text = "0 LEFT"
	_stamp_ink(SCRIP_COL)
	_round_light.pulse(false, 0.0, Feedback.strength(GLSettings.values))


func _place_act_label() -> void:
	if is_instance_valid(_act_label) and is_instance_valid(_stamp_panel):
		_act_label.position = _stamp_panel.position + Vector2(2.0, _stamp_panel.size.y + 4.0)


func _stamp_ink(color: Color) -> void:
	_stamp_label.add_theme_color_override("font_color", color)
	var frame := _stamp_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if frame != null:
		frame.border_color = color


func _on_round_started(round_number: int, special: bool) -> void:
	_stamp_ink(INK)
	_stamp_panel.visible = true
	_stamp_label.text = str(round_number)
	_update_remaining()
	_fit_stamp()
	if _act_label != null:
		_act_label.text = RoundManager.act_label(round_number)
		_act_label.visible = _act_label.text != ""
		# A method belongs to this HUD and expires if a map transition removes it
		# before the deferred layout pass.
		_place_act_label.call_deferred()
	_stamp_panel.pivot_offset = _stamp_panel.size * 0.5
	var strength := Feedback.strength(GLSettings.values)
	_stamp_panel.scale = Vector2.ONE * (1.0 + 0.9 * strength)
	_stamp_panel.modulate.a = 0.0
	var tw: Tween = create_tween()
	# The stamp hits (0.22 s slam) on the stinger's downbeat.
	var beat: float = AudioDirector.stinger_downbeat(AudioDirector.round_stinger_key(round_number, special))
	_round_light.pulse(true, beat, strength)
	if beat > 0.22:
		tw.tween_interval(beat - 0.22)
	tw.tween_property(_stamp_panel, "modulate:a", 1.0, 0.08)
	tw.parallel().tween_property(_stamp_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if player != null and player.camera != null:
			player.camera.v_offset = 0.0)


func _on_scrip_changed(p: int, total: int, delta: int) -> void:
	if player == null or p != player.player_id:
		return
	_scrip_label.text = "ǂ %d" % total
	if delta == 0:
		return
	if Zombie.t283_opt and Zombie.t283_death:
		# T-283 item 7: a grenade that kills twenty pays twenty times in one frame; one "+N" pop a frame carries the
		# frame's sum (gains and costs apart) instead of twenty labels, each a node and a tween (0.1 ms a kill). The
		# Scrip itself and the total on screen change at once, as before.
		var k: int = 0 if delta > 0 else 1
		if _pop_acc[0] == 0 and _pop_acc[1] == 0:
			_flush_pops.call_deferred()
		_pop_acc[k] += delta
		return
	_scrip_pop(delta)


var _pop_acc: PackedInt64Array = [0, 0]   # T-283: this frame's Scrip gains and costs, not yet popped


func _flush_pops() -> void:
	for k: int in 2:
		if _pop_acc[k] != 0 and is_inside_tree():
			_scrip_pop(int(_pop_acc[k]))
		_pop_acc[k] = 0


func _scrip_pop(delta: int) -> void:
	# One reusable receipt per sign. A burst updates the same amount while purchases
	# remain legible on their own line. The authoritative total above is untouched.
	var lane := 0 if delta > 0 else 1
	var now := Time.get_ticks_msec()
	var elapsed := now - _slip_times[lane]
	if delta > 0 and elapsed > Feedback.SLIP_MERGE_MS and GLSettings.values.get("hit_sounds", true):
		var cfg: Dictionary = MenuKit.cfg().receipts
		if cfg.enabled:
			AudioDirector.play_2d("scrip_tick", cfg.gain_db)
	_slip_totals[lane] = Feedback.slip_amount(_slip_totals[lane], delta, elapsed)
	_slip_times[lane] = now
	if _slips[lane] == null:
		var label := _label(_scrip_anchor, "", MenuKit.size("hud_pop"),
			SCRIP_COL if delta > 0 else INK.lightened(0.3), MenuKit.font("mono_bold"))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.size = Vector2(196, 28)
		label.pivot_offset = Vector2(196, 14)
		_slips[lane] = label
	var pop := _slips[lane]
	if _slip_tweens[lane] != null and _slip_tweens[lane].is_valid():
		_slip_tweens[lane].kill()
	pop.text = "%+d" % _slip_totals[lane]
	pop.position = Vector2(-210, -7 + 34 * lane)
	pop.modulate.a = 1.0
	var strength := Feedback.strength(GLSettings.values)
	pop.scale = Vector2.ONE * (1.0 + strength * 0.12)
	var tw: Tween = pop.create_tween()
	_slip_tweens[lane] = tw
	tw.tween_property(pop, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(pop, "position:y", pop.position.y - 11.0 * strength, 0.6)
	tw.parallel().tween_property(pop, "modulate:a", 0.0, 0.28).set_delay(0.53)


## T-078: a named bonus. Scrip bonuses stack as typed slips above the Scrip ("+175  ROUND 5 PAY"); a tonic bottle's
## gift is the banner.
func _on_bonus_awarded(p: int, kind: StringName, amount: int, text: String) -> void:
	if player == null or p != player.player_id:
		return
	if kind == &"tonic_bottle":
		show_banner(text, 3.0)
		if amount <= 0:
			return
	toast(("+%d  %s" % [amount, text]) if amount > 0 else text)


## A line over the Scrip that rises and fades (a bonus, a perk's new level).
func toast(text: String) -> void:
	var slot: int = _toasts
	_toasts += 1
	var tw_w: float = float(MenuKit.hud("toast_width", 420.0))
	var row_h: float = float(MenuKit.hud("toast_row", 28.0))
	var t: Label = _label(_scrip_anchor, text, MenuKit.size("hud_toast"), SCRIP_COL, MenuKit.type_font())
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	t.size = Vector2(tw_w, row_h)
	t.position = Vector2(-tw_w - 10.0, -46 - row_h * float(slot % 5))
	var tw: Tween = t.create_tween()
	tw.tween_property(t, "position:y", t.position.y - 24.0, 2.2).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(t, "modulate:a", 0.0, 0.8).set_delay(1.6)
	tw.tween_callback(func() -> void:
		_toasts = maxi(0, _toasts - 1)
		t.queue_free())


func _on_hit_feedback(p: int, killed: bool, headshot: bool) -> void:
	if player != null and p == player.player_id:
		var rank := Feedback.rank(killed, headshot)
		# A piercing shot may kill again behind a headshot in this same burst.
		if rank >= _hit_rank:
			_hitmarker.flash(killed, headshot)
		# A burst shares a single cue. The marker still appears on the first hit.
		if _hit_rank == 0:
			_flush_hit_feedback.call_deferred()
		_hit_rank = maxi(_hit_rank, rank)


func _flush_hit_feedback() -> void:
	var rank := _hit_rank
	_hit_rank = 0
	if not is_inside_tree() or not is_instance_valid(player):
		return
	for cue: Array in Feedback.cues(rank, GLSettings.values):
		AudioDirector.play_2d(str(cue[0]), float(cue[1]), float(cue[2]))
	if rank == Feedback.HEAD_KILL and Feedback.strength(GLSettings.values) > 0.0:
		# Player applies Screen Shake once, to the visual camera offsets only.
		var punch := 0.06 if str(GLSettings.values.get("camera_sway", "full")) == "reduced" else 0.12
		player._shake = maxf(player._shake, punch)


## T-137: a hit on the Marke arrives from the zombie just before the weapon's hit feedback; the marker that
## follows within a frame is tinted violet.
func _on_marke_hit(p: int) -> void:
	if player != null and p == player.player_id:
		_hitmarker.marke()


func _on_overlay(overlay: StringName, enabled: bool) -> void:
	match overlay:
		&"fps":
			_show_fps = enabled
		&"zombies":
			_zombie_markers.visible = enabled


## The console's zombies overlay. Snapshot positions once so the count and markers agree
## even if an enemy is freed between the HUD update and the draw.
class ZombieMarkers extends Control:
	var points := PackedVector3Array()

	func refresh(director: ZombieDirector) -> int:
		points.clear()
		if director != null:
			for z: Zombie in director.active_zombies():
				points.append(z.global_position + Vector3.UP)
		queue_redraw()
		return points.size()

	func _draw() -> void:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam == null or points.is_empty():
			return
		var center: Vector2 = size * 0.5
		var limit: Vector2 = (center - Vector2(40, 36)).max(Vector2.ONE)
		var font: Font = MenuKit.mono_font()
		for world: Vector3 in points:
			if not world.is_finite():
				continue
			var behind: bool = cam.is_position_behind(world)
			var offset: Vector2
			if behind:
				# Rear targets point down, with left/right preserved even directly beside the camera.
				var local: Vector3 = cam.to_local(world)
				offset = Vector2(local.x, maxf(local.z, 0.01))
			else:
				offset = cam.unproject_position(world) - center
			var edge: float = maxf(absf(offset.x) / limit.x, absf(offset.y) / limit.y)
			var at: Vector2 = center + offset
			if behind or edge > 1.0:
				at = center + offset / edge
				var tip: Vector2 = offset.normalized() * 10.0
				var side: Vector2 = tip.orthogonal() * 0.7
				draw_circle(at, 13.0, Color(0, 0, 0, 0.8))
				draw_colored_polygon(PackedVector2Array([at + tip, at - tip + side, at - tip - side]), Hud.SCRIP_COL)
			else:
				draw_circle(at, 9.0, Color.BLACK, false, 5.0, true)
				draw_circle(at, 9.0, Color(0.45, 1.0, 0.5), false, 3.0, true)
			if points.size() <= 6 and font != null:
				var dist: String = "%dm" % roundi(cam.global_position.distance_to(world))
				var label: Vector2 = at + Vector2(-40, 29)
				draw_string_outline(font, label, dist, HORIZONTAL_ALIGNMENT_CENTER, 80, 16, 4, Color.BLACK)
				draw_string(font, label, dist, HORIZONTAL_ALIGNMENT_CENTER, 80, 16, Hud.PAPER)


## The scale of canvas px to physical px under a CanvasItem (window/stretch canvas_items), for pixel-crisp lines.
static func canvas_scale(ci: CanvasItem) -> float:
	var s: Vector2 = ci.get_global_transform_with_canvas().get_scale()
	var vs: Vector2 = ci.get_viewport().get_final_transform().get_scale()
	return maxf(0.25, s.x * vs.x)


## Snaps a canvas point to the physical pixel grid and draws a line `w` physical pixels thick along an axis, so
## 1-2 px ticks never land between pixels (no blur under the stretch).
static func crisp_line(ci: CanvasItem, a: Vector2, b: Vector2, w: float, col: Color, s: float) -> void:
	var pw: float = maxf(1.0, roundf(w * s))   # thickness in physical px
	var pa: Vector2 = (a * s).round()
	var pb: Vector2 = (b * s).round()
	var vertical: bool = absf(pb.x - pa.x) < absf(pb.y - pa.y)
	var r: Rect2
	if vertical:
		r = Rect2(Vector2(pa.x - floorf(pw * 0.5), minf(pa.y, pb.y)), Vector2(pw, absf(pb.y - pa.y)))
	else:
		r = Rect2(Vector2(minf(pa.x, pb.x), pa.y - floorf(pw * 0.5)), Vector2(absf(pb.x - pa.x), pw))
	ci.draw_rect(Rect2(r.position / s, r.size / s), col)


## Hip crosshair: four 2 px ticks on the edge of the real shot cone (spread_deg projected through the camera FOV),
## so bloom, walking and jumping visibly open it, plus a small spread with movement speed (ui.json "crosshair");
## it eases between sizes and fades out while sprinting / aiming. Lines are snapped to physical pixels (crisp under
## the canvas stretch) with a 1 px dark edge for snow.
class Crosshair extends Control:
	var spread: float = 2.0
	var fov: float = 80.0
	var speed: float = 0.0
	var target_alpha: float = 1.0
	var _gap: float = 12.0
	var _alpha: float = 1.0
	var _cfg: Dictionary = {}

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cfg = MenuKit.cfg().get("crosshair", {})

	func _process(d: float) -> void:
		var half_h: float = get_viewport_rect().size.y * 0.5
		var px: float = half_h * tan(deg_to_rad(clampf(spread, 0.0, 40.0))) / tan(deg_to_rad(clampf(fov, 20.0, 150.0)) * 0.5)
		var move: float = float(_cfg.get("move_spread_px", 5.0)) * clampf(speed / maxf(0.1, float(_cfg.get("move_speed_ref", 5.2))), 0.0, 1.0)
		var want: float = clampf(px + move, float(_cfg.get("gap_min_px", 5.0)), half_h * 0.6)
		_gap = lerpf(_gap, want, 1.0 - exp(-(22.0 if want > _gap else 10.0) * d))
		_alpha = move_toward(_alpha, target_alpha, d * 8.0)
		queue_redraw()

	func _draw() -> void:
		if _alpha <= 0.01:
			return
		var s: float = Hud.canvas_scale(self)
		var c: Color = Color(0.95, 0.92, 0.85, float(_cfg.get("alpha", 0.9)) * _alpha)
		var edge: Color = Color(0, 0, 0, 0.5 * _alpha)
		var len_px: float = float(_cfg.get("len_px", 9.0))
		var w: float = float(_cfg.get("thickness_px", 2.0))
		var gap: float = roundf(_gap)
		for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var a: Vector2 = d * gap
			var b: Vector2 = d * (gap + len_px)
			var side: Vector2 = Vector2(d.y, d.x).abs()   # the across direction
			# the dark edge: the same tick one physical px wider each side, under the light one
			Hud.crisp_line(self, a - d * (1.0 / s) - side * (1.0 / s), b + d * (1.0 / s) - side * (1.0 / s), w + 2.0 / s, edge, s)
			Hud.crisp_line(self, a, b, w, c, s)


## Hit confirmation, three states that read apart at a glance (sizes in ui.json "hitmarker"):
##   hit      four short white ticks;
##   headshot longer amber ticks with a dot at the centre;
##   kill     a thick red X that pops out with a ring racing outward (amber-edged, an amber ring, on a headshot kill).
## Multiple hits in quick succession re-pop it; a kill or headshot is never downgraded by a plain hit in the burst.
## T-128: hits landing within streak_s of each other build a streak (each a little bigger and brighter, up to
## streak_max), every mark gets a small random tilt so a burst doesn't stamp the same shape, and each state's pop
## (how far it starts out) is in the config.
class HitMarker extends Control:
	const HIT: Color = Color(1.0, 1.0, 1.0, 0.92)
	const HEAD: Color = Color(1.0, 0.72, 0.2, 0.97)
	const KILL: Color = Color(0.9, 0.12, 0.1, 0.97)
	## T-137: a hit on the Marke tints the ticks Darkmatter violet (a kill keeps its red X with violet ticks' edge).
	const MARKE: Color = Color(0.75, 0.49, 1.0, 0.97)
	const MARKE_LATCH_MS: int = 50
	var _t: float = 0.0
	var _dur: float = 0.2
	var _kill: bool = false
	var _head: bool = false
	var _marke: bool = false
	var _marke_ms: int = -100000
	var _cfg: Dictionary = {}
	var _streak: int = 0
	var _last_hit_ms: int = -100000
	var _tilt: float = 0.0
	var _motion: float = 1.0
	var _ring_t: float = 0.0
	var _ring_dur: float = 0.3
	var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cfg = MenuKit.cfg().get("hitmarker", {})

	func _state(key: String) -> Dictionary:
		return _cfg.get(key, {"gap": 8.0, "len": 8.0, "width": 2.0, "seconds": 0.2})

	## A hit on the Marke was reported (GLBus.marke_hit); the flash that follows within MARKE_LATCH_MS wears violet.
	func marke() -> void:
		_marke_ms = Time.get_ticks_msec()

	## Pure, for the tests: is a flash at `now_ms` a Marke flash after a marke() call at `marke_ms`?
	static func marke_latched(now_ms: int, marke_ms: int) -> bool:
		return now_ms - marke_ms <= MARKE_LATCH_MS

	func flash(killed: bool, headshot: bool) -> void:
		var now: int = Time.get_ticks_msec()
		var marke_now: bool = marke_latched(now, _marke_ms)
		if now - _last_hit_ms <= int(float(_cfg.get("streak_s", 0.3)) * 1000.0):
			_streak = mini(_streak + 1, int(_cfg.get("streak_max", 5)))
		else:
			_streak = 0
		_last_hit_ms = now
		_motion = Feedback.strength(GLSettings.values)
		_tilt = deg_to_rad(_rng.randf_range(-1.0, 1.0) * float(_cfg.get("tilt_deg", 6.0))) * _motion
		if _motion <= 0.0:
			_ring_t = 0.0
		elif killed:
			var rc: Dictionary = _cfg.get("ring", {})
			_ring_dur = float(rc.get("seconds", 0.3))
			_ring_t = _ring_dur
		# a kill or headshot is never downgraded by a plain hit arriving in the same burst
		if _t > 0.0 and (_kill and not killed or _head and not headshot and not killed):
			_t = maxf(_t, 0.12)
			return
		var st: Dictionary = _state("kill" if killed else ("head" if headshot else "hit"))
		_dur = float(st.get("seconds", 0.2))
		_t = _dur
		_kill = killed
		_head = headshot
		_marke = marke_now

	## The streak's growth now (1 = none), pure for the tests: each step `step`, `streak` steps.
	static func streak_scale(streak: int, step: float) -> float:
		return 1.0 + step * float(maxi(0, streak))

	func _process(delta: float) -> void:
		if _t > 0.0 or _ring_t > 0.0:
			_t -= delta
			_ring_t -= delta
			queue_redraw()

	func _draw() -> void:
		var s: float = Hud.canvas_scale(self)
		if _ring_t > 0.0:   # the kill's ring, racing outward and thinning
			var rc: Dictionary = _cfg.get("ring", {})
			var rk: float = 1.0 - _ring_t / _ring_dur
			var ease: float = 1.0 - pow(1.0 - rk, 3.0)
			var rr: float = lerpf(float(rc.get("from", 10.0)), float(rc.get("to", 34.0)), ease)
			var rcol: Color = MARKE if _marke else (HEAD if _head else KILL)
			rcol.a = 0.85 * (1.0 - rk)
			draw_arc(Vector2.ZERO, rr, 0.0, TAU, 48, rcol, maxf(1.0, float(rc.get("width", 2.5)) * (1.0 - rk)), true)
		if _t <= 0.0:
			return
		var st: Dictionary = _state("kill" if _kill else ("head" if _head else "hit"))
		var age: float = 1.0 - _t / _dur                     # 0 -> 1
		var fade: float = clampf(_t / (_dur * 0.45), 0.0, 1.0)
		var pop: float = 1.0 + float(st.get("pop", 0.45)) * (1.0 - clampf(age / 0.18, 0.0, 1.0))   # starts big, settles fast
		pop *= streak_scale(_streak, float(_cfg.get("streak_step", 0.06)))
		if _kill and _head:
			pop *= 1.0 + 0.16 * (1.0 - smoothstep(0.0, 0.48, age))
		pop = lerpf(1.0, pop, _motion)
		var gap: float = float(st.get("gap", 8.0)) * pop
		var length: float = float(st.get("len", 8.0)) * pop
		var width: float = float(st.get("width", 2.0)) * (1.0 + 0.04 * float(_streak))
		var c: Color = KILL if _kill else (MARKE if _marke else (HEAD if _head else HIT))
		c.a *= fade
		draw_set_transform(Vector2.ZERO, _tilt, Vector2.ONE)
		for d: Vector2 in [Vector2(0.7071, 0.7071), Vector2(-0.7071, 0.7071), Vector2(0.7071, -0.7071), Vector2(-0.7071, -0.7071)]:
			var a: Vector2 = d * gap
			var b: Vector2 = d * (gap + length)
			draw_line(a + Vector2(1, 1), b + Vector2(1, 1), Color(0, 0, 0, 0.5 * fade), width + 1.5 / s, true)
			if _kill and _marke:
				draw_line(a, b, Color(MARKE.r, MARKE.g, MARKE.b, fade), width + 2.0, true)   # T-137: a Marke kill's violet edge
			elif _kill and _head:
				draw_line(a, b, Color(HEAD.r, HEAD.g, HEAD.b, fade), width + 2.0, true)
			draw_line(a, b, c, width, true)
		if _head and not _kill:
			draw_circle(Vector2.ZERO, maxf(1.5, 2.0 * pop), c)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Scoped ADS (rifles with a "scope" model meta): a round field of view with an original post-and-wire
## reticle, everything outside the eyepiece blacked out. The viewmodel hides while this shows.
class ScopeOverlay extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var sz: Vector2 = size
		var c: Vector2 = sz * 0.5
		var r: float = sz.y * 0.46
		var black: Color = Color(0.0, 0.0, 0.0, 1.0)
		# mask: four bars plus a ring of quads around the circle
		draw_rect(Rect2(0, 0, c.x - r, sz.y), black)
		draw_rect(Rect2(c.x + r, 0, sz.x - c.x - r, sz.y), black)
		var n: int = 64
		for i: int in n:
			var a0: float = TAU * float(i) / n
			var a1: float = TAU * float(i + 1) / n
			var p0: Vector2 = c + Vector2(cos(a0), sin(a0)) * r
			var p1: Vector2 = c + Vector2(cos(a1), sin(a1)) * r
			var q0: Vector2 = c + Vector2(cos(a0), sin(a0)) * r * 1.5
			var q1: Vector2 = c + Vector2(cos(a1), sin(a1)) * r * 1.5
			draw_colored_polygon(PackedVector2Array([p0, p1, q1, q0]), black)
		# soft inner edge
		for k: int in 6:
			draw_arc(c, r - k * 3.0, 0.0, TAU, 96, Color(0, 0, 0, 0.32 - k * 0.05), 3.0)
		# reticle: thick posts from left, right and bottom ending short of center, thin crosswires
		var ink: Color = Color(0.03, 0.03, 0.03, 0.95)
		var gap: float = r * 0.12
		draw_rect(Rect2(c.x - r, c.y - 3.0, r - gap, 6.0), ink)
		draw_rect(Rect2(c.x + gap, c.y - 3.0, r - gap, 6.0), ink)
		var post: PackedVector2Array = PackedVector2Array([Vector2(c.x - 6.0, c.y + r), Vector2(c.x + 6.0, c.y + r),
			Vector2(c.x + 1.5, c.y + 2.0), Vector2(c.x - 1.5, c.y + 2.0)])
		draw_colored_polygon(post, ink)
		draw_line(Vector2(c.x - gap, c.y), Vector2(c.x + gap, c.y), ink, 1.2)
		draw_line(Vector2(c.x, c.y - r), Vector2(c.x, c.y), ink, 1.2)
