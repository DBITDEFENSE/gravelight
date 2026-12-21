extends GutTest
## Exercise the real second scene off-tree. No round, match state, or cameras.

const District := preload("res://gravelight/world/front_valley.gd")
const CFG := "res://data/gravelight/world_links.json"


func test_mount_keeps_one_match_and_rebases_mechanics() -> void:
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
	var inn_forge := Crucible.new()
	gp.add_child(inn_forge)
	var valley := District.mount(root, GLData.load_json(CFG))
	assert_eq(valley.get_parent(), root)
	assert_eq(valley.name, &"Kaltenbrunn")
	assert_null(valley.get_script())
	for node: String in ["Moon", "WorldEnvironment", "PostFx", "Gameplay/InnOpening", "Gameplay/PlayerSpawn1"]:
		assert_false(valley.has_node(node), node)
	for poi: String in ["Gameplay/Pylon_H", "Gameplay/Altar", "Gameplay/Lift", "Gameplay/Trap_OreCart", "Gameplay/Workbench"]:
		assert_true(valley.has_node(poi), poi)
	assert_eq(root.quest_files.size(), 3)
	assert_true(valley.has_node("Story_INT_M1_FENSKE_LEDGER"))
	assert_false(inn_forge.requiem)
	assert_true((valley.get_node("Gameplay/Crucible") as Crucible).requiem)
	var generator := valley.get_node("Gameplay/Hauptschalter") as PowerSwitch
	assert_true(inn_switch.zone_order.has("G_GENERATOR"))
	assert_true(generator.zone_order.has("TAPROOM"))
	assert_eq(generator.zone_order[0], "G_GENERATOR")
	assert_eq(root.nav_zone_bits.size(), 10)
	assert_eq(root.nav_zone_bits[&"A_MINEHEAD"], 2)
	assert_eq(root.nav_zone_bits[&"I_CORE"], 11)
	assert_eq(root.nav_always_bits, [1, 17])
	assert_has(root.zone_adjacency[&"A_MINEHEAD"], "SWITCH")
	assert_has(root.zone_adjacency[&"GROUNDS"], &"SWITCH")
	assert_false(root.zone_adjacency[&"GROUNDS"].has(&"A_MINEHEAD"))
	assert_eq(root.clamp_inside(Vector3(224,-18,266)), Vector3(224,-18,266))
	assert_eq(root.clamp_inside(Vector3(120,0,98)), Vector3(120,0,98))
	for node: Node in valley.get_node("Navigation").get_children():
		var zone := String(node.name).trim_prefix("Nav_").rsplit("_", true, 1)[0]
		if node is NavigationLink3D:
			zone = String(node.name).split("_", true, 2)[2]
		assert_eq(node.get("navigation_layers"), 1 << (int(root.nav_zone_bits[zone]) - 1), node.name)
	var climb := valley.get_node("ClimbLinks/Climb_Headframe") as NavigationLink3D
	var ladder := valley.get_node("Ladders/HeadframeLadder_Foot") as LadderClimb
	assert_eq(climb.navigation_layers, ClimbLink.climb_bit(2))
	assert_eq(climb.get_meta(ClimbLink.LINE), ladder.line)
	assert_eq(ladder.to_pos, valley.position + climb.end_position)
	assert_almost_eq(ladder.to_pos, Vector3(205.95,6,165), Vector3.ONE * 0.001)
	var zip := valley.get_node("ZipLines/EastZip") as ZipLine
	assert_almost_eq(zip.to_pos, Vector3(225.68,0,176.25), Vector3.ONE * 0.001)
	var horse := valley.get_node("Horses/YardHorse") as Horse
	assert_eq(horse.home_pos, valley.position + horse.position)
	var crate := valley.get_node("Gameplay/Crate_Boxcar") as MysteryCrate
	assert_eq(crate.spot_index, 4)
	assert_eq(crate.drummer_route[0], Vector3(243.5,0,174))
	var occupied := 0
	for node: Node in valley.get_node("Gameplay").get_children():
		if node is PerkSpot or node is PerkMachine:
			assert_true(node.is_in_group(&"front_valley_perks"))
		if node is PerkSpot and not (node as PerkSpot).is_free():
			occupied += 1
	assert_eq(occupied, 8, "all eight dealt cabinets block their filler crate")


func test_quest_rebases_once_and_preserves_classic() -> void:
	var original: Dictionary = GLData.load_json("res://data/gravelight/quests/map01_requiem.json")
	var classic := original.duplicate(true)
	var linked := District.quest(original, GLData.load_json(CFG))
	var params: Dictionary = {}
	for step: Dictionary in linked.steps:
		params[step.id] = step.get("params", {})
		if step.id == "s8a_place":
			assert_true(step.bot_task.deliver.where.requiem)
		if step.id == "s9_heartstorm":
			assert_true(step.bot_task.target.where.requiem)
	assert_eq(params.s4_key.near, [202.0,-12.0,230.0])
	assert_eq(params.s8b_charge.center, [224.0,-18.0,266.0])
	assert_eq(params.s8b_charge.feed_points[0], [211.0,-18.0,260.0])
	assert_eq(params.s9_heartstorm.points, params.s8b_charge.feed_points)
	assert_eq(params.s9_heartstorm.timeline["40"][0].summon_boss, ["foreman",224.0,-18.0,254.0])
	assert_eq(params.s9_heartstorm.timeline["90"][0].summon_boss, ["foreman",224.0,-18.0,278.0])
	assert_true(original == classic, "the shared quest cache still has valley-local locations")


func test_paul_uses_the_joined_headframe_lift_and_vault() -> void:
	var classic: Dictionary = GLData.table("bosses/map01").bosses.paul
	var linked := District.paul(classic, GLData.load_json(CFG))
	assert_eq(linked.arena.headframe, [210.0,0.0,165.0])
	assert_eq(linked.arena.vault_box, [207.0,-19.5,232.0,267.0,-12.4,289.0])
	assert_eq(linked.arena.lift_bottom, [215.0,-12.0,207.0])
	assert_eq(linked.arena.wait_point, [234.5,-12.0,228.0])
	assert_eq(linked.arrival.radio_room_door, [181.0,3.8,166.2])
	assert_eq(classic.arena.headframe, [20.0,0.0,15.0])


func test_joined_land_and_approach_clearance() -> void:
	var config := GLData.load_json(CFG)
	var cut := LandscapeTerrain.FrontRelief.new(config, GLData.load_json("res://data/gravelight/front_landscape.json"))
	LandscapeTerrain.reset_profile(cut)
	assert_true(LandscapeTerrain.on_flat(180,202), "no terrain over maintenance stairs")
	assert_true(LandscapeTerrain.on_flat(215,202), "no terrain over lift")
	# The road's widest sections need both shoulders clear, not just the centre.
	var road: Array = config.road.points
	var tallest := -INF
	for i: int in range(2, road.size()):
		var a := ClimbLink._v3(road[i-1])
		var b := ClimbLink._v3(road[i])
		var side := Vector3.UP.cross(b-a).normalized()
		for j: int in 12:
			for width: float in [-12.5, 0.0, 12.5]:
				var p := a.lerp(b, j / 11.0) + side * width
				tallest = maxf(tallest, LandscapeTerrain.ground_height(p.x,p.z))
	assert_lt(tallest, 0.0)
	assert_true(cut.by_road(Vector3(43,0,71)))
	assert_false(cut.by_road(Vector3(20,0,-35)))
	# T-566: ground seen from close by is drawn as near ground (the Inn's snow, not the far hills' flat tone)
	assert_true(cut.near(-60,-150), "a hillside 50 m west of the coast road")
	assert_true(cut.near(100,-100), "under the ropeway")
	assert_true(cut.near(110,150), "beside Kaltenbrunn's shelf")
	assert_false(cut.near(-250,-150), "open country far from every road and district")
	var strip: Array = config.strip_rect
	var end: float = strip[0] + strip[2]
	var obstruction := -INF
	for x: int in range(int(strip[0]) - 720, int(end + 401), 4):
		for z: float in [float(strip[1]), float(strip[1]) + 8.0, float(strip[1] + strip[3])]:
			var glide := maxf(0.0, maxf(strip[0] - x, x - end)) * tan(deg_to_rad(4.0))
			obstruction = maxf(obstruction, LandscapeTerrain.ground_height(x, z) - glide)
	assert_lt(obstruction, 0.0, "both ridges and the flight surface clear a four-degree approach")
	assert_eq(LandscapeTerrain.forest_density(210,157), 0.0)
	assert_eq(LandscapeTerrain.far_masks(490,181).b, 0.0)
	assert_gt(LandscapeTerrain.build_east_approach().get_surface_count(), 0)
	LandscapeTerrain.reset_profile()
	assert_false(LandscapeTerrain.on_flat(215,202))
	assert_true(is_inf(LandscapeTerrain.strip_cap(550,181)), "classic terrain restored")
