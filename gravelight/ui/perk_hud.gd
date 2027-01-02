extends CanvasLayer
## Owned perks as bottle caps in a row above the round stamp (bottom-left). Added by PerkManager per match.
## Each cap is drawn by PerkCap.draw_cap (T-082: the tonic's glyph on its crimped cap, the single cap renderer).
## Upgraded tonics (T-075) carry their tier on a brass band under the glyph (II / III; the crimp turns gold at III),
## and a cap pops when one of its tier effects fires (PerkManager.perk_proc). T-096: the row sits on the HUD grid
## (ui.json hud: margin, perk_cap, perk_gap, perk_row_gap over the stamp) with a soft shadow under each cap.
## T-183 (the owner: "the perk circles on the screen are a little bit too big"): perk_cap 54 -> 40 px at 1080p, the
## gap 10 -> 8 (six caps: 364 -> 280 px wide); the tier band's numeral still shows (it needs a 30 px cap).

## T-320: the LOCAL player's caps. Was a fixed 1, so a co-op client saw the host's tonics and tiers and never its own
## (the owner: "perks in coop dont get upgraded when the player buys them"). -1 = follow Net.local_player_id().
var player_id: int = -1
var _row: Control
## The owner (2026-12-19): "more visual cues for what these perks do": the tags that say what just fired (above the
## cap, in the tonic's colour) and the glow at the screen's edge (perk_fx.json cues, tag_seconds, edge_alpha).
var _tags: Control
var _edge: TextureRect
var _edge_tw: Tween
var _tag_of: Dictionary = {}     # perk id -> its live tag Label (one per tonic: a new proc replaces it)
var _tag_at: Dictionary = {}     # perk id -> msec of its last tag (tag_gap_s between two of one tonic)
## Tags shown this match (tests, the dev overlay).
var tags_shown: int = 0
var _font: Font
var _cap_size: float = 40.0
var _gap: float = 8.0


func _init() -> void:
	layer = 11


func _ready() -> void:
	_font = MenuKit.stamp_font()
	_cap_size = float(MenuKit.hud("perk_cap", 40.0))
	_gap = float(MenuKit.hud("perk_gap", 8.0))
	_row = Control.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuKit.apply_theme(_row)
	add_child(_row)
	_edge = TextureRect.new()
	_edge.name = "ProcEdge"
	_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge.stretch_mode = TextureRect.STRETCH_SCALE
	_edge.texture = _edge_texture()
	_edge.modulate = Color(1, 1, 1, 0)
	add_child(_edge)
	_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tags = Control.new()
	_tags.name = "ProcTags"
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tags)
	GLBus.perks_changed.connect(_on_perks_changed)
	PerkManager.perk_proc.connect(_on_perk_proc)
	get_viewport().size_changed.connect(_layout)
	_rebuild()


## The player whose caps this row shows: the local one (1 solo / host, the client's own id in co-op).
func shown_pid() -> int:
	if player_id > 0:
		return player_id
	return maxi(1, Net.local_player_id())


func _on_perks_changed(pid: int) -> void:
	if pid == shown_pid():
		_rebuild()


func _on_perk_proc(pid: int, perk_id: StringName, _effect: StringName) -> void:
	if pid != shown_pid():
		return
	for c: Node in _row.get_children():
		if c is BottleCap and (c as BottleCap).perk_id == perk_id and not c.is_queued_for_deletion():
			(c as BottleCap).pop()
			_show_tag(c as BottleCap, perk_id, _effect)


## A clear middle and a soft rim: tinted with the tonic's colour for a beat when one of its effects fires.
static func _edge_texture() -> GradientTexture2D:
	var g: Gradient = Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 1)])
	var t: GradientTexture2D = GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 1.0)
	t.width = 128
	t.height = 72
	return t


## What `effect` of `perk_id` reads as beside its cap ("" when that proc has no tag: the cap just pops).
static func tag_text(perk_id: StringName, effect: StringName) -> String:
	return str(PerkFx.cue_row(perk_id, effect).get("text", ""))


## The tag over `cap`: the effect's name in the tonic's colour, rising a little and fading over tag_seconds; the
## screen's edge takes the colour for a beat. One tag per tonic at a time, tag_gap_s apart.
func _show_tag(cap: BottleCap, perk_id: StringName, effect: StringName) -> void:
	var text: String = tag_text(perk_id, effect)
	if text == "":
		return
	var C: Dictionary = PerkFx.cfg()
	var now: int = Time.get_ticks_msec()
	if now - int(_tag_at.get(perk_id, -100000)) < int(float(C.get("tag_gap_s", 0.35)) * 1000.0):
		return
	_tag_at[perk_id] = now
	var old: Variant = _tag_of.get(perk_id)   # (untyped: the last tag has usually faded and freed itself by now)
	if is_instance_valid(old) and not (old as Node).is_queued_for_deletion():
		(old as Node).queue_free()
	var col: Color = PerkFx.perk_color(perk_id)
	if col.get_luminance() < 0.3:
		col = col.lightened(0.5)   # (a dark enamel would not read on a dark scene)
	var tag: Label = Label.new()
	tag.text = text
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_font_override("font", _font)
	tag.add_theme_font_size_override("font_size", maxi(12, int(_cap_size * 0.42)))
	tag.add_theme_color_override("font_color", col)
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	tag.add_theme_constant_override("outline_size", 5)
	var live: int = 0
	for other: Node in _tags.get_children():
		if not other.is_queued_for_deletion():
			live += 1   # tags of neighbouring caps are wider than a cap: each new one starts a line higher
	_tags.add_child(tag)
	var at: Vector2 = _row.position + cap.position + Vector2(0.0, -_cap_size * (0.62 + 0.5 * float(mini(live, 3))))
	tag.position = at
	_tag_of[perk_id] = tag
	tags_shown += 1
	var secs: float = maxf(0.2, float(C.get("tag_seconds", 1.6)))
	var tw: Tween = tag.create_tween().set_parallel()
	tw.tween_property(tag, "position:y", at.y - _cap_size * 0.45, secs).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(tag, "modulate:a", 0.0, secs * 0.4).set_delay(secs * 0.6)
	tw.chain().tween_callback(tag.queue_free)
	var peak: float = float(C.get("edge_alpha", 0.22)) * (0.5 if bool(GLSettings.values.get("reduce_motion", false)) else 1.0)
	if peak > 0.0:
		if _edge_tw != null:
			_edge_tw.kill()
		_edge.modulate = Color(col, peak)
		_edge_tw = create_tween()
		_edge_tw.tween_property(_edge, "modulate:a", 0.0, maxf(0.1, float(C.get("edge_seconds", 0.45))))


## The row's top-left: the HUD margin from the left, above the round stamp (stamp height ~ the stamp size x 1.3
## plus its border) by perk_row_gap.
func _layout() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var m: Vector2 = MenuKit.hud_margin(vp)
	var stamp_h: float = float(MenuKit.size("hud_stamp")) * 1.3 + float(MenuKit.hud("stamp_border", 5)) * 2.0 + 8.0
	_row.position = Vector2(m.x + 2.0, vp.y - m.y - stamp_h - float(MenuKit.hud("perk_row_gap", 14.0)) - _cap_size)


func _rebuild() -> void:
	for c: Node in _row.get_children():
		c.queue_free()
	var i: int = 0
	var pid: int = shown_pid()
	for perk_id: Variant in PerkManager.owned(pid):
		var cap: BottleCap = BottleCap.new()
		cap.perk_id = StringName(perk_id)
		cap.tier = PerkManager.tier_of(pid, StringName(perk_id))
		cap.sealed = PerkManager.is_sealed(pid, StringName(perk_id))
		cap.font = _font
		cap.size = Vector2(_cap_size, _cap_size)
		var per: int = maxi(1, int(MenuKit.hud("perk_row_max", 8.0)))   # (T-637: no perk limit, so the row wraps upward, clear of the subtitles)
		cap.position = Vector2(float(i % per) * (_cap_size + _gap), -float(i / per) * (_cap_size + _gap))
		cap.tooltip_text = PerkManager.tier_name(StringName(perk_id), cap.tier)
		_row.add_child(cap)
		cap.pop()
		i += 1
	_layout()


class BottleCap extends Control:
	var font: Font
	var perk_id: StringName = &""
	var tier: int = 1
	var sealed: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func pop() -> void:
		pivot_offset = size * 0.5
		scale = Vector2(1.6, 1.6)
		var tw: Tween = create_tween()
		tw.tween_property(self, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func _draw() -> void:
		var r: float = size.x * 0.5
		draw_circle(size * 0.5 + Vector2(1.5, 3.0), r + 1.0, Color(0, 0, 0, 0.45))   # the drop shadow (snow)
		# the gold ring: a tonic kept through a down (a tonic bottle's measure, T-121), as on a bot's bonus perk
		PerkCap.draw_cap(self, size * 0.5, r, perk_id, sealed, font, 1.0, tier)
