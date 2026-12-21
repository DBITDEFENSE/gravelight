extends GutTest
## T-565: the joined map's district list and Totenhafen's mount as the third district. Off-tree, like
## test_front_valley.gd: no round, no match state, no cameras.

const World := preload("res://gravelight/world/front_world.gd")
const Stream := preload("res://gravelight/world/front_stream.gd")
const Valley := preload("res://gravelight/world/front_valley.gd")
const Harbour := preload("res://gravelight/world/front_harbour.gd")
const Split := preload("res://gravelight/world/front_pressure.gd")
const CFG := "res://data/gravelight/world_links.json"
const HARBOUR := 3
const COAST := 4

var _unlocked: Variant


func before_each() -> void:
	_unlocked = ProfileSave.profile.get("maps_unlocked", []).duplicate()


func after_each() -> void:
	ProfileSave.profile["maps_unlocked"] = _unlocked
	ClimbLink.walk_extra = 0


func _links() -> Dictionary:
	return GLData.load_json(CFG)


# ================================================================== the list

func test_the_districts_are_a_list_and_kaltenbrunn_reads_its_old_keys() -> void:
	var links := _links()
	var rows := World.rows(links)
	assert_eq(rows.map(func(r: Dictionary) -> String: return str(r.id)), ["inn", "valley", "harbour"])
	assert_eq(rows.map(func(r: Dictionary) -> int: return int(r.region)), [Stream.INN, Stream.MINE, HARBOUR])
	assert_eq(rows.map(func(r: Dictionary) -> int: return int(r.road_region)), [-1, Stream.ROAD, COAST])
	var valley := World.by_id(links, "valley")
	assert_eq(valley.origin, ClimbLink._v3(links.valley_origin), "the valley's origin is the valley_origin key, stored once")
	assert_eq(str(valley.scene), str(links.valley_scene))
	assert_eq(str(valley.place), str(links.valley_map))
	assert_eq(valley.spawns, links.valley_spawns)
	assert_eq((valley.rects as Array)[0], Stream.rect(links.valley_rect))
	assert_eq(World.regions(links), 5, "one tally slot per region")
	assert_eq(str(World.by_place(links, "map02_totenhafen").id), "harbour")
	assert_eq(str(World.by_region(links, COAST).id), "harbour", "a road belongs to the district it leads to")
	assert_true(World.is_road(links, COAST) and World.is_road(links, Stream.ROAD) and not World.is_road(links, HARBOUR))


func test_a_links_block_without_the_list_is_the_inn_and_kaltenbrunn() -> void:
	var old := _links()
	old.erase("districts")
	var rows := World.rows(old)
	assert_eq(rows.map(func(r: Dictionary) -> String: return str(r.id)), ["inn", "valley"])
	assert_eq(World.regions(old), 3)
	assert_eq(World.extra_region(old, Vector2(48, -230)), -1)
	assert_eq(Stream.district(Vector3(48, 0, -230), old), Stream.INN, "as before the harbour existed")


func test_regions_of_the_harbour_and_the_coast_road() -> void:
	var links := _links()
	var row := World.by_id(links, "harbour")
	var at: Vector3 = row.origin
	assert_eq(Stream.district(at + Vector3(24, 0, 20), links), HARBOUR, "the quay")
	assert_eq(Stream.district(at + Vector3(7, -3, 60), links), HARBOUR, "the lower pens, under the quay's level")
	var road: Array = links.coast_road.points
	assert_eq(Stream.district(ClimbLink._v3(road[5]), links), COAST, "the middle of the coast road")
	assert_eq(Stream.district(ClimbLink._v3(road[0]), links), Stream.INN, "the seam inside the churchyard is the Inn's")
	# Kaltenbrunn's own answers (test_front_pressure.gd's points) do not move
	assert_eq(Stream.district(Vector3(100, -10, 66), links), Stream.INN)
	assert_eq(Stream.district(Vector3(174, -12, 227), links), Stream.MINE)
	assert_eq(Stream.district(Vector3(120, 0, 98), links), Stream.ROAD)
	assert_eq(Stream.district(Vector3(500, 0, 181), links), Stream.MINE)
	assert_eq(Stream.district(Vector3(10, 0, 5), links), Stream.INN)


func test_the_horde_split_counts_five_regions() -> void:
	assert_eq(Split.quotas([1, 0, 0, 1, 0], 24, 0), [12, 0, 0, 12, 0], "one at the Inn, one at the harbour")
	assert_eq(Split.quotas([0, 0, 0, 3, 0], 24, 0), [0, 0, 0, 24, 0])
	var split = Split.new()
	var none: Array[Player] = []
	var dead: Array[Zombie] = []
	assert_eq(split.choose(none, dead, _links(), 0).size(), 5, "a tally slot for every region")
	assert_eq(split.excess.size(), 5)


func test_navigation_layers_do_not_collide() -> void:
	var c := Harbour.cfg()
	var used := {1: "Inn", 17: "Inn climb"}
	for bit in range(2, 12):
		used[bit] = "valley"
		used[bit + ClimbLink.CLIMB_OFFSET] = "valley climb"
	var plain: Array = c.plain
	for zone: String in c.nav_bits:
		var bit := int(c.nav_bits[zone])
		assert_between(bit, 1, 32, zone)
		assert_false(used.has(bit), "%s: layer %d is free (%s)" % [zone, bit, used.get(bit, "")])
		used[bit] = zone
		if not plain.has(zone):
			var up := bit + ClimbLink.CLIMB_OFFSET
			assert_between(up, 17, 32, "%s has room for a climb layer" % zone)
			assert_false(used.has(up), "%s: climb layer %d is free (%s)" % [zone, up, used.get(up, "")])
			used[up] = zone + " climb"
	assert_eq((c.nav_bits as Dictionary).size(), 7, "all seven zones")


# ================================================================== the mount

func _world() -> Array:
	var links := _links()
	var root: MapRoot = autofree(MapRoot.new())
	root.drop_bounds = Rect2(-20, -30, 80, 94)
	var gp := Node3D.new()
	gp.name = "Gameplay"
	root.add_child(gp)
	var inn_crate := MysteryCrate.new()
	inn_crate.spot_index = 3
	gp.add_child(inn_crate)
	var inn_switch := PowerSwitch.new()
	inn_switch.name = "Kellerschalter"
	inn_switch.zone_order = PackedStringArray(["TAPROOM"])
	gp.add_child(inn_switch)
	var valley := Valley.mount(root, links)
	valley.set_meta(World.META, "valley")
	var harbour: Node3D = Harbour.mount(root, links, World.by_id(links, "harbour"))
	return [root, valley, harbour, links]


func test_mount_keeps_one_match_and_moves_the_harbour() -> void:
	var w := _world()
	var root: MapRoot = w[0]
	var valley: Node3D = w[1]
	var harbour: Node3D = w[2]
	var c := Harbour.cfg()
	assert_eq(harbour.get_parent(), root)
	assert_eq(harbour.name, &"Totenhafen")
	assert_null(harbour.get_script(), "only the Inn owns the match")
	assert_eq(harbour.position, Vector3(24, 0, -250))
	assert_eq(harbour.rotation, Vector3.ZERO, "translation only")
	assert_eq(World.of(harbour.get_node("Gameplay/Tide")), "harbour")
	assert_eq(World.origin_of(harbour.get_node("Gameplay/Tide")), harbour.position)
	assert_eq(World.of(valley.get_node("Gameplay")), "valley")
	assert_eq(World.of(root.get_node("Gameplay")), "", "the Inn's own nodes belong to no mounted district")
	for path: String in c.strip:
		assert_false(harbour.has_node(path), "%s is stripped" % path)
	for path: String in ["Gameplay/Tide", "Gameplay/Pumpenschalter", "Gameplay/Crate_Hut", "Gameplay/Door_Cannery", "TideWater", "ViewCells",
			"Shore/FarSea", "Shore/SeaGate"]:
		assert_true(harbour.has_node(path), path)
	assert_true(root.quest_files.has("res://data/gravelight/quests/map02_letzte_fahrt.json") or
		Array(root.quest_files).any(func(f: String) -> bool: return f.contains("map02_letzte_fahrt")), "Letzte Fahrt is one of the match's quests")
	# navigation: the valley's ten zones as before, the harbour's seven on their own layers
	assert_eq(root.nav_zone_bits[&"A_MINEHEAD"], 2)
	assert_eq(root.nav_zone_bits[&"I_CORE"], 11)
	for zone: String in c.nav_bits:
		assert_eq(int(root.nav_zone_bits[StringName(zone)]), int(c.nav_bits[zone]), zone)
	assert_eq(root.nav_zone_bits.size(), 17)
	assert_eq(root.nav_plain_bits.size(), (c.plain as Array).size())
	assert_eq(ClimbLink.walk_mask(), ClimbLink.WALK_MASK | (1 << 29) | (1 << 30), "the bots' walk mask learns layers 30 and 31")
	for node: Node in harbour.get_node("Navigation").get_children():
		var layers := int(node.get("navigation_layers"))
		assert_ne(layers, 0, "%s keeps a layer" % node.name)
		assert_eq(layers & (1 | (1 << 16)), 0, "%s is off the Inn's layers" % node.name)
		for bit in range(2, 12):
			assert_eq(layers & (1 << (bit - 1)), 0, "%s is off the valley's layer %d" % [node.name, bit])
	assert_has(root.zone_adjacency[&"COAST"], &"A_QUAY")
	assert_has(root.zone_adjacency[&"A_QUAY"], &"COAST")
	assert_has(root.zone_adjacency[&"A_MINEHEAD"], "SWITCH", "the valley's adjacency is untouched")


## Front faces wind clockwise from outside: (b - a) x (c - a) points into the solid. A hand-built face wound the
## other way is drawn from below only, which no headless check sees (the far sea was, until the first rendered frame).
func _facing(mi: MeshInstance3D, outward: Vector3) -> float:
	var faces := mi.mesh.get_faces()
	var good := 0.0
	var all := 0.0
	for i: int in range(0, faces.size(), 3):
		var n := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
		all += n.length()
		if n.dot(outward) < 0.0:
			good += n.length()
	return good / maxf(all, 0.001)


func test_the_shore_faces_up_and_the_bunker_is_dressed() -> void:
	var w := _world()
	var harbour: Node3D = w[2]
	var c := Harbour.cfg()
	assert_almost_eq(_facing(harbour.get_node("Shore/FarSea"), Vector3.UP), 1.0, 0.001, "the far sea is seen from above")
	for i: int in (c.apron.rects as Array).size():
		assert_almost_eq(_facing(harbour.get_node("Shore/Apron%d" % i), Vector3.UP), 1.0, 0.001, "apron %d is seen from above" % i)
	var shell := harbour.get_node("StaticBatches/VisGroup_ALL")
	var b: Dictionary = c.bunker
	for part: String in ["BunkerConcrete", "BunkerBands", "BunkerSnow", "BunkerLadder", "BunkerDoor", "BunkerLamp", "BunkerDrifts", "BunkerRoofWalk", "BunkerStreaks", "BunkerWindow", "BunkerBeacon"]:
		var mi := shell.get_node_or_null(part) as MeshInstance3D
		assert_not_null(mi, part)
		if mi == null:
			continue
		assert_eq(mi.get_child_count(), 0, "%s is a leaf, so it streams out with the walls" % part)
		assert_null(mi.get_script())
		var box := mi.get_aabb()
		assert_lt(box.end.y, float(c.backdrop_min_y), "%s stays under the cliff height the mount strips" % part)
		assert_gt(box.position.x, float(b.wall[0]) - 5.0, part)
		assert_lt(box.end.x, float(b.wall[2]) + 5.0, part)
	# a box's six faces all look outward: the snow cap's top is seen from above, a west buttress from the west
	var snow := shell.get_node("BunkerSnow") as MeshInstance3D
	var up := 0.0
	var faces := snow.mesh.get_faces()
	for i: int in range(0, faces.size(), 3):
		var n := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
		var centre := (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0
		if absf(centre.y - (float(b.top_y) + float(b.snow_m))) < 0.01 and absf(n.normalized().y) > 0.9:
			assert_lt(n.y, 0.0, "the cap's top face winds clockwise from above")
			up += 1.0
	assert_gt(up, 0.0)
	assert_almost_eq(_facing(shell.get_node("BunkerDrifts"), Vector3(0, 1, 0)), 1.0, 0.35, "the drifts' slopes look up")
	# T-566: the face toward the Inn carries lamps that are still lit from the churchyard, 110 m off
	var seen := 0
	for pool: Node in harbour.get_node("Shore").get_children():
		if String(pool.name).begins_with("BunkerFar"):
			seen += 1
			assert_gt((pool as OmniLight3D).distance_fade_begin, 150.0, "lit from the churchyard")
			assert_false((pool as OmniLight3D).shadow_enabled)
	assert_eq(seen, (b.far.lamps.x as Array).size())
	# nothing of it collides or is walked on
	for part: Node in shell.get_children():
		if String(part.name).begins_with("Bunker"):
			assert_true(part is MeshInstance3D and not (part is CollisionObject3D))


## T-566: the ropeway's cars cross the pen bunker's roof, over its snow and its vents: no part of their path lies
## in the roof block (it once ran through it at 22 m, and the block's wall filled the view from the seat).
func test_the_ropeway_clears_the_pen_bunker() -> void:
	var w := _world()
	var harbour: Node3D = w[2]
	var line: Dictionary = GLData.load_json("res://data/gravelight/front_coast_line.json")
	var b: Dictionary = Harbour.cfg().bunker
	var pts: Array = (line.inn_points as Array).duplicate()
	for p: Array in line.harbour_points:
		pts.append([p[0] + harbour.position.x, p[1] + harbour.position.y, p[2] + harbour.position.z])
	var path: Curve3D = preload("res://gravelight/world/front_train.gd").curve(pts)
	var reach := 1.6 + 0.25   # half a cabin and its roof's overhang
	var over := 0
	var d := 0.0
	while d <= path.get_baked_length():
		var p := path.sample_baked(d) - harbour.position
		d += 0.5
		if p.x < float(b.wall[0]) or p.x > float(b.wall[2]) or p.z < float(b.wall[1]) - reach or p.z > float(b.hall[3]) + reach:
			continue
		over += 1
		var need := float(b.top_y) + float(b.snow_m) + 1.0
		for v: Array in b.vents:
			if absf(p.x - float(v[0])) < float(b.vent.half_m) + 1.4 and absf(p.z - float(v[1])) < float(b.vent.half_m) + reach:
				need = float(b.top_y) + float(b.vent.height_m) + float(b.snow_m) + 0.5
		assert_gt(p.y - 0.2, need, "the cabin's underframe at (%.1f, %.1f) is over the roof" % [p.x, p.z])
	assert_gt(over, 50, "the path does cross the roof")
	for tower: Array in line.harbour_pylons:
		assert_almost_eq(float(tower[1]), float(b.top_y) + float(b.snow_m), 0.1, "a tower on the roof stands on its snow")


## T-566: a mounted district carries its own air and its own lamp rules into the joined map.
func test_the_districts_keep_their_own_air() -> void:
	var w := _world()
	var air: Dictionary = (w[2] as Node3D).get_meta(&"front_air", {})
	assert_eq((air.get("levels", []) as Array).size(), 1, "Totenhafen has one level")
	assert_almost_eq(float(air["levels"][0]["tonemap_exposure"]), float(LookGrade.data("map02_totenhafen")["exposure"]), 0.001)
	assert_eq(str((w[2] as Node3D).get_meta(LookGrade.PLACE_META, "")), "map02_totenhafen")
	var mine: Dictionary = (w[1] as Node3D).get_meta(&"front_air", {})
	assert_eq((mine.get("levels", []) as Array).size(), 3, "Kaltenbrunn has the yard, the depths and the vault")
	assert_eq((mine.get("steps", []) as Array).size(), 2)
	assert_gt(float(mine["levels"][1]["ambient_light_energy"]), float(mine["levels"][0]["ambient_light_energy"]), "the depths have more fill than the yard")
	assert_null((w[1] as Node3D).get_node_or_null("WorldEnvironment"), "and the district's own sky is still stripped")


func test_crates_power_and_ladders_follow_the_mount() -> void:
	var w := _world()
	var root: MapRoot = w[0]
	var valley: Node3D = w[1]
	var harbour: Node3D = w[2]
	var seen := {}
	var top := 0
	for holder: Node in [root.get_node("Gameplay"), valley.get_node("Gameplay")]:
		for n: Node in holder.get_children():
			if n is MysteryCrate:
				seen[(n as MysteryCrate).spot_index] = true
				top = maxi(top, (n as MysteryCrate).spot_index)
	var mine := 0
	for n: Node in harbour.get_node("Gameplay").get_children():
		if n is MysteryCrate:
			var i := (n as MysteryCrate).spot_index
			assert_gt(i, top, "a harbour spot follows every earlier spot")
			assert_false(seen.has(i), "spot %d is used once" % i)
			seen[i] = true
			mine += 1
	assert_eq(mine, 5, "the harbour's five crate spots")
	var pumps := harbour.get_node("Gameplay/Pumpenschalter") as PowerSwitch
	var cellar := root.get_node("Gameplay/Kellerschalter") as PowerSwitch
	var generator := valley.get_node("Gameplay/Hauptschalter") as PowerSwitch
	assert_true(pumps.zone_order.has("TAPROOM") and pumps.zone_order.has("G_GENERATOR"), "the pump switch lights the other two places")
	assert_true(cellar.zone_order.has("D_PENHALL") and generator.zone_order.has("D_PENHALL"), "and theirs light the pens")
	assert_eq(generator.zone_order[0], "G_GENERATOR", "each switch runs its own circuit first")
	for ladder: Node in harbour.find_children("*", "LadderClimb", true, false):
		var l := ladder as LadderClimb
		assert_true(World.in_rects(World.by_id(w[3], "harbour"), Vector2(l.to_pos.x, l.to_pos.z)), "%s ends inside the harbour (%s)" % [l.name, l.to_pos])


# ================================================================== offsets and start rules (pure)

func test_letzte_fahrt_is_moved_on_a_copy() -> void:
	var links := _links()
	var def := GLData.load_json("res://data/gravelight/quests/map02_letzte_fahrt.json")
	var before := JSON.stringify(def)
	var moved := Harbour.quest(def, links)
	assert_eq(JSON.stringify(def), before, "the quest's own data is never changed")
	var at: Vector3 = World.by_id(links, "harbour").origin
	var was: Array = _first_summon(def)
	var now: Array = _first_summon(moved)
	assert_eq(was.size(), 4, "the quest summons its boss by point")
	assert_eq(str(now[0]), str(was[0]))
	assert_almost_eq(Vector3(now[1], now[2], now[3]), Vector3(was[1], was[2], was[3]) + at, Vector3.ONE * 0.001)
	assert_eq(JSON.stringify(Harbour.quest({"id": "map01_requiem", "steps": [{"params": {"near": [1, 2, 3]}}]}, links)),
		JSON.stringify({"id": "map01_requiem", "steps": [{"params": {"near": [1, 2, 3]}}]}), "another place's quest is left alone")


func _first_summon(node: Variant) -> Array:
	if node is Dictionary:
		for key: Variant in node:
			if str(key) == "summon_boss":
				return node[key]
			var found := _first_summon(node[key])
			if not found.is_empty():
				return found
	elif node is Array:
		for item: Variant in node:
			var found := _first_summon(item)
			if not found.is_empty():
				return found
	return []


func test_tide_boxes_and_the_raid_block_move_on_copies() -> void:
	var boxes: Array[AABB] = [AABB(Vector3(1, -3, 2), Vector3(4, 2, 6))]
	assert_eq(TideController.moved(boxes, Vector3.ZERO), boxes, "a separate map: the boxes as they are")
	assert_eq(TideController.moved(boxes, Vector3(24, 0, -250))[0], AABB(Vector3(25, -3, -248), Vector3(4, 2, 6)))
	assert_eq(boxes[0].position, Vector3(1, -3, 2))
	var block := ShermanEvent.block_for(&"map02_totenhafen")
	var moved := ShermanEvent.moved(block, Vector3(24, 0, -250))
	assert_eq(moved.stuka_target, [float(block.stuka_target[0]) + 24.0, float(block.stuka_target[1]), float(block.stuka_target[2]) - 250.0])
	assert_eq((moved.shelter_points as Array).size(), (block.shelter_points as Array).size())
	assert_eq(float(moved.shelter_points[0][2]), float(block.shelter_points[0][2]) - 250.0)
	assert_eq(int(moved.stuka_round), 30, "the harbour's raid keeps its round")
	assert_eq(float(ShermanEvent.block_for(&"map02_totenhafen").stuka_target[0]), float(block.stuka_target[0]), "the map's own block is untouched")


func test_a_harbour_start_counts_for_totenhafen_once_it_is_earned() -> void:
	var links := _links()
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads"]
	assert_false(ProfileSave.is_map_unlocked(&"front_harbour"), "the harbour start stays locked until Totenhafen is earned")
	assert_true(ProfileSave.is_map_unlocked(&"front_inn") and ProfileSave.is_map_unlocked(&"front_valley"), "as before")
	assert_eq(MapRoot.joined_start_at(&"map00_crossroads", links, "harbour"), &"map00_crossroads", "locked: the match counts for the Inn")
	assert_eq(MapRoot.joined_start_at(&"map00_crossroads", links, "valley"), &"map00_crossroads")
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen"]
	assert_true(ProfileSave.is_map_unlocked(&"front_harbour"))
	assert_eq(MapRoot.joined_start_at(&"map00_crossroads", links, "harbour"), &"map02_totenhafen")
	assert_eq(MapRoot.joined_start_at(&"map00_crossroads", links, "valley"), &"map01_kaltenbrunn", "Kaltenbrunn's rule is unchanged")
	assert_eq(MapRoot.joined_start_at(&"map00_crossroads", links, "inn"), &"map00_crossroads")
	assert_eq(MenuCharacter.start_id("map02_totenhafen", true), "front_harbour")
	assert_eq(MenuCharacter.place_of("front_harbour"), "map02_totenhafen")
	assert_true(ResourceLoader.exists(MenuCharacter.scene_of("front_harbour")))


func test_the_crate_rule_asks_the_district_list() -> void:
	var maps: Array = CrateManager.cfg().get("upgraded_maps", [])
	assert_true(maps.has("map01_kaltenbrunn"), "Kaltenbrunn's crate hands out Crucible guns")
	assert_false(maps.has("map02_totenhafen"), "Totenhafen's stays ordinary unless crate.json lists it")
