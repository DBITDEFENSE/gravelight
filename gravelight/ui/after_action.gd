class_name AfterAction
extends CanvasLayer
## UPDATE 22 section 8 (T-305): the After-Action Report, the shared end screen. It replaces the game-over summary:
## one column per human (solo: one column) with the player's card, survivor, kills / headshots / downs / revives /
## Scrip, medals and their XP bar; every bar fills at the same moment, with rank-ups and unlocks per player. Under
## the columns: the squad awards, this match's Squad Order and Deployment progress, and the Play Again vote online.
##
## Where the numbers come from:
##  - the ledger (kills, headshots ...) is the match stats' "players" block the host shares at game over;
##  - each peer's XP / rank / medals / unlocks are its own ProfileSave.last_summary, trimmed (trim_summary) and sent to
##    the host (Net.send_summary -> _rpc_summary), which shares the set (_rpc_summaries). The screen trusts each peer's
##    numbers, as rank is trusted today; trimming only keeps a hostile peer from sending a wall of text.
##  - a peer whose summary hasn't arrived after `wait_s` shows its stats without the XP.
## Data: data/gravelight/after_action.json. The pure parts (trim_summary, awards, fill_plan, fill_at) are static and
## unit-tested (test_after_action).

signal restart_requested
signal menu_requested
## The player voted Leave on the Play Again panel (MapRoot takes them out of the match).
signal leave_requested

const PATH: String = "res://data/gravelight/after_action.json"
## Section 6's panel (T-303), used when it exists; before it lands the screen has the old buttons.
const PLAY_AGAIN_PANEL: String = "res://gravelight/ui/play_again_panel.gd"
const CLOSING_LINE: String = "The account is closed."
const INK: Color = Color(0.2, 0.13, 0.09)
const GOLD: Color = Color(0.95, 0.86, 0.55)
const PURPLE: Color = Color(0.62, 0.45, 0.85)
const STAT_ROWS: Array = [["Kills", &"kills"], ["Headshots", &"headshots"], ["Downs", &"downs"], ["Revives", &"revives"],
	["Scrip", &"scrip"]]
const INT_KEYS: PackedStringArray = ["xp", "base_xp", "squad_bonus_xp"]
const LEVEL_KEYS: PackedStringArray = ["dossier_before", "dossier_after", "veteran_before", "veteran_after", "prestige"]
const RANK_KEYS: PackedStringArray = ["rank_before", "rank_after"]
const STRING_LISTS: PackedStringArray = ["challenges", "unlocks", "camos", "map_medals"]

static var _cfg: Dictionary = {}

## --- the live screen
var typed: Label = null
var columns: Dictionary = {}          # pid -> {"xp": VBoxContainer, "bar": ProgressBar, "rank": Label, "plan": Dictionary}
var shown_summaries: Dictionary = {}  # pid -> the trimmed summary the column shows (the smoke reads this)
var human_ids: Array = []
var play_again: Control = null
var stats_in: Dictionary = {}
var _age: float = 0.0
var _fill_t: float = 0.0
var _cue_done: bool = false
var _local_pid: int = 1
var _reduce: bool = false
var _content: VBoxContainer = null
var _awards_box: VBoxContainer = null
var _bar_style: StyleBoxFlat = null


func _init() -> void:
	name = "AfterAction"
	layer = 40   # over the HUD (10-15), the subtitles and the pause page, as the game-over screen was
	process_mode = Node.PROCESS_MODE_ALWAYS


# ================================================================== pure logic (static, tested)

static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var text: String = FileAccess.get_file_as_string(PATH)
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		_cfg = parsed if parsed is Dictionary else {"caps": {}, "awards": []}
	return _cfg


static func _cap(key: String, fallback: int) -> int:
	return int((cfg().get("caps", {}) as Dictionary).get(key, fallback))


static func _int(v: Variant, lo: int, hi: int) -> int:
	if v is int or v is float or v is bool:
		var f: float = float(v)
		if is_nan(f):
			return lo
		return clampi(int(clampf(f, float(lo), float(hi))), lo, hi)
	return lo


static func _frac(v: Variant) -> float:
	if v is int or v is float:
		var f: float = float(v)
		if is_nan(f) or is_inf(f):
			return 0.0
		return clampf(f, 0.0, 1.0)
	return 0.0


## A display string from the network: control characters become spaces, cut to the data's text_max.
static func _text(v: Variant) -> String:
	var s: String = str(v)
	var out: String = ""
	for i: int in s.length():
		out += " " if s.unicode_at(i) < 32 else s[i]
	return out.strip_edges().left(_cap("text_max", 90))


## An id from the network: lowercase letters, digits and underscores only.
static func _id(v: Variant) -> String:
	var s: String = str(v).to_lower().left(_cap("id_max", 48))
	var out: String = ""
	for i: int in s.length():
		var c: String = s[i]
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_":
			out += c
	return out


## A peer's shared summary, trimmed: numbers clamped, lists capped, ids only (names come from our own data, free
## text is cut and cleaned). Anything that isn't a dictionary gives an empty summary ({"v": 1}); a practice match
## gives {"v": 1, "practice": true}. Pure.
static func trim_summary(d: Variant) -> Dictionary:
	var out: Dictionary = {"v": 1}
	if not (d is Dictionary):
		return out
	var src: Dictionary = d
	if bool(src.get("practice", false)):
		out["practice"] = true
		return out
	var imax: int = _cap("int_max", 100000000)
	var lmax: int = _cap("list_max", 12)
	for k: String in INT_KEYS:
		if src.has(k):
			out[k] = _int(src[k], 0, imax)
	for k2: String in LEVEL_KEYS:
		if src.has(k2):
			out[k2] = _int(src[k2], 0, _cap("level_max", 1000))
	for k3: String in RANK_KEYS:
		if src.has(k3):
			out[k3] = _int(src[k3], 1, _cap("rank_max", 200))
	for k4: String in ["squad_bonus_pct"]:
		if src.has(k4):
			out[k4] = _int(src[k4], 0, 1000)
	if src.has("squad_others"):
		out["squad_others"] = _int(src["squad_others"], 0, 16)
	for k5: String in ["progress_before", "progress_after"]:
		if src.has(k5):
			out[k5] = _frac(src[k5])
	if src.has("same_squad"):
		out["same_squad"] = bool(src["same_squad"])
	if src.has("character"):
		out["character"] = _id(src["character"])
	if src.get("rank_ups", null) is Array:
		var ups: Array = []
		for u: Variant in src["rank_ups"]:
			if ups.size() < lmax:
				ups.append(_int(u, 1, _cap("rank_max", 200)))
		out["rank_ups"] = ups
	for k6: String in STRING_LISTS:
		if src.get(k6, null) is Array:
			var lst: Array = []
			for s: Variant in src[k6]:
				var t: String = _text(s)
				if t != "" and lst.size() < _cap("unlock_max", 12):
					lst.append(t)
			out[k6] = lst
	if src.get("medals", null) is Array:
		var meds: Array = []
		for m: Variant in src["medals"]:
			var mid: String = _id(m)
			if mid != "" and not meds.has(mid) and not MedalJudge.medal_def(mid).is_empty() and meds.size() < _cap("medal_max", 12):
				meds.append(mid)
		out["medals"] = meds
	if src.get("weapon_levels", null) is Array:
		var wls: Array = []
		for w: Variant in src["weapon_levels"]:
			if w is Dictionary and wls.size() < _cap("weapon_levels_max", 6):
				var wid: String = _id((w as Dictionary).get("weapon", ""))
				if wid != "":
					wls.append({"weapon": wid, "before": _int((w as Dictionary).get("before", 0), 0, 1000),
						"after": _int((w as Dictionary).get("after", 0), 0, 1000)})
		out["weapon_levels"] = wls
	if src.get("deployment", null) is Dictionary:
		var dp: Dictionary = src["deployment"]
		out["deployment"] = {"id": _id(dp.get("id", "")), "name": _text(dp.get("name", "")),
			"tier_before": _int(dp.get("tier_before", 0), 0, 1000), "tier_after": _int(dp.get("tier_after", 0), 0, 1000),
			"claimable": _int(dp.get("claimable", 0), 0, 1000)}
	if src.get("tokens", null) is Dictionary:
		out["tokens"] = {"available": _int((src["tokens"] as Dictionary).get("available", 0), 0, imax)}
	if src.get("squad_orders", null) is Array:
		var rows: Array = []
		for r: Variant in src["squad_orders"]:
			if not (r is Dictionary) or rows.size() >= _cap("order_max", 8):
				continue
			var rid: String = _id((r as Dictionary).get("id", ""))
			var known: Dictionary = ChallengeBoard.row(rid)
			if rid == "" or known.is_empty():
				continue   # ids only: an order we don't know isn't shown (and a Sealed Order never leaks a name)
			rows.append({"id": rid, "name": str(known.get("name", rid)), "before": _int(r.get("before", 0), 0, imax),
				"after": _int(r.get("after", 0), 0, imax), "target": maxi(1, _int(r.get("target", 1), 0, imax)),
				"done": bool(r.get("done", false)), "total": _int(r.get("total", 0), 0, imax)})
		out["squad_orders"] = rows
	return out


## A whole shared set ({pid: summary}) trimmed: int pids 1..16 only, at most 16 entries. Pure.
static func trim_set(d: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (d is Dictionary):
		return out
	for k: Variant in (d as Dictionary).keys():
		if (k is int or k is float) and int(k) >= 1 and int(k) <= 16 and out.size() < 16:
			out[int(k)] = trim_summary((d as Dictionary)[k])
	return out


static func _stat(row: Dictionary, key: String) -> int:
	if row.has(key):
		return int(row[key])
	if row.has(StringName(key)):
		return int(row[StringName(key)])
	return 0


## One player's ledger line from the match stats' players block (int / String / StringName keys all read).
static func player_row(players: Dictionary, pid: int) -> Dictionary:
	var row: Dictionary = {}
	if players.has(pid) and players[pid] is Dictionary:
		row = players[pid]
	elif players.has(str(pid)) and players[str(pid)] is Dictionary:
		row = players[str(pid)]
	var out: Dictionary = {}
	for k: String in ["kills", "headshots", "marke_kills", "scrip", "downs", "revives", "doors", "boards"]:
		out[k] = _stat(row, k)
	return out


static func _award_value(rule: Dictionary, row: Dictionary) -> int:
	if rule.has("score"):
		var total: int = 0
		for k: Variant in (rule["score"] as Dictionary).keys():
			total += int(row.get(str(k), 0)) * int((rule["score"] as Dictionary)[k])
		return total
	if rule.has("sum"):
		var s: int = 0
		for k2: Variant in rule["sum"]:
			s += int(row.get(str(k2), 0))
		return s
	return int(row.get(str(rule.get("stat", "")), 0))


## The squad awards: [{id, name, desc, pids: [..], value}] in the data's order. `players` is the match stats' players
## block, `humans` the pids that can win (bots never do). The highest value wins (the lowest for a `lowest` rule),
## ties are shared, `min` must be met, and a squad smaller than min_players gets none. Pure.
static func awards(players: Dictionary, humans: Array) -> Array:
	var out: Array = []
	var c: Dictionary = cfg()
	var default_min: int = int(c.get("awards_min_players", 2))
	for a: Variant in c.get("awards", []):
		if not (a is Dictionary):
			continue
		var rule: Dictionary = (a as Dictionary).get("rule", {})
		if humans.size() < int(rule.get("min_players", default_min)) or humans.is_empty():
			continue
		var lowest: bool = bool(rule.get("lowest", false))
		var vals: Dictionary = {}
		var best: int = 0
		var first: bool = true
		for pid: Variant in humans:
			var v: int = _award_value(rule, player_row(players, int(pid)))
			vals[int(pid)] = v
			if first or (v < best if lowest else v > best):
				best = v
				first = false
		if not lowest and best < int(rule.get("min", 1)):
			continue
		var winners: Array = []
		for pid2: Variant in humans:
			if int(vals[int(pid2)]) == best:
				winners.append(int(pid2))
		winners.sort()
		out.append({"id": str((a as Dictionary).get("id", "")), "name": str((a as Dictionary).get("name", "")),
			"desc": str((a as Dictionary).get("desc", "")), "pids": winners, "value": best})
	return out


## One player's XP bar plan from their summary: {has, practice, xp, rank_before, rank_after, ups, before, after}.
## `ups` is the number of rank-ups the bar passes (the shared list when there is one, else the rank difference).
static func fill_plan(summary: Dictionary) -> Dictionary:
	if summary.is_empty() or bool(summary.get("practice", false)) or not summary.has("progress_after"):
		return {"has": false, "practice": bool(summary.get("practice", false)), "xp": 0, "rank_before": 1, "rank_after": 1,
			"ups": 0, "before": 0.0, "after": 0.0}
	var rb: int = int(summary.get("rank_before", 1))
	var ra: int = int(summary.get("rank_after", rb))
	var ups: int = (summary.get("rank_ups", []) as Array).size()
	if ups == 0:
		ups = maxi(0, ra - rb)
	return {"has": true, "practice": false, "xp": int(summary.get("xp", 0)), "rank_before": rb, "rank_after": ra, "ups": ups,
		"before": float(summary.get("progress_before", 0.0)), "after": float(summary.get("progress_after", 0.0))}


## The bar at fill time t (0..1): {rank, value}. Every bar of the screen is read at the same t, so they fill together.
## With rank-ups it runs to the end of the bar, wraps, and stops at progress_after. Pure.
static func fill_at(plan: Dictionary, t: float) -> Dictionary:
	var rb: int = int(plan.get("rank_before", 1))
	var before: float = float(plan.get("before", 0.0))
	var after: float = float(plan.get("after", 0.0))
	var ups: int = int(plan.get("ups", 0))
	var tt: float = clampf(t, 0.0, 1.0)
	if ups <= 0:
		return {"rank": rb, "value": lerpf(before, maxf(before, after), tt)}
	var first: float = 1.0 - before
	var span: float = first + float(ups - 1) + after
	var u: float = tt * span
	if u < first:
		return {"rank": rb, "value": before + u}
	u -= first
	if u >= float(ups - 1):
		return {"rank": rb + ups, "value": clampf(u - float(ups - 1), 0.0, after)}
	return {"rank": rb + 1 + int(u), "value": u - floorf(u)}


## The humans the screen has a column for: online the roster's humans, solo the local player.
static func humans_now() -> Array:
	if Net.is_online():
		var out: Array = []
		for pid: int in Net.human_pids():
			out.append(pid)
		if not out.has(Net.local_player_id()):
			out.append(Net.local_player_id())
		out.sort()
		return out
	return [Net.local_player_id()]


# ================================================================== the screen

## Builds the report. `stats` is the match stats the host shared (with the "players" block).
func show_stats(stats: Dictionary, map_name: String, seconds: float) -> void:
	stats_in = stats
	_reduce = bool(GLSettings.values.get("reduce_motion", false))
	_local_pid = Net.local_player_id()
	human_ids = humans_now()
	var font: Font = MenuKit.type_font()
	var stamp: Font = MenuKit.stamp_font()
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 0.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuKit.apply_theme(bg)
	add_child(bg)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	MenuKit.apply_theme(scroll)
	add_child(scroll)
	var center: CenterContainer = CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Report"
	box.custom_minimum_size = Vector2(1180, 0)
	box.add_theme_constant_override("separation", 10)
	box.modulate.a = 0.0
	center.add_child(box)
	_content = box
	var title: Label = Label.new()
	title.text = "SQUAD EVACUATED" if bool(stats.get("evacuated",false)) else "AFTER-ACTION REPORT"
	title.add_theme_font_override("font", stamp)
	title.add_theme_font_size_override("font_size", MenuKit.size("display"))
	title.add_theme_color_override("font_color", Color(0.65, 0.1, 0.09))
	MenuKit.outline(title, "stamp")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var r: int = int(stats.get(&"round", stats.get("round", 0)))
	var sub: Label = Label.new()
	sub.text = "%s  ·  %d round%s  ·  %d:%02d" % [map_name, r, "" if r == 1 else "s", int(seconds) / 60, int(seconds) % 60]
	sub.add_theme_font_override("font", font)
	sub.add_theme_font_size_override("font_size", MenuKit.px(28))
	MenuKit.outline(sub, "menu")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	# the columns: one per human, on a ruled page
	var page: PanelContainer = PanelContainer.new()
	var psb: StyleBoxFlat = MenuKit.paper_box(0.97)
	psb.set_content_margin_all(18)
	page.add_theme_stylebox_override("panel", psb)
	box.add_child(page)
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Columns"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)
	page.add_child(row)
	_bar_style = StyleBoxFlat.new()
	_bar_style.bg_color = Color(0.62, 0.09, 0.08)
	var players: Dictionary = stats.get(&"players", stats.get("players", {})) as Dictionary
	for pid: Variant in human_ids:
		row.add_child(_build_column(int(pid), players, font, human_ids.size()))
	_build_extras(box, players, font)
	_build_moments(box, MatchMoments.last_record)   # UPDATE 32 (T-402): absent when the match saved no still
	typed = Label.new()
	typed.name = "Closing"
	typed.text = CLOSING_LINE
	typed.visible_characters = 0
	typed.add_theme_font_override("font", font)
	typed.add_theme_font_size_override("font_size", 28)
	typed.add_theme_color_override("font_color", MenuKit.PAPER)
	MenuKit.outline(typed, "menu")
	typed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(typed)
	var focus: Control = _build_buttons(box, font)
	if Net.is_online() and not Net.summaries_changed.is_connected(_on_summaries_changed):
		Net.summaries_changed.connect(_on_summaries_changed)
	_send_own_summary()
	var tw: Tween = create_tween()
	tw.tween_property(bg, "color:a", 0.86, 0.6 if not _reduce else 0.01)
	tw.parallel().tween_property(box, "modulate:a", 1.0, 0.8 if not _reduce else 0.01).set_delay(0.3 if not _reduce else 0.0)
	tw.tween_callback(func() -> void:
		if focus != null and is_instance_valid(focus) and not (focus is Button and (focus as Button).disabled):
			focus.grab_focus())
	for i: int in CLOSING_LINE.length():
		tw.tween_interval(0.04 if not _reduce else 0.0)
		tw.tween_callback(func() -> void:
			typed.visible_characters = i + 1
			if CLOSING_LINE[i] != " " and not _reduce:
				AudioDirector.play_2d("ui_tick", -4.0, 0.08))
	if _reduce:
		_fill_t = 1.0
		_apply_fill()


func _exit_tree() -> void:
	if Net.summaries_changed.is_connected(_on_summaries_changed):
		Net.summaries_changed.disconnect(_on_summaries_changed)


## This peer's own summary goes to the host (online); the host's own and a solo run's stay local.
func _send_own_summary() -> void:
	if Net.is_online():
		Net.send_summary(ProfileSave.last_summary)
	else:
		Net.summaries = {_local_pid: trim_summary(ProfileSave.last_summary)}


## The summary the column of `pid` shows: this peer's own from the profile, the others from the shared set.
func summary_of(pid: int) -> Dictionary:
	if pid == _local_pid:
		return trim_summary(ProfileSave.last_summary)
	var s: Variant = Net.summaries.get(pid, null)
	return s as Dictionary if s is Dictionary else {}


func _build_column(pid: int, players: Dictionary, font: Font, count: int) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.name = "Player%d" % pid
	col.add_theme_constant_override("separation", 6)
	col.custom_minimum_size = Vector2(maxi(220, 1100 / maxi(1, count) - 20) if count > 1 else 520, 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var wide: float = col.custom_minimum_size.x
	var card: TextureRect = TextureRect.new()
	card.name = "Card"
	card.texture = PlayerCard.for_pid(pid, PlayerCard.Size.MEDIUM if count > 2 else PlayerCard.Size.LARGE)
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var tex_size: Vector2 = card.texture.get_size() if card.texture != null else Vector2(360, 120)
	card.custom_minimum_size = Vector2(wide, wide * tex_size.y / maxf(1.0, tex_size.x))
	col.add_child(card)
	var who: Label = Label.new()
	who.name = "Survivor"
	who.text = "%s as %s" % [Net.label_name(pid), Net.display_name(pid)] if Net.label_name(pid) != Net.display_name(pid) else Net.display_name(pid)
	who.add_theme_font_override("font", font)
	who.add_theme_font_size_override("font_size", 22)
	who.add_theme_color_override("font_color", INK)
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	who.clip_text = true
	col.add_child(who)
	var prow: Dictionary = player_row(players, pid)
	var grid: GridContainer = GridContainer.new()
	grid.name = "Stats"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	col.add_child(grid)
	for sr: Array in STAT_ROWS:
		var l: Label = _small(str(sr[0]), font, INK, HORIZONTAL_ALIGNMENT_LEFT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		grid.add_child(_small(_thousands(int(prow.get(str(sr[1]), 0))), MenuKit.mono_font(), INK, HORIZONTAL_ALIGNMENT_RIGHT))
	var meds: VBoxContainer = VBoxContainer.new()
	meds.name = "Medals"
	col.add_child(meds)
	var xp_box: VBoxContainer = VBoxContainer.new()
	xp_box.name = "XP"
	xp_box.add_theme_constant_override("separation", 4)
	col.add_child(xp_box)
	columns[pid] = {"xp": xp_box, "medals": meds, "bar": null, "rank": null, "plan": {}, "font": font, "wide": wide}
	_fill_column(pid)
	return col


## (Re)builds the XP and medal part of a column from the summary it has now (or "waiting...").
func _fill_column(pid: int) -> void:
	var c: Dictionary = columns[pid]
	var xp_box: VBoxContainer = c["xp"]
	var meds: VBoxContainer = c["medals"]
	var font: Font = c["font"]
	for n: Node in xp_box.get_children():
		n.queue_free()
	for n2: Node in meds.get_children():
		n2.queue_free()
	c["bar"] = null
	c["rank"] = null
	var sm: Dictionary = summary_of(pid)
	if sm.is_empty():
		shown_summaries.erase(pid)
		var waiting: bool = _age < float(cfg().get("wait_s", 6.0))
		xp_box.add_child(_small("waiting..." if waiting else "(no XP report from this player)", font,
			Color(0.45, 0.35, 0.3), HORIZONTAL_ALIGNMENT_CENTER))
		return
	shown_summaries[pid] = sm
	var plan: Dictionary = fill_plan(sm)
	c["plan"] = plan
	for mid: Variant in sm.get("medals", []):
		meds.add_child(_small("Medal: %s" % str(MedalJudge.medal_def(str(mid)).get("name", mid)), font, Color(0.55, 0.38, 0.05), HORIZONTAL_ALIGNMENT_CENTER))
	if bool(plan["practice"]):
		xp_box.add_child(_small("Easter Egg Mode: practice, no progress", font, INK, HORIZONTAL_ALIGNMENT_CENTER))
		return
	if not bool(plan["has"]):
		xp_box.add_child(_small("(no XP this match)", font, Color(0.45, 0.35, 0.3), HORIZONTAL_ALIGNMENT_CENTER))
		return
	var bonus: String = ""
	if int(sm.get("squad_bonus_pct", 0)) > 0:
		bonus = "  (squad bonus +%d%%)" % int(sm["squad_bonus_pct"])
	xp_box.add_child(_small("+%s XP%s" % [_thousands(int(plan["xp"])), bonus], font, Color(0.5, 0.36, 0.05), HORIZONTAL_ALIGNMENT_CENTER))
	var coupons: Variant = ProfileSave.last_summary.get("coupons", null) if pid == _local_pid else null
	if coupons is Dictionary and int((coupons as Dictionary).get("total", 0)) > 0:   # UPDATE 30 (T-399): the Store's Coupons this match paid (your own column only; never on the wire)
		xp_box.add_child(_small("+%s for the Store" % StoreCatalog.amount_text(int((coupons as Dictionary)["total"])), font, Color(0.5, 0.36, 0.05), HORIZONTAL_ALIGNMENT_CENTER))
	var rank_l: Label = _small("Rank %d" % int(plan["rank_before"]), font, INK, HORIZONTAL_ALIGNMENT_CENTER)
	rank_l.name = "Rank"
	xp_box.add_child(rank_l)
	var pb: ProgressBar = ProgressBar.new()
	pb.name = "Bar"
	pb.max_value = 1.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(maxf(160.0, float(c["wide"]) - 20.0), 10)
	pb.add_theme_stylebox_override("fill", _bar_style)
	pb.value = float(plan["before"])
	xp_box.add_child(pb)
	c["bar"] = pb
	c["rank"] = rank_l
	var lines: PackedStringArray = []
	if int(plan["ups"]) > 0:
		lines.append("Rank up! Rank %d" % int(plan["rank_after"]))
	if int(sm.get("veteran_after", 0)) > int(sm.get("veteran_before", 0)):
		lines.append("Veteran Level %d" % int(sm["veteran_after"]))
	for ch: Variant in sm.get("challenges", []):
		lines.append("Challenge complete: " + str(ch))
	for wl: Variant in sm.get("weapon_levels", []):
		lines.append("%s: weapon level %d" % [ProfileSave.weapon_name(str((wl as Dictionary)["weapon"])), int((wl as Dictionary)["after"])])
	for u: Variant in sm.get("unlocks", []):
		if not lines.has("Unlocked: " + str(u)):
			lines.append("Unlocked: " + str(u))
	var cap: int = int(cfg().get("column_lines_max", 4))
	for i: int in mini(lines.size(), cap):
		var l: Label = _small(lines[i], font, PURPLE.darkened(0.25), HORIZONTAL_ALIGNMENT_CENTER)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = float(c["wide"]) - 10.0
		xp_box.add_child(l)
	if lines.size() > cap:
		xp_box.add_child(_small("+%d more" % (lines.size() - cap), font, PURPLE.darkened(0.25), HORIZONTAL_ALIGNMENT_CENTER))
	_apply_fill()


func _small(text: String, font: Font, col: Color, align: int) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align as HorizontalAlignment
	return l


## Squad awards, the bots' line, this match's Squad Orders and the Deployment.
func _build_extras(box: VBoxContainer, players: Dictionary, font: Font) -> void:
	_awards_box = VBoxContainer.new()
	_awards_box.name = "Awards"
	_awards_box.add_theme_constant_override("separation", 2)
	box.add_child(_awards_box)
	var personal: Dictionary = ProfileSave.last_summary.get("record",{})
	if not personal.is_empty():
		var details := PackedStringArray()
		for item in cfg().get("more_rows",[]):
			var n := int(personal.get(item[1],0))
			if n > 0:
				details.append("%s %s" % [item[0],_thousands(n)])
		if not details.is_empty():
			_awards_box.add_child(_small("    ·    ".join(details),font,INK,HORIZONTAL_ALIGNMENT_CENTER))
	var aw: Array = awards(players, human_ids)
	if not aw.is_empty():
		var parts: PackedStringArray = []
		for a: Dictionary in aw:
			var names: PackedStringArray = []
			for p: Variant in a["pids"]:
				names.append(Net.label_name(int(p)))
			parts.append("%s: %s" % [str(a["name"]), " & ".join(names)])
		for i: int in range(0, parts.size(), 3):
			var chunk: PackedStringArray = parts.slice(i, i + 3)
			var l: Label = _small("   ·   ".join(chunk), font, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
			l.add_theme_font_size_override("font_size", 24)
			MenuKit.outline(l, "menu")
			_awards_box.add_child(l)
	# the bots' numbers, one line (they have no column and earn no XP)
	var bk: int = 0
	var br: int = 0
	for k: Variant in players.keys():
		if not human_ids.has(int(str(k))):
			var pr: Dictionary = player_row(players, int(str(k)))
			bk += int(pr["kills"])
			br += int(pr["revives"])
	if bk > 0 or br > 0:
		var bl: Label = _small("The bots: %s kills, %d revives (bots earn no XP)" % [_thousands(bk), br], font, MenuKit.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
		bl.name = "Bots"
		MenuKit.outline(bl, "menu")
		box.add_child(bl)
	# this match's Squad Orders and Deployment, from the local summary
	var mine: Dictionary = summary_of(_local_pid)
	for o: Variant in mine.get("squad_orders", []):
		var od: Dictionary = o
		var t: String = "Squad Order: %s  %d / %d%s" % [str(od["name"]), int(od["after"]), int(od["target"]),
			"   DONE" if bool(od["done"]) else "   (+%d this match)" % int(od["total"])]
		var ol: Label = _small(t, font, PURPLE.lightened(0.2), HORIZONTAL_ALIGNMENT_CENTER)
		ol.name = "Order_%s" % str(od["id"])
		MenuKit.outline(ol, "menu")
		box.add_child(ol)
	var dp: Dictionary = mine.get("deployment", {}) as Dictionary
	if not dp.is_empty() and str(dp.get("name", "")) != "":
		var dl: Label = _small("Deployment: %s, tier %d%s" % [str(dp["name"]), int(dp["tier_after"]),
			(" (up from %d)" % int(dp["tier_before"])) if int(dp["tier_after"]) > int(dp["tier_before"]) else ""], font, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		dl.name = "Deployment"
		MenuKit.outline(dl, "menu")
		box.add_child(dl)


## UPDATE 32 (T-402): the "Best moments" strip: this player's saved stills of the match (MatchMoments), each with its
## line as the tooltip, and a quiet Open folder. Nothing at all when there is no still (headless, the setting off, a
## short match): the screen is then exactly as before. Returns the strip (null when absent).
func _build_moments(box: VBoxContainer, rec: Dictionary) -> Control:
	var items: Array = MatchMoments.strip_items(rec)
	if items.is_empty():
		return null
	var thumb_w: int = int(MatchMoments.cfg().get("thumb_width", 192))
	var card: PanelContainer = MenuKit.card("m")
	card.name = "BestMoments"
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", MenuKit.gap("s"))
	card.add_child(col)
	col.add_child(MenuKit.heading("Best moments"))
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Stills"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", MenuKit.gap("s"))
	col.add_child(row)
	for it: Variant in items:
		var img: Image = Image.load_from_file(str((it as Dictionary)["path"]))
		if img == null or img.is_empty():
			continue
		var h: int = maxi(1, roundi(float(img.get_height()) * float(thumb_w) / float(maxi(1, img.get_width()))))
		img.resize(thumb_w, h, Image.INTERPOLATE_BILINEAR)
		var tr: TextureRect = TextureRect.new()
		tr.texture = ImageTexture.create_from_image(img)
		tr.custom_minimum_size = Vector2(thumb_w, h)
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.tooltip_text = str((it as Dictionary)["line"])
		tr.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(tr)
	if row.get_child_count() == 0:
		card.free()
		return null
	if DisplayServer.get_name() != "headless":
		var dir: String = str(rec.get("dir", ""))
		col.add_child(MenuKit.quiet_button("Open folder", func() -> void: OS.shell_open(ProjectSettings.globalize_path(dir))))
	box.add_child(card)
	return card


## The Play Again vote online (section 6's panel when it exists), else the old buttons. Returns the control to focus.
func _build_buttons(box: VBoxContainer, font: Font) -> Control:
	if Net.is_online() and ResourceLoader.exists(PLAY_AGAIN_PANEL) and Net.has_signal("play_again_changed"):
		var panel_script: Script = load(PLAY_AGAIN_PANEL) as Script
		if panel_script != null:
			play_again = panel_script.new() as Control
			if play_again.has_signal("chose"):
				play_again.connect("chose", func(c: String) -> void:
					if c == "leave":
						leave_requested.emit())
			box.add_child(play_again)
			return play_again.call("first_button") as Control if play_again.has_method("first_button") else null
		play_again = null
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 30)
	box.add_child(buttons)
	# Co-op without the vote: the host restarts everyone (same map) or takes the squad back to the lobby; a client can leave.
	var coop_client: bool = Net.is_client() and Net.in_match
	var again: Button = _button("Play again" if not Net.is_online() else ("Again, everyone" if Net.is_host() else "Host decides..."), font)
	again.name = "Again"
	again.disabled = coop_client
	again.pressed.connect(func() -> void: restart_requested.emit())
	buttons.add_child(again)
	var menu: Button = _button("Main menu" if not Net.is_online() else ("Back to lobby" if Net.is_host() else "Leave"), font)
	menu.name = "Menu"
	menu.pressed.connect(func() -> void: menu_requested.emit())
	buttons.add_child(menu)
	again.focus_neighbor_right = again.get_path_to(menu)
	menu.focus_neighbor_left = menu.get_path_to(again)
	return menu if coop_client else again


func _button(text: String, font: Font) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", MenuKit.size("subheading"))
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(240, 54)
	return b


static func _thousands(n: int) -> String:
	var s: String = str(absi(n))
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


# ================================================================== the XP fill (every bar reads the same t)

func _on_summaries_changed() -> void:
	for pid: Variant in columns.keys():
		if int(pid) != _local_pid:
			var have: bool = not summary_of(int(pid)).is_empty()
			if have != shown_summaries.has(int(pid)) or (have and shown_summaries[int(pid)] != summary_of(int(pid))):
				_fill_column(int(pid))


func _process(delta: float) -> void:
	if _content == null:
		return
	_age += delta
	# a column still waiting past wait_s changes its words
	for pid: Variant in columns.keys():
		if not shown_summaries.has(int(pid)) and (columns[pid]["xp"] as VBoxContainer).get_child_count() > 0 and _age >= float(cfg().get("wait_s", 6.0)) and _age - delta < float(cfg().get("wait_s", 6.0)):
			_fill_column(int(pid))
	var delay: float = float(cfg().get("fill_delay_s", 1.6))
	if _reduce:
		return
	if _age >= delay and _fill_t < 1.0:
		_fill_t = clampf((_age - delay) / maxf(0.1, float(cfg().get("fill_s", 2.4))), 0.0, 1.0)
		_apply_fill()
		if _fill_t >= 1.0 and not _cue_done:
			_cue_done = true
			for pid2: Variant in columns.keys():
				if int((columns[pid2]["plan"] as Dictionary).get("ups", 0)) > 0:
					AudioDirector.play_2d("ui_rank_up", 0.0, 0.0)
					break


## Every bar and rank label to the shared fill time.
func _apply_fill() -> void:
	for pid: Variant in columns.keys():
		var c: Dictionary = columns[pid]
		var bar: ProgressBar = c["bar"] as ProgressBar
		if bar == null or not is_instance_valid(bar):
			continue
		var f: Dictionary = fill_at(c["plan"], _fill_t)
		bar.value = float(f["value"])
		(c["rank"] as Label).text = "Rank %d" % int(f["rank"])


## What the lead's smoke reads: how many columns, and which pids have their XP report on screen.
func column_count() -> int:
	return columns.size()
