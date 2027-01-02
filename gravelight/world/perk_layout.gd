class_name PerkLayout
extends Node
## T-251 (UPDATE 19; the owner: "spread perks randomly around the map"): deals a map's tonic machines onto its perk
## spots at match start. MapRoot attaches it (a map without PerkSpot nodes gets none). The deal is PerkShuffle's:
## pure, from one seed, so every peer builds the same layout from the match seed it already shares
## (QuestManager.match_seed; a rejoining client is sent the same seed again). The host is the authority all the same:
## its seed rides in the state snapshot (NetMatch "pl") and a re-deal (`perks shuffle`) is mirrored, so a client that
## started from another seed (a pinned one on the host) is put right as soon as it hears the host.
##
## A machine is moved as a whole node (its body, its interact area, its plaque, its hum are children), a spot left
## without one shows its filler crate (PerkSpot), and the map's POIs are re-read (MapState.refresh_live_pois), so the
## minimap, the pause map, the intel ping and the loadout tab show where the machines stand this match. Bots and
## companions find machines through the "perk_machines" group and their live positions.
##
## Fixed seed: perk_layout.json "fixed_seed"; --perk-seed=<n> on the command line; PerkLayout.forced_seed (tests, the
## dev console's `perks seed <n>`: the next match). Dev console: perks list | shuffle [seed] | seed <n>.

signal applied(seed_value: int)

## The next match's deal seed (consumed by it); -1: none.
static var forced_seed: int = -1
## The script a perk spot node carries (scene_spot_rows reads only those from a packed scene).
const PERK_SPOT_SCRIPT: String = "res://gravelight/world/perk_spot.gd"

var seed_value: int = -1
var deal: Dictionary = {}          # perk id (String) -> spot id (String)
var _spots: Dictionary = {}        # spot id -> PerkSpot
var _machines: Dictionary = {}     # perk id -> PerkMachine
var _map: Node = null


static func rules() -> Dictionary:
	return GLData.load_json(PerkShuffle.RULES_PATH)


## T-586 (the owner: "I want the ledger perk to always be by the bank"): the rules of the deal on one map (its key,
## "map02", or its id): perk_layout.json, with the bank's tonic (bank.json ledger_perk) pinned to the spot that
## map's branch names. The joined map's pin is in the file itself (one_front). The saved scenes and the generators
## still hold the unpinned seed-0 deal; the match deals again from these rules as it starts.
static func rules_for(map_key: String) -> Dictionary:
	var r: Dictionary = rules()
	var spot: String = BankBranch.ledger_spot(map_key)
	if spot == "":
		return r
	r = r.duplicate(true)
	var fixed: Dictionary = r["fixed"] if r.get("fixed") is Dictionary else {}
	fixed[str(BankAccount.cfg().get("ledger_perk", "ledger_lager"))] = spot
	r["fixed"] = fixed
	return r


## The layout of the running map (null: this map deals nothing).
static func current(tree: SceneTree) -> PerkLayout:
	return tree.get_first_node_in_group(&"perk_layout") as PerkLayout if tree != null else null


## Called by MapRoot once the match has its seed (after GLBus.match_started).
static func attach(map: Node) -> PerkLayout:
	if map == null or map.get_tree().get_nodes_in_group(&"perk_spots").is_empty():
		return null
	var pl: PerkLayout = PerkLayout.new()
	pl.name = "PerkLayout"
	pl._map = map
	map.add_child(pl)
	pl.begin()
	return pl


func _ready() -> void:
	add_to_group(&"perk_layout")


## The seed this match deals from: a pinned one (host / solo only), else the match seed every peer shares.
static func pick_seed() -> int:
	if Net.is_client():
		return QuestManager.match_seed
	if forced_seed >= 0:
		var f: int = forced_seed
		forced_seed = -1
		return f
	for a: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--perk-seed="):
			return maxi(0, int(a.get_slice("=", 1)))
	var fixed: Variant = rules().get("fixed_seed", null)
	if fixed != null and (fixed is float or fixed is int):
		return maxi(0, int(fixed))
	return QuestManager.match_seed


func begin() -> void:
	_collect()
	apply(pick_seed())


func _collect() -> void:
	_spots.clear()
	_machines.clear()
	for n: Node in get_tree().get_nodes_in_group(&"perk_spots"):
		if n.is_in_group(&"front_valley_perks") or n.is_in_group(&"theater_perks"):
			continue  # Kaltenbrunn has its own cabinets with the same ids as the Inn's.
		var s: PerkSpot = n as PerkSpot
		if s != null and (_map == null or _map.is_ancestor_of(s)):
			_spots[String(s.spot_id)] = s
	var key: String = str(_map.get("map_id")).get_slice("_", 0) if _map != null else ""
	var ids: Array = ((rules().get("maps", {}) as Dictionary).get(key, {}) as Dictionary).get("perks", [])
	for n2: Node in get_tree().get_nodes_in_group(&"perk_machines"):
		if n2.is_in_group(&"front_valley_perks") or n2.is_in_group(&"theater_perks"):
			continue
		var m: PerkMachine = n2 as PerkMachine
		if m != null and ids.has(String(m.perk_id)) and (_map == null or _map.is_ancestor_of(m)):
			_machines[String(m.perk_id)] = m
	# T-412: a tonic in the map's list with no machine in the saved scene (Cutthroat Kirsch, added after the scene was
	# baked) gets one built now, named as the generator names them, under the same parent as the others: every peer
	# builds it the same way, so its node path (co-op interact) is the same everywhere. The deal places it.
	for id: Variant in ids:
		if not _machines.has(str(id)) and (GLData.table("perks")["perks"] as Dictionary).has(str(id)):
			var m2: PerkMachine = spawn_machine(StringName(str(id)))
			if m2 != null:
				_machines[str(id)] = m2


## T-412: a machine for `perk_id` built at match start (see _collect), beside the map's other machines (its Gameplay
## node; the map itself when it has none).
func spawn_machine(perk_id: StringName) -> PerkMachine:
	var parent: Node = null
	for m: Node in _machines.values():
		parent = (m as Node).get_parent()
		break
	if parent == null and _map != null:
		parent = _map.get_node_or_null("Gameplay")
	if parent == null:
		parent = _map if _map != null else self
	var nm: String = "Perk_" + String(perk_id)
	var have: PerkMachine = parent.get_node_or_null(nm) as PerkMachine
	if have != null:
		return have
	var m2: PerkMachine = PerkMachine.new()
	m2.name = nm
	m2.perk_id = perk_id
	parent.add_child(m2)
	return m2


func spot_rows() -> Array:
	var out: Array = []
	for id: String in _spots.keys():
		out.append((_spots[id] as PerkSpot).row())
	return out


func perk_rows() -> Array:
	var out: Array = []
	var table: Dictionary = GLData.table("perks")["perks"]
	for id: String in _machines.keys():
		var d: Dictionary = table.get(id, {})
		out.append({"id": id, "cost": int(d.get("cost", 0)), "shape": str(d.get("shape", "cabinet"))})
	return out


## Deal from `seed_now` and stand every machine on its spot. Safe to call again (a re-deal moves them).
func apply(seed_now: int) -> void:
	if _spots.is_empty():
		_collect()
	seed_value = seed_now
	var joined := _map is MapRoot and (_map as MapRoot).one_front
	if joined:
		deal = preload("res://gravelight/world/front_perks.gd").mount(_map, rules().one_front, _stand)
	else:
		deal = PerkShuffle.assign(seed_now, spot_rows(), perk_rows(), rules_for(str(_map.get("map_id")) if _map != null else ""))
	for sid: String in _spots.keys():
		(_spots[sid] as PerkSpot).set_machine(null)
	for pid: String in deal.keys():
		var m: PerkMachine = (_machines.get(pid) if is_instance_valid(_machines.get(pid)) else null) as PerkMachine
		var s: PerkSpot = _spots.get(str(deal[pid])) as PerkSpot
		if m == null or s == null or not is_instance_valid(m):
			continue
		_stand(m, s)
	var ms: MapState = MapState.current()
	if ms != null:
		if joined:
			preload("res://gravelight/world/front_perks.gd").complete_chart(ms)
		ms.refresh_live_pois(["perk"])
	for sq: Node in get_tree().get_nodes_in_group(&"bot_squad"):   # where a bot stands to use a machine is cached for a few seconds
		for b: Variant in (sq.get("brains") as Array):
			if b is Object and (b as Object).has_method("invalidate_stand_cache"):
				(b as Object).call("invalidate_stand_cache")
	print("[PerkLayout] seed %d: %s" % [seed_value, describe()])
	applied.emit(seed_value)


func _stand(m: PerkMachine, s: PerkSpot) -> void:
	m.global_transform = s.stand_transform(m.depth())
	m.set_panel_side(s.flush)
	m.set_stand_back(s.stand_offset(m.depth()).z)
	m.reset_physics_interpolation()
	s.set_machine(m)


## Host / solo: a new deal now (the dev console), mirrored to every client.
func reshuffle(seed_now: int) -> void:
	if not Net.is_authority():
		return
	apply(seed_now)
	Net.mirror(self, &"_net_apply", [seed_now])


## Client: the host dealt again, or its snapshot names another seed than ours.
func _net_apply(seed_now: int) -> void:
	if seed_now != seed_value:
		apply(seed_now)


## The spot a tonic stands on this match ("" when it is not on the map).
func spot_of(perk_id: StringName) -> String:
	return str(deal.get(String(perk_id), ""))


## "second_wind@guest_hall (UPSTAIRS), ..." in perk-id order.
func describe() -> String:
	var parts: PackedStringArray = []
	var ids: Array = deal.keys()
	ids.sort()
	for pid: String in ids:
		var s: PerkSpot = _spots.get(str(deal[pid])) as PerkSpot
		parts.append("%s@%s (%s)" % [pid, str(deal[pid]), String(s.zone_id) if s != null else "?"])
	return ", ".join(parts)


# ================================================================== tools (tests, smokes, captures)

## The spot rows of a map scene read from its packed state, without loading it: [{id, zone, outdoor, start, near}].
static func scene_spot_rows(scene_path: String) -> Array:
	var out: Array = []
	var ps: PackedScene = load(scene_path) as PackedScene
	if ps == null:
		return out
	var st: SceneState = ps.get_state()
	for i: int in st.get_node_count():
		var props: Dictionary = {}
		for j: int in st.get_node_property_count(i):
			props[String(st.get_node_property_name(i, j))] = st.get_node_property_value(i, j)
		# T-383, T-384 (both found it): only the perk spots. The buildables' part places (BuildablePart, Part_* on map00, map01 and map04c)
		# carry a spot_id too; read as tonic places they changed every deal seed_where pinned.
		var sc: Script = props.get("script") as Script
		if props.has("spot_id") and sc != null and sc.resource_path.ends_with("perk_spot.gd"):
			out.append({"id": str(props["spot_id"]), "zone": str(props.get("zone_id", "")), "outdoor": bool(props.get("outdoor", false)),
				"start": bool(props.get("start", false)), "near": bool(props.get("near", false)), "node": String(st.get_node_name(i))})
	return out


## The perk rows of a map key ("map00") from perk_layout.json and perks.json: [{id, cost, shape}].
static func map_perk_rows(map_key: String) -> Array:
	var out: Array = []
	var table: Dictionary = GLData.table("perks")["perks"]
	for id: String in ((rules().get("maps", {}) as Dictionary).get(map_key, {}) as Dictionary).get("perks", []):
		var d: Dictionary = table.get(id, {})
		out.append({"id": id, "cost": int(d.get("cost", 0)), "shape": str(d.get("shape", "cabinet"))})
	return out


## The first seed from `from` whose deal on `scene_path` suits `want` (a smoke that needs a machine where its story
## has it pins that seed: PerkLayout.forced_seed = PerkLayout.seed_where(...)). `want` gets {perk id -> zone id} and
## {perk id -> spot id}. -1 when none of `tries` seeds does.
static func seed_where(scene_path: String, want: Callable, from: int = 0, tries: int = 3000) -> int:
	var spots: Array = scene_spot_rows(scene_path)
	var key := scene_path.get_file().get_basename().get_slice("_", 0)
	# MapRoot adds InnDeep.chapel_spot() before attach(). Without this seat the
	# preview puts Mole Rat Rum on a free surface spot and rejects valid seeds.
	if key == "map00" and not MapRoot.skip_deep and PerkShuffle.fixed_spot("chapel", spots).is_empty():
		spots.append({"id":"chapel", "zone":"GALLERIES", "node":"PerkSpot_Chapel"})
	# T-586: and the bank's own spot (BankBranch.perk_spot), where the match pins Ledger Lager.
	var bank_row: Dictionary = BankBranch.ledger_row(key)
	if not bank_row.is_empty() and PerkShuffle.fixed_spot(str(bank_row["id"]), spots).is_empty():
		spots.append(bank_row)
	var zone_of: Dictionary = {}
	for s: Dictionary in spots:
		zone_of[s["id"]] = s["zone"]
	var perks: Array = map_perk_rows(key)
	var r: Dictionary = rules_for(key)
	for seed_now: int in range(from, from + tries):
		var d: Dictionary = PerkShuffle.assign(seed_now, spots, perks, r)
		var zones: Dictionary = {}
		for pid: String in d.keys():
			zones[pid] = str(zone_of.get(str(d[pid]), ""))
		if bool(want.call(zones, d)):
			return seed_now
	return -1


## Every zone that holds a machine this match (a smoke opens the doors to them).
func machine_zones() -> Array:
	var out: Array = []
	for pid: String in deal.keys():
		var s: PerkSpot = _spots.get(str(deal[pid])) as PerkSpot
		if s != null and not out.has(String(s.zone_id)):
			out.append(String(s.zone_id))
	return out
