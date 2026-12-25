extends Node
## Meta-progression profile (user://gravelight_profile.json): versioned, migrated step by step, written atomically.
## Rank 1–60 + Commendations (prestige), character dossiers, weapon mastery camos, rotating challenges,
## the Intel Archive, stats, and map unlocks. XP earned during a match is held in `cur_match` and committed
## when the match ends (game over, quitting to the menu, or restarting), so the game-over screen can show it.

const PATH: String = "user://gravelight_profile.json"
const Blocks := preload("res://gravelight/progression/profile_blocks.gd")
const Records := preload("res://gravelight/progression/record_book.gd")
const History := preload("res://gravelight/progression/match_history.gd")
const Ledger := preload("res://gravelight/progression/stat_ledger.gd")
const QA := preload("res://gravelight/progression/test_profiles.gd")
var ledger := Ledger.new()
const CURRENT_VERSION: int = 7   # v4: UPDATE 22 (T-297, docs/gravelight/MULTIPLAYER_PROGRESSION.md section 4); v5: UPDATE 30 friends (T-398); v6: UPDATE 30 the Store (T-399, docs/STORE.md)
const LOCAL_PLAYER: int = 1   # solo player id; in co-op the local id comes from Net (local_id())
## UPDATE 22 (T-298): rolling backups, export / import (docs/u22/t298_profile_sync.md).
const BACKUPS: int = 3                       # gravelight_profile.json.bak1..3, the last 3 good saves
const EXPORT_DIR: String = "user://exports/"
const EXPORT_KEY: String = "gravelight_profile_export"
const EXPORT_FORMAT: int = 1
const IMPORT_MAX_BYTES: int = 2 * 1024 * 1024

var profile: Dictionary = {}
var path: String = PATH   # tests point this elsewhere
## T-389: where a HEADLESS run keeps its profile unless it names its own. Every unattended run (unit tests, smokes,
## probes, tools) is headless and the real game never is, so a test or tool that forgets to point `path` elsewhere
## can no longer read or write the owner's save (it happened three times on 2026-12-03: two probes and a unit test).
const HEADLESS_PATH: String = "user://_headless_profile.json"
## UPDATE 22 (T-298): what load_profile() had to do ("" normally): a damaged main file and the backup it loaded
## instead. Settings > Profile shows it.
var load_note: String = ""
## The match in progress (empty when none). See _on_match_started().
var cur_match: Dictionary = {}
## What the last finished match earned, for the game-over screen.
var last_summary: Dictionary = {}

var _prog: Dictionary = {}
var _dossiers: Dictionary = {}
var _intel: Dictionary = {}     # id -> row
## T-181: this match is an Easter Egg Mode practice match (EggMode): nothing it does reaches the profile (no XP,
## challenges, stats, best round, map unlocks, endings, egg records or egg rewards). Set at match start, cleared
## once the match is committed.
var practice: bool = false
# Use a monotonic clock, independent of simulation speed and campaign time credit.
var _play_tick: int = -1
var _unsaved_play_ms: int = 0
## UPDATE 22 (T-300): Squad Order totals of the match in progress (order id -> squad-wide count). The authority (host, or a
## solo player) counts every human's events; clients take the host's numbers from the state broadcast
## (squad_state / squad_apply). Every peer credits the final totals to its own challenge_board at the match end.
var squad_totals: Dictionary = {}
## Tests pin "today" here ({year, month, day, hour, minute, second}); empty = the system's local clock.
var clock_override: Dictionary = {}
var _active_cache: Dictionary = {}

## UPDATE 22 section 3 (T-299): a medal for player `pid` (every peer: the host's MedalJudge award, relayed by
## Net._rpc_medal). The medals feed (section 7) listens; the owner peer has already credited it (award_medal).
signal medal_awarded(pid: int, medal_id: String)
## T-299: the match XP crossed a rank (or a Veteran Level, `veteran` true) during the match (the stinger and banner).
signal rank_up_live(level: int, veteran: bool)

## T-299: the host's / solo medal judge for the match in progress (null on a client and between matches).
var medal_judge: MedalJudge = null
## T-299: set by Zombie right before it announces a kill (the crawler weapon challenge reads it once, then clears it).
var last_kill_crawler: bool = false
## T-299: tests pin the Deployment's clock ("YYYY-MM-DD"); "" = the local date.
var today_override: String = ""
## T-299: the in-match rank-up banner (tests and smokes may turn it off; the signal fires either way).
var live_banner: bool = true
var _revive_clock: Dictionary = {}    # pid -> bleed-out seconds left, noted by NetMatch right before a revive
var _scrip_log: Dictionary = {}       # pid -> [[t, total] ...] (host: door crew)
var _door_pending: Dictionary = {}    # door id -> {pid, afford_s}
var _kill_queue: Array = []           # kills this frame waiting for their position (enemy_killed_at)
var _unlock_ctx: Dictionary = {}


func _ready() -> void:
	var qa := QA.arg_profile(OS.get_cmdline_user_args())
	if qa != "":
		path = "user://_qa_" + qa + ".json"
		if qa == "new":
			var fresh := new_profile()
			fresh.friends.settings.online = false
			profile = fresh
			save_profile()
	elif path == PATH and is_headless_run():
		path = HEADLESS_PATH   # T-389
	_prog = GLData.load_json("res://data/gravelight/progression.json")
	_dossiers = GLData.load_json("res://data/gravelight/dossiers.json")
	for row: Dictionary in GLData.load_json("res://data/gravelight/intel.json").get("intel", []):
		_intel[str(row["id"])] = row
	_add_cabinet_rows()
	for row: Dictionary in MachineLore.archive_rows():   # maker's plates, the Crucibles, the chalk (T-075)
		_intel[str(row["id"])] = row
	_add_homage_rows()
	_add_hint_rows()
	_add_lazarus_rows()
	_add_v2_rows()
	load_profile()
	GLBus.match_started.connect(_on_match_started)
	GLBus.game_over.connect(_on_game_over)
	GLBus.round_started.connect(_on_round_started)
	GLBus.round_ended.connect(_on_round_ended)
	GLBus.enemy_killed.connect(_on_enemy_killed)
	GLBus.player_damaged.connect(_on_player_damaged)
	GLBus.player_downed.connect(_on_player_downed)
	GLBus.player_revived.connect(_on_player_revived)
	GLBus.door_opened.connect(_on_door_opened)
	GLBus.perk_bought.connect(_on_perk_bought)
	GLBus.board_repaired.connect(_on_board_repaired)
	GLBus.crate_opened.connect(_on_crate_opened)
	GLBus.powerup_collected.connect(_on_powerup_collected)
	GLBus.weapon_upgraded.connect(_on_weapon_upgraded)
	GLBus.quest_step_completed.connect(_on_quest_step)
	GLBus.quest_completed.connect(_on_quest_completed)
	GLBus.intel_found.connect(_on_intel_found)
	# T-299: the medal judge's events (host / solo) and map mastery's set pieces (every peer)
	GLBus.round_started.connect(_u22_round_started)
	GLBus.round_ended.connect(_u22_round_ended)
	GLBus.player_downed.connect(_u22_downed)
	GLBus.player_revived.connect(_u22_revived)
	GLBus.player_damaged.connect(_u22_damaged)
	GLBus.enemy_killed.connect(_u22_killed)
	GLBus.enemy_killed_at.connect(_u22_killed_at)
	GLBus.scrip_changed.connect(_u22_scrip)
	GLBus.purchase_made.connect(_u22_purchase)
	GLBus.door_opened.connect(_u22_door)
	GLBus.flag_changed.connect(_u22_flag)
	GLBus.player_jumped.connect(_on_player_jumped)
	GLBus.purchase_made.connect(_on_purchase_made)
	GLBus.great_toll.connect(_on_great_toll)
	GLBus.buildable_completed.connect(_on_buildable_completed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED:
		_play_tick = -1


func _exit_tree() -> void:
	if _unsaved_play_ms > 0:
		save_profile()


static func play_seconds(value: Variant) -> float:
	if not (value is int or value is float) or not is_finite(float(value)):
		return 0.0
	return maxf(0.0, float(value))


func _advance_playtime(now_ms: int, playing: bool) -> void:
	var prev := _play_tick
	_play_tick = now_ms if playing else -1
	if not playing or prev < 0 or now_ms <= prev:
		return
	var elapsed := now_ms - prev
	profile["playtime_seconds"] = play_seconds(profile.get("playtime_seconds")) + float(elapsed) * 0.001
	Records.add_time(profile, cur_match, float(elapsed) * 0.001)
	_unsaved_play_ms += elapsed
	if _unsaved_play_ms >= int(_prog.playtime_checkpoint_seconds) * 1000:
		save_profile()


func _process(_delta: float) -> void:
	var playing := GameState.phase == GameState.Phase.PLAYING and not practice and _tracked() \
			and path != HEADLESS_PATH and get_tree().current_scene is MapRoot \
			and not get_tree().current_scene.has_node(^"ArrivalFade")
	_advance_playtime(Time.get_ticks_msec(), playing)
	# Quitting to the menu ends the match without a game-over: commit what was earned.
	if not cur_match.is_empty() and GameState.phase == GameState.Phase.MENU and (practice or _tracked()):
		finish_match()


# ================================================================== profile shape & migrations

static func new_profile() -> Dictionary:
	var fresh := {
		"version": CURRENT_VERSION,
		"playtime_seconds": 0.0,
		"xp": 0, "xp_lifetime": 0, "rank": 1, "prestige": 0,
		"dossiers": {"dutch": 0, "peg": 0, "deacon": 0, "wren": 0},
		"weapon_kills": {},
		"maps_unlocked": ["map00_crossroads"],
		"best_round": {},
		"intel": [],
		"stats": _default_stats(),
		"egg_rewards": {},
		"unlocked": [],
		"equipped": {"calling_card": "", "emblem": "", "cap_style": "", "menu_theme": ""},
		"challenges": {},
		"challenge_career": {},
		"challenges_done": [],
		"muster": _default_muster(),
	}.merged(v4_defaults()).merged(FriendsRules.profile_defaults()).merged(StoreWallet.profile_defaults()).merged(Blocks.defaults())   # v5 (T-398): friends; v6 (T-399): the Store's wallet, owned items and ledger
	fresh.record.seeded = true
	return fresh


## UPDATE 22 (T-297): the keys profile v4 adds, with their defaults (MULTIPLAYER_PROGRESSION.md section 4). Pure.
static func v4_defaults() -> Dictionary:
	var outfits: Dictionary = {}
	for c: String in ["dutch", "peg", "deacon", "wren"]:
		outfits[c] = "default"
	return {
		"card": {"title": "", "tag": "", "showcase": ["", "", ""], "favorite": ""},
		"outfits": outfits,
		"weapon_cosmetics": {},
		"gestures": ["gesture_salute", "gesture_thumbs_up", "gesture_point", "gesture_wave"],
		"chalk": "chalk_kilroy",
		"quick_chat": ["qc_on_me", "qc_need_help", "qc_thanks", "qc_reviving", "qc_low_ammo", "qc_open_door", "qc_power", "qc_follow"],
		"medals": {},
		"veteran_xp": 0,
		"tokens": {"available": 0, "spent": []},
		"deployment": {"id": "", "xp": 0, "claimed": []},
		"map_mastery": {},
		"weapon_xp": {},
		"weapon_challenges": {},
		"challenge_board": {"daily": {"key": "", "progress": {}, "done": []}, "weekly": {"key": "", "progress": {}, "done": []},
			"squad": {}, "career": {}, "sealed_done": []},
		"recent_squad": [],
		"records_opt_in": false,
	}


## The Muster (T-079, Muster): each survivor's sidearm and Field Habits; everyone starts with the M1911, no habits.
static func _default_muster() -> Dictionary:
	var out: Dictionary = {}
	for c: String in ["dutch", "peg", "deacon", "wren"]:
		out[c] = {"pistol": "m1911", "habits": []}
	return out


static func _default_stats() -> Dictionary:
	return {"matches": 0, "kills": 0, "headshots": 0, "downs": 0, "revives": 0, "eggs": 0, "scrip": 0,
		"rounds": 0, "boards": 0, "doors": 0}


## Upgrades an older profile one version at a time. Add a step per schema change.
static func migrate(data: Dictionary) -> Dictionary:
	var v: int = int(data.get("version", 0))
	if v < 1:
		var fresh: Dictionary = new_profile()
		fresh.merge(data, true)
		if not data.has("record"):
			fresh.record.seeded = false
		fresh["version"] = 1
		data = fresh
		v = 1
	if v < 2:
		data = _migrate_to_2(data)
	if int(data.get("version", 0)) < 3:
		data = _migrate_to_3(data)
	if int(data.get("version", 0)) < 4:
		data = _migrate_to_4(data)
	if int(data.get("version", 0)) < 5:
		data = _migrate_to_5(data)
	if int(data.get("version", 0)) < 6:
		data = _migrate_to_6(data)
	Records.seed_from_v6(data)
	data["version"] = maxi(7, int(data.get("version",0)))
	data["playtime_seconds"] = play_seconds(data.get("playtime_seconds"))
	return data


## v2 adds lifetime XP, unlocks/equipped cosmetics, challenges, and full stats. v1 dossier values become XP.
static func _migrate_to_2(data: Dictionary) -> Dictionary:
	var fresh: Dictionary = new_profile()
	for k: String in fresh.keys():
		if not data.has(k):
			data[k] = fresh[k]
	if int(data.get("xp_lifetime", 0)) < int(data.get("xp", 0)):
		data["xp_lifetime"] = int(data.get("xp", 0))
	var stats: Dictionary = data.get("stats", {})
	for sk: String in _default_stats().keys():
		if not stats.has(sk):
			stats[sk] = 0
	data["stats"] = stats
	var dos: Dictionary = data.get("dossiers", {})
	for c: String in ["dutch", "peg", "deacon", "wren"]:
		dos[c] = int(dos.get(c, 0))
	data["dossiers"] = dos
	data["version"] = 2
	return data


## v3 adds the Muster (T-079): every survivor's sidearm and Field Habits, defaulting to the M1911 and none.
static func _migrate_to_3(data: Dictionary) -> Dictionary:
	var m: Dictionary = data.get("muster", {}) if data.get("muster", {}) is Dictionary else {}
	for c: String in ["dutch", "peg", "deacon", "wren"]:
		if not (m.get(c, null) is Dictionary):
			m[c] = {"pistol": "m1911", "habits": []}
	data["muster"] = m
	data["version"] = 3
	return data


## v4 (UPDATE 22, T-297): the squad keys (card, outfits, weapon cosmetics, gestures, chalk, quick chat, medals,
## Veteran XP, tokens, the Deployment, map mastery, weapon XP, the challenge board, recent squadmates). Append-only:
## a key that exists is never touched, so nothing a v3 profile holds is lost (test_profile_v4 with a real v3 fixture).
static func _migrate_to_4(data: Dictionary) -> Dictionary:
	var defs: Dictionary = v4_defaults()
	for k: String in defs.keys():
		if not data.has(k):
			data[k] = defs[k]
		elif defs[k] is Dictionary and data[k] is Dictionary:
			for sk: Variant in (defs[k] as Dictionary).keys():
				if not (data[k] as Dictionary).has(sk):
					data[k][sk] = defs[k][sk]
	data["version"] = 4
	return data


## v5 (UPDATE 30, T-398): the `friends` block (FriendsRules.profile_defaults: player id, friend code, secret, the
## settings, the cached list). Append-only and safe whatever else has run: it only adds its own key (a `friends`
## block that is already there is completed, never replaced) and raises the version only when it is below 5.
static func _migrate_to_5(data: Dictionary) -> Dictionary:
	FriendsRules.ensure(data)
	if int(data.get("version", 0)) < 5:
		data["version"] = 5
	return data


## v6 (UPDATE 30, T-399, docs/STORE.md): the Store's key ("store": wallet, owned, ledger, grant_done, earned, spent,
## last_earn_day). It adds that one key and nothing else, and a "store" that is already there is only repaired, never
## reset, so it is right from v4 or from v5 (the friends step, T-398, adds its own keys and touches none of these) and
## safe to run twice. The one-time gift by rank is NOT given here (a migration reads no tables): the Store gives it
## the first time it reads the wallet (LocalStoreBackend, StoreWallet.grant_once), flagged by grant_done.
static func _migrate_to_6(data: Dictionary) -> Dictionary:
	StoreWallet.shape(data)
	data["version"] = 6
	return data


## Loads the profile. UPDATE 22 (T-298): a main file that exists but doesn't parse (a crash, a bad copy, a full disk)
## loads the newest backup that does (.bak1, then .bak2, then .bak3), keeps the broken file as `.corrupt` and says so
## in `load_note` (Settings > Profile shows it). A missing main file is a fresh profile, as before.
func load_profile() -> void:
	_play_tick = -1
	_unsaved_play_ms = 0
	load_note = ""
	if not FileAccess.file_exists(path):
		profile = new_profile()
		return
	var parsed: Variant = parse_profile_text(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		profile = migrate(parsed)
		return
	DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".corrupt"))
	for i: int in range(1, BACKUPS + 1):
		var b: Variant = parse_profile_text(FileAccess.get_file_as_string(backup_path(i)))
		if b is Dictionary:
			profile = migrate(b)
			var when: String = Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(backup_path(i)), true)
			load_note = "Your profile file was damaged, so the game loaded your backup %d from %s. The damaged file was kept as %s." % [
				i, when, (path + ".corrupt").get_file()]
			push_warning("ProfileSave: %s didn't parse; loaded %s" % [path, backup_path(i)])
			return
	profile = new_profile()
	load_note = "Your profile file was damaged and no backup could be read, so a new profile was started. The damaged file was kept as %s." % (path + ".corrupt").get_file()
	push_warning("ProfileSave: %s didn't parse and no backup did either; new profile" % path)


## The JSON of a profile file as a Dictionary, or null when it isn't one (empty, cut short, not JSON, not an object).
static func parse_profile_text(text: String) -> Variant:
	if text.strip_edges().is_empty():
		return null
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data if json.data is Dictionary else null


## `gravelight_profile.json.bak<i>` next to the profile (1 = the newest).
func backup_path(i: int) -> String:
	return "%s.bak%d" % [path, i]


## Before a save replaces the main file: the main file (only if it parses, so a broken file never pushes a good
## backup out) becomes .bak1, .bak1 becomes .bak2, .bak2 becomes .bak3; the old .bak3 goes.
func _rotate_backups() -> void:
	if parse_profile_text(FileAccess.get_file_as_string(path)) == null:
		return
	var g: Callable = func(p: String) -> String: return ProjectSettings.globalize_path(p)
	if FileAccess.file_exists(backup_path(BACKUPS)):
		DirAccess.remove_absolute(g.call(backup_path(BACKUPS)))
	for i: int in range(BACKUPS - 1, 0, -1):
		if FileAccess.file_exists(backup_path(i)):
			DirAccess.rename_absolute(g.call(backup_path(i)), g.call(backup_path(i + 1)))
	DirAccess.copy_absolute(g.call(path), g.call(backup_path(1)))   # a copy: the main file is never missing


# ================================================================== export / import (UPDATE 22, T-298)

## Writes the profile to one file in `dir` (Settings > Profile > Export): {"gravelight_profile_export": 1,
## "exported": <date>, "profile": {...}}. Returns the file's path, "" when it can't be written.
func export_profile(dir: String = EXPORT_DIR) -> String:
	_ensure_shape()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var stamp: String = Time.get_datetime_string_from_system(false, false).replace(":", "").replace("T", "_")
	var out: String = dir.path_join("gravelight_profile_%s.json" % stamp)
	var n: int = 2
	while FileAccess.file_exists(out):
		out = dir.path_join("gravelight_profile_%s_%d.json" % [stamp, n])
		n += 1
	var f: FileAccess = FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		push_error("ProfileSave: cannot write %s" % out)
		return ""
	# UPDATE 30 (T-398): the export never holds the friends secret; it carries a one-use ticket instead (FriendsRules.export_view)
	var armed_before: String = str(FriendsRules.ensure(profile)["move_arm"])
	f.store_string(JSON.stringify({EXPORT_KEY: EXPORT_FORMAT, "exported": Time.get_datetime_string_from_system(false, true),
		"profile": FriendsRules.export_view(profile)}, "  "))
	f.close()
	if str(FriendsRules.ensure(profile)["move_arm"]) != armed_before:
		save_profile()   # the ticket's hash waits here until the service has been told (FriendsService._after_beat)
	return out


## The newest .json file in `dir` (the one-click Import option), "" when there is none.
static func newest_export(dir: String = EXPORT_DIR) -> String:
	var best: String = ""
	var best_t: int = -1
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir)):
		return ""
	for fn: String in DirAccess.get_files_at(dir):
		if not fn.ends_with(".json"):
			continue
		var p: String = dir.path_join(fn)
		var t: int = FileAccess.get_modified_time(p)
		if t > best_t or (t == best_t and fn > best.get_file()):
			best_t = t
			best = p
	return best


## Reads and checks a profile file for Import, without touching the current profile: an export file or a plain
## profile file, under 2 MB, a JSON object, a version this game knows (<= CURRENT_VERSION), every known key of the
## right type. Returns {"ok": true, "profile": <migrated>, "summary": {rank, prestige, matches, ...}} or
## {"ok": false, "error": <plain words>}.
static func read_import(file: String) -> Dictionary:
	file = file.strip_edges()
	if file == "" or not FileAccess.file_exists(file):
		return {"ok": false, "error": "No file at %s." % file if file != "" else "Type the path of a profile file first."}
	var f: FileAccess = FileAccess.open(file, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Couldn't open %s." % file}
	var size: int = f.get_length()
	if size >= IMPORT_MAX_BYTES:
		f.close()
		return {"ok": false, "error": "That file is too big for a profile (%d KB, the limit is %d KB)." % [size / 1024, IMPORT_MAX_BYTES / 1024]}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = parse_profile_text(text)
	if parsed == null:
		return {"ok": false, "error": "That file isn't a readable profile (not JSON, or cut short)."}
	var data: Dictionary = parsed
	if data.has(EXPORT_KEY):
		if not (data.get("profile", null) is Dictionary):
			return {"ok": false, "error": "That export file has no profile in it."}
		data = data["profile"]
	var v: Variant = data.get("version", 0)
	if not (v is int or v is float) or int(v) < 0 or float(v) != floorf(float(v)):
		return {"ok": false, "error": "That file has no valid profile version."}
	if int(v) > CURRENT_VERSION:
		return {"ok": false, "error": "That profile is from a newer version of the game (v%d, this one reads up to v%d)." % [int(v), CURRENT_VERSION]}
	if not data.has("xp") and not data.has("stats") and not data.has("rank"):
		return {"ok": false, "error": "That file doesn't look like a Claude Zombies profile."}
	var bad: String = shape_error(data)
	if bad != "":
		return {"ok": false, "error": bad}
	var p: Dictionary = migrate(data.duplicate(true))
	bad = shape_error(p)
	if bad != "":
		return {"ok": false, "error": bad}
	return {"ok": true, "profile": p, "summary": import_summary(p), "exported": str((parsed as Dictionary).get("exported", ""))}


## "" when every key a fresh profile has is either missing or of the same JSON type in `p` (numbers are numbers,
## lists are lists, objects are objects); else a plain sentence naming the first bad key.
static func shape_error(p: Dictionary) -> String:
	var fresh: Dictionary = new_profile()
	for k: String in fresh.keys():
		if not p.has(k):
			continue
		var want: Variant = fresh[k]
		var have: Variant = p[k]
		var ok: bool
		if want is int or want is float:
			ok = have is int or have is float
		elif want is bool:
			ok = have is bool
		elif want is String:
			ok = have is String
		elif want is Array:
			ok = have is Array
		elif want is Dictionary:
			ok = have is Dictionary
		else:
			ok = true
		if not ok:
			return "That profile's \"%s\" entry is the wrong kind of value, so it can't be imported." % k
	return ""


## What the Import confirmation shows: rank, prestige, matches played (and a little more).
static func import_summary(p: Dictionary) -> Dictionary:
	var prog: Dictionary = GLData.load_json("res://data/gravelight/progression.json")
	var c: Dictionary = prog.get("rank_curve", {"base": 800, "linear": 120, "quad": 6, "max_rank": 60})
	var st: Dictionary = p.get("stats", {}) if p.get("stats", {}) is Dictionary else {}
	return {"rank": rank_for_xp(int(p.get("xp", 0)), c), "prestige": int(p.get("prestige", 0)),
		"matches": int(st.get("matches", 0)), "kills": int(st.get("kills", 0)),
		"xp_lifetime": int(p.get("xp_lifetime", 0)), "version": int(p.get("version", 0))}


## Replaces the current profile with an imported one (from read_import, after the player confirmed). The current
## profile is saved first and kept as `gravelight_profile.json.pre_import` (and it is .bak1 after the import), so an
## import can always be undone by importing that file.
func import_profile(p: Dictionary) -> bool:
	if p.is_empty() or shape_error(p) != "":
		return false
	_ensure_shape()
	save_profile()
	DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".pre_import"))
	var incoming: Dictionary = migrate(p.duplicate(true))
	FriendsRules.keep_own_secret(profile, incoming)   # T-398: this PC's own export coming back keeps this PC's secret
	profile = incoming
	cur_match = {}
	last_summary = {}
	save_profile()
	load_note = ""
	if Net.is_online() and not Net.in_match:
		Net.send_identity()   # the squad sees the imported card at once
	return true


## An ending the player has seen (UPDATE 07 Map 4 Act IV, T-113: "kuendigung" / "renewed"); the list lives in the profile.
func note_ending(ending_id: String) -> void:
	if practice:
		return
	var seen: Array = profile.get("endings_seen", []) if profile.get("endings_seen", []) is Array else []
	if not seen.has(ending_id):
		seen.append(ending_id)
	profile["endings_seen"] = seen
	if ending_id == "kuendigung":
		profile["fernflug_beaten"] = true   # T-144: the main menu's MONDLICHT hook (contract C7)
	save_profile()


## T-144 (contract C7): Fernflug beaten = the plan cancelled on the Moon (the "kuendigung" ending), recorded as the
## profile flag `fernflug_beaten` (older profiles: read from endings_seen).
func fernflug_beaten() -> bool:
	return bool(profile.get("fernflug_beaten", false)) or endings_seen().has("kuendigung")


## T-144: whether the easter egg `quest_id` was ever completed on this profile (every egg is recorded in "eggs_done";
## the progression.json main eggs also in "egg_rewards"; Fernflug's egg is its kuendigung ending).
func egg_done(quest_id: String) -> bool:
	if quest_id == "":
		return false
	if bool((profile.get("eggs_done", {}) as Dictionary).get(quest_id, false)):
		return true
	if bool((profile.get("egg_rewards", {}) as Dictionary).get(quest_id, false)):
		return true
	return quest_id == "map04_kuendigung" and fernflug_beaten()


func endings_seen() -> Array:
	var seen: Variant = profile.get("endings_seen", [])
	return seen if seen is Array else []


## Writes to a temp file then renames, so a crash mid-write can't corrupt the profile. Before the rename the old main
## file (if it parses) rotates into .bak1..3 (UPDATE 22, T-298).
## T-389: an unattended run (no window). The owner's save is only ever the profile of a game with a screen.
static func is_headless_run() -> bool:
	return DisplayServer.get_name() == "headless"


func save_profile() -> void:
	if path == PATH and is_headless_run():
		# a test or tool put the real path back: never write the owner's save from a run without a window
		push_warning("ProfileSave: a headless run tried to save the real profile; saved to %s instead" % HEADLESS_PATH)
		path = HEADLESS_PATH
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("ProfileSave: cannot write %s" % tmp)
		return
	f.store_string(JSON.stringify(profile, "  "))
	f.close()
	_rotate_backups()   # UPDATE 22 (T-298): the last 3 good saves stay as .bak1..3
	var result := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	if result != OK:
		push_error("ProfileSave: cannot replace %s (%s)" % [path, error_string(result)])
		return
	_unsaved_play_ms = 0
	if not is_instance_valid(Net):
		return
	Net.invalidate_identity()   # UPDATE 22: the next Net.identity(local) read rebuilds from the saved profile


func _ensure_shape() -> void:
	if int(profile.get("version", 0)) < CURRENT_VERSION or not profile.has("challenges"):
		profile = migrate(profile)


# ================================================================== maps

func is_map_unlocked(map_id: StringName) -> bool:
	if map_id == &"front_inn" or map_id == &"front_valley":
		return true
	if map_id == &"front_harbour":   # T-565: a start at the harbour stays locked until Totenhafen is earned, as today
		map_id = &"map02_totenhafen"
	return (profile.get("maps_unlocked", []) as Array).has(String(map_id))


func unlock_map(map_id: StringName) -> void:
	if practice:
		return
	if not is_map_unlocked(map_id):
		if not profile.has("maps_unlocked"):
			profile["maps_unlocked"] = []
		(profile["maps_unlocked"] as Array).append(String(map_id))
		if not cur_match.is_empty():
			(cur_match["unlocks"] as Array).append("Map unlocked: %s" % map_id)
		save_profile()


func best_round(map_id: StringName) -> int:
	return int((profile.get("best_round", {}) as Dictionary).get(String(map_id), 0))


## T-558: the place a match's records belong to. A joined match (Crossroads Inn and Kaltenbrunn as one map) runs under
## the Inn's map id from either start, so its best round, challenges, map unlocks and set pieces go to the district
## it started in (GameState.joined_start, kept until the next match starts, so a quit to the menu still counts
## there; a valley start counts as the Inn until Kaltenbrunn is unlocked: MapRoot.joined_start_of). Joined and
## separate play share a place's records. Any other match: its own map id.
static func record_key(map_id: StringName) -> StringName:
	if GameState.joined_start != &"" and map_id == GameState.map_id:
		return GameState.joined_start
	return map_id


# ================================================================== rank & prestige

func curve() -> Dictionary:
	return _prog.get("rank_curve", {"base": 800, "linear": 120, "quad": 6, "max_rank": 60})


static func xp_to_next(rank_n: int, c: Dictionary) -> int:
	var k: int = rank_n - 1
	return int(c["base"]) + int(c["linear"]) * k + int(c["quad"]) * k * k


## Total XP needed to reach `rank_n` from rank 1.
static func total_for_rank(rank_n: int, c: Dictionary) -> int:
	var t: int = 0
	for n: int in range(1, rank_n):
		t += xp_to_next(n, c)
	return t


static func rank_for_xp(xp: int, c: Dictionary) -> int:
	var r: int = 1
	var t: int = 0
	var max_r: int = int(c.get("max_rank", 60))
	while r < max_r:
		var need: int = xp_to_next(r, c)
		if t + need > xp:
			break
		t += need
		r += 1
	return r


func rank() -> int:
	return rank_for_xp(int(profile.get("xp", 0)), curve())


func prestige() -> int:
	return int(profile.get("prestige", 0))


## 0..1 progress toward the next rank (1.0 at max rank).
func rank_progress() -> float:
	var c: Dictionary = curve()
	var r: int = rank()
	if r >= int(c["max_rank"]):
		return 1.0
	var into: int = int(profile.get("xp", 0)) - total_for_rank(r, c)
	return clampf(float(into) / float(xp_to_next(r, c)), 0.0, 1.0)


func can_prestige() -> bool:
	return rank() >= int(curve()["max_rank"]) and prestige() < int(_prog.get("max_prestige", 10))


## Resets rank to 1 for the next Commendation emblem. Returns false if not allowed.
func do_prestige() -> bool:
	if not can_prestige():
		return false
	profile["prestige"] = prestige() + 1
	profile["xp"] = 0
	profile["rank"] = 1
	for c: Dictionary in _prog.get("commendations", []):
		if int(c["prestige"]) == prestige():
			_grant_unlock(str(c["id"]))
	# T-299: every Prestige grants a Requisition Token (spend_token: one Loadout item ahead of rank, for good)
	_ensure_shape()
	var tok: Dictionary = profile["tokens"]
	tok["available"] = int(tok.get("available", 0)) + int((_prog.get("tokens", {}) as Dictionary).get("per_prestige", 1))
	save_profile()
	return true


func max_prestige() -> int:
	return int(_prog.get("max_prestige", 10))


## T-299: at the top (max Prestige, rank 60) XP past rank 60 fills veteran_xp instead (pure on the numbers): returns
## [xp to keep in profile.xp, xp for veteran_xp].
static func split_veteran(xp_now: int, amount: int, prestige_n: int, max_prestige_n: int, cap_xp: int) -> Array:
	if prestige_n < max_prestige_n:
		return [xp_now + amount, 0]
	var total: int = xp_now + amount
	if total <= cap_xp:
		return [total, 0]
	return [cap_xp, total - maxi(xp_now, cap_xp)]


func _apply_xp(amount: int) -> Array:
	var before: int = rank()
	var vet_before: int = veteran_level()
	var c: Dictionary = curve()
	var split: Array = split_veteran(int(profile.get("xp", 0)), amount, prestige(), max_prestige(), total_for_rank(int(c.get("max_rank", 60)), c))
	profile["xp"] = int(split[0])
	if int(split[1]) > 0:
		_ensure_shape()
		profile["veteran_xp"] = int(profile.get("veteran_xp", 0)) + int(split[1])
		for lvl: Variant in ProgressMath.veteran_milestones(vet_before, veteran_level(), int(veteran_cfg().get("milestone_every", 25))):
			if not cur_match.is_empty():
				(cur_match["unlocks"] as Array).append("Veteran Level %d reward" % int(lvl))
	profile["xp_lifetime"] = int(profile.get("xp_lifetime", 0)) + amount
	var after: int = rank()
	profile["rank"] = after
	var ups: Array = []
	for r: int in range(before + 1, after + 1):
		ups.append(r)
		for u: Dictionary in _prog.get("unlocks", []):
			if int(u["rank"]) == r:
				_grant_unlock(str(u["id"]))
		if not cur_match.is_empty() and prestige() == 0:
			(cur_match["unlocks"] as Array).append_array(Array(Muster.unlocks_at_rank(r)))   # sidearms, Field Habits, slots
	return ups


func unlock_rows() -> Array:
	return _prog.get("unlocks", []) + _prog.get("commendations", [])


func is_unlocked(item_id: String) -> bool:
	return (profile.get("unlocked", []) as Array).has(item_id)


func _grant_unlock(item_id: String) -> void:
	if item_id == "" or is_unlocked(item_id):
		return
	(profile["unlocked"] as Array).append(item_id)
	if not cur_match.is_empty():
		(cur_match["unlocks"] as Array).append(_unlock_name(item_id))


func _unlock_name(item_id: String) -> String:
	for u: Dictionary in unlock_rows():
		if str(u["id"]) == item_id:
			return str(u["name"])
	for ch: Dictionary in _challenge_pool():
		if str(ch.get("card", "")) == item_id:
			return "Calling card: " + str(ch["name"])
	for kind: String in ChallengeBoard.KIND_NAMES.keys():   # UPDATE 22: the cards, emblems, titles and charms challenges pay
		var cr: Dictionary = Cosmetics.row(kind, item_id)
		if not cr.is_empty():
			return "%s: %s" % [ChallengeBoard.KIND_NAMES[kind], str(cr.get("name", item_id))]
	return cosmetic_label(item_id)


## T-299: "Calling card: Tide Table", "Title: Old Hand" ... for any cosmetic id (the id itself when unknown).
static func cosmetic_label(item_id: String) -> String:
	for kind: String in Cosmetics.KINDS:
		var r: Dictionary = Cosmetics.row(kind, item_id)
		if not r.is_empty():
			return "%s: %s" % [KIND_NAMES.get(kind, kind.capitalize()), str(r.get("name", item_id))]
	return item_id


const KIND_NAMES: Dictionary = {"calling_card": "Calling card", "emblem": "Emblem", "title": "Title", "showcase": "Map medal",
	"camo": "Camo", "outfit": "Outfit", "charm": "Charm", "stamp": "Kill stamp", "chalk": "Chalk mark", "gesture": "Gesture",
	"quick_chat": "Quick chat"}


## XP from quests, challenges etc. During a match it shows on the game-over screen; otherwise it applies now.
func add_xp(amount: int) -> void:
	if amount <= 0 or practice:
		return
	if not cur_match.is_empty() and bool(cur_match.get("active", false)):
		_match_xp(amount)
	else:
		_apply_xp(amount)


func _xp_table() -> Dictionary:
	return _prog.get("xp", {})


# ================================================================== dossiers

func dossier_thresholds() -> Array:
	return _dossiers.get("xp_levels", [0, 3000, 8000, 15000, 25000, 38000, 55000, 75000, 100000, 130000])


static func dossier_level_for(xp: int, thresholds: Array) -> int:
	var lvl: int = 0
	for t: Variant in thresholds:
		if xp >= int(t):
			lvl += 1
	return clampi(lvl, 1, thresholds.size())


func dossier_xp(character: StringName) -> int:
	return int((profile.get("dossiers", {}) as Dictionary).get(String(character), 0))


func dossier_level(character: StringName) -> int:
	return dossier_level_for(dossier_xp(character), dossier_thresholds())


func dossier_pages(character: StringName) -> Array:
	return (_dossiers.get("characters", {}) as Dictionary).get(String(character), [])


# ================================================================== weapon mastery

static func base_weapon(weapon_id: StringName) -> String:
	return String(weapon_id).trim_suffix("_up")


func weapon_kills(weapon_id: StringName) -> int:
	return int((profile.get("weapon_kills", {}) as Dictionary).get(base_weapon(weapon_id), 0))


static func camo_tier(kills: int, thresholds: Array) -> StringName:
	var best: StringName = &""
	for t: Dictionary in thresholds:
		if kills >= int(t["kills"]):
			best = StringName(t["id"])
	return best


## True once every base weapon has reached Gold.
func nachtglas_unlocked() -> bool:
	var th: Array = _prog["camos"]["thresholds"]
	var gold: int = int(th[th.size() - 1]["kills"])
	var weps: Dictionary = GLData.table("weapons")["weapons"]
	for w: Variant in weps.keys():
		if bool((weps[w] as Dictionary).get("muster_sidearm", false)):
			continue   # the Muster's optional sidearms (T-079) don't hold the meta camo back
		if weapon_kills(StringName(str(w))) < gold:
			return false
	return true


## The best camo earned for a weapon along the mastery chain: "" (none), olive_drab … gold, its class mastery camo
## (T-299: every weapon of its class Gold), or nachtglas (every class: the meta reward).
func camo_for(weapon_id: StringName) -> StringName:
	if nachtglas_unlocked():
		return &"nachtglas"
	var base: String = base_weapon(weapon_id)
	var cls: String = weapon_class(base)
	if cls != "" and class_mastered(cls):
		var cid: String = ProgressMath.class_camo_id(cls, Cosmetics.rows("camo"))
		if cid != "":
			return StringName(cid)
	return camo_tier(weapon_kills(weapon_id), _prog["camos"]["thresholds"])


# ================================================================== T-299: weapon levels, challenge + mastery camos

func weapon_cfg() -> Dictionary:
	return _prog.get("weapon_levels", {})


## The weapons.json class of a base weapon ("" for a melee weapon, an unknown id, or a Loadout-only sidearm, which
## the mastery chain doesn't count).
static func weapon_class(base: String) -> String:
	var weps: Dictionary = GLData.table("weapons")["weapons"]
	var d: Dictionary = weps.get(base, {}) if weps.get(base, {}) is Dictionary else {}
	if bool(d.get("muster_sidearm", false)):
		return ""
	return str(d.get("class", ""))


func class_mastered(cls: String) -> bool:
	return ProgressMath.class_mastered(cls, profile.get("weapon_kills", {}), GLData.table("weapons")["weapons"], _prog["camos"]["thresholds"])


func weapon_xp(weapon_id: StringName) -> int:
	return int((profile.get("weapon_xp", {}) as Dictionary).get(base_weapon(weapon_id), 0))


## The Weapon Level (Range Book) of a weapon, 1..weapon_levels.max_level.
func weapon_level(weapon_id: StringName) -> int:
	return ProgressMath.weapon_level_for(weapon_xp(weapon_id), weapon_cfg())


func weapon_challenge(weapon_id: StringName, challenge: String) -> int:
	var all: Dictionary = profile.get("weapon_challenges", {}) if profile.get("weapon_challenges", {}) is Dictionary else {}
	var w: Dictionary = all.get(base_weapon(weapon_id), {}) if all.get(base_weapon(weapon_id), {}) is Dictionary else {}
	return int(w.get(challenge, 0))


## Whether camo `camo_id` is earned on this weapon: a kill tier by its kills, Nachtglas, a challenge camo by its
## counter, a class mastery camo when its class (the weapon's own) is mastered.
func camo_unlocked_on(weapon_id: StringName, camo_id: String) -> bool:
	var base: String = base_weapon(weapon_id)
	if camo_id == "":
		return true
	if is_unlocked(camo_id):
		return true
	var th: Array = _prog["camos"]["thresholds"]
	for t: Dictionary in th:
		if str(t["id"]) == camo_id:
			return weapon_kills(StringName(base)) >= int(t["kills"])
	if camo_id == str((_prog["camos"].get("meta", {}) as Dictionary).get("id", "nachtglas")):
		return nachtglas_unlocked()
	var row: Dictionary = Cosmetics.row("camo", camo_id)
	match str(row.get("kind", "")):
		"challenge":
			return weapon_challenge(StringName(base), str(row.get("challenge", ""))) >= int(row.get("target", 1))
		"class_mastery":
			return weapon_class(base) == str(row.get("class", "")) and class_mastered(str(row.get("class", "")))
		"store":   # UPDATE 30 (T-399): bought in the Store: open on every weapon (the one evaluator's "store" rule)
			return CosmeticUnlocks.row_met(row, profile, unlock_context())
	return false


## The camo ids a weapon has earned (kill tiers, challenge camos, class mastery, Nachtglas), table order.
func camos_earned(weapon_id: StringName) -> Array:
	var out: Array = []
	for r: Dictionary in Cosmetics.rows("camo"):
		if camo_unlocked_on(weapon_id, str(r["id"])):
			out.append(str(r["id"]))
	return out


# ================================================================== T-302: outfits and weapon cosmetics (your own)

## The camo your own gun shows: the one chosen in Customize (weapon_cosmetics.<w>.camo) while it is earned on that
## weapon, else the best earned (camo_for). Teammates read theirs from your identity (Net.identity), never from here.
func equipped_camo(weapon_id: StringName) -> StringName:
	var e: Dictionary = weapon_cosmetic(weapon_id)
	var c: String = str(e.get("camo", ""))
	if c != "" and Cosmetics.known("camo", c) and camo_unlocked_on(weapon_id, c):
		return StringName(c)
	return camo_for(weapon_id)


## The weapon_cosmetics entry of a weapon ({camo, charm, stamp}, "" each when nothing is chosen). A copy.
func weapon_cosmetic(weapon_id: StringName) -> Dictionary:
	var all: Dictionary = profile.get("weapon_cosmetics", {}) if profile.get("weapon_cosmetics", {}) is Dictionary else {}
	var e: Variant = all.get(base_weapon(weapon_id), {})
	var d: Dictionary = e if e is Dictionary else {}
	return {"camo": str(d.get("camo", "")), "charm": str(d.get("charm", "")), "stamp": str(d.get("stamp", ""))}


## What your own gun carries (the viewmodel, the Customize preview): the camo, charm, stamp and the kill tally.
func weapon_entry(weapon_id: StringName) -> Dictionary:
	var e: Dictionary = weapon_cosmetic(weapon_id)
	e["camo"] = String(equipped_camo(weapon_id))
	e["tally"] = weapon_kills(weapon_id)
	return e


## Chooses a weapon cosmetic (`slot` camo / charm / stamp; "" clears it: the best camo, no charm, no tally). A locked
## id is refused (false): a camo must be earned on that weapon, a charm or stamp unlocked (cosmetic_unlocked). Does
## not save (Customize saves once).
func set_weapon_cosmetic(weapon_id: StringName, slot: String, id: String) -> bool:
	if not ["camo", "charm", "stamp"].has(slot):
		return false
	var base: String = base_weapon(weapon_id)
	if not (GLData.table("weapons")["weapons"] as Dictionary).has(base):
		return false
	if id != "":
		if not Cosmetics.known(slot, id):
			return false
		if slot == "camo" and not camo_unlocked_on(StringName(base), id):
			return false
		if slot != "camo" and not cosmetic_unlocked(slot, id):
			return false
	if not (profile.get("weapon_cosmetics", null) is Dictionary):
		profile["weapon_cosmetics"] = {}
	var all: Dictionary = profile["weapon_cosmetics"]
	var e: Dictionary = all.get(base, {}) if all.get(base, {}) is Dictionary else {}
	for k: String in ["camo", "charm", "stamp"]:
		if not e.has(k):
			e[k] = ""
	e[slot] = id
	if str(e["camo"]) == "" and str(e["charm"]) == "" and str(e["stamp"]) == "":
		all.erase(base)   # nothing chosen: keep the profile (and the identity) small
	else:
		all[base] = e
	return true


## The outfit a survivor wears ("default" when none is set or it is no longer unlocked).
func outfit_of(survivor: String) -> String:
	var outs: Dictionary = profile.get("outfits", {}) if profile.get("outfits", {}) is Dictionary else {}
	var o: String = str(outs.get(survivor, "default"))
	return o if Cosmetics.outfit_fits(survivor, o) and outfit_unlocked(o) else "default"


## Puts a survivor in an outfit (a locked one, or one of another survivor's, is refused). Does not save.
func set_outfit(survivor: String, id: String) -> bool:
	if not Cosmetics.SURVIVORS.has(survivor) or not Cosmetics.outfit_fits(survivor, id) or not outfit_unlocked(id):
		return false
	if not (profile.get("outfits", null) is Dictionary):
		profile["outfits"] = {}
	(profile["outfits"] as Dictionary)[survivor] = id
	return true


## True when a set piece is running (kills count for the set-piece weapon challenge): a boss fight, a holdout or a
## cutscene (GameState.in_event) or one of weapon_levels.set_piece_flags.
func set_piece_active() -> bool:
	if GameState.in_event():
		return true
	for f: Variant in weapon_cfg().get("set_piece_flags", []):
		if GameState.has_flag(StringName(str(f))):
			return true
	return false


func favorite_weapon() -> String:
	var best: String = ""
	var best_k: int = 0
	var wk: Dictionary = profile.get("weapon_kills", {})
	for w: Variant in wk.keys():
		if int(wk[w]) > best_k:
			best_k = int(wk[w])
			best = str(w)
	return best


# ================================================================== intel

func add_intel(intel_id: StringName) -> void:
	var list: Array = profile.get("intel", [])
	if not list.has(String(intel_id)):
		list.append(String(intel_id))
		profile["intel"] = list


## Helvetia cabinets in the Archive (T&C section 11.2): each machine's fine-print panel ("panel.<perk>", filed
## when read) with the story of the human behind the formula, and its plan-ID stencil ("plan.<perk>", filed when
## an upgraded muzzle flash reveals it). The eight standard perks and Overclock Cordial (in the game since T-034);
## Fine Print Fernet joins when it ships with Helvetia Works.
const CABINET_PERKS: PackedStringArray = ["ironhide_stout", "second_wind", "trigger_tonic", "twin_barrel",
	"marathon_malt", "hawkeye_brandy", "packmule_porter", "blastproof_bock", "overclock_cordial", "skyhook_sekt", "magpie_mead", "ledger_lager", "rocket_man", "cutthroat_kirsch", "mole_rat_rum"]


func _add_cabinet_rows() -> void:
	var lore: Dictionary = GLData.load_json("res://data/gravelight/perk_lore.json").get("perks", {})
	var strip: RegEx = RegEx.create_from_string("\\[/?[a-z]+\\]")
	for pid: String in CABINET_PERKS:
		var lo: Dictionary = lore.get(pid, {})
		if lo.is_empty():
			continue
		var panel: String = strip.sub("\n".join(PackedStringArray((lo.get("panel", []) as Array).map(func(x: Variant) -> String: return str(x)))), "", true)
		var story: String = strip.sub(str(lo.get("human_story", "")), "", true)
		_intel["panel." + pid] = {"id": "panel." + pid, "title": "Conditions of Use: %s" % lo.get("name", pid), "type": "PANEL",
			"map": "cabinets", "text": "%s\n\nTHE FORMULA: %s\n%s" % [panel, lo.get("human", ""), story]}
		_intel["plan." + pid] = {"id": "plan." + pid, "title": "Vitality Plan: %s" % str(lo.get("plan_name", "")).split(" (")[0], "type": "STENCIL",
			"map": "cabinets", "text": "%s · %s\n\nA stencil under the enamel of the %s cabinet, matte violet on bare steel.\n\nSee also: The Fine Print, Chapter 3." % [
				lo.get("plan_id", ""), lo.get("plan_name", ""), lo.get("name", pid)]}


## UPDATE 10 (T-159, T-160): the homage bosses' Archive cards and documents (bosses/map01.json and map02.json
## "archive": PAUL's card, his POW card and his letter; THE SLENDER's card and the Watch-Book). Likeness tokens are
## resolved with the sheet's defaults, so no placeholder ever shows.
func _add_homage_rows() -> void:
	for file: String in ["bosses/map01", "bosses/map02"]:
		for b: Variant in (GLData.table(file).get("bosses", {}) as Dictionary).values():
			if not (b is Dictionary):
				continue
			for id: Variant in ((b as Dictionary).get("archive", {}) as Dictionary).keys():
				var a: Variant = (b as Dictionary)["archive"][id]
				if not (a is Dictionary):
					continue
				_intel[str(id)] = {"id": str(id), "title": str(a.get("title", id)), "type": str(a.get("type", "DOC")),
					"map": str(a.get("map", "")), "text": HomageEncounter.fill_tokens(str(a.get("text", "")))}


## T-162: the Archive card each first-time hint files when it is shown (data/gravelight/hints.json "card"): the tide table,
## the ballast order, the wing-walk rule card, the terminator log, the visor notice and the rest.
func _add_hint_rows() -> void:
	var hints: Dictionary = GLData.load_json("res://data/gravelight/hints.json").get("hints", {})
	for k: String in hints:
		var c: Variant = (hints[k] as Dictionary).get("card", null)
		if c is Dictionary:
			var id: String = "ARC_HINT_" + k.to_upper()
			_intel[id] = {"id": id, "title": str(c.get("title", id)), "type": str(c.get("type", "CARD")), "map": str(c.get("map", "")), "text": str(c.get("text", ""))}


## UPDATE 11 (T-200): the Lazarus Archive documents (archive_lazarus.json), filed by their story props on the Archive's
## "lazarus" shelf, in their order. Their story props are placed in story_props.json (docs/U11_CONTRACTS.md C7).
func _add_lazarus_rows() -> void:
	for row: Dictionary in StoryProp.archive_rows():
		_intel[str(row["id"])] = row


## UPDATE 27 (T-367): the Archive entry of the first Wiederkehr rocket brought down (data/gravelight/v2_intercept.json
## "archive"; the rocket site files it on the pilot's machine through GLBus.intel_found).
func _add_v2_rows() -> void:
	# T-369: and the airship Totenvogel's log (bosses/totenvogel.json "archive"; the encounter files it on every peer)
	for table: String in ["v2_intercept", "bosses/totenvogel"]:
		_add_archive_row(GLData.table(table).get("archive", {}))


func _add_archive_row(a: Variant) -> void:
	if a is Dictionary and str((a as Dictionary).get("id", "")) != "":
		var id: String = str(a["id"])
		_intel[id] = {"id": id, "title": str(a.get("title", id)), "type": str(a.get("type", "LOG")), "map": str(a.get("map", "")), "text": str(a.get("text", ""))}


func intel_rows() -> Array:
	# the Watch-Book's pages are this profile's own: the last match he logged (SlenderEncounter writes them)
	if _intel.has("INT_HB_04") and (profile.get("watch_book", []) as Array).size() > 0:
		var row: Dictionary = (_intel["INT_HB_04"] as Dictionary).duplicate()
		row["text"] = str(row["text"]) + "\n\n" + "\n".join(PackedStringArray((profile["watch_book"] as Array).map(func(x: Variant) -> String: return str(x))))
		var out: Array = []
		for r: Variant in _intel.values():
			out.append(row if (r as Dictionary).get("id", "") == "INT_HB_04" else r)
		return out
	return _intel.values()


func has_intel(intel_id: String) -> bool:
	return (profile.get("intel", []) as Array).has(intel_id)


func _on_intel_found(intel_id: StringName) -> void:
	if _intel.has(String(intel_id)) and not has_intel(String(intel_id)):
		add_xp(int(_xp_table().get("intel", 150)))
		_challenge_event("intel")
	add_intel(intel_id)


# ================================================================== challenges

func _challenge_pool() -> Array:
	return _prog.get("challenges", {}).get("pool", [])


func challenge_def(cid: String) -> Dictionary:
	for c: Dictionary in _challenge_pool():
		if str(c["id"]) == cid:
			return c
	return {}


## Active challenge ids for a map, topping the list up to 3 from the pool.
func active_challenges(map_id: StringName) -> Array:
	_ensure_shape()
	var key: String = String(map_id)
	var all: Dictionary = profile["challenges"]
	var list: Array = all.get(key, [])
	var want: int = int(_prog.get("challenges", {}).get("active_per_map", 3))
	var done: Array = profile.get("challenges_done", [])
	var candidates: Array = []
	for c: Dictionary in _challenge_pool():
		var maps: Array = c.get("maps", ["any"])
		if (maps.has(key) or maps.has("any")) and not done.has(str(c["id"])) and not list.has(str(c["id"])):
			candidates.append(str(c["id"]))
	candidates.shuffle()
	while list.size() < want and not candidates.is_empty():
		list.append(candidates.pop_back())
	all[key] = list
	return list


## Progress for display: career progress from the profile, match progress from the current match.
func challenge_progress(cid: String) -> int:
	var c: Dictionary = challenge_def(cid)
	if str(c.get("scope", "career")) == "match":
		return int((cur_match.get("challenge_progress", {}) as Dictionary).get(cid, 0)) if not cur_match.is_empty() else 0
	return int((profile.get("challenge_career", {}) as Dictionary).get(cid, 0))


## Pure filter check (tests use it). info: weapon_id, weapon_class, headshot, melee.
static func challenge_matches(c: Dictionary, event: String, info: Dictionary, match_state: Dictionary) -> bool:
	return ChallengeBoard.matches(c, event, info, match_state)   # UPDATE 22: one filter set for every challenge system


func _challenge_event(event: String, info: Dictionary = {}, amount: int = 1) -> void:
	if cur_match.is_empty() or not bool(cur_match.get("active", false)):
		return
	var map_id: StringName = StringName(cur_match["map"])
	for cid: Variant in active_challenges(map_id).duplicate():
		var c: Dictionary = challenge_def(str(cid))
		if c.is_empty() or not challenge_matches(c, event, info, cur_match):
			continue
		var target: int = int(c["target"])
		var value: int
		if str(c.get("scope", "career")) == "match":
			var mp: Dictionary = cur_match["challenge_progress"]
			_touch(str(cid), "map", int(mp.get(cid, 0)))
			value = maxi(int(mp.get(cid, 0)), amount) if event == "round" else int(mp.get(cid, 0)) + amount
			mp[cid] = value
		else:
			var cp: Dictionary = profile["challenge_career"]
			_touch(str(cid), "map", int(cp.get(cid, 0)))
			value = int(cp.get(cid, 0)) + amount
			cp[cid] = value
		if value >= target:
			_complete_challenge(str(cid), map_id)
	_board_event(event, info, amount)


func _complete_challenge(cid: String, map_id: StringName) -> void:
	var c: Dictionary = challenge_def(cid)
	var list: Array = profile["challenges"].get(String(map_id), [])
	list.erase(cid)
	(profile["challenges_done"] as Array).append(cid)
	add_xp(int(c.get("xp", 1000)))
	if c.has("card"):
		_grant_unlock(str(c["card"]))
	(cur_match["challenges"] as Array).append(str(c.get("name", cid)))
	active_challenges(map_id)   # tops the list back up


# ================================================================== the challenge board (UPDATE 22, T-300)
## Daily / weekly / career / Sealed Orders count the local player's events; Squad Orders count everyone's (the authority
## counts, every peer credits the final totals at the match end). Rules and data: ChallengeBoard, challenges.json.

## The profile's challenge board, its shape filled in.
func board() -> Dictionary:
	if not (profile.get("challenge_board", null) is Dictionary):
		profile["challenge_board"] = {}
	return ChallengeBoard.ensure_shape(profile["challenge_board"])


## Today, local time ({year, month, day, hour, minute, second}); tests pin it with clock_override.
func board_now() -> Dictionary:
	return clock_override if not clock_override.is_empty() else Time.get_datetime_dict_from_system()


## The board after the daily / weekly rotation has run (a new day or week starts clean). Cheap: call it freely.
func refresh_board() -> Dictionary:
	var b: Dictionary = board()
	if ChallengeBoard.rotate(b, board_now()):
		_active_cache.clear()
	return b


## The ids of a tab's rows that are live now (the rotated set for daily / weekly).
func board_ids(tab: String) -> Array:
	var b: Dictionary = refresh_board()
	var ck: String = tab
	if tab == "daily" or tab == "weekly":
		ck = "%s|%s" % [tab, str((b[tab] as Dictionary)["key"])]
	if not _active_cache.has(ck):
		_active_cache[ck] = ChallengeBoard.active_ids(tab, b)
	return _active_cache[ck]


func board_progress(tab: String, id: String) -> int:
	return ChallengeBoard.progress_of(board(), tab, id)


func board_done(tab: String, id: String) -> bool:
	if tab == "sealed":
		return (board()["sealed_done"] as Array).has(id)
	return ChallengeBoard.is_done(board(), tab, id)


func _cm_dict(key: String) -> Dictionary:
	if not (cur_match.get(key, null) is Dictionary):
		cur_match[key] = {}
	return cur_match[key]


## Remembers a row's progress the first time this match moves it (the After-Action Report shows before -> after).
func _touch(id: String, tab: String, before: int) -> void:
	var t: Dictionary = _cm_dict("touched")
	if not t.has(id):
		t[id] = {"tab": tab, "before": before}


## A local event against the daily, weekly, career and sealed rows.
func _board_event(event: String, info: Dictionary, amount: int) -> void:
	var b: Dictionary = refresh_board()
	var map_id: String = str(cur_match.get("map", ""))
	var bp: Dictionary = _cm_dict("bp")
	for tab: String in ["daily", "weekly", "career", "sealed"]:
		var store: Dictionary = ChallengeBoard.store_of(b, tab)
		for idv: Variant in board_ids(tab):
			var r: Dictionary = ChallengeBoard.row(str(idv))
			if r.is_empty() or str(r["event"]) != event or not ChallengeBoard.applies(r, map_id) \
					or not ChallengeBoard.matches(r, event, info, cur_match):
				continue
			var before: int = int(store.get(str(idv), 0))
			var res: Dictionary = ChallengeBoard.advance(r, store, bp, event, amount)
			if int(res["after"]) != before:
				_touch(str(idv), tab, before)
			if bool(res["done_now"]):
				_complete_row(tab, r)


## A row reached its target: XP, its cosmetic, the match's "challenge complete" line, the daily / weekly bonus.
func _complete_row(tab: String, r: Dictionary) -> void:
	var b: Dictionary = board()
	var id: String = str(r["id"])
	add_xp(int(r.get("xp", 0)))
	var rw: Dictionary = ChallengeBoard.reward_of(r)
	if not rw.is_empty():
		_grant_unlock(str(rw["id"]))
	if cur_match.has("challenges"):
		var line: String = str(r["name"]) if tab != "sealed" else "Sealed Order opened: " + str(r["name"])
		(cur_match["challenges"] as Array).append(line)
	if tab == "sealed":
		if not (b["sealed_done"] as Array).has(id):
			(b["sealed_done"] as Array).append(id)
	elif tab == "daily" or tab == "weekly":
		var p: Dictionary = b[tab]
		if not (p["done"] as Array).has(id):
			(p["done"] as Array).append(id)
		_check_period_bonus(tab)


## Every row of today's / this week's set done: the bonus XP (and the weekly card), once per period.
func _check_period_bonus(tab: String) -> void:
	var b: Dictionary = board()
	var p: Dictionary = b[tab]
	if bool(p["bonus"]):
		return
	for idv: Variant in board_ids(tab):
		if not (p["done"] as Array).has(str(idv)):
			return
	p["bonus"] = true
	var bonus: Dictionary = ChallengeBoard.rotation().get(tab + "_bonus", {})
	add_xp(int(bonus.get("xp", 0)))
	var rw: Variant = bonus.get("reward", {})
	if rw is Dictionary and (rw as Dictionary).has("id"):
		_grant_unlock(str((rw as Dictionary)["id"]))
	if cur_match.has("challenges"):
		(cur_match["challenges"] as Array).append("%s orders all done" % ChallengeBoard.TAB_NAMES[tab])


## --- Squad Orders -------------------------------------------------------------------------------------------------

## The authority counts `event` for the whole squad (humans only unless challenges.json counts bots). pid 0 = no player.
func _squad_event(event: String, info: Dictionary, amount: int, pid: int) -> void:
	if not _tracked() or not Net.is_authority():
		return
	if pid != 0 and not ChallengeBoard.counts_bots() and not GameState.human_ids().has(pid):
		return
	var map_id: String = str(cur_match.get("map", ""))
	for r: Dictionary in ChallengeBoard.rows("squad"):
		if str(r["event"]) != event or not ChallengeBoard.applies(r, map_id) or not ChallengeBoard.matches(r, event, info, {}):
			continue
		var id: String = str(r["id"])
		squad_totals[id] = maxi(int(squad_totals.get(id, 0)), amount) if event == "round" else int(squad_totals.get(id, 0)) + amount


## The running totals the host shares with the squad (ids and numbers only).
func squad_state() -> Dictionary:
	var out: Dictionary = {}
	for id: Variant in squad_totals.keys():
		if int(squad_totals[id]) > 0:
			out[str(id)] = int(squad_totals[id])
	return out


## A client takes the host's totals (unknown ids and silly numbers are dropped; the host's own copy is never overwritten).
func squad_apply(d: Variant) -> void:
	if Net.is_authority() or not (d is Dictionary):
		return
	var out: Dictionary = {}
	for id: Variant in (d as Dictionary).keys():
		if ChallengeBoard.tab_of(str(id)) == "squad":
			out[str(id)] = clampi(int((d as Dictionary)[id]), 0, 1000000)
	squad_totals = out


## The match's Squad Order totals as rows for a screen: {id, name, desc, total, target, done, progress}.
func squad_rows_now() -> Array:
	var out: Array = []
	var map_id: String = str(cur_match.get("map", GameState.map_id))
	for r: Dictionary in ChallengeBoard.rows("squad"):
		if not ChallengeBoard.applies(r, map_id):
			continue
		var total: int = int(squad_totals.get(str(r["id"]), 0))
		out.append({"id": r["id"], "name": r["name"], "desc": r["desc"], "total": total, "target": int(r["target"]),
			"done": total >= int(r["target"])})
	return out


## The match is ending: credit this match's squad totals to the profile (rewards for the orders they finish).
func _credit_squad_orders() -> Array:
	var out: Array = []
	var b: Dictionary = board()
	var store: Dictionary = b["squad"]
	var map_id: String = str(cur_match.get("map", ""))
	for r: Dictionary in ChallengeBoard.rows("squad"):
		if not ChallengeBoard.applies(r, map_id):
			continue
		var id: String = str(r["id"])
		var total: int = int(squad_totals.get(id, 0))
		var res: Dictionary = ChallengeBoard.credit_squad(r, store, total)
		if bool(res["done_now"]):
			_complete_row("squad", r)
		if total > 0:
			out.append({"id": id, "name": str(r["name"]), "before": int(res["before"]), "after": int(res["after"]),
				"target": int(r["target"]), "done": int(res["after"]) >= int(r["target"]), "total": total})
	return out


## The exfil beacon fired (every peer): the squad's "everyone home" order and the local exfil event.
func note_exfil(all_alive: bool) -> void:
	if not _tracked():
		return
	_squad_event("exfil", {"all_alive": all_alive}, 1, 0)
	_challenge_event("exfil", {"all_alive": all_alive})


## This match's challenge rows for the After-Action Report: [{id, name, before, after, target, done, tab}]. A Sealed Order
## appears only once it is opened (its name is no secret then).
func _progress_rows() -> Array:
	var out: Array = []
	var touched: Dictionary = _cm_dict("touched")
	for idv: Variant in touched.keys():
		var id: String = str(idv)
		var tab: String = str((touched[idv] as Dictionary)["tab"])
		var before: int = int((touched[idv] as Dictionary)["before"])
		var name_s: String
		var target: int
		var after: int
		if tab == "map":
			var c: Dictionary = challenge_def(id)
			if c.is_empty():
				continue
			name_s = str(c["name"])
			target = int(c["target"])
			after = challenge_progress(id)
		else:
			var r: Dictionary = ChallengeBoard.row(id)
			if r.is_empty():
				continue
			name_s = str(r["name"])
			target = int(r["target"])
			after = board_progress(tab, id)
			if tab == "sealed" and after < target:
				continue
		out.append({"id": id, "name": name_s, "before": before, "after": mini(after, target), "target": target,
			"done": after >= target, "tab": tab})
	return out


# ================================================================== match tracking

## The player id whose events count for this profile (1 solo; the local co-op slot online).
func local_id() -> int:
	return Net.local_player_id()


func _tracked() -> bool:
	return not cur_match.is_empty() and bool(cur_match.get("active", false))


## T-357: the tuning panel changed a value mid-match: from now on nothing this match does reaches the profile (as in
## Easter Egg Mode; the match start sets the same flag when a saved preset or a hand-tuned value is already live).
func mark_practice() -> void:
	practice = true
	if not cur_match.is_empty():
		cur_match["active"] = false


## T-403: this match pays no Coupons (and changes nothing else): RoundManager.debug_set_round calls it, so the
## Sherman's console jump, the dev launcher's round skip and every tool's jump never pay the rounds they skipped,
## while the tools that check XP, unlocks and intel after a jump keep working (mark_practice would stop those).
func mark_unpaid() -> void:
	if not cur_match.is_empty():
		cur_match["unpaid"] = true


## T-403: RoundManager.resume_at (a campaign arrival or a begin_at start, host / solo): the round count goes on from
## `left_on`, which the match before already paid (or which nobody played), so this match's Coupons count from it.
func note_round_resume(left_on: int) -> void:
	if not cur_match.is_empty():
		cur_match["round_from"] = maxi(1, left_on)


## T-403: the round this peer's match reached. The authority (host, solo) writes GameState.stats round; a co-op
## client never does (RoundManager._process stops on clients): it mirrors RoundManager.current_round from the host's
## state and hears every round_started, so it takes the larger of the stats value and what it saw this match. The
## mirror is read only once this match has seen a round start: before that it can still hold the last match's round.
func match_round() -> int:
	var r: int = int(GameState.stats.get(&"round", 0))
	if cur_match.is_empty() or not cur_match.get("client",Net.is_client()):
		return r
	r = maxi(r,int(cur_match.get("row",{}).get("r",0)))
	var seen: int = int(cur_match.get("round_hi", 0))
	if seen > 0:
		r = maxi(r, maxi(seen, RoundManager.current_round))
	return r


## T-403: the round this match's Coupons count from (pay = reached - this): 1 for a match from the start; the
## resumed round after RoundManager.resume_at; on a client (no resume_at runs there) the round before the first
## round it saw start, so a late join or a rejoin within the grace pays only the rounds played since (the match
## before the drop was finished and paid when the client went back to the menu).
func match_round_from() -> int:
	return maxi(1, int(cur_match.get("round_from", 1)))


func _on_match_started(map_id: StringName) -> void:
	_play_tick = -1
	if _tracked():
		finish_match()
	_ensure_shape()
	last_summary = {}
	var no_prog: Array = _prog.get("no_progress_maps", [])
	# Practice maps must block direct XP and record writes as well as match tracking.
	practice = no_prog.has(String(map_id)) or EggMode.on() or GLFeel.deviates() or (Net.is_online() and bool(Net.lobby.get("cheats", false)))   # T-357: a saved feel preset, a hand-tuned value or a Cheats lobby is a practice match too
	var key: StringName = record_key(map_id)   # T-558: a joined match counts for the district it started in
	cur_match = {
		"active": not practice,
		"map": String(key), "character": String(GameState.character_id),
		"xp": 0, "kills": 0, "headshots": 0, "revives": 0, "weapon_kills": {},
		"perks": false, "doors": false, "special": false, "special_damage": false,
		"challenge_progress": {}, "challenges": [], "unlocks": [],
		# T-299: weapon XP / challenge counters, medals, the squad at the start, the live rank for the banner
		"weapon_xp": {}, "weapon_ch": {}, "medals": [], "squad_start": squad_now(),
		"live_rank": rank(), "live_veteran": veteran_level(),
		"bp": {}, "touched": {}, "downed": false, "purchased": false, "jumped": false,
		# T-403: the Coupons' round count (match_round_from / match_round); "unpaid" after a debug round jump
		"round_from": 1, "round_hi": 0, "unpaid": false,
	}
	squad_totals = {}
	if bool(cur_match["active"]):
		var humans := Net.human_pids().size() if Net.is_online() else 1
		var bots := maxi(0,GameState.player_ids.size()-humans)
		var stamp := Time.get_datetime_dict_from_system()
		var match_id := MatchMoments.make_match_id(String(key),stamp) + "_" + str(Time.get_ticks_usec())
		var mk := str(Net.match_seed) if Net.is_online() else match_id
		cur_match.merge({"key":mk,"id":match_id,"date":Time.get_datetime_string_from_system(),
			"pid":local_id(),"client":Net.is_client(),"humans":humans,"bots":bots,
			"crew":"squad" if humans > 1 else ("bots" if bots else "solo"),"classic":false,
			"self":{"shots":0,"taken":0,"challenges":0},"row":{}})
		ledger.begin(mk)
		active_challenges(key)
		refresh_board()
		cur_match["snap"] = cosmetic_snapshot()   # T-299: what this match unlocks = the difference at the end
	_apply_egg_rewards(map_id)
	_start_medal_judge()


## Map 1 main-egg reward: a permanent extra perk slot on that map (the profile key keeps its old "slot_5" name).
func _apply_egg_rewards(map_id: StringName) -> void:
	var eggs: Dictionary = profile.get("egg_rewards", {})
	var has_slot: bool = bool(eggs.get("map01_requiem", false)) or bool(eggs.get("map01_perk_slot_5", false))
	if map_id == &"map01_kaltenbrunn" and has_slot and "_bonus_slots" in PerkManager:
		var slots: Dictionary = PerkManager.get("_bonus_slots")
		slots[local_id()] = 1


func _on_enemy_killed(_enemy_id: StringName, limb: StringName, weapon_id: StringName, by_player: int) -> void:
	var crawler: bool = last_kill_crawler   # T-299: Zombie sets it right before this signal; read once, cleared
	last_kill_crawler = false
	if not _tracked():
		return
	_squad_event("kill", _kill_info(weapon_id, limb == &"head"), 1, by_player)
	if by_player != local_id():
		return
	var head: bool = limb == &"head"
	var x: Dictionary = _xp_table()
	_match_xp(int(x.get("headshot_kill", 15) if head else x.get("kill", 10)))
	cur_match["kills"] = int(cur_match["kills"]) + 1
	if head:
		cur_match["headshots"] = int(cur_match["headshots"]) + 1
	var base: String = base_weapon(weapon_id)
	var weps: Dictionary = GLData.table("weapons")
	var cls: String = ""
	if weps["weapons"].has(base):
		cls = str(weps["weapons"][base].get("class", ""))
	if weps["weapons"].has(base) or weps["melee"].has(base):
		var wk: Dictionary = cur_match["weapon_kills"]
		wk[base] = int(wk.get(base, 0)) + 1
	if weps["weapons"].has(base):
		_weapon_kill(base, head, crawler, String(weapon_id).ends_with("_up"))
	_challenge_event("kill", _kill_info(weapon_id, head))


## What a kill says to the challenge filters: the weapon (raw and base id), its class, headshot, melee.
func _kill_info(weapon_id: StringName, head: bool) -> Dictionary:
	var base: String = base_weapon(weapon_id)
	var weps: Dictionary = GLData.table("weapons")
	var cls: String = ""
	if (weps["weapons"] as Dictionary).has(base):
		cls = str(weps["weapons"][base].get("class", ""))
	return {"weapon_id": String(weapon_id), "weapon_base": base, "weapon_class": cls, "headshot": head,
		"melee": (weps["melee"] as Dictionary).has(base)}


## T-299: a kill with gun `base` this match: its Weapon Level XP and its challenge-camo counters (headshots, crawler
## kills, kills with it upgraded, kills during a set piece). Held in cur_match, committed in finish_match.
func _weapon_kill(base: String, head: bool, crawler: bool, upgraded: bool) -> void:
	var wx: Dictionary = cur_match.get("weapon_xp", {})
	wx[base] = int(wx.get(base, 0)) + ProgressMath.weapon_kill_xp(head, weapon_cfg())
	cur_match["weapon_xp"] = wx
	var all: Dictionary = cur_match.get("weapon_ch", {})
	var ch: Dictionary = all.get(base, {})
	for pair: Array in [["headshots", head], ["crawlers", crawler], ["upgraded", upgraded], ["set_piece", set_piece_active()]]:
		if bool(pair[1]):
			ch[str(pair[0])] = int(ch.get(str(pair[0]), 0)) + 1
	all[base] = ch
	cur_match["weapon_ch"] = all


func _on_round_started(round_number: int, is_special: bool) -> void:
	if not cur_match.is_empty():   # T-403: the rounds this match saw (a client's only round source; see match_round)
		if int(cur_match.get("round_hi", 0)) <= 0:
			cur_match["round_from"] = maxi(int(cur_match.get("round_from", 1)), round_number - 1)
		cur_match["round_hi"] = maxi(int(cur_match.get("round_hi", 0)), round_number)
	if practice:
		return
	# Map 1 unlocks on reaching round 10 at the inn (or the radio quest); Map 2 on round 30 at Kaltenbrunn.
	# T-558: a joined match counts as the district it started in (record_key).
	var here: String = String(record_key(GameState.map_id))
	for target: Variant in (_prog.get("map_unlock_rounds", {}) as Dictionary).keys():
		var rule: Dictionary = _prog["map_unlock_rounds"][target]
		if here == str(rule["from"]) and round_number >= int(rule["round"]):
			unlock_map(StringName(str(target)))
	if not _tracked():
		return
	if round_number > 1:
		_match_xp(int(_xp_table().get("round_mult", 50)) * (round_number - 1))
	cur_match["special"] = is_special
	cur_match["special_damage"] = false
	_squad_event("round", {}, round_number, 0)
	_challenge_event("round", {}, round_number)


func _on_round_ended(_round_number: int) -> void:
	if _tracked():
		_challenge_event("round_survived")
	if _tracked() and bool(cur_match["special"]) and not bool(cur_match["special_damage"]):
		_challenge_event("special_clean")


func _on_player_damaged(player: int, amount: float) -> void:
	if _tracked() and player == local_id() and amount > 0.0:
		if cur_match.has("self") and is_finite(amount):
			cur_match["self"].taken += roundi(amount)
		cur_match["special_damage"] = true


func _on_player_downed(player: int) -> void:
	if _tracked() and player == local_id():
		cur_match["downed"] = true   # (the "never down" Sealed Order and weekly)


func _on_player_jumped(player: int, _at: Vector3) -> void:
	if _tracked() and player == local_id():
		cur_match["jumped"] = true


func _on_purchase_made(player: int, _item: StringName, _cost: int) -> void:
	if _tracked() and player == local_id():
		cur_match["purchased"] = true


func _on_great_toll(player: int, _origin: Vector3, _dir: Vector3, _range: float) -> void:
	if player == local_id():
		_challenge_event("great_toll")


func _on_buildable_completed(_id: StringName, by: int) -> void:
	if by == local_id():
		_challenge_event("build")


func _on_board_repaired(_w: StringName, by: int) -> void:
	_squad_event("boards", {}, 1, by)
	if by == local_id():
		_challenge_event("boards")


func _on_crate_opened(p: int) -> void:
	_squad_event("crate", {}, 1, p)
	if p == local_id():
		_challenge_event("crate")


func _on_powerup_collected(_id: StringName, by: int) -> void:
	_squad_event("powerup", {}, 1, by)
	if by == local_id():
		_challenge_event("powerup")


func _on_weapon_upgraded(p: int, _w: StringName) -> void:
	_squad_event("upgrade", {}, 1, p)
	if p == local_id():
		_challenge_event("upgrade")


func _on_quest_step(_q: StringName, _s: StringName) -> void:
	add_xp(int(_xp_table().get("egg_step", 500)))
	_challenge_event("egg_step", {"quest": String(_q)})


func _on_player_revived(player: int, by_player: int) -> void:
	if _tracked() and player != by_player:
		_squad_event("revive", {}, 1, by_player)
		if player == local_id():
			_challenge_event("revived")
	if _tracked() and by_player == local_id() and player != by_player:
		_match_xp(int(_xp_table().get("revive", 100)))
		cur_match["revives"] = int(cur_match["revives"]) + 1
		_challenge_event("revive")


func _on_door_opened(_door: StringName, by_player: int) -> void:
	if not _tracked():
		return
	cur_match["doors"] = true
	_squad_event("doors", {}, 1, by_player)
	if by_player == local_id():
		_match_xp(int(_xp_table().get("door", 25)))
		_challenge_event("doors")


func _on_perk_bought(player: int, _perk: StringName) -> void:
	if _tracked() and player == local_id():
		cur_match["perks"] = true
		var have: Array = PerkManager.owned(player)
		_challenge_event("perk", {"owned": have.size() + (0 if have.has(_perk) else 1)})


func _on_quest_completed(quest_id: StringName) -> void:
	_challenge_event("egg_done", {"quest": String(quest_id)})   # (not tracked in a practice match: no progress)
	if practice:
		return   # T-181: a practice egg is no egg on the profile (the map cards, the rewards, the unlock)
	if not profile.has("eggs_done") or not (profile["eggs_done"] is Dictionary):   # T-144: every egg, for the map cards
		profile["eggs_done"] = {}
	if not bool((profile["eggs_done"] as Dictionary).get(String(quest_id), false)):
		profile["eggs_done"][String(quest_id)] = true
		save_profile()
	note_main_egg(String(quest_id))   # T-299: map mastery (every map whose main egg this is)
	var eggs: Dictionary = _prog.get("main_eggs", {})
	if not eggs.has(String(quest_id)):
		return
	add_xp(int(_xp_table().get("egg_complete", 10000)))
	if not profile.has("egg_rewards"):
		profile["egg_rewards"] = {}
	profile["egg_rewards"][String(quest_id)] = true
	profile["stats"]["eggs"] = int(profile["stats"].get("eggs", 0)) + 1
	var rule: Dictionary = eggs[String(quest_id)]
	if rule.has("unlock_map"):
		unlock_map(StringName(str(rule["unlock_map"])))
	save_profile()


func _on_game_over(_stats: Dictionary) -> void:
	finish_match()


## Commits the cur_match: stats, best round, mastery, XP → rank/dossier, map unlocks. Fills `last_summary`.
## T-299: the Squad Bonus on the match XP, weapon XP and challenge counters, Veteran XP, the Deployment, and the full
## list of what the match unlocked (cosmetics by rule, camos, map medals, medals, Deployment tiers, tokens).
func note_shot(pid: int) -> void:
	if _tracked() and cur_match.has("self") and pid == cur_match.pid:
		cur_match["self"].shots += 1


func ledger_apply(row: Dictionary) -> void:
	if Net.is_authority() or not _tracked() or not cur_match.get("client",false):
		return
	if row.get("mk") != cur_match.key or row.get("pid") != cur_match.pid or row.get("v") != 1:
		return
	var cfg := Ledger.limits()
	if var_to_bytes(row).size() > int(cfg.row_max_bytes):
		return
	cur_match.row = Ledger.trim(Ledger.merge_max(Ledger.trim(row,cfg), cur_match.row), cfg)


func _close_record(reached: int) -> void:
	if not cur_match.has("key"):
		return
	var cfg := Ledger.limits()
	var row: Dictionary = cur_match.row
	var own: Dictionary = cur_match["self"]
	own.challenges = cur_match.challenges.size()
	var seconds := int(row.get("s",GameState.elapsed_seconds()))
	cur_match.seconds = seconds
	var ended := {"how":"over" if GameState.phase == GameState.Phase.GAME_OVER else "quit","zone":cur_match.get("down_zone","")}
	var result := Records.commit(profile,row,cur_match,cfg)
	Records.commit_self(profile,own,cur_match,cfg)
	var bests := Records.note_run(profile,cur_match,reached,seconds,ended) if result.suspect.is_empty() else []
	last_summary["record"] = row
	last_summary["bests"] = bests
	var report := {"v":1,"id":cur_match.key,"mk":cur_match.key,"date":cur_match.date,"map":cur_match.map,
		"crew":cur_match.crew,"humans":cur_match.humans,"bots":cur_match.bots,"classic":cur_match.classic,
		"src":"host" if cur_match.client or Net.is_host() else "local","suspect":result.suspect,
		"unpaid":cur_match.unpaid,"round":reached,"secs":seconds,"evac":GameState.stats.get("evacuated",false),
		"ended":ended,"me":cur_match.pid,"stats":row,"players":GameState.player_stats.duplicate(true),
		"awards":last_summary.get("unlocks",[]),"self":own,"bests":bests,"character":cur_match.character}
	if not History.write_own(path, report):
		push_warning("Could not store the local match report")


func finish_match() -> void:
	_play_tick = -1
	var gstats: Dictionary = GameState.stats
	var map_key: String = str(cur_match.get("map", record_key(GameState.map_id)))   # T-558: a joined match's best round goes to its start district
	var r: int = match_round()   # T-403: not gstats round alone: a co-op client never writes it
	if not profile.has("best_round"):
		profile["best_round"] = {}
	var tracked: bool = not cur_match.is_empty() and bool(cur_match.get("active", false))
	var snap_before: Dictionary = {}
	if tracked:
		snap_before = cur_match["snap"] if cur_match.get("snap", null) is Dictionary else cosmetic_snapshot()
	if map_key != "" and r > int(profile["best_round"].get(map_key, 0)) and not practice \
			and not _prog.get("no_progress_maps", []).has(map_key):
		profile["best_round"][map_key] = r
	medal_judge = null
	if not tracked:
		if practice:
			last_summary = {"practice": true}
		practice = false
		cur_match = {}
		if not _prog.get("no_progress_maps", []).has(map_key):
			save_profile()
		return
	var squad_rows: Array = _credit_squad_orders()   # before the match closes: their XP and rewards join this match
	var progress_rows: Array = _progress_rows()
	ledger.flush_all()
	cur_match["active"] = false
	var st: Dictionary = profile["stats"]
	st["matches"] = int(st.get("matches", 0)) + 1
	st["kills"] = int(st.get("kills", 0)) + int(cur_match["kills"])
	st["headshots"] = int(st.get("headshots", 0)) + int(cur_match["headshots"])
	st["downs"] = int(st.get("downs", 0)) + int(gstats.get(&"downs", 0))
	st["revives"] = int(st.get("revives", 0)) + int(cur_match["revives"])
	st["scrip"] = int(st.get("scrip", 0)) + int(gstats.get(&"scrip_earned", 0))
	st["rounds"] = int(st.get("rounds", 0)) + r
	st["boards"] = int(st.get("boards", 0)) + int(gstats.get(&"boards", 0))
	st["doors"] = int(st.get("doors", 0)) + int(gstats.get(&"doors", 0))
	var wk: Dictionary = profile["weapon_kills"]
	for w: Variant in (cur_match["weapon_kills"] as Dictionary).keys():
		wk[w] = int(wk.get(w, 0)) + int(cur_match["weapon_kills"][w])
	var weapon_levels: Array = _commit_weapons()
	# the Squad Bonus (T-299): only humans count, the same squad start to end adds more; solo = +0%
	var base_xp: int = int(cur_match["xp"])
	var sq: Dictionary = ProgressMath.squad_bonus(cur_match.get("squad_start", []), squad_now(), local_id(), _prog.get("squad_xp", {}))
	var earned: int = ProgressMath.with_bonus(base_xp, int(sq["pct"]))
	var rank_before: int = rank()
	var prog_before: float = rank_progress()
	var vet_before: int = veteran_level()
	var ch: String = str(cur_match["character"])
	var dos_before: int = dossier_level(StringName(ch))
	var ups: Array = _apply_xp(earned)
	profile["dossiers"][ch] = dossier_xp(StringName(ch)) + earned
	# the Deployment (T-299): match XP after the bonus fills the active track (a new Deployment resets it first)
	var dep: Dictionary = profile["deployment"]
	Deployment.sync(dep, deployment_today())
	var dep_row: Dictionary = deployment_row()
	var tier_before: int = Deployment.tier(dep, dep_row)
	Deployment.add_xp(dep, earned)
	var tier_after: int = Deployment.tier(dep, dep_row)
	var unlocks: Array = (cur_match["unlocks"] as Array).duplicate()
	if tier_after > tier_before:
		unlocks.append("Deployment: tier %d reached (%s), %d to claim" % [tier_after, str(dep_row.get("name", "")), Deployment.claimable(dep, dep_row).size()])
	var vet_after: int = veteran_level()
	if vet_after > vet_before:
		unlocks.append("Veteran Level %d" % vet_after)
	for wl: Dictionary in weapon_levels:
		unlocks.append("%s: weapon level %d" % [weapon_name(str(wl["weapon"])), int(wl["after"])])
	var medals: Array = (cur_match.get("medals", []) as Array).duplicate()
	var new_items: Dictionary = cosmetic_snapshot_diff(snap_before, cosmetic_snapshot())
	for nm: Variant in new_items["names"]:
		if not unlocks.has(nm):
			unlocks.append(nm)
	# UPDATE 30 (T-399, docs/STORE.md): the Store's currency, earned here and nowhere else: the rounds survived, the
	# challenges finished this match and the day's first match (store.json "earn"). Never real money.
	# T-403: from the round this match started on (a campaign map does not pay the maps before it again), and nothing
	# at all after a debug round jump (mark_unpaid).
	var coupons: Dictionary = {}
	if not bool(cur_match.get("unpaid", false)):
		coupons = StoreBackend.current().pay_match(r, (cur_match["challenges"] as Array).size(), match_round_from())
	last_summary = {
		"xp": earned, "rank_before": rank_before, "rank_after": rank(), "progress_before": prog_before,
		"progress_after": rank_progress(), "rank_ups": ups, "prestige": prestige(),
		"challenges": (cur_match["challenges"] as Array).duplicate(), "unlocks": unlocks,
		"character": ch, "dossier_before": dos_before, "dossier_after": dossier_level(StringName(ch)),
		# T-299
		"base_xp": base_xp, "squad_bonus_pct": int(sq["pct"]), "squad_bonus_xp": earned - base_xp,
		"same_squad": bool(sq["same_squad"]), "squad_others": int(sq["others"]),
		"veteran_before": vet_before, "veteran_after": vet_after,
		"medals": medals, "weapon_levels": weapon_levels,
		"camos": new_items["camos"], "map_medals": new_items["map_medals"], "cosmetics": new_items["ids"],
		"tokens": {"available": int((profile["tokens"] as Dictionary).get("available", 0))},
		"deployment": {"id": str(dep.get("id", "")), "name": str(dep_row.get("name", "")), "tier_before": tier_before,
			"tier_after": tier_after, "claimable": Deployment.claimable(dep, dep_row).size()},
		"challenge_progress": progress_rows, "squad_orders": squad_rows,   # UPDATE 22 section 8 (After-Action Report)
		"coupons": coupons,   # T-399: {survived, rounds, challenges, daily, total, capped, balance}
	}
	_close_record(r)
	squad_totals = {}
	cur_match = {}
	save_profile()


## T-299: weapon XP and challenge counters from cur_match into the profile; returns the level-ups
## [{weapon, before, after}].
func _commit_weapons() -> Array:
	var out: Array = []
	var wx: Dictionary = profile["weapon_xp"]
	for w: Variant in (cur_match.get("weapon_xp", {}) as Dictionary).keys():
		var before: int = weapon_level(StringName(str(w)))
		wx[w] = int(wx.get(w, 0)) + int(cur_match["weapon_xp"][w])
		var after: int = weapon_level(StringName(str(w)))
		if after > before:
			out.append({"weapon": str(w), "before": before, "after": after})
	var wc: Dictionary = profile["weapon_challenges"]
	for w2: Variant in (cur_match.get("weapon_ch", {}) as Dictionary).keys():
		var dst: Dictionary = wc.get(w2, {}) if wc.get(w2, {}) is Dictionary else {}
		var src: Dictionary = cur_match["weapon_ch"][w2]
		for k: Variant in src.keys():
			dst[k] = int(dst.get(k, 0)) + int(src[k])
		wc[w2] = dst
	return out


func weapon_name(id: String) -> String:
	var w: Dictionary = GLData.table("weapons")
	if (w["weapons"] as Dictionary).has(id):
		return str(w["weapons"][id].get("name", id))
	return id



# ================================================================== T-299: the squad, Veteran Levels, tokens

## The humans in the squad right now (Squad Bonus): online the roster's humans (no bots, no away players), solo you.
func squad_now() -> Array:
	if Net.is_online():
		return ProgressMath.squad_humans(Net.roster)
	return [local_id()]


func veteran_cfg() -> Dictionary:
	return _prog.get("veteran", {})


## The Veteran Level (Service Stripes): 0 until max Prestige at rank 60, then 1..1000 from veteran_xp.
func veteran_level() -> int:
	return ProgressMath.veteran_level_for(int(profile.get("veteran_xp", 0)), veteran_cfg())


func veteran_progress() -> float:
	return ProgressMath.veteran_progress(int(profile.get("veteran_xp", 0)), veteran_cfg())


## The Veteran badge row ({id, name, level, art}; {} at level 0) the Player Card draws.
func veteran_badge() -> Dictionary:
	return ProgressMath.veteran_badge_for(veteran_level(), veteran_cfg())


func tokens_available() -> int:
	_ensure_shape()
	return int((profile["tokens"] as Dictionary).get("available", 0))


func token_spent_on(item_id: String) -> bool:
	return Muster.token_unlocked(item_id, profile)


## T-299: spends a Requisition Token on a locked Loadout sidearm or Field Habit (muster.json): unlocked for good,
## through every later Prestige. False when there is no token, the id is no Loadout item, or it is already open.
func spend_token(item_id: String) -> bool:
	_ensure_shape()
	var tok: Dictionary = profile["tokens"]
	if int(tok.get("available", 0)) <= 0:
		return false
	var is_pistol: bool = not Muster.pistol_def(item_id).is_empty()
	var is_habit: bool = not Muster.habit_def(item_id).is_empty()
	if not is_pistol and not is_habit:
		return false
	if not (tok.get("spent", null) is Array):
		tok["spent"] = []
	if (tok["spent"] as Array).has(item_id):
		return false
	if (is_pistol and Muster.pistol_unlocked(item_id, profile)) or (is_habit and Muster.habit_unlocked(item_id, profile)):
		return false
	tok["available"] = int(tok["available"]) - 1
	(tok["spent"] as Array).append(item_id)
	save_profile()
	return true


# ================================================================== T-299: the one cosmetic unlock evaluator

## The data CosmeticUnlocks reads (cached; tests that edit progression.json call reset_unlock_context()).
func unlock_context() -> Dictionary:
	if _unlock_ctx.is_empty():
		_unlock_ctx = {"curve": curve(), "max_prestige": max_prestige(), "veteran": veteran_cfg(),
			"dossier_thresholds": dossier_thresholds(), "map_mastery": map_mastery_cfg()}
	return _unlock_ctx


func reset_unlock_context() -> void:
	_unlock_ctx = {}


## T-299 (MULTIPLAYER_PROGRESSION.md section 4b): THE unlock check for every cosmetic: `kind` a Cosmetics kind
## (calling_card, emblem, title, showcase, camo, outfit, charm, stamp, chalk, gesture, quick_chat) or "mapmedal" /
## "medal". True for "" (an empty slot), the slot's free default, an id in profile.unlocked, a camo earned on any
## weapon, or a row whose unlock rule holds (CosmeticUnlocks). Sections 2, 4, 5 and 7 all ask this.
func cosmetic_unlocked(kind: String, id: String) -> bool:
	if id == "":
		return true
	if kind == "mapmedal":
		return CosmeticUnlocks.map_medal_earned(id, profile, map_mastery_cfg())
	if kind == "medal":
		return int((profile.get("medals", {}) as Dictionary).get(id, 0)) > 0
	if kind == "outfit" and id == "default":
		return true
	if id == Cosmetics.default_of(kind):
		return true
	if is_unlocked(id):
		return true
	if kind == "camo":
		for w: Variant in GLData.table("weapons")["weapons"].keys():
			if camo_unlocked_on(StringName(str(w)), id):
				return true
		return false
	var row: Dictionary = Cosmetics.row(kind, id)
	if row.is_empty():
		return false
	if str(row.get("legacy_ink", "")) != "" and is_unlocked(str(row["legacy_ink"])):
		return true   # T-302: a Kill Stamp that grew from a round-stamp ink you already own (ink_violet, ink_amber)
	return CosmeticUnlocks.row_met(row, profile, unlock_context())


## What a list shows for a cosmetic: its name, or "???" for a row with "sealed": true (a Sealed Order's reward) while
## it is locked (section 4's rule: a Sealed Order never shows before it is opened).
func cosmetic_name(kind: String, id: String) -> String:
	var row: Dictionary = Cosmetics.row(kind, id)
	if row.is_empty():
		return id
	return CosmeticUnlocks.display_name(row, cosmetic_unlocked(kind, id))


## Section 5's outfit check (dossier levels, mastery ...): the same evaluator.
func outfit_unlocked(id: String) -> bool:
	return cosmetic_unlocked("outfit", id)


## Every unlocked new-style cosmetic (legacy rank / challenge rows are announced by _grant_unlock), every earned
## per-weapon camo and every map medal: key -> label. finish_match diffs two of these for the unlock list.
func cosmetic_snapshot() -> Dictionary:
	var out: Dictionary = {}
	for kind: String in Cosmetics.KINDS:
		if kind == "camo":
			continue
		for r: Dictionary in Cosmetics.rows(kind):
			var id: String = str(r["id"])
			if bool(r.get("legacy", false)) or bool(r.get("free", false)) or not (r.get("unlock", null) is Dictionary):
				continue
			if id.begins_with("mapmedal_"):
				continue
			if cosmetic_unlocked(kind, id):
				out["c:" + id] = cosmetic_label(id)
	var seen_w: Dictionary = {}
	for src: String in ["weapon_kills", "weapon_challenges"]:
		for w: Variant in (profile.get(src, {}) as Dictionary).keys():
			if seen_w.has(str(w)) or weapon_class(str(w)) == "":
				continue
			seen_w[str(w)] = true
			for cid: String in camos_earned(StringName(str(w))):
				if str(Cosmetics.row("camo", cid).get("kind", "")) == "store":
					continue   # T-399: bought, not earned in a match: never a match's "new camo" line
				out["w:%s:%s" % [w, cid]] = "Camo: %s on the %s" % [str(Cosmetics.row("camo", cid).get("name", cid)), weapon_name(str(w))]
	var mm: Dictionary = map_mastery_cfg()
	for m: Variant in (mm.get("maps", {}) as Dictionary).keys():
		for mid: Variant in CosmeticUnlocks.map_medal_ids(str(m), mm):
			if CosmeticUnlocks.map_medal_earned(str(mid), profile, mm):
				out["m:" + str(mid)] = "Map medal: " + str(Cosmetics.row("showcase", str(mid)).get("name", mid))
	return out


## What became unlocked between two snapshots: {names, ids (cosmetic ids), camos (labels), map_medals (ids)}.
static func cosmetic_snapshot_diff(before: Dictionary, after: Dictionary) -> Dictionary:
	var out: Dictionary = {"names": [], "ids": [], "camos": [], "map_medals": []}
	for k: Variant in after.keys():
		if before.has(k):
			continue
		var key: String = str(k)
		(out["names"] as Array).append(str(after[k]))
		if key.begins_with("c:"):
			(out["ids"] as Array).append(key.substr(2))
		elif key.begins_with("w:"):
			(out["camos"] as Array).append(str(after[k]))
		elif key.begins_with("m:"):
			(out["map_medals"] as Array).append(key.substr(2))
	return out


# ================================================================== T-299: map mastery (Field Record)

func map_mastery_cfg() -> Dictionary:
	return _prog.get("map_mastery", {})


func _map_record(map_id: String) -> Dictionary:
	_ensure_shape()
	var all: Dictionary = profile["map_mastery"]
	if not (all.get(map_id, null) is Dictionary):
		all[map_id] = {"exfil": false, "egg": false, "set_pieces": []}
	return all[map_id]


func map_medal_earned(id: String) -> bool:
	return CosmeticUnlocks.map_medal_earned(id, profile, map_mastery_cfg())


## The campaign exfil left `map_id` (ExfilPoint, every peer): its exfil map medal.
func note_map_exfil(map_id: String) -> void:
	if practice or not _tracked() or not (map_mastery_cfg().get("maps", {}) as Dictionary).has(map_id):
		return
	_map_record(map_id)["exfil"] = true


## A set piece of the match's map was seen (its flag turned on, or a special round on a special_round map).
func note_set_piece(map_id: String, piece_id: String) -> void:
	if practice or not _tracked() or not (map_mastery_cfg().get("maps", {}) as Dictionary).has(map_id):
		return
	var rec: Dictionary = _map_record(map_id)
	if not (rec.get("set_pieces", null) is Array):
		rec["set_pieces"] = []
	if not (rec["set_pieces"] as Array).has(piece_id):
		(rec["set_pieces"] as Array).append(piece_id)


## A main Easter egg was completed: every map whose main egg it is (Fernflug's spans its four acts).
func note_main_egg(quest_id: String) -> void:
	if practice:
		return
	var maps: Dictionary = map_mastery_cfg().get("maps", {})
	for m: Variant in maps.keys():
		if str((maps[m] as Dictionary).get("main_egg", "")) == quest_id:
			_map_record(str(m))["egg"] = true


func _u22_flag(flag: StringName, value: Variant) -> void:
	if not _tracked() or not bool(value):
		return
	var m: Dictionary = (map_mastery_cfg().get("maps", {}) as Dictionary).get(str(cur_match["map"]), {})
	for sp: Variant in m.get("set_pieces", []):
		if str((sp as Dictionary).get("flag", "")) == String(flag):
			note_set_piece(str(cur_match["map"]), str((sp as Dictionary)["id"]))


# ================================================================== T-299: the Deployment

func deployment_today() -> String:
	return today_override if today_override != "" else Deployment.today()


## The active Deployment row (rolled over onto the profile).
func deployment_row() -> Dictionary:
	_ensure_shape()
	Deployment.sync(profile["deployment"], deployment_today())
	return Deployment.active(deployment_today())


func deployment_tier() -> int:
	return Deployment.tier(profile["deployment"], deployment_row())


## Claims tier n and grants its reward (a cosmetic id into profile.unlocked, or tokens). Returns the reward ({}
## when it can't be claimed).
func deployment_claim(n: int) -> Dictionary:
	var row: Dictionary = deployment_row()
	var reward: Dictionary = Deployment.claim(profile["deployment"], row, n, deployment_today())
	if reward.is_empty():
		return {}
	if str(reward.get("kind", "")) == "token":
		var tok: Dictionary = profile["tokens"]
		tok["available"] = int(tok.get("available", 0)) + maxi(1, int(reward.get("count", 1)))
	else:
		_grant_unlock(str(reward.get("id", "")))
	save_profile()
	return reward


## Claims every reached tier; returns the rewards.
func deployment_claim_all() -> Array:
	var out: Array = []
	for n: Variant in Deployment.claimable(profile["deployment"], deployment_row()):
		var r: Dictionary = deployment_claim(int(n))
		if not r.is_empty():
			out.append(r)
	return out


# ================================================================== T-299: live match XP, the rank-up moment

## Match XP during a match (held in cur_match until finish_match); checks the live rank for the banner.
func _match_xp(amount: int) -> void:
	cur_match["xp"] = int(cur_match.get("xp", 0)) + amount
	_check_live_rank()


## The rank (or Veteran Level) the match XP would reach now; fires rank_up_live and shows the banner on a rise.
func _check_live_rank() -> void:
	if not _tracked() or not cur_match.has("live_rank"):
		return
	var c: Dictionary = curve()
	var projected: Array = split_veteran(int(profile.get("xp", 0)), int(cur_match["xp"]), prestige(), max_prestige(), total_for_rank(int(c.get("max_rank", 60)), c))
	var r: int = rank_for_xp(int(projected[0]), c)
	if r > int(cur_match["live_rank"]):
		cur_match["live_rank"] = r
		var first: String = ""
		for u: Dictionary in _prog.get("unlocks", []):
			if int(u["rank"]) == r:
				first = "Unlocked: " + str(u.get("name", u["id"]))
				break
		if first == "" and prestige() == 0:
			var mu: PackedStringArray = Muster.unlocks_at_rank(r)
			if not mu.is_empty():
				first = "Unlocked: " + mu[0]
		rank_up_live.emit(r, false)
		_banner("RANK %d" % r, first if first != "" else "Rank up")
	var vl: int = ProgressMath.veteran_level_for(int(profile.get("veteran_xp", 0)) + int(projected[1]), veteran_cfg())
	if vl > int(cur_match.get("live_veteran", 0)):
		cur_match["live_veteran"] = vl
		rank_up_live.emit(vl, true)
		_banner("VETERAN LEVEL %d" % vl, "Service Stripes")


func _banner(title: String, line: String) -> void:
	if not live_banner or GameState.phase != GameState.Phase.PLAYING or not is_inside_tree():
		return
	RankUpBanner.show_on(get_tree().root, title, line)


# ================================================================== T-299: medals (MedalJudge on the host / solo)

## A medal for `pid` reached this peer (the judge's own award on the host / solo, Net._rpc_medal on a client):
## everyone emits medal_awarded (the feed); the owner credits it.
func receive_medal(pid: int, medal_id: String) -> void:
	if MedalJudge.medal_def(medal_id).is_empty():
		return
	medal_awarded.emit(pid, medal_id)
	if pid == local_id():
		award_medal(medal_id)


## Credits medal `medal_id` to this profile: the count and its XP (a tracked match only: practice maps and Easter
## Egg Mode earn nothing). Returns true when it counted.
func award_medal(medal_id: String) -> bool:
	if not _tracked():
		return false
	var d: Dictionary = MedalJudge.medal_def(medal_id)
	if d.is_empty():
		return false
	_ensure_shape()
	var m: Dictionary = profile["medals"]
	m[medal_id] = int(m.get(medal_id, 0)) + 1
	if not (cur_match.get("medals", null) is Array):
		cur_match["medals"] = []
	(cur_match["medals"] as Array).append(medal_id)
	_match_xp(int(d.get("xp", 0)))
	return true


## NetMatch, right before a revive completes: the bleed-out seconds the downed player had left (clutch revive).
func note_revive_clock(pid: int, seconds_left: float) -> void:
	_revive_clock[pid] = seconds_left


func _start_medal_judge() -> void:
	medal_judge = MedalJudge.new() if Net.is_authority() else null
	_revive_clock.clear()
	_scrip_log.clear()
	_door_pending.clear()
	_kill_queue.clear()


func _judging() -> bool:
	return medal_judge != null and not cur_match.is_empty()


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _judge(e: Dictionary) -> void:
	if not _judging():
		return
	e["t"] = _now()
	for a: Dictionary in medal_judge.feed(e):
		Net.send_medal(int(a["pid"]), str(a["id"]))


static func _pos_of(pid: int, tree: SceneTree) -> Variant:
	if tree == null:
		return null
	for n: Node in tree.get_nodes_in_group(&"players"):
		var p: Variant = n.get("player_id")
		if n is Node3D and p != null and int(p) == pid:
			var v: Vector3 = (n as Node3D).global_position
			return [v.x, v.y, v.z]
	return null


func _u22_round_started(round_number: int, is_special: bool) -> void:
	if _tracked() and is_special:
		var m: Dictionary = (map_mastery_cfg().get("maps", {}) as Dictionary).get(str(cur_match["map"]), {})
		for sp: Variant in m.get("set_pieces", []):
			if bool((sp as Dictionary).get("special_round", false)):
				note_set_piece(str(cur_match["map"]), str((sp as Dictionary)["id"]))
	if not _judging():
		return
	medal_judge.no_award.clear()
	if not MedalJudge.bots_earn():
		for b: int in GameState.bot_ids:
			medal_judge.no_award[b] = true
	_judge({"type": "round_start", "round": round_number, "players": Array(GameState.player_ids)})


func _u22_round_ended(round_number: int) -> void:
	_judge({"type": "round_end", "round": round_number})


func _u22_downed(pid: int) -> void:
	if _judging():
		_judge({"type": "down", "pid": pid, "pos": _pos_of(pid, get_tree() if is_inside_tree() else null)})


func _u22_revived(pid: int, by_player: int) -> void:
	if _judging():
		_judge({"type": "revive", "pid": pid, "by": by_player, "bleed_left": float(_revive_clock.get(pid, -1.0))})
	_revive_clock.erase(pid)


func _u22_damaged(pid: int, amount: float) -> void:
	if amount > 0.0 and _judging():
		_judge({"type": "hurt", "pid": pid})


## A kill waits for its position (enemy_killed_at follows in the same frame) and is judged at the end of the frame.
func _u22_killed(_enemy_id: StringName, limb: StringName, _weapon_id: StringName, by_player: int) -> void:
	if not _judging() or by_player <= 0:
		return
	_kill_queue.append({"type": "kill", "pid": by_player, "head": limb == &"head", "pos": null})
	if _kill_queue.size() == 1:
		call_deferred("_flush_kills")


func _u22_killed_at(_enemy_id: StringName, position: Vector3, by_player: int) -> void:
	for i: int in range(_kill_queue.size() - 1, -1, -1):
		var k: Dictionary = _kill_queue[i]
		if int(k["pid"]) == by_player and k["pos"] == null:
			k["pos"] = [position.x, position.y, position.z]
			return


func _flush_kills() -> void:
	var q: Array = _kill_queue.duplicate()
	_kill_queue.clear()
	for k: Dictionary in q:
		_judge(k)


func _u22_scrip(pid: int, total: int, _delta: int) -> void:
	if not _judging():
		return
	var log_p: Array = _scrip_log.get(pid, [])
	log_p.append([_now(), total])
	while log_p.size() > 48:
		log_p.pop_front()
	_scrip_log[pid] = log_p


func _u22_purchase(pid: int, item_id: StringName, cost: int) -> void:
	if not _judging():
		return
	var log_p: Array = (_scrip_log.get(pid, []) as Array).duplicate()
	if not log_p.is_empty():
		log_p.pop_back()   # the entry the purchase itself wrote (scrip_changed comes first)
	_door_pending[String(item_id)] = {"pid": pid, "afford_s": MedalJudge.afford_since(log_p, cost, _now())}


func _u22_door(door_id: StringName, by_player: int) -> void:
	var p: Dictionary = _door_pending.get(String(door_id), {})
	_door_pending.erase(String(door_id))
	if p.is_empty() or int(p["pid"]) != by_player:
		return
	_judge({"type": "door", "pid": by_player, "afford_s": float(p["afford_s"])})
