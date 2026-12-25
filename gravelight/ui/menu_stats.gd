class_name MenuStats
extends MenuScreen
## Service record: rank, Commendations (prestige), career stats, best rounds, weapon mastery.
## UPDATE 22 (T-299): Veteran Level, Requisition Tokens, the Deployment (claim the tiers you reached), medals, map
## mastery, and each weapon's level next to its kills and best camo.

const STAT_NAMES: Array = [["matches", "Matches"], ["kills", "Kills"], ["headshots", "Headshots"], ["downs", "Times downed"],
	["revives", "Revives"], ["eggs", "Easter eggs completed"], ["rounds", "Rounds survived (total)"], ["scrip", "Scrip earned (match money)"],
	["boards", "Boards rebuilt"], ["doors", "Doors opened"]]
const CAMO_NAMES: Dictionary = {"": "-", "olive_drab": "Olive Drab", "winter": "Winter", "bronze": "Bronze", "silver": "Silver",
	"gold": "Gold", "nachtglas": "Nachtglas"}
const MAP_ORDER: Array = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen", "map04a_thalbach", "map04b_kranich",
	"map04c_groomlake", "map04d_mondlicht"]

var _confirm: bool = false


var _history := false
var _selected := {}

func _init() -> void:
	super._init("Service Record")
	subtitle = "Your rank, your career numbers, achievements and weapon camos."


func build() -> void:
	if _history:
		_reports()
		return
	content.add_child(MenuKit.button("Match history", _open_history, 22))
	var r: int = ProfileSave.rank()
	var p: int = ProfileSave.prestige()
	content.add_child(MenuKit.label("Rank %d%s" % [r, ("   ·   Prestige %d" % p) if p > 0 else ""], 30, MenuKit.INK.lightened(0.3), true))
	content.add_child(MenuKit.bar(ProfileSave.rank_progress(), 520))
	content.add_child(MenuKit.label("Lifetime XP: %d" % int(ProfileSave.profile.get("xp_lifetime", 0)), 18, MenuKit.DIM))
	if ProfileSave.can_prestige():
		if _confirm:
			content.add_child(MenuKit.para("Prestige? Your rank resets to 1 and you earn a Prestige star. Unlocks, character levels, camos and stats are kept.", 20, MenuKit.GOLD))
			var h: HBoxContainer = HBoxContainer.new()
			h.add_child(MenuKit.button("Yes, reset my rank", _do_prestige, 22, "ui_confirm"))
			h.add_child(MenuKit.button("No", _cancel_prestige, 22, "ui_back"))
			content.add_child(h)
		else:
			content.add_child(MenuKit.button("Prestige (reset your rank for a Prestige star)", _ask_prestige, 22))
	_build_u22()
	var stats: Dictionary = ProfileSave.profile.get("stats", {})
	content.add_child(MenuKit.label("Career", 26, MenuKit.VIOLET, true))
	var g: GridContainer = GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 60)
	content.add_child(g)
	for s: Array in STAT_NAMES:
		g.add_child(MenuKit.label(str(s[1]), 20))
		g.add_child(MenuKit.label(str(int(stats.get(s[0], 0))), 20, MenuKit.GOLD))
	g.add_child(MenuKit.label("Best round: Crossroads Inn", 20))
	g.add_child(MenuKit.label(str(ProfileSave.best_round(&"map00_crossroads")), 20, MenuKit.GOLD))
	g.add_child(MenuKit.label("Best round: Kaltenbrunn", 20))
	g.add_child(MenuKit.label(str(ProfileSave.best_round(&"map01_kaltenbrunn")), 20, MenuKit.GOLD))
	var fav: String = ProfileSave.favorite_weapon()
	g.add_child(MenuKit.label("Favorite weapon", 20))
	g.add_child(MenuKit.label(_weapon_name(fav) if fav != "" else "-", 20, MenuKit.GOLD))
	_personal()
	# T-162: the citations (achievements): earned in gold, the rest dim with their task
	var cits: Array = Citations.rows()
	content.add_child(MenuKit.label("Achievements  %d / %d" % [Citations.count_earned(), cits.size()], 26, MenuKit.VIOLET, true))
	for c: Dictionary in cits:
		content.add_child(MenuKit.label("%s  -  %s" % [c["name"], c["desc"]], 18, MenuKit.GOLD if bool(c["earned"]) else MenuKit.DIM))
	content.add_child(MenuKit.label("Weapon camos", 26, MenuKit.VIOLET, true))
	content.add_child(MenuKit.para("Camos: Olive Drab 100 · Winter 250 · Bronze 500 · Silver 1000 · Gold 2000 kills. Gold on every weapon of a class unlocks that class's mastery camo; every class unlocks Nachtglas for all. Challenge camos come from headshots, crawler kills, upgraded kills and set-piece kills with that weapon.", 17, MenuKit.DIM))
	var mg: GridContainer = GridContainer.new()
	mg.columns = 4
	mg.add_theme_constant_override("h_separation", 50)
	content.add_child(mg)
	for w: Variant in GLData.table("weapons")["weapons"].keys():
		var id: StringName = StringName(str(w))
		mg.add_child(MenuKit.label(_weapon_name(str(w)), 18))
		mg.add_child(MenuKit.label("Level %d" % ProfileSave.weapon_level(id), 18, MenuKit.PAPER.darkened(0.1)))
		mg.add_child(MenuKit.label("%d kills" % ProfileSave.weapon_kills(id), 18, MenuKit.DIM))
		mg.add_child(MenuKit.label(camo_name(String(ProfileSave.camo_for(id))), 18, MenuKit.GOLD))
	if content.get_child_count() > 0:
		var spacer: Control = Control.new()
		spacer.focus_mode = Control.FOCUS_ALL   # lets a controller scroll the long page
		content.add_child(spacer)


## A camo's plain name: the kill camos, Nachtglas, and the camos.json ones (T-299).
static func camo_name(id: String) -> String:
	if CAMO_NAMES.has(id):
		return str(CAMO_NAMES[id])
	return str(Cosmetics.row("camo", id).get("name", id))


## T-299: Veteran Level, tokens, the Deployment, medals and map mastery.
func _build_u22() -> void:
	var vl: int = ProfileSave.veteran_level()
	if vl > 0 or ProfileSave.prestige() >= ProfileSave.max_prestige():
		var badge: Dictionary = ProfileSave.veteran_badge()
		content.add_child(MenuKit.label("Veteran Level %d%s" % [vl, ("   ·   " + str(badge["name"])) if not badge.is_empty() else ""], 24, MenuKit.GOLD, true))
		content.add_child(MenuKit.bar(ProfileSave.veteran_progress(), 520, MenuKit.GOLD.darkened(0.2)))
		content.add_child(MenuKit.para("Service Stripes: past Prestige %d at rank 60, your XP keeps counting. A reward every %d levels." % [
			ProfileSave.max_prestige(), int(ProfileSave.veteran_cfg().get("milestone_every", 25))], 17, MenuKit.DIM))
	var tok: Dictionary = ProfileSave.profile.get("tokens", {})
	var spent: Array = tok.get("spent", []) if tok.get("spent", []) is Array else []
	if int(tok.get("available", 0)) > 0 or not spent.is_empty():
		var names: PackedStringArray = []
		for s: Variant in spent:
			names.append(Muster.pistol_name(str(s)) if not Muster.pistol_def(str(s)).is_empty() else str(Muster.habit_def(str(s)).get("name", s)))
		content.add_child(MenuKit.para("Requisition Tokens: %d to use (in the Loadout, on a locked pistol or starting perk)%s" % [
			int(tok.get("available", 0)), ("   ·   used on " + ", ".join(names)) if not names.is_empty() else ""], 19, MenuKit.PAPER))
	# the Deployment
	var row: Dictionary = ProfileSave.deployment_row()
	if not row.is_empty():
		var dep: Dictionary = ProfileSave.profile["deployment"]
		var tier: int = Deployment.tier(dep, row)
		content.add_child(MenuKit.label("Deployment: %s" % str(row.get("name", "")), 26, MenuKit.VIOLET, true))
		content.add_child(MenuKit.para("Marching Orders. A free reward track filled by match XP. Tier %d of %d  ·  %d days left  ·  claim what you reach before it ends." % [
			tier, Deployment.tier_count(), Deployment.days_left(row, ProfileSave.deployment_today())], 18, MenuKit.DIM))
		content.add_child(MenuKit.bar(Deployment.tier_progress(dep, row), 520, MenuKit.VIOLET))
		var claim: Array = Deployment.claimable(dep, row)
		if not claim.is_empty():
			var cb: Button = MenuKit.button("Claim %d reward%s" % [claim.size(), "" if claim.size() == 1 else "s"], _claim_deployment, 22, "ui_confirm")
			cb.name = "ClaimDeployment"
			content.add_child(cb)
		var nxt: Dictionary = Deployment.tier_row(row, tier + 1)
		if not nxt.is_empty():
			content.add_child(MenuKit.para("Next: tier %d  ·  %s" % [tier + 1, reward_text(nxt.get("reward", {}))], 18, MenuKit.PAPER.darkened(0.1)))
	# medals
	var medals: Dictionary = ProfileSave.profile.get("medals", {}) if ProfileSave.profile.get("medals", {}) is Dictionary else {}
	if not medals.is_empty():
		content.add_child(MenuKit.label("Medals", 26, MenuKit.VIOLET, true))
		var parts: PackedStringArray = []
		for r: Dictionary in MedalJudge.medal_rows():
			if int(medals.get(str(r["id"]), 0)) > 0:
				parts.append("%s ×%d" % [str(r["name"]), int(medals[str(r["id"])])])
		content.add_child(MenuKit.para("   ·   ".join(parts), 18, MenuKit.GOLD))
	# map mastery
	content.add_child(MenuKit.label("Map mastery", 26, MenuKit.VIOLET, true))
	content.add_child(MenuKit.para("Field Record. Each map gives a medal for its round goal, the exfil, the main Easter egg and seeing every set piece; all of them earn the map's calling card.", 17, MenuKit.DIM))
	var mm: Dictionary = ProfileSave.map_mastery_cfg()
	for m: String in MAP_ORDER:
		var ids: Array = CosmeticUnlocks.map_medal_ids(m, mm)
		if ids.is_empty():
			continue
		var got: int = 0
		for mid: Variant in ids:
			if ProfileSave.map_medal_earned(str(mid)):
				got += 1
		content.add_child(MenuKit.label("%s   %d / %d" % [Campaign.display_name(StringName(m)), got, ids.size()], 18, MenuKit.GOLD if got == ids.size() else MenuKit.PAPER.darkened(0.1)))


static func reward_text(rw: Dictionary) -> String:
	if str(rw.get("kind", "")) == "token":
		return "a Requisition Token"
	return ProfileSave.cosmetic_label(str(rw.get("id", "")))


func _claim_deployment() -> void:
	ProfileSave.deployment_claim_all()
	AudioDirector.play_2d("ui_rank_up", -4.0, 0.0)
	rebuild()


func _weapon_name(id: String) -> String:
	var w: Dictionary = GLData.table("weapons")
	if w["weapons"].has(id):
		return str(w["weapons"][id]["name"])
	if w["melee"].has(id):
		return str(w["melee"][id]["name"])
	return id


func _ask_prestige() -> void:
	_confirm = true
	rebuild()


func _cancel_prestige() -> void:
	_confirm = false
	rebuild()


func _do_prestige() -> void:
	ProfileSave.do_prestige()
	_confirm = false
	rebuild()


func _open_history() -> void:
	_history = not _history
	_selected.clear()
	rebuild()


func _select_report(row: Dictionary) -> void:
	_selected = row.duplicate(true)
	rebuild()


func _personal() -> void:
	var p := ProfileSave.profile
	var record: Dictionary = p.get("record",{})
	if record.is_empty():
		return
	content.add_child(MenuKit.label("Personal totals",26,MenuKit.VIOLET,true))
	var lines := PackedStringArray()
	lines.append("%d eliminations   ·   %d headshots   ·   %d revives" % [record.kills.total, record.kills.head, record.revives])
	lines.append("%d damage dealt   ·   %d taken   ·   %d downs" % [record.dmg.dealt,record.dmg.taken,record.downs])
	lines.append("%d Scrip earned   ·   %d spent   ·   %d doors opened" % [record.scrip.earned,record.scrip.spent,record.doors])
	for id: String in record.time.map:
		var elapsed := int(record.time.map[id])
		lines.append("%s    %d h %02d min" % [Campaign.display_name(StringName(id)),elapsed/3600,(elapsed/60)%60])
	for id: String in p.best_runs.maps:
		for mode in p.best_runs.maps[id]:
			var run: Dictionary = p.best_runs.maps[id][mode]
			lines.append("%s   ·   %s   ·   Round %d" % [Campaign.display_name(StringName(id)),str(mode).capitalize(),run.round])
	content.add_child(MenuKit.para("\n".join(lines),20))
	content.add_child(MenuKit.label("Leaderboards are not available yet.",18,MenuKit.DIM))


func _reports() -> void:
	content.add_child(MenuKit.button("Back to Service Record",_open_history,22))
	var history := ProfileSave.History.read(ProfileSave.path)
	if not _selected.is_empty():
		content.add_child(MenuKit.button("All matches",_select_report.bind({}),20))
		content.add_child(MenuKit.label(_heading(_selected),24,MenuKit.GOLD,true))
		var report: Dictionary = _selected.get("stats",{})
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation",48)
		content.add_child(grid)
		for item in GLData.load_json("res://data/gravelight/service_record.json").order_rows:
			grid.add_child(MenuKit.label(item[0],20))
			grid.add_child(MenuKit.label(str(int(report.get(item[1],0))),20,MenuKit.GOLD))
		for id in report.get("w",{}):
			grid.add_child(MenuKit.label(_weapon_name(id) if id != "other" else "Other",20))
			grid.add_child(MenuKit.label("%d kills" % report.w[id][0],20,MenuKit.GOLD))
		if not _selected.get("suspect",[]).is_empty():
			content.add_child(MenuKit.para("Some totals could not be verified. This match stays local.",18))
		return
	if history.is_empty():
		content.add_child(MenuKit.para("Finish a match to see its report here.",20))
	for row: Dictionary in history:
		content.add_child(MenuKit.button(_heading(row),_select_report.bind(row),20))


static func _heading(row: Dictionary) -> String:
	return "%s    %s    %s    Round %d    %d min" % [str(row.get("date","")).left(10),
		Campaign.display_name(StringName(row.get("map",""))),str(row.get("crew","")).capitalize(),
		int(row.get("round",0)),int(row.get("secs",0))/60]
