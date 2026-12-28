extends GutTest
## T-587: the bots in every district of the joined map. The joined map has the Inn's map id, so everything the bots
## read by map (the training loops, the bot-mode agent's plan, the relief squads' edges) was the Inn's wherever the
## squad stood. Off-tree: the links block and the pure lookups, no map, no round.

const World := preload("res://gravelight/world/front_world.gd")
const Stream := preload("res://gravelight/world/front_stream.gd")
const CFG := "res://data/gravelight/world_links.json"
const INN_ID := "map00_crossroads"

var _links: Dictionary


func before_each() -> void:
	_links = GLData.load_json(CFG)
	GameState.world_links = _links


func after_each() -> void:
	GameState.world_links = {}


func _origin(id: String) -> Vector3:
	return World.by_id(_links, id).origin as Vector3


func _near(got: Vector3, want: Vector3, label: String = "") -> void:
	assert_lt(got.distance_to(want), 0.01, "%s (%s against %s)" % [label, got, want])


func _mid(points: Array) -> Vector3:
	var a: Array = points[points.size() / 2]
	return Vector3(float(a[0]), float(a[1]) + 0.1, float(a[2]))


# ================================================================== where a bot stands

func test_the_place_under_a_bot_names_its_own_map() -> void:
	assert_eq(TrainingRoute.key_at(INN_ID, Vector3(15, 0, 8)), "map00", "the taproom is the Inn's")
	assert_eq(TrainingRoute.key_at(INN_ID, _origin("valley") + Vector3(10, 0, 28)), "map01", "Kaltenbrunn's yard")
	assert_eq(TrainingRoute.key_at(INN_ID, _origin("harbour") + Vector3(24, 0, 20)), "map02", "Totenhafen's quay")
	var road := _mid(_links.road.points)
	assert_eq(Stream.district(road, _links), Stream.ROAD, "the middle of the freight road is the road's own region")
	assert_eq(TrainingRoute.key_at(INN_ID, road), "map01", "a road counts for the district it leads to")
	var coast := _mid(_links.coast_road.points)
	assert_eq(TrainingRoute.key_at(INN_ID, coast), "map02", "and so does the coast road")


func test_a_separate_map_keeps_its_own_key_everywhere() -> void:
	GameState.world_links = {}
	assert_eq(TrainingRoute.key_at(INN_ID, Vector3(200, 0, 178)), "map00", "no joined map: the map's own key")
	assert_eq(TrainingRoute.key_at("map01_kaltenbrunn", Vector3(10, 0, 28)), "map01")
	assert_true(TrainingRoute.joined_places(INN_ID).is_empty())
	GameState.world_links = _links
	assert_true(TrainingRoute.joined_places("map01_kaltenbrunn").is_empty(), "only the joined map itself mounts districts")
	assert_eq(TrainingRoute.key_at("map01_kaltenbrunn", Vector3(15, 0, 8)), "map01", "another map's id is not re-read by the links")
	var keys: Array = TrainingRoute.joined_places(INN_ID).map(func(p: Dictionary) -> String: return str(p.key))
	assert_eq(keys, ["map01", "map02"], "the joined map mounts Kaltenbrunn and Totenhafen")


# ================================================================== the training loops

func test_the_joined_map_has_every_districts_loops_where_the_district_stands() -> void:
	var all: Array[TrainingRoute] = TrainingRoute.all_for_map(INN_ID)
	var by_id: Dictionary = {}
	for r: TrainingRoute in all:
		by_id[r.id] = r
	for id: String in ["map00_taproom", "map01_headframe", "map01_turbines", "map02_hut", "map02_apron"]:
		assert_true(by_id.has(id), "%s is in the joined map's list" % id)
	if not (by_id.has("map01_headframe") and by_id.has("map02_hut") and by_id.has("map00_taproom")):
		return
	var own: TrainingRoute = by_id["map00_taproom"]
	assert_eq([own.map, own.region], ["map00", 0], "the Inn's loops are the map's own")
	var head: TrainingRoute = by_id["map01_headframe"]
	assert_eq([head.map, head.region], ["map01", Stream.MINE], "a district's loop keeps its own map key")
	GameState.world_links = {}
	var alone: TrainingRoute = null
	for r2: TrainingRoute in TrainingRoute.all_for_map("map01_kaltenbrunn"):
		if r2.id == "map01_headframe":
			alone = r2
	GameState.world_links = _links
	assert_not_null(alone, "the separate map still has the loop")
	if alone == null:
		return
	_near(head.center(), alone.center() + _origin("valley"), "moved by the district's origin")
	assert_almost_eq(head.length(), alone.length(), 0.01, "and otherwise the same loop")
	assert_eq(alone.region, 0, "the separate map's own copy is not touched")
	assert_eq(TrainingRoute.key_at(INN_ID, head.center()), "map01", "it lies in Kaltenbrunn")
	var hut: TrainingRoute = by_id["map02_hut"]
	assert_eq(TrainingRoute.key_at(INN_ID, hut.center()), "map02", "the harbour's loop lies at the harbour")
	assert_eq(hut.region, 3)


func test_a_separate_map_lists_only_its_own_loops() -> void:
	GameState.world_links = {}
	for r: TrainingRoute in TrainingRoute.all_for_map(INN_ID):
		assert_eq(r.map, "map00", "%s on the separate Crossroads Inn" % r.id)
	GameState.world_links = _links
	for r2: TrainingRoute in TrainingRoute.all_for_map("map02_totenhafen"):
		assert_eq([r2.map, r2.region], ["map02", 0], "%s: the separate Totenhafen is not a joined map" % r2.id)


func test_only_the_loops_of_the_bots_own_district_count() -> void:
	var all: Array[TrainingRoute] = TrainingRoute.all_for_map(INN_ID)
	var inn: Array[TrainingRoute] = BotTrainer.in_district(all, "map00")
	var mine: Array[TrainingRoute] = BotTrainer.in_district(all, "map01")
	var quay: Array[TrainingRoute] = BotTrainer.in_district(all, "map02")
	assert_gt(inn.size(), 0)
	assert_gt(mine.size(), 0)
	assert_gt(quay.size(), 0)
	assert_eq(inn.size() + mine.size() + quay.size(), all.size(), "every loop belongs to one district")
	for r: TrainingRoute in mine:
		assert_true(r.id.begins_with("map01_"), "%s is Kaltenbrunn's" % r.id)
	for r2: TrainingRoute in inn:
		assert_false(r2.id.begins_with("map01_") or r2.id.begins_with("map02_"), "%s is the Inn's" % r2.id)


func test_a_loop_a_map_adds_while_it_lives_joins_and_leaves_the_list() -> void:
	var pts: PackedVector3Array = [Vector3(0, 0, 0), Vector3(6, 0, 0), Vector3(6, 0, 6), Vector3(0, 0, 6)]
	var road := _mid(_links.road.points)
	for i: int in pts.size():
		pts[i] += road
	var live: TrainingRoute = TrainingRoute.make("t587_live", pts, 3.0, 1)
	var before: int = TrainingRoute.all_for_map(INN_ID).size()
	TrainingRoute.add_live(INN_ID, live)
	assert_true(TrainingRoute.all_for_map(INN_ID).has(live), "in the joined list")
	assert_eq(TrainingRoute.all_for_map(INN_ID).size(), before + 1)
	assert_eq(live.map, "map01", "a loop on the freight road is Kaltenbrunn's side")
	TrainingRoute.add_live(INN_ID, live)
	assert_eq(TrainingRoute.all_for_map(INN_ID).size(), before + 1, "added once")
	GameState.world_links = {}   # (the map can be gone before its road leaves the tree)
	TrainingRoute.remove_live(INN_ID, live)
	assert_false(TrainingRoute.all_for_map(INN_ID).has(live), "gone from the separate list")
	GameState.world_links = _links
	assert_false(TrainingRoute.all_for_map(INN_ID).has(live), "and from the joined one")
	assert_eq(TrainingRoute.all_for_map(INN_ID).size(), before)


# ================================================================== the agent's plan

func test_every_district_has_a_plan_whose_training_grounds_are_its_own() -> void:
	var all: Array[TrainingRoute] = TrainingRoute.all_for_map(INN_ID)
	for key: String in ["map00", "map01", "map02"]:
		var plan: Dictionary = AgentPlan.plan_for(key)
		assert_gt((plan.get("steps", []) as Array).size(), 5, "%s has a plan" % key)
		var mine: Array = BotTrainer.in_district(all, key).map(func(r: TrainingRoute) -> String: return r.id)
		for id: Variant in plan.get("train_at", []):
			assert_true(mine.has(str(id)), "%s: the plan's loop %s is one of the district's" % [key, id])


# ================================================================== the relief squads

func test_a_relief_squad_comes_from_the_edges_of_the_players_district() -> void:
	var tbl: Dictionary = ReliefSquad.table()
	var inn: Array[Dictionary] = ReliefSquad.factions_at(INN_ID, Vector3(15, 0, 8), tbl)
	var plain: Array[Dictionary] = ReliefSquad.factions_for("map00", tbl)
	assert_eq(inn.size(), plain.size())
	for i: int in inn.size():
		assert_eq(str(inn[i].map_key), "map00")
		assert_eq((inn[i].edge_spawns as Array).size(), (plain[i].edge_spawns as Array).size())
		for j: int in (inn[i].edge_spawns as Array).size():
			_near(ReliefSquad.vec(inn[i].edge_spawns[j]), ReliefSquad.vec(plain[i].edge_spawns[j]), "the Inn's edges as written")
		assert_false(plain[i].has("map_key"), "the table's own row is not written to")
	for place: Array in [["valley", "map01", Vector3(10, 0, 28)], ["harbour", "map02", Vector3(24, 0, 20)]]:
		var origin := _origin(str(place[0]))
		var there: Array[Dictionary] = ReliefSquad.factions_at(INN_ID, origin + (place[2] as Vector3), tbl)
		var written: Array[Dictionary] = ReliefSquad.factions_for(str(place[1]), tbl)
		assert_gt(there.size(), 0, "%s has factions" % place[0])
		assert_eq(there.size(), written.size())
		for i2: int in there.size():
			assert_eq(str(there[i2].id), str(written[i2].id))
			assert_eq(str(there[i2].map_key), str(place[1]), "a guest looks the faction up under its own map")
			assert_false(ReliefSquad.faction_by_id(str(there[i2].map_key), str(there[i2].id), tbl).is_empty())
			for j2: int in (there[i2].edge_spawns as Array).size():
				var edge: Vector3 = ReliefSquad.vec(there[i2].edge_spawns[j2])
				_near(edge, ReliefSquad.vec(written[i2].edge_spawns[j2]) + origin, "moved by the district's origin")
				assert_eq(TrainingRoute.key_at(INN_ID, edge), str(place[1]), "%s edge %d of %s stands in its own district" % [there[i2].id, j2, place[0]])
	GameState.world_links = {}
	var alone: Array[Dictionary] = ReliefSquad.factions_at("map01_kaltenbrunn", Vector3(10, 0, 28), tbl)
	assert_eq(str(alone[0].map_key), "map01")
	_near(ReliefSquad.vec(alone[0].edge_spawns[0]), ReliefSquad.vec(ReliefSquad.factions_for("map01", tbl)[0].edge_spawns[0]), "a separate map's edges as written")
	assert_eq(str(ReliefSquad.factions_at(INN_ID, Vector3.INF, tbl)[0].map_key), "map00", "nobody up: the map's own")


func test_the_squad_goes_where_most_of_the_players_are() -> void:
	assert_eq(ReliefSquad.main_key([]), "")
	assert_eq(ReliefSquad.main_key(["map01"]), "map01")
	assert_eq(ReliefSquad.main_key(["map00", "map01", "map01"]), "map01")
	assert_eq(ReliefSquad.main_key(["map02", "map00"]), "map02", "a tie goes to the first player's place")
	assert_eq(ReliefSquad.main_key(["map00", "map02", "map02", "map00"]), "map00")


# ================================================================== bot mode's key on a Mac

func test_bot_mode_has_a_key_a_mac_keyboard_sends() -> void:
	var inp: Dictionary = GLData.load_json("res://data/gravelight/input_defaults.json")
	var b: Dictionary = inp["bot_mode"]
	assert_eq(GLSettings.default_keys(b, "Windows"), PackedStringArray(["F6"]), "as before on Windows")
	assert_eq(GLSettings.default_keys(b, "Linux"), PackedStringArray(["F6"]))
	var mac: PackedStringArray = GLSettings.default_keys(b, "macOS")
	assert_eq(mac.size(), 2, "the Mac key, and F6 still works with fn held")
	assert_eq(mac[1], "F6")
	assert_false(mac[0].begins_with("F"), "the first key is not on the function row: %s" % mac[0])
	assert_ne(OS.find_keycode_from_string(mac[0]), KEY_NONE, "%s is a key the engine knows" % mac[0])
	for action: String in inp.keys():
		if action.begins_with("_") or action == "bot_mode":
			continue
		var other: Dictionary = inp[action]
		assert_ne(str(other.get("key", "")), mac[0], "%s does not use the Mac's bot mode key" % action)
		assert_ne(str(other.get("key_mac", "")), mac[0], "%s does not use the Mac's bot mode key" % action)
	assert_eq(GLSettings.default_keys({"key": "W"}, "macOS"), PackedStringArray(["W"]), "a binding without a Mac key is the same everywhere")
	assert_eq(GLSettings.default_keys({"key": "W", "key_mac": "W"}, "macOS"), PackedStringArray(["W"]), "never the same key twice")
	assert_eq(GLSettings.default_keys({"mouse": "LEFT"}, "macOS"), PackedStringArray([]))
