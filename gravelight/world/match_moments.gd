class_name MatchMoments
extends Node
## UPDATE 32 (T-402; docs/u32/t402_moments.md; data/gravelight/moments.json): the match's best moments. MapRoot
## attaches one per match on every peer; it listens to the facts the game already announces (kills, takedowns, boss
## kills, the airship coming down, the medals' clutch revive / last one standing / the rocket, the local player's
## health, the round), gives each candidate a kind and a score, keeps the best few and saves a still of each: this
## player's own view, the HUD's layers hidden for the one frame it is read from. At the end of the match (game over,
## or the map left any other way) it writes user://moments/<match id>/ with NN_<kind>.jpg, match.json and
## film_prompt.txt (a prompt for a 15-second realistic film made from the best still). Nothing goes over the network.
##
## Cost: no _process; a 0.5 s Timer settles the pending moments (a multi-kill still growing, a close call waiting to
## be survived) and reaps the JPEG tasks. One viewport readback per kept moment, never two inside min_readback_s; the
## scaling and the JPEG run on the WorkerThreadPool.
## A headless run, a _qa_ profile (ProfileSave.path is not the real one) and a test write under user://_qa_moments/
## and never read a frame (the record is kept, its file is ""). The Settings switch off (save_moments) or the data's
## enabled off: no node, nothing written.

const PATH: String = "res://data/gravelight/moments.json"
const REAL_ROOT: String = "user://moments/"
const QA_ROOT: String = "user://_qa_moments/"
const TICK_S: float = 0.5
const NUMBER_WORDS: PackedStringArray = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
	"ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]

static var _cfg: Dictionary = {}
## The last finished match's record (match.json's content plus "dir"), read by the after-action strip. Cleared when a
## match starts, so a match without moments never shows the one before.
static var last_record: Dictionary = {}

var map: Node = null
var map_id: String = ""
var map_name: String = ""
var root_dir: String = REAL_ROOT
var match_id: String = ""
## True when a real frame can be read (a windowed run on the owner's real profile).
var images: bool = false
var kept: Array = []               # the kept moments (dictionaries), in capture order
var pending: Dictionary = {}       # kind -> a moment still settling (multikill, close_call)
var local_pid: int = 1
## Tests: the clock (seconds; < 0 = the real clock), a stand-in for the frame grab (Callable(m, file) -> file), the
## local player's state, and the zone phrase.
var fake_now: float = -1.0
var capture_override: Callable = Callable()
var alive_override: int = -1       # -1 real, 0 down, 1 up
var zone_override: String = ""
var finished: bool = false

var _seq: int = 0
var _t0: float = 0.0
var _last_readback: float = -1000.0
var _tasks: Array = []             # WorkerThreadPool task ids not yet waited for
var _streak: Dictionary = {}       # {first, last, n, weapons: {id: count}, moment}
var _best_before: int = 0
var _best_noted: bool = false
var _ship: Object = null
var _timer: Timer = null


# ================================================================== data and pure rules (static, tested)

static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var text: String = FileAccess.get_file_as_string(PATH)
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		_cfg = parsed if parsed is Dictionary else {"enabled": false}
	return _cfg


static func kind_cfg(kind: String) -> Dictionary:
	return (cfg().get("kinds", {}) as Dictionary).get(kind, {}) as Dictionary


## The feature is on: the data's switch and the player's Settings switch.
static func is_on() -> bool:
	return bool(cfg().get("enabled", true)) and bool(GLSettings.values.get("save_moments", true))


## Where this run's moments go: the real folder only for a windowed run on the real profile.
static func default_root() -> String:
	if ProfileSave.path == ProfileSave.PATH and not ProfileSave.is_headless_run():
		return REAL_ROOT
	return QA_ROOT


static func can_read_frames(root: String) -> bool:
	return root == REAL_ROOT and DisplayServer.get_name() != "headless"


static func make_match_id(id: String, dt: Dictionary) -> String:
	var clean: String = ""
	for c: String in id.to_lower():
		clean += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" else "_"
	return "%04d%02d%02d_%02d%02d%02d_%s" % [int(dt.get("year", 2000)), int(dt.get("month", 1)), int(dt.get("day", 1)),
		int(dt.get("hour", 0)), int(dt.get("minute", 0)), int(dt.get("second", 0)), clean if clean != "" else "map"]


static func is_match_dir(dir_name: String) -> bool:
	var re: RegEx = RegEx.create_from_string("^\\d{8}_\\d{6}_[a-z0-9_]+$")
	return re.search(dir_name) != null


## Deletes the oldest match folders under `root` beyond `keep` (names sort by date). Only folders named like a match id
## directly under a moments root, only the files inside them; a folder holding anything else stays. Never `protect`.
## Returns how many were removed.
static func prune(root: String, keep: int, protect: String = "") -> int:
	if not root.begins_with("user://") or not root.contains("moments"):
		return 0
	var d: DirAccess = DirAccess.open(root)
	if d == null:
		return 0
	var names: Array = []
	for dn: String in d.get_directories():
		if is_match_dir(dn):
			names.append(dn)
	names.sort()
	names.reverse()
	var removed: int = 0
	for i: int in range(maxi(0, keep), names.size()):
		if str(names[i]) == protect:
			continue
		var sub: String = root.trim_suffix("/") + "/" + str(names[i])
		var sd: DirAccess = DirAccess.open(sub)
		if sd == null:
			continue
		if not sd.get_directories().is_empty():
			continue
		for fn: String in sd.get_files():
			sd.remove(fn)
		if DirAccess.remove_absolute(sub) == OK:
			removed += 1
	return removed


static func words(n: int) -> String:
	return NUMBER_WORDS[n] if n >= 0 and n < NUMBER_WORDS.size() else str(n)


static func capitalized(s: String) -> String:
	return s.left(1).to_upper() + s.substr(1) if s != "" else s


## A zone id as people say it: TAPROOM -> "in the taproom", A_QUAY -> "in the quay" ("" for none).
static func zone_phrase(zone_id: String) -> String:
	var z: String = zone_id.strip_edges()
	if z == "":
		return ""
	if z.length() > 2 and z[1] == "_" and z[0] >= "A" and z[0] <= "Z":
		z = z.substr(2)
	return "in the " + z.to_lower().replace("_", " ")


static func map_row(id: String) -> Dictionary:
	var maps: Dictionary = cfg().get("maps", {})
	return (maps.get(id, maps.get("default", {})) as Dictionary)


static func weapon_row(wid: String) -> Dictionary:
	if wid == "":
		return {}
	var w: Dictionary = GLData.table("weapons").get("weapons", {}) as Dictionary
	return w.get(wid, {}) as Dictionary


static func weapon_words(weapon_class: String) -> String:
	var ww: Dictionary = cfg().get("weapon_words", {})
	return str(ww.get(weapon_class, ww.get("", "a rifle")))


## A multi-kill's score: bigger (each kill past min_kills) and faster (the mean gap against gap_s) scores higher.
static func multikill_score(n: int, duration: float, k: Dictionary) -> float:
	var min_k: int = int(k.get("min_kills", 4))
	var gap: float = float(k.get("gap_s", 1.6))
	var nn: int = mini(n, int(k.get("max_kills", 20)))
	var pace: float = duration / float(maxi(1, nn - 1))
	var fast: float = clampf(1.0 - pace / maxf(0.01, gap), 0.0, 1.0)
	return float(k.get("base", 40)) + float(k.get("per_extra_kill", 10)) * float(maxi(0, nn - min_k)) + float(k.get("fast_bonus", 25)) * fast


static func multikill_line(n: int, duration: float, weapon_name: String, zone: String, round_n: int) -> String:
	var secs: String = "in under a second"
	if duration >= 1.0:
		var s: int = maxi(1, roundi(duration))
		secs = "in %s second%s" % [words(s), "" if s == 1 else "s"]
	var parts: PackedStringArray = ["%s kills %s" % [capitalized(words(n)), secs]]
	if weapon_name != "":
		parts.append("with the " + weapon_name)
	if zone != "":
		parts.append(zone)
	return " ".join(parts) + round_suffix(round_n)


## ", round 9" (nothing before the first round).
static func round_suffix(r: int) -> String:
	return ", round %d" % r if r > 0 else ""


static func word_count(text: String) -> int:
	return text.split(" ", false).size()


## The film prompt for a moment (kind + facts) on a map: 60..120 words from the data's parts, never a banned word.
static func film_prompt(kind: String, facts: Dictionary, map_key: String) -> String:
	var f: Dictionary = cfg().get("film", {})
	var acts: Dictionary = f.get("actions", {})
	var cams: Dictionary = f.get("cameras", {})
	var m: Dictionary = map_row(map_key)
	var key: String = kind
	if kind == "clutch" and str(facts.get("variant", "")) == "revive":
		key = "clutch_revive"
	if not acts.has(key):
		key = "clutch"
	var fill: Dictionary = {"weapon": weapon_words(str(facts.get("weapon_class", ""))), "count": words(int(facts.get("count", 4)))}
	var parts: Array = [str(f.get("open", "")), "The place: %s." % str(m.get("setting", "")), str(acts.get(key, "")).format(fill),
		str(f.get("mood", "")), str(cams.get(key, "")), "Light: %s." % str(m.get("light", "")), str(f.get("close", ""))]
	var text: String = " ".join(PackedStringArray(parts)).strip_edges()
	if word_count(text) < 60:
		parts.insert(parts.size() - 1, str(f.get("pad", "")))
		text = " ".join(PackedStringArray(parts)).strip_edges()
	if word_count(text) > 120:
		parts.remove_at(4)   # the camera sentence goes first
		text = " ".join(PackedStringArray(parts)).strip_edges()
	return text


## What breaks the prompt's rules: banned words / phrases (whole words, any case) and the word count.
static func prompt_problems(text: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var low: String = text.to_lower()
	for b: Variant in (cfg().get("film", {}) as Dictionary).get("banned", []):
		var re: RegEx = RegEx.create_from_string("\\b" + str(b).to_lower() + "\\b")
		if re.search(low) != null:
			out.append("banned: " + str(b))
	var n: int = word_count(text)
	if n < 60 or n > 120:
		out.append("words: %d" % n)
	return out


## The moment kept best for the film: the highest score with a still, else the highest score.
static func best_of(moments: Array) -> Dictionary:
	var best: Dictionary = {}
	for m: Variant in moments:
		var md: Dictionary = m
		var has: bool = str(md.get("file", "")) != ""
		var best_has: bool = not best.is_empty() and str(best.get("file", "")) != ""
		if best.is_empty() or (has and not best_has) or (has == best_has and float(md.get("score", 0)) > float(best.get("score", 0))):
			best = md
	return best


## The after-action strip's stills from a record: [{path, line}] for the files that exist, at most max_stills.
static func strip_items(rec: Dictionary) -> Array:
	var out: Array = []
	var dir: String = str(rec.get("dir", ""))
	if dir == "":
		return out
	for m: Variant in rec.get("moments", []):
		if not (m is Dictionary) or out.size() >= int(cfg().get("max_stills", 6)):
			continue
		var f: String = str((m as Dictionary).get("file", ""))
		if f != "" and FileAccess.file_exists(dir + f):
			out.append({"path": dir + f, "line": str((m as Dictionary).get("line", ""))})
	return out


# ================================================================== life

static func attach(map_root: Node) -> MatchMoments:
	last_record = {}
	if map_root == null or not is_on():
		return null
	var mm: MatchMoments = MatchMoments.new()
	mm.name = "MatchMoments"
	map_root.add_child(mm)
	mm.setup(map_root)
	mm.listen()
	return mm


## `root` "" = default_root(). Tests call setup(null, "user://_qa_.../") and feed the on_* functions.
func setup(map_root: Node, root: String = "") -> void:
	map = map_root
	if map_root != null:
		map_id = str(map_root.get("map_id"))
		map_name = str(map_root.get("display_name"))
	root_dir = root if root != "" else default_root()
	if not root_dir.ends_with("/"):
		root_dir += "/"
	images = can_read_frames(root_dir) and not capture_override.is_valid()
	match_id = make_match_id(map_id, Time.get_datetime_dict_from_system())
	var n: int = 2
	var base_id: String = match_id
	while DirAccess.dir_exists_absolute(root_dir + match_id):
		match_id = "%s_%d" % [base_id, n]
		n += 1
	local_pid = Net.local_player_id()
	_t0 = now()
	_best_before = ProfileSave.best_round(ProfileSave.record_key(StringName(map_id))) if map_id != "" else 0   # T-558: a joined start's own record


## Method connections (not lambdas): they go away with this node.
func listen() -> void:
	GLBus.enemy_killed.connect(_on_killed)
	GLBus.takedown_impact.connect(_on_takedown)
	GLBus.player_damaged.connect(_on_damaged)
	GLBus.player_downed.connect(on_downed)
	GLBus.round_started.connect(_on_round_started)
	GLBus.game_over.connect(_on_game_over)
	ProfileSave.medal_awarded.connect(on_medal)
	_timer = Timer.new()
	_timer.wait_time = TICK_S
	_timer.process_callback = Timer.TIMER_PROCESS_IDLE
	add_child(_timer)
	_timer.timeout.connect(tick)
	_timer.start()


func _exit_tree() -> void:
	finish()


func now() -> float:
	return fake_now if fake_now >= 0.0 else float(Time.get_ticks_msec()) / 1000.0


func _round() -> int:
	return int(RoundManager.current_round)


func _zone() -> String:
	if zone_override != "":
		return zone_override
	var p: Node3D = map.get("player") as Node3D if map != null else null
	if p == null or not is_instance_valid(p) or not is_inside_tree():
		return ""
	return zone_phrase(String(ZoneVolume.zone_at(get_tree(), p.global_position)))


func _place() -> String:
	return str(map_row(map_id).get("place", ""))


func _local_up() -> bool:
	if alive_override >= 0:
		return alive_override == 1
	var p: Player = map.get("player") as Player if map != null else null
	return p != null and is_instance_valid(p) and not p.downed


# ================================================================== the facts

func _on_killed(enemy_id: StringName, _limb: StringName, weapon_id: StringName, by: int) -> void:
	on_kill(String(enemy_id), String(weapon_id), by)


func _on_takedown(pid: int, z: Node, _move: StringName) -> void:
	on_takedown(pid, z != null and is_instance_valid(z) and z is Zombie and CloseQuarters.is_boss(z as Zombie))


func _on_round_started(r: int, _special: bool) -> void:
	on_round_started(r)


func _on_game_over(_stats: Dictionary) -> void:
	finish()


func on_kill(enemy_id: String, weapon_id: String, by: int) -> void:
	if finished:
		return
	var bosses: Dictionary = cfg().get("bosses", {})
	if bosses.has(enemy_id):
		_boss_kill(bosses[enemy_id] as Dictionary, weapon_id, by)
	if by != local_pid:
		return
	var k: Dictionary = kind_cfg("multikill")
	var t: float = now()
	if _streak.is_empty() or t - float(_streak["last"]) > float(k.get("gap_s", 1.6)):
		_close_streak()
		_streak = {"first": t, "last": t, "n": 0, "weapons": {}}
	_streak["n"] = int(_streak["n"]) + 1
	_streak["last"] = t
	var wc: Dictionary = _streak["weapons"]
	wc[weapon_id] = int(wc.get(weapon_id, 0)) + 1
	var n: int = int(_streak["n"])
	var dur: float = t - float(_streak["first"])
	if n == int(k.get("min_kills", 4)):
		var m: Dictionary = offer({"kind": "multikill", "score": multikill_score(n, dur, k), "zone": _zone(), "pending": true})
		if not m.is_empty():
			_streak["moment"] = m
	elif n > int(k.get("min_kills", 4)) and _streak.has("moment"):
		(_streak["moment"] as Dictionary)["score"] = multikill_score(n, dur, k)


func _streak_weapon() -> String:
	var best: String = ""
	var bn: int = 0
	for w: Variant in (_streak.get("weapons", {}) as Dictionary).keys():
		var c: int = int(_streak["weapons"][w])
		if c > bn and not weapon_row(str(w)).is_empty():
			best = str(w)
			bn = c
	return best


## The streak is over: its moment (if one was taken) gets its final count, score and line and is kept.
func _close_streak() -> void:
	if _streak.is_empty():
		return
	var m: Dictionary = _streak.get("moment", {}) as Dictionary
	if not m.is_empty() and not bool(m.get("dropped", false)):
		var n: int = int(_streak["n"])
		var dur: float = float(_streak["last"]) - float(_streak["first"])
		var wid: String = _streak_weapon()
		m["score"] = multikill_score(n, dur, kind_cfg("multikill"))
		m["line"] = multikill_line(n, dur, str(weapon_row(wid).get("name", "")), str(m.get("zone", "")), int(m["round"]))
		m["facts"] = {"count": n, "seconds": snappedf(dur, 0.1), "weapon": wid, "weapon_class": str(weapon_row(wid).get("class", ""))}
		pending.erase("multikill")
		_commit(m)
	_streak = {}


func _boss_kill(row: Dictionary, weapon_id: String, by: int) -> void:
	var special: bool = bool(row.get("special", false))
	var k: Dictionary = kind_cfg("boss_kill")
	var score: float = float(row.get("score", 60))
	var wname: String = str(weapon_row(weapon_id).get("name", ""))
	var zone: String = _zone()
	var bname: String = str(row.get("name", "a boss"))
	var line: String = ""
	if by == local_pid:
		score += float(k.get("local_bonus", 10))
		line = "%s %s%s" % ["Cut down" if special else "Brought down", bname, (" with the " + wname) if wname != "" else ""]
	elif JakubCompanion.is_companion_pid(by):
		score *= float(k.get("squad_mult", 0.75))
		line = "Jakub, standing with the squad, brought down %s" % bname
	else:
		score *= float(k.get("squad_mult", 0.75))
		line = "The squad brought down %s" % bname
	if zone != "":
		line += " " + zone
	line += round_suffix(_round())
	offer({"kind": "special_kill" if special else "boss_kill", "score": score, "line": line, "zone": zone,
		"facts": {"enemy": "", "weapon": weapon_id, "weapon_class": str(weapon_row(weapon_id).get("class", "")), "by_local": by == local_pid}})


func on_takedown(pid: int, on_boss: bool) -> void:
	if finished or pid != local_pid:
		return
	var k: Dictionary = kind_cfg("takedown")
	var zone: String = _zone()
	var line: String = "A close-quarters takedown" + (" on a boss" if on_boss else "") + ((" " + zone) if zone != "" else "") + round_suffix(_round())
	offer({"kind": "takedown", "score": float(k.get("base", 45)) + (float(k.get("boss_bonus", 30)) if on_boss else 0.0), "line": line, "zone": zone, "facts": {}})


func _on_damaged(pid: int, _amount: float) -> void:
	if pid != local_pid or finished:
		return
	var p: Player = map.get("player") as Player if map != null else null
	if p == null or not is_instance_valid(p) or p.downed or p.max_hp <= 0.0:
		return
	note_health(p.hp / p.max_hp)


## The local player's health fraction after a hit: very low (and still up) starts a close call, kept if they are
## still up confirm_s later.
func note_health(frac: float) -> void:
	var k: Dictionary = kind_cfg("close_call")
	var low: float = float(k.get("low_frac", 0.2))
	if finished or pending.has("close_call") or frac <= 0.0 or frac > low:
		return
	var zone: String = _zone()
	offer({"kind": "close_call", "score": float(k.get("base", 45)) + float(k.get("low_bonus", 20)) * clampf(1.0 - frac / low, 0.0, 1.0),
		"line": "On the edge of going down %sand still standing ten seconds later%s" % [(zone + " ") if zone != "" else "", round_suffix(_round())],
		"zone": zone, "pending": true, "due": now() + float(k.get("confirm_s", 10.0)), "facts": {"health": snappedf(frac, 0.01)}})


func on_downed(pid: int) -> void:
	if pid == local_pid and pending.has("close_call"):
		_drop(pending["close_call"] as Dictionary)
		pending.erase("close_call")


func on_round_started(r: int) -> void:
	if finished or _best_noted or _best_before <= 0 or r <= _best_before or ProfileSave.practice:
		return
	_best_noted = true
	var place: String = _place()
	offer({"kind": "personal_best", "score": float(kind_cfg("personal_best").get("score", 55)),
		"line": "A new personal best: round %d%s" % [r, (" " + place) if place != "" else ""], "facts": {"previous": _best_before}})


func on_medal(pid: int, medal_id: String) -> void:
	if finished or pid != local_pid:
		return
	var c: Dictionary = kind_cfg("clutch")
	var zone: String = _zone()
	var where: String = (" " + zone) if zone != "" else ""
	if medal_id == str(c.get("last_standing_medal", "medal_last_standing")):
		offer({"kind": "clutch", "score": float(c.get("last_standing", 70)), "line": "Last one standing%s: held the round alone%s" % [where, round_suffix(_round())],
			"zone": zone, "facts": {"variant": "last_standing"}})
	elif medal_id == str(c.get("revive_medal", "medal_clutch_revive")):
		offer({"kind": "clutch", "score": float(c.get("revive", 65)), "line": "A revive with seconds to spare%s%s" % [where, round_suffix(_round())],
			"zone": zone, "facts": {"variant": "revive"}})
	elif medal_id == str(kind_cfg("rocket_down").get("medal", "medal_v2_down")):
		offer({"kind": "rocket_down", "score": float(kind_cfg("rocket_down").get("score", 85)),
			"line": "Brought the rocket down before it cleared the sky" + round_suffix(_round()), "zone": zone, "facts": {}})


func on_airship_down(air: bool) -> void:
	if finished:
		return
	var k: Dictionary = kind_cfg("airship_down")
	var place: String = _place()
	var where: String = (" " + place) if place != "" else ""
	offer({"kind": "airship_down", "score": float(k.get("air", 100)) if air else float(k.get("landed", 70)),
		"line": ("The airship came down in flames%s%s" if air else "The airship was forced down%s%s") % [where, round_suffix(_round())],
		"facts": {"air": air}})


# ================================================================== keeping the best

func _all_live() -> Array:
	var out: Array = kept.duplicate()
	for m: Variant in pending.values():
		out.append(m)
	return out


func _worst_kept() -> Dictionary:
	var w: Dictionary = {}
	for m: Variant in kept:
		if w.is_empty() or float((m as Dictionary)["score"]) < float(w["score"]):
			w = m
	return w


## A candidate: {kind, score, line, zone, facts, pending?, due?}. Returns the moment when a still was taken for it
## (or would have been, without frames), {} when it was not wanted. The rules, in order: below min_score no;
## inside spacing_s of a live moment it must score higher (and min_readback_s must have passed) and then replaces it;
## with the kept list full it must beat the worst kept.
func offer(c: Dictionary) -> Dictionary:
	if finished:
		return {}
	var t: float = now()
	var score: float = float(c.get("score", 0.0))
	if score < float(cfg().get("min_score", 20)):
		return {}
	var spacing: float = float(cfg().get("spacing_s", 8.0))
	var clash: Dictionary = {}
	for m: Variant in _all_live():
		if absf(t - float((m as Dictionary)["at"])) < spacing:
			clash = m
			break
	if not clash.is_empty():
		if score <= float(clash["score"]) or t - _last_readback < float(cfg().get("min_readback_s", 3.0)):
			return {}
		_drop(clash)
	var cap: int = maxi(1, int(cfg().get("max_stills", 6)))
	if kept.size() >= cap and score <= float(_worst_kept().get("score", 0.0)):
		return {}
	var m2: Dictionary = c.duplicate()
	m2["at"] = t
	m2["seconds"] = snappedf(t - _t0, 0.1)
	m2["round"] = _round()
	if not m2.has("line"):
		m2["line"] = ""
	if not m2.has("facts"):
		m2["facts"] = {}
	m2["task"] = -1
	_capture(m2)
	if bool(c.get("pending", false)):
		pending[str(c["kind"])] = m2
	else:
		_commit(m2)
	return m2


func _commit(m: Dictionary) -> void:
	if bool(m.get("dropped", false)) or kept.has(m):
		return
	var cap: int = maxi(1, int(cfg().get("max_stills", 6)))
	if kept.size() >= cap:
		var w: Dictionary = _worst_kept()
		if float(m["score"]) <= float(w["score"]):
			_drop(m)
			return
		_drop(w)
	kept.append(m)


## A moment is let go: off the kept list, its still deleted (after its JPEG task, if one is running).
func _drop(m: Dictionary) -> void:
	m["dropped"] = true
	kept.erase(m)
	for k: Variant in pending.keys():
		if pending[k] == m:
			pending.erase(k)
	var task: int = int(m.get("task", -1))
	if task >= 0:
		_wait_task(task)
		m["task"] = -1
	var f: String = str(m.get("file", ""))
	if f != "" and not bool(m.get("grabbing", false)):
		var path: String = root_dir + match_id + "/" + f
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	m["file"] = ""


func _wait_task(id: int) -> void:
	if _tasks.has(id):
		WorkerThreadPool.wait_for_task_completion(id)
		_tasks.erase(id)


## The timer: settles the pending moments and reaps finished JPEG tasks; hooks the airship once it exists.
func tick() -> void:
	if finished:
		return
	var t: float = now()
	if not _streak.is_empty() and t - float(_streak["last"]) > float(kind_cfg("multikill").get("gap_s", 1.6)):
		_close_streak()
	if pending.has("close_call"):
		var cc: Dictionary = pending["close_call"]
		if t >= float(cc.get("due", 0.0)):
			pending.erase("close_call")
			if _local_up():
				_commit(cc)
			else:
				_drop(cc)
	for id: Variant in _tasks.duplicate():
		if WorkerThreadPool.is_task_completed(int(id)):
			_wait_task(int(id))
	_hook_airship()


## The airship (TotenvogelShip.came_down, on every peer) is rebuilt per visit: hook the current one.
func _hook_airship() -> void:
	if not is_inside_tree():
		return
	var enc: Node = get_tree().get_first_node_in_group(&"totenvogel_encounter")
	# A timer can outlive the last visit. Validate before assigning to an
	# Object slot, since Godot rejects an already freed instance on assignment.
	var current: Variant = enc.get("ship") if enc != null else null
	if not is_instance_valid(current):
		_ship = null
		return
	var ship: Object = current
	if ship == _ship:
		return
	_ship = ship
	if ship.has_signal(&"came_down") and not ship.is_connected(&"came_down", on_airship_down):
		ship.connect(&"came_down", on_airship_down)


# ================================================================== the still

func _capture(m: Dictionary) -> void:
	_seq += 1
	m["seq"] = _seq
	var fname: String = "%02d_%s.jpg" % [_seq, str(m["kind"])]
	_last_readback = now()
	if capture_override.is_valid():
		m["file"] = str(capture_override.call(m, fname))
		return
	if not images or not is_inside_tree():
		m["file"] = ""
		return
	m["file"] = fname
	m["grabbing"] = true
	_grab_frame(m)


## The HUD's layers off for the one frame the still is read from, then back (also by a failsafe timer).
func _grab_frame(m: Dictionary) -> void:
	var vp: Viewport = get_viewport()
	var hidden: Array = _hide_layers() if bool(cfg().get("hide_hud", true)) else []
	if not hidden.is_empty():
		get_tree().create_timer(0.5, true, false, true).timeout.connect(MatchMoments._restore_layers.bind(hidden))
	await RenderingServer.frame_post_draw
	var img: Image = null
	if not finished and not bool(m.get("dropped", false)) and vp != null and is_instance_valid(vp):
		var tex: ViewportTexture = vp.get_texture()
		if tex != null:
			img = tex.get_image()
	_restore_layers(hidden)
	m.erase("grabbing")
	if img == null or img.is_empty() or finished or bool(m.get("dropped", false)):
		m["file"] = ""
		return
	var dir: String = root_dir + match_id + "/"
	DirAccess.make_dir_recursive_absolute(dir)
	var id: int = WorkerThreadPool.add_task(MatchMoments._write_jpg.bind(img, dir + str(m["file"]), int(cfg().get("max_width", 1280)),
		float(cfg().get("jpg_quality", 0.9))), false, "moment still")
	m["task"] = id
	_tasks.append(id)


static func _script_names(n: Node) -> PackedStringArray:
	var out: PackedStringArray = [String(n.name)]
	var sc: Script = n.get_script() as Script
	while sc != null:
		out.append(String(sc.get_global_name()))
		sc = sc.get_base_script()
	return out


func _hide_layers() -> Array:
	var out: Array = []
	var keep: Array = cfg().get("keep_layers", [])
	for n: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var cl: CanvasLayer = n as CanvasLayer
		if cl == null or not cl.visible or cl is LookPost or GLSettings.is_ancestor_of(cl):
			continue
		var skip: bool = false
		for nm: String in _script_names(cl):
			if keep.has(nm):
				skip = true
				break
		if skip:
			continue
		out.append([cl, cl.offset])
		cl.visible = false
		cl.offset = Vector2(100000.0, 0.0)   # a layer that sets its own visible every frame is off-screen all the same
	return out


static func _restore_layers(hidden: Array) -> void:
	for e: Variant in hidden:
		var cl: CanvasLayer = ((e as Array)[0] if is_instance_valid((e as Array)[0]) else null) as CanvasLayer
		if cl != null and is_instance_valid(cl):
			cl.offset = (e as Array)[1]
			cl.visible = true
	hidden.clear()


## On a worker thread: scale to max_w wide and write the JPEG (the image is no one else's).
static func _write_jpg(img: Image, path: String, max_w: int, quality: float) -> void:
	if img.is_compressed():
		return
	if img.get_width() > max_w:
		var h: int = maxi(1, roundi(float(img.get_height()) * float(max_w) / float(img.get_width())))
		img.resize(max_w, h, Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_RGB8)
	img.save_jpg(path, quality)


# ================================================================== the end of the match

## Settles everything, writes match.json and film_prompt.txt (only when a moment was kept), prunes old matches.
func finish() -> void:
	if finished:
		return
	_close_streak()
	if pending.has("close_call"):
		_drop(pending["close_call"] as Dictionary)
	pending.clear()
	finished = true
	if _timer != null and is_instance_valid(_timer):
		_timer.stop()
	for id: Variant in _tasks.duplicate():
		_wait_task(int(id))
	for m: Variant in kept:
		if bool((m as Dictionary).get("grabbing", false)):
			(m as Dictionary)["file"] = ""   # its frame never came: the record stays without a still
	if kept.is_empty():
		last_record = {}
		return
	var rec: Dictionary = record()
	var dir: String = root_dir + match_id + "/"
	DirAccess.make_dir_recursive_absolute(dir)
	var fa: FileAccess = FileAccess.open(dir + "match.json", FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(rec, "  "))
		fa.close()
	var fp: FileAccess = FileAccess.open(dir + "film_prompt.txt", FileAccess.WRITE)
	if fp != null:
		fp.store_string(str(rec["film"]["prompt"]) + "\n")
		fp.close()
	prune(root_dir, int(cfg().get("keep_matches", 20)), match_id)
	print("[moments] %d kept (%s) -> %s" % [kept.size(), ", ".join(PackedStringArray(kept.map(func(m: Dictionary) -> String: return str(m["kind"])))), dir])
	rec["dir"] = dir
	last_record = rec


## match.json's content.
func record() -> Dictionary:
	var list: Array = kept.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("seq", 0)) < int(b.get("seq", 0)))
	var rows: Array = []
	for m: Variant in list:
		var md: Dictionary = m
		rows.append({"file": str(md.get("file", "")), "kind": str(md["kind"]), "round": int(md["round"]), "seconds": float(md["seconds"]),
			"score": snappedf(float(md["score"]), 0.1), "line": str(md.get("line", ""))})
	var best: Dictionary = best_of(list)
	var squad: Array = []
	var ids: Array = []
	for pid: Variant in GameState.player_ids:
		ids.append(int(pid))
	for b: Variant in GameState.bot_ids:
		if not ids.has(int(b)):
			ids.append(int(b))
	for pid2: Variant in ids:
		squad.append(Net.display_name(int(pid2)))
	var mr: Dictionary = map_row(map_id)
	return {"v": 1, "match_id": match_id, "map_id": map_id, "map_name": map_name, "setting": str(mr.get("setting", "")),
		"date": Time.get_datetime_string_from_system(false, true), "round": maxi(_round(), int(GameState.stats.get(&"round", 0))),
		"seconds": snappedf(now() - _t0, 0.1), "squad": squad, "moments": rows,
		"film": {"seconds": int((cfg().get("film", {}) as Dictionary).get("seconds", 15)), "start_frame": str(best.get("file", "")),
			"kind": str(best.get("kind", "")), "line": str(best.get("line", "")),
			"prompt": film_prompt(str(best.get("kind", "clutch")), best.get("facts", {}) as Dictionary, map_id)}}
