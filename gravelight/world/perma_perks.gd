class_name PermaPerks
extends Node
## T-635 (the owner, 1 January: "add a pick two perks option at the start of the match, these will be perma perks for
## the whole match, include a level up system that will level up the perks as they are used across matches, eventually
## they can start with tier 4 perks"). One node per match under the MapRoot, named "PermaPerks" on every peer.
##   The pick: before round 1 each human chooses two perks (PermaPicker). They are free and sealed: no down takes them.
##   Alone, round 1 waits for the choice. In co-op it waits until every human has chosen, at most `coop_seconds`; who
##   has not chosen by then gets the two marked on their card (the last ones they played with).
##   The levels: a perk's points are PerkManager's mastery, earned with the perk in your system (a kill, a round
##   survived) in every match, from the machine or from the pick. perks.json "perma" turns points into levels and says
##   which tier a level starts at: a perk at the top level begins the match at tier IV.
##   Online the host gives them out: a client sends its two with the tiers its own profile earned (net_by_picks).
## Not in Classic Rules, not when a squad arrives by exfil (what it picked came along), not for bots (they have a
## bonus perk of their own), and not in runs started by a tool (`mode`).

signal picked(pid: int, picks: Array)

const NODE_NAME: String = "PermaPerks"
const GATE: StringName = &"perma_perks"

## Tests and tools: 1 = the card comes up whatever started the run, 0 = never, -1 = decided by `automated()`.
static var mode: int = -1

var map: Node = null
## pid -> [[perk id, tier], ...] as given (host: everyone's; a client: its own).
var given: Dictionary = {}
var card: CanvasLayer = null
var left: float = 0.0        # co-op: seconds until round 1 stops waiting
var _open: bool = false      # round 1 is waiting
var _asked: bool = false


# ================================================================== rules (pure)

static func cfg() -> Dictionary:
	return GLData.table("perks").get("perma", {})


## The points each level needs, level 1 first.
static func thresholds() -> Array:
	return cfg().get("levels", [0])


static func max_level() -> int:
	return maxi(1, thresholds().size())


static func level_for(points: int) -> int:
	var t: Array = thresholds()
	var out: int = 1
	for i: int in t.size():
		if points >= int(t[i]):
			out = i + 1
	return out


## The tier a perk of this level begins the match at.
static func tier_for(level: int) -> int:
	var out: int = 1
	for k: Variant in (cfg().get("start_tier", {}) as Dictionary).keys():
		if level >= int(str(k)):
			out = maxi(out, int((cfg()["start_tier"] as Dictionary)[k]))
	return mini(out, PerkManager.max_tier())


## The next level that raises the starting tier (0: it starts at the top already).
static func next_tier_level(level: int) -> int:
	var now: int = tier_for(level)
	for l: int in range(level + 1, max_level() + 1):
		if tier_for(l) > now:
			return l
	return 0


## How far into its level: {"level", "into", "span", "frac"} (at the top level span 0, frac 1).
static func progress(points: int) -> Dictionary:
	var t: Array = thresholds()
	var l: int = level_for(points)
	if l >= t.size():
		return {"level": l, "into": 0, "span": 0, "frac": 1.0}
	var base: int = int(t[l - 1])
	var span: int = maxi(1, int(t[l]) - base)
	return {"level": l, "into": points - base, "span": span, "frac": clampf(float(points - base) / float(span), 0.0, 1.0)}


## A list of picks with unknown and doubled perks dropped, cut to `count`.
static func clean(picks: Variant, count: int) -> Array:
	var out: Array = []
	if picks is Array:
		for p: Variant in picks as Array:
			var id: String = str(p)
			if out.size() < count and not out.has(id) and not PerkManager.perk_data(StringName(id)).is_empty():
				out.append(id)
	return out


## `picks` filled up to `count` from `order` (so a player who never chose still starts with something useful).
static func filled(picks: Array, count: int, order: Array) -> Array:
	var out: Array = clean(picks, count)
	for id: Variant in order:
		if out.size() >= count:
			break
		if not out.has(str(id)) and not PerkManager.perk_data(StringName(str(id))).is_empty():
			out.append(str(id))
	return out


## Whether this run was started by a tool or a test (a scene or a script on the command line, no window): nobody is
## there to choose, and a round that waits for a choice would stand still.
static func automated() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	for a: String in OS.get_cmdline_args():
		if a == "-s" or a == "--script" or (a.ends_with(".tscn") and not a.ends_with("/main_menu.tscn")):
			return true   # (the launcher itself names the menu's scene)
	return false


# ================================================================== this player's profile

static func points(perk_id: StringName) -> int:
	return PerkManager.mastery(perk_id)


static func level(perk_id: StringName) -> int:
	return level_for(points(perk_id))


static func start_tier(perk_id: StringName) -> int:
	return mini(tier_for(level(perk_id)), PerkManager.top_tier(perk_id))


static func saved() -> Array:
	return clean(ProfileSave.profile.get("perma_picks", []), 8)


static func save(picks: Array) -> void:
	ProfileSave.profile["perma_picks"] = clean(picks, 8)
	ProfileSave.save_profile()


## How many this player picks: perks.json "picks", one more with the Requiem reward where it counts (it was a seventh
## slot while perks were limited; PerkManager._bonus_slots still says who has it).
static func count_for(pid: int) -> int:
	return int(cfg().get("picks", 2)) + int(PerkManager._bonus_slots.get(pid, 0))


# ================================================================== the match

static func attach(map_node: Node) -> PermaPerks:
	var p: PermaPerks = PermaPerks.new()
	p.name = NODE_NAME
	p.map = map_node
	map_node.add_child(p)
	return p


static func of(map_node: Node) -> PermaPerks:
	return map_node.get_node_or_null(NODE_NAME) as PermaPerks if map_node != null else null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	set_process(false)


func _exit_tree() -> void:
	RoundManager.start_gate.erase(GATE)


## MapRoot, when everything else of the match stands (before the rounds start). `arriving`: a squad that came by exfil.
func begin(arriving: bool) -> void:
	if arriving or Net.rejoining or Muster.classic_rules() or int(cfg().get("picks", 2)) <= 0 or mode == 0 or (mode < 0 and automated()):
		return
	_open = true
	left = float(cfg().get("coop_seconds", 30.0))
	if Net.is_authority():
		RoundManager.start_gate[GATE] = true
	set_process(true)


func _process(delta: float) -> void:
	if not _asked:
		# the card comes up once the loading card and the fade from black are gone
		if map.has_node(^"ArrivalFade") or GameState.phase != GameState.Phase.PLAYING:
			return
		_ask()
		return
	if not _open:
		set_process(false)
		return
	if Net.is_online():
		left -= delta
		if left <= 0.0 and card != null:
			card.call(&"take")
	if Net.is_authority() and (everyone_chose() or (Net.is_online() and left < -2.0)):
		_close_gate()


func _ask() -> void:
	_asked = true
	var me: int = _me()
	var p: Player = _player(me)
	var first: Array = filled(saved(), count_for(me), cfg().get("default", []))
	if p != null and p.bot_driven:   # the player bot holds the pad: it takes the marked ones
		choose(first)
		return
	card = (load("res://gravelight/ui/perma_picker.gd") as GDScript).new() as CanvasLayer
	card.set("owner_node", self)
	card.set("count", count_for(me))
	card.set("marked", first if not saved().is_empty() else [])
	card.set("fallback", first)
	add_child(card)


func _me() -> int:
	return maxi(1, Net.local_player_id())


func _player(pid: int) -> Player:
	return (map.get(&"players") as Dictionary).get(pid) as Player if map.get(&"players") is Dictionary else null


## The local player's choice (the card, the clock or the player bot).
func choose(picks: Array) -> void:
	var me: int = _me()
	var ids: Array = clean(picks, count_for(me))
	save(ids)
	var rows: Array = []
	for id: String in ids:
		rows.append([id, start_tier(StringName(id))])
	card = null
	if Net.is_client():
		given[me] = rows
		if Net.session != null:
			Net.session.request_call(self, &"net_by_picks", [rows])
	else:
		give(me, rows)


func net_callable() -> Array:
	return ["net_by_picks"]


## Host: a client's two, with the tiers its own profile earned (the host takes its word, as for its other unlocks).
func net_by_picks(pid: int, rows: Variant) -> void:
	if rows is Array and _open and not given.has(pid):
		give(pid, rows as Array)


## Host / offline: the perks go in, at their tier, sealed. Once a match for each player.
func give(pid: int, rows: Array) -> void:
	if not Net.is_authority() or given.has(pid):
		return
	var out: Array = []
	for r: Variant in rows:
		if not (r is Array) or (r as Array).size() < 2 or out.size() >= count_for(pid):
			continue
		var id: StringName = StringName(str((r as Array)[0]))
		if PerkManager.perk_data(id).is_empty() or out.any(func(o: Array) -> bool: return str(o[0]) == String(id)):
			continue
		var tier: int = clampi(int((r as Array)[1]), 1, PerkManager.top_tier(id))
		PerkManager.grant_perma(pid, id, tier)
		out.append([String(id), tier])
	given[pid] = out
	picked.emit(pid, out)
	print("[perma] P%d starts with %s" % [pid, str(out)])


func everyone_chose() -> bool:
	for pid: int in humans():
		if not given.has(pid):
			return false
	return true


## The players who choose: everyone but the bots.
func humans() -> Array[int]:
	var out: Array[int] = []
	for pid: int in (Net.player_ids() if Net.is_online() else GameState.player_ids):
		if not GameState.is_bot(pid) and _player(pid) != null:
			out.append(pid)
	return out


func _close_gate() -> void:
	_open = false
	RoundManager.start_gate.erase(GATE)


## Whether the card is up (or about to come) on this peer: what shows itself before round 1 waits for it.
static func choosing(map_node: Node) -> bool:
	var p: PermaPerks = of(map_node)
	return p != null and p._open and not p.given.has(p._me())
