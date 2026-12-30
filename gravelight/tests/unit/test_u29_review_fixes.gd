extends GutTest
## T-391 (UPDATE 29, "fix all"): one test per finding of the code review of the UPDATE 28 merge, where a unit test
## can show it (docs/u29/t391_review_fixes.md has the table: finding, confirmed how, fix, test). Each test failed on
## the merge (253583d5) and passes on the fix. The walks on the real maps are the shop smokes and
## probe_shop_floors (`--walls`).

const FLOOR: int = 16   # NetMatch.PF_FLOOR

var _gore0: String
var _map0: StringName
var _alive0: int
var _world: Node3D


func before_each() -> void:
	_gore0 = str(GLSettings.values.get("gore", "full"))
	_map0 = GameState.map_id
	_alive0 = RoundManager.alive
	GLSettings.values["gore"] = "full"
	GLSettings.values["vfx_quality"] = "high"
	GLSettings.compat_override = 0
	RoundManager.alive = 0
	GameState.map_id = &"map00_crossroads"
	Effects.clear_marks()
	for k: String in Effects.gore.stats.keys():
		Effects.gore.stats[k] = 0
	_world = Node3D.new()
	add_child_autofree(_world)


func after_each() -> void:
	GLSettings.values["gore"] = _gore0
	GLSettings.compat_override = -1
	GameState.map_id = _map0
	RoundManager.alive = _alive0
	Effects.clear_marks()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _box(bname: String, at: Vector3, size: Vector3, surface: String = "", parent: Node3D = null) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = bname
	body.collision_layer = 1
	if surface != "":
		body.set_meta("surface", surface)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	body.add_child(cs)
	(parent if parent != null else _world).add_child(body)
	body.global_position = at
	return body


func _settle() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	Effects.gore.new_frame()


func _player(at: Vector3) -> Player:
	var p: Player = Player.new()
	add_child_autofree(p)
	p.set_physics_process(false)
	p.set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	p.global_position = at
	return p


## A brain outside the tree with a squad clock (the give-up memory, the errand's end): free both after.
func _brain(p: Player = null) -> BotBrain:
	var b: BotBrain = autofree(BotBrain.new())
	b.squad = autofree(BotSquad.new())
	b.player = p if p != null else autofree(Player.new())
	b.economy = BotEconomy.new()
	b.squad._t = 100.0
	return b


# ================================================================== 1: bots buy through a wall

func test_01_a_ring_spot_behind_the_wall_is_not_in_sight_of_a_wall_buy() -> void:
	# gen_map00's wall: T = 0.3 m thick; a wall-buy's use box centres 0.12 m off its face (WallBuy.interact_offset)
	_box("Mauer", Vector3(0, 301.5, -200), Vector3(6, 3, 0.3))
	_box("CellarFloor", Vector3(0, 299.5, -200), Vector3(10, 1, 10), "stone")
	await _settle()
	var b: BotBrain = _brain(_player(Vector3(4, 300, -196)))
	var up: Vector3 = Vector3(0, 301.5, -200.0 + 0.15 + 0.12)
	assert_true(b._sees_use_point(Vector3(0.6, 300.0, -198.9), up), "a ring spot in the wall-buy's own room sees its board")
	assert_false(b._sees_use_point(Vector3(0.0, 300.0, -200.9), up), "a ring spot behind the wall it hangs on is another room")
	assert_false(b._sees_use_point(Vector3(0.6, 300.0, -201.2), up), "and so is one behind it at an angle")
	# a tonic machine: its use box is inside its own cabinet (a body under the machine), 0.4 m behind the cabinet's face
	var machine: Node3D = Node3D.new()
	_world.add_child(machine)
	machine.global_position = Vector3(20, 300, -200)
	_box("Cabinet", Vector3(20, 301.0, -200), Vector3(0.9, 2.0, 0.8), "", machine)
	_box("Kiste", Vector3(21.2, 300.6, -200), Vector3(0.6, 1.2, 0.6))   # a crate beside it, not the machine's
	await _settle()
	var mup: Vector3 = Vector3(20, 301.0, -200)
	assert_true(b._sees_use_point(Vector3(20.0, 300.0, -198.8), mup, machine), "stopped by the machine's own cabinet: in sight")
	assert_false(b._sees_use_point(Vector3(22.4, 300.0, -200.0), mup, machine), "stopped by the crate beside it, more than the slack from the box: not")


func test_01b_what_may_stop_the_sight_ray() -> void:
	var c: Dictionary = BotAIData.table("economy")["shop_reach"]
	var slack: float = float(c["sight_slack_m"])
	assert_lt(slack, 0.3 + 0.12, "the slack is under a wall-buy's box to the far face of gen_map00's 0.3 m wall")
	assert_lt(slack, 0.3, "and under that wall's own thickness")
	var shop: Node3D = autofree(Node3D.new())
	var own: Node3D = Node3D.new()
	shop.add_child(own)
	var other: Node3D = autofree(Node3D.new())
	var up: Vector3 = Vector3(0, 1.5, 0)
	assert_true(BotBrain.sight_hit_ok({}, up, shop, slack), "nothing in the way")
	assert_true(BotBrain.sight_hit_ok({"position": Vector3(0, 1.5, 0.5), "collider": own}, up, shop, slack), "the shop's own body, however far from the box")
	assert_true(BotBrain.sight_hit_ok({"position": Vector3(0, 1.5, 0.5), "collider": shop}, up, shop, slack))
	assert_false(BotBrain.sight_hit_ok({"position": Vector3(0, 1.5, 0.42), "collider": other}, up, shop, slack), "the far face of the wall it hangs on")
	assert_true(BotBrain.sight_hit_ok({"position": Vector3(0, 1.5, 0.16), "collider": other}, up, shop, slack), "the board the map built round the box (Map 0's stop 0.14 to 0.20 m from it)")
	assert_false(BotBrain.sight_hit_ok({"position": Vector3(0, 1.5, 0.42), "collider": other}, up, null, slack), "no shop given: the slack alone")


# ================================================================== 2: the bot-mode agent and the shop rule

class FakeBrain:
	extends BotBrain
	var stand: Vector3 = Vector3(1.0, 2.0, 3.0)

	func shop_stand(_node: Node3D) -> Vector3:
		return stand

	func reachable(_p: Vector3) -> bool:
		return true


func test_02_the_agents_own_errand_follows_the_shop_rule() -> void:
	var pid: int = 9731
	var fb: FakeBrain = FakeBrain.new()
	fb.squad = autofree(BotSquad.new())
	fb.player = _player(Vector3(0, 340.0, 0))
	fb.player.player_id = pid
	fb.squad._t = 100.0
	add_child_autofree(fb)
	fb.set_physics_process(false)
	var wb: WallBuy = WallBuy.new()
	wb.weapon_id = &"kar98k"
	add_child_autofree(wb)
	fb.squad._wall_buys.append(wb)
	Economy._scrip[pid] = 50000
	var step: Dictionary = {"gun": "kar98k"}
	var e: Dictionary = AgentPlan.errand_for(step, fb)
	assert_eq(e.get("node"), wb, "the plan's wall gun is offered")
	assert_eq(e.get("stand", Vector3.INF), fb.stand, "with the spot on its own floor (BotBrain.shop_stand), as the economy's errands have")
	fb.give_up_shop(wb, "buy the Kar98k wall gun", "no way there")
	assert_true(AgentPlan.errand_for(step, fb).is_empty(), "a shop just given up is not offered again at the next think")
	fb.squad._t += float(BotAIData.table("economy")["shop_reach"]["give_up_s"]) + 1.0
	assert_false(AgentPlan.errand_for(step, fb).is_empty(), "after give_up_s it is")
	fb.stand = Vector3.INF
	assert_true(AgentPlan.errand_for(step, fb).is_empty(), "no spot on its floor: not offered (its front being reachable is not enough)")
	Economy._scrip.erase(pid)


func test_02b_a_give_up_line_is_only_written_for_what_the_lists_skip() -> void:
	var b: BotBrain = _brain()
	var sw: Node3D = Node3D.new()
	add_child_autofree(sw)
	b.task = {"node": sw, "kind": "power", "action": "buy", "label": "throw the power switch (nobody else will)", "why": "no way there"}
	b.finish_task(false)
	assert_eq(b.give_up_note(), "", "no list skips the power switch: no 'gave up ... 60 s' line for it")
	assert_false(b.shop_skipped(sw))
	var shop: Node3D = Node3D.new()
	add_child_autofree(shop)
	b.task = {"node": shop, "kind": "perk", "action": "buy", "label": "drink Ironhide Stout (2500 Scrip)", "why": "no way there"}
	b.finish_task(false)
	assert_string_contains(b.give_up_note(), "no way there", "a shop it could not get to is still given up, with its reason")
	assert_true(b.shop_skipped(shop))


# ================================================================== 3: one slow walk bans a shop

func test_03_an_errand_that_runs_out_of_time_is_not_a_give_up() -> void:
	var b: BotBrain = _brain()
	var tasks: BotTasks = BotTasks.new()
	tasks.brain = b
	var shop: Node3D = Node3D.new()
	add_child_autofree(shop)
	# on the way (hold 0), or at the shop with its hold just reset for a weapon swap: the time is up
	var e: Dictionary = {"node": shop, "kind": "perk", "action": "buy", "label": "drink Ironhide Stout (2500 Scrip)", "hold": 0.0,
		"until": b.squad.time() - 0.1}
	assert_eq(tasks.run(e, 1.0 / 60.0), "failed", "the errand ends")
	assert_false(e.has("why"), "with no reason to leave the shop alone")
	b.task = e
	b.finish_task(false)
	assert_false(b.shop_skipped(shop), "it may set out again at the next think (it is nearer now)")
	assert_eq(b.give_up_note(), "")


# ================================================================== 4: plain snow prints, left and right

func test_04_a_walker_with_clean_boots_alternates_its_feet_in_the_snow() -> void:
	var g: GoreFx = Effects.gore
	_box("SnowField", Vector3(0, 299.5, 140), Vector3(40, 1, 40), "snow")
	await _settle()
	var p: Node3D = Node3D.new()
	p.add_to_group(&"players")
	add_child_autofree(p)
	var facing: Vector3 = Vector3.RIGHT
	var right: Vector3 = facing.cross(Vector3.UP).normalized()
	var sides: Array[float] = []
	for i: int in 6:
		g.new_frame()
		var at: Vector3 = Vector3(float(i) * 0.6 - 2.0, 300.0, 140.0)
		g.footfall(p, at, facing)   # left = -1, "alternate": what RemoteBody sends for a teammate or a squad bot
		sides.append(signf((g.last_xf.origin - at).dot(right)))
	assert_eq(g.live(GoreFx.SNOW), 6, "six plain prints")
	for i: int in 5:
		assert_ne(sides[i], sides[i + 1], "print %d and %d are not the same foot" % [i, i + 1])


# ================================================================== 5: the squad forgets a live power-up

func test_05_a_collected_power_up_takes_its_own_entry_off_the_board() -> void:
	var squad: BotSquad = autofree(BotSquad.new())
	var bb: BotBlackboard = squad.blackboard
	var live: PowerupPickup = autofree(PowerupPickup.new())
	var taken: PowerupPickup = autofree(PowerupPickup.new())
	bb.add_powerup(live, &"resupply", Vector3(0, 0, 0), 1.0)
	bb.add_powerup(taken, &"resupply", Vector3(30, 0, 0), 2.0)
	taken.set("_taken", true)   # (PowerupPickup._on_body_entered: taken, then `collected`, then freed)
	squad._on_powerup_collected(&"resupply", 7)   # (the merge: blackboard.remove_powerup_at(id, Vector3.INF), the first entry of that id)
	assert_true(bb.powerups.has(live.get_instance_id()), "the pickup still on the ground stays on the board")
	assert_false(bb.powerups.has(taken.get_instance_id()), "the one that was taken leaves it")
	# a timed effect running out (GLBus.powerup_expired) is no pickup going: nothing on the board is its business
	var ds: PowerupPickup = autofree(PowerupPickup.new())
	bb.add_powerup(ds, &"double_scrip", Vector3(5, 0, 5), 3.0)
	assert_false(FileAccess.get_file_as_string("res://gravelight/bots/bot_squad.gd").contains("powerup_expired.connect"),
		"the squad takes nothing off the board when an effect ends")
	# a power-up applied with no pickup of its own (a Magpie drop) while another of its kind lies on the ground
	squad._on_powerup_collected(&"double_scrip", 0)
	assert_true(bb.powerups.has(ds.get_instance_id()), "a live pickup is not forgotten for it")
	# a milestone drop that ran out: taken (PowerupPickup._process), applied for nobody (by 0)
	ds.set("_taken", true)
	squad._on_powerup_collected(&"double_scrip", 0)
	assert_false(bb.powerups.has(ds.get_instance_id()))


# ================================================================== 6: prints from things that are not steps

func test_06_only_a_stride_lays_a_print() -> void:
	var g: GoreFx = Effects.gore
	_box("SnowField", Vector3(0, 299.5, 200), Vector3(20, 1, 20), "snow")
	await _settle()
	var p: Player = _player(Vector3(0, 300.0, 200))
	g.new_frame()
	var before: int = g.live(GoreFx.SNOW)
	p._footstep(-8.0)   # going prone, landing, a mantle, a wall run, a jump, a slide: the step sound, not a step
	assert_eq(g.live(GoreFx.SNOW), before, "the sound of going prone lays no print")
	g.new_frame()
	p._footstep(-8.0, true)
	assert_eq(g.live(GoreFx.SNOW), before + 1, "a stride of the walk lays one")


# ================================================================== 7: wall blood on Map 0

func test_07_blood_on_a_plain_wall_of_map_0_takes_the_stone_look() -> void:
	var g: GoreFx = Effects.gore
	_box("Mauer", Vector3(0, 301.5, -260), Vector3(8, 4, 0.3))
	var wainscot: StaticBody3D = _box("Mauer2", Vector3(40, 301.5, -260), Vector3(8, 4, 0.3), "wood")
	await _settle()
	var prof: PackedFloat32Array = PackedFloat32Array()
	prof.resize(GoreFx.P_COUNT)
	prof[GoreFx.P_REACH] = 3.0
	prof[GoreFx.P_SIZE_MIN] = 0.2
	prof[GoreFx.P_SIZE_MAX] = 0.4
	g._exit_spatter(Vector3(0, 301.5, -259.0), Vector3(0, 0, -1), prof)
	assert_eq(int(g.stats["walls"]), 1, "the wall took a mark")
	assert_eq(g.last_ground(), GoreFx.G_STONE, "plaster, not the floor's boards (Map 0's default floor is wood)")
	g.new_frame()
	g._exit_spatter(wainscot.global_position + Vector3(0, 0, 1.0), Vector3(0, 0, -1), prof)
	assert_eq(int(g.stats["walls"]), 2)
	assert_eq(g.last_ground(), GoreFx.G_WOOD, "a wall that says wood keeps the wood look")


# ================================================================== 8: blood on a gun that is not in hand

func test_08_blood_goes_with_the_gun_that_is_given_up() -> void:
	var p: Player = _player(Vector3(0, 320.0, 0))
	var h: WeaponHolder = p.weapons
	assert_not_null(h.blood, "the local player's holder has its GunBlood")
	if h.blood == null:
		return
	var gb: GunBlood = h.blood
	var first: StringName = h.current().id
	gb.kill_at(Vector3(0, 1.6, -1.0), Vector3(0, 1.6, 0))
	assert_gt(gb.amount_of(first), 0.0, "a close kill marks the gun in hand")
	# the Crucible takes the only gun: empty hands
	h.remove_current()
	assert_null(h.current())
	assert_eq(gb.amount_of(first), 0.0, "the gun went into the Crucible: its blood is not kept for the next gun of that kind")
	gb.takedown()
	assert_eq(gb.amount(GunBlood.GUN), 0.0, "empty hands: a takedown marks no gun")
	assert_eq(gb.amount_of(first), 0.0, "and not the gun that was in hand before")
	# a trade at a wall with the slots full: the gun in hand is given up, the one put away is kept
	h.give_weapon(&"m1911")
	h.give_weapon(&"mp40")
	assert_eq(h.slots.size(), h.max_slots(), "two guns: the slots are full")
	h.current_index = 0
	h.call("_rebuild_gun")
	gb.kill_at(Vector3(0, 1.6, -1.0), Vector3(0, 1.6, 0))
	h.current_index = 1
	h.call("_rebuild_gun")
	gb.kill_at(Vector3(0, 1.6, -1.0), Vector3(0, 1.6, 0))
	assert_gt(gb.amount_of(&"mp40"), 0.0)
	h.give_weapon(&"thompson")
	assert_null(h.find_weapon(&"mp40"), "the MP 40 was traded for the wall's gun")
	assert_eq(gb.amount_of(&"mp40"), 0.0, "its blood went with it")
	assert_gt(gb.amount_of(&"m1911"), 0.0, "the pistol put away keeps its own")
	assert_eq(gb.amount(GunBlood.GUN), 0.0, "the new gun is clean")


# ================================================================== 9: far remote bodies

func test_09_a_remote_body_far_from_the_camera_lays_no_prints() -> void:
	var g: GoreFx = Effects.gore
	_box("SnowField", Vector3(0, 299.5, 260), Vector3(30, 1, 30), "snow")
	await _settle()
	var who: Node3D = Node3D.new()
	who.add_to_group(&"players")
	add_child_autofree(who)
	who.global_position = Vector3(0, 300.0, 260)
	var b: RemoteBody = RemoteBody.new()
	who.add_child(b)
	b.setup(&"dutch", 41)
	var cam: Camera3D = Camera3D.new()
	add_child_autofree(cam)
	cam.global_position = Vector3(0, 301.6, 320)
	cam.make_current()
	for i: int in 90:
		g.new_frame()
		b.update_pose(1.0 / 60.0, 4.0, 0.0, FLOOR)
	assert_eq(int(g.stats["footfalls"]), 0, "60 m from the camera: no ray, no slot in the print ring (the step sound's own 20 m test)")
	cam.global_position = Vector3(0, 301.6, 266)
	for i: int in 90:
		g.new_frame()
		b.update_pose(1.0 / 60.0, 4.0, 0.0, FLOOR)
	assert_gt(int(g.stats["footfalls"]), 2, "6 m from it: a print at each step")


# ================================================================== 10: the shop-floors smoke on nothing

func test_10_a_judged_run_needs_a_walk_test() -> void:
	var probe: GDScript = load("res://gravelight/tools_src/probe_shop_floors.gd") as GDScript
	assert_false(bool(probe.call("judged_pass", {}, 0, 3)), "no walk test at all is not a pass (it was 0 == 0)")
	assert_true(bool(probe.call("judged_pass", {"used": 12}, 12, 3)), "every walk used its shop")
	assert_true(bool(probe.call("judged_pass", {"used": 10, "excused": 1, "gave up far off": 1}, 12, 3)), "T-388's rule stands: excused and far-off give-ups count")
	assert_false(bool(probe.call("judged_pass", {"used": 8, "gave up far off": 4}, 12, 3)), "above max_far_giveups: fail")
	assert_false(bool(probe.call("judged_pass", {"used": 11, "wrong floor": 1}, 12, 3)), "a bot on the wrong floor: fail")


# ================================================================== 11, 12: a stale note, a home path

func test_11_the_bench_note_says_what_the_values_do() -> void:
	var bc: Dictionary = BotAIData.table("economy")["bench"]
	assert_true(bool(bc["first_part_skips_reteach_save"]) and int(bc["keep_scrip"]) == 500, "T-388: the two money rules are on")
	assert_false(str(bc["_t382_doc"]).contains("are off"), "so the T-382 note must not say they are off")


func test_12_the_render_lock_is_not_a_home_path() -> void:
	for f: String in ["res://tools/wsl_u28_gore_shots.sh", "res://tools/wsl_perf_flight.sh"]:
		var src: String = FileAccess.get_file_as_string(f)
		assert_ne(src, "", f + " is read")
		assert_false(src.contains("/Users/"), f + ": no hard-coded home path (CLAUDE.md)")
		assert_true(src.contains("--git-common-dir"), f + ": the lock's folder comes from the main checkout of this repository")


# ================================================================== 13: the script error at every start

func test_13_the_boot_line_reads_the_render_thread_safely() -> void:
	# Play.bat starts the game with `--render-thread separate`: the engine then never defines the project setting
	# (probed headless with that option: has_setting false, and the option is not in OS.get_cmdline_args())
	assert_eq(GLSettings.render_thread_name(null), "set on the command line (--render-thread)", "no setting: no int(null), and no guess")
	assert_eq(GLSettings.render_thread_name(0), "unsafe")
	assert_eq(GLSettings.render_thread_name(1), "safe", "the project setting when the engine has one")
	assert_eq(GLSettings.render_thread_name(2), "separate")
	assert_eq(GLSettings.render_thread_name(7), "separate", "out of range is clamped, as before")
	var line: String = GLSettings.boot_line()
	assert_string_contains(line, "[GLSettings] ", "the line it was meant to print")
	assert_string_contains(line, "| render thread ")


# ================================================================== follow-up: "Kaltenbrunn's Crucible has no bot spot"

func test_14_the_shop_survey_opens_the_zones_no_door_opens() -> void:
	# The survey opened every door and called that every room open. Kaltenbrunn's Core Vault (I_CORE) is opened by no
	# door (the Resonance Pylons open it: pylon.gd), so its navmesh layer stayed out of the bots' mask and the
	# Crucible in it read "no spot" on a map where a squad bot walks up to it and uses it once the vault is open.
	var probe: GDScript = load("res://gravelight/tools_src/probe_shop_floors.gd") as GDScript
	var zones: Array = ["A_YARD", "H_LAB", "I_CORE"]
	assert_eq(Array(probe.call("zones_to_open", zones, ["A_YARD", "H_LAB"], PackedStringArray())), ["I_CORE"], "the zone no door opened is opened by the survey")
	assert_eq(Array(probe.call("zones_to_open", zones, zones, PackedStringArray())), [], "every zone open: nothing to do")
	assert_eq(Array(probe.call("zones_to_open", zones, ["A_YARD"], PackedStringArray(["H_LAB"]))), ["I_CORE"], "--shut keeps a door's zone shut")
	# and the fact the finding rests on: no door of the map opens the vault, the pylons do
	var scene: String = FileAccess.get_file_as_string("res://gravelight/maps/map01_kaltenbrunn/map01.tscn")
	assert_string_contains(scene, 'opens_zone = &"H_LAB"', "the scene's doors are read")
	var re: RegEx = RegEx.create_from_string('(opens_zone = &"I_CORE")|(also_opens = PackedStringArray\\([^)]*I_CORE)')
	assert_null(re.search(scene), "Kaltenbrunn: no door opens the Core Vault")
	assert_string_contains(FileAccess.get_file_as_string("res://gravelight/world/pylon.gd"), 'open_zone(&"I_CORE")', "the pylons open it")


# ================================================================== follow-up 2: Map 0's second bake

func test_15_map00s_breach_open_navmesh_is_the_first_one_with_the_breach_open() -> void:
	# gen_map00 freed every bake-only piece before the second bake, so "NavigationBreachOpen" (swapped in when both
	# cellars are open) had no edge carve: 6,800 m2 of navmesh beyond the fence against the first bake's 2,172, joined to
	# the grounds through the spawn pockets. A bot's path to the airfield left the map through a pocket and read "no
	# way there". Now only the breach's own cut goes before the second bake.
	var tool: GDScript = load("res://gravelight/tools_src/probe_map00_bakes.gd") as GDScript
	var map: Node = (load("res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate()
	var sets: Array = []
	var beyond: Array[float] = []
	for rn: String in ["Navigation", "NavigationBreachOpen"]:
		var r: NavigationRegion3D = map.get_node(rn) as NavigationRegion3D
		var ps: Dictionary = tool.call("polys", r.navigation_mesh, r.transform)
		sets.append(ps)
		var out: float = 0.0
		for k: String in ps.keys():
			if str(tool.call("place", (ps[k] as Array)[1])) == "beyond the grounds' edge":
				out += float((ps[k] as Array)[0])
		beyond.append(out)
	assert_gt(beyond[0], 1000.0, "the first bake's pockets, track and launch site lie beyond the edge")
	assert_almost_eq(beyond[1], beyond[0], 0.5, "the breach-open bake has no more navmesh beyond the grounds' edge than the first (m2)")
	var differ: int = 0
	var elsewhere: PackedStringArray = []
	for pair: Array in [[sets[1], sets[0]], [sets[0], sets[1]]]:
		for k2: String in (pair[0] as Dictionary).keys():
			if (pair[1] as Dictionary).has(k2):
				continue
			differ += 1
			var c: Vector3 = ((pair[0] as Dictionary)[k2] as Array)[1]
			if c.y > -1.0 or c.x < 18.0 or c.x > 32.0 or c.z < 12.0 or c.z > 32.0:
				elsewhere.append(str(c.snapped(Vector3(0.1, 0.1, 0.1))))
	assert_gt(differ, 0, "the two bakes do differ: the breach is open in the second")
	assert_eq(elsewhere.size(), 0, "and only in the cellars round the breach (x 18..32, z 12..32): %s" % ", ".join(elsewhere.slice(0, 8)))
	# the breach itself: shut in the first bake (the way round is by the taproom), a few steps in the second
	var lens: Array[float] = []
	var rids: Array[RID] = []
	for rn2: String in ["Navigation", "NavigationBreachOpen"]:
		var r2: NavigationRegion3D = map.get_node(rn2) as NavigationRegion3D
		var m: RID = NavigationServer3D.map_create()
		NavigationServer3D.map_set_cell_size(m, r2.navigation_mesh.cell_size)
		NavigationServer3D.map_set_cell_height(m, r2.navigation_mesh.cell_height)
		NavigationServer3D.map_set_active(m, true)
		var reg: RID = NavigationServer3D.region_create()
		NavigationServer3D.region_set_map(reg, m)
		NavigationServer3D.region_set_transform(reg, r2.transform)
		NavigationServer3D.region_set_navigation_mesh(reg, r2.navigation_mesh)
		rids.append(reg)
		rids.append(m)
	for f: int in 120:   # (a new map answers once the server has built its regions, which it does over some frames)
		await get_tree().process_frame
		if NavigationServer3D.map_get_iteration_id(rids[1]) == 0 or NavigationServer3D.map_get_iteration_id(rids[3]) == 0:
			continue
		if NavigationServer3D.map_get_closest_point(rids[1], Vector3(22.4, -3.2, 19.0)).y < -1.0 and NavigationServer3D.map_get_closest_point(rids[3], Vector3(22.4, -3.2, 19.0)).y < -1.0:
			break
	for mi: int in [1, 3]:
		NavigationServer3D.map_force_update(rids[mi])
		lens.append(float(tool.call("path_len", NavigationServer3D.map_get_path(rids[mi], Vector3(22.4, -3.2, 19.0), Vector3(25.6, -3.2, 20.25), true))))
	for rid: RID in rids:
		NavigationServer3D.free_rid(rid)
	assert_gt(lens[0], 20.0, "the first bake: no path through the breach (%.1f m round)" % lens[0])
	assert_between(lens[1], 2.0, 6.0, "the second: straight through it (%.1f m)" % lens[1])
	map.free()
	# the generator: only the breach's cut is named to go before the second bake
	var gen: String = FileAccess.get_file_as_string("res://gravelight/tools_src/gen_map00.gd")
	assert_string_contains(gen, 'const BREACH_ONLY: PackedStringArray = ["BreachNavCut"]')
	assert_lt(gen.find("if BREACH_ONLY.has(String(n.name)):"), gen.find("\t_bake_breach_open()\n"), "freed before the second bake")
	assert_gt(gen.find("for n2: Node in _bake_only:"), gen.find("\t_bake_breach_open()\n"), "the rest after it")


func test_16_the_shut_navmesh_leaves_the_map_when_the_breach_opens() -> void:
	# Map 0, the real meshes and the three links across the firebreak's mouth, on a navigation map of the test's own:
	# after the swap a path from the Inn's yard must still reach the airfield. With the shut region only disabled
	# (and still on the map) the links bound to its polygons and the path ended on the firebreak.
	var tool: GDScript = load("res://gravelight/tools_src/probe_map00_bakes.gd") as GDScript
	var map: Node = (load("res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate()
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var m: RID = NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(m, 0.25)
	NavigationServer3D.map_set_cell_height(m, 0.25)
	NavigationServer3D.map_set_use_async_iterations(m, false)
	NavigationServer3D.map_set_active(m, true)
	var names: Dictionary = {"Navigation": "Shut", "NavigationBreachOpen": "Open", "NavigationAirfield": "Field"}
	for rn: String in names.keys():
		var src: NavigationRegion3D = map.get_node(rn) as NavigationRegion3D
		var r: NavigationRegion3D = NavigationRegion3D.new()
		r.name = str(names[rn])
		r.navigation_mesh = src.navigation_mesh
		r.enabled = src.enabled
		r.set_navigation_map(m)
		holder.add_child(r)
	var link_ids: Array[RID] = []
	for ln: Node in map.find_children("*", "NavigationLink3D", true, false):
		var lid: RID = NavigationServer3D.link_create()
		NavigationServer3D.link_set_map(lid, m)
		NavigationServer3D.link_set_bidirectional(lid, (ln as NavigationLink3D).bidirectional)
		NavigationServer3D.link_set_start_position(lid, (ln as NavigationLink3D).start_position)
		NavigationServer3D.link_set_end_position(lid, (ln as NavigationLink3D).end_position)
		link_ids.append(lid)
	assert_eq(link_ids.size(), 3, "the firebreak's three mouth links")
	# and the map's climb links (the watchtower's ladders, the cellar hatch), as MapRoot spawns them
	for cl: NavigationLink3D in ClimbLink.spawn_all(holder, &"map00_crossroads", {}):
		cl.set_navigation_map(m)
	var s: SealedPassage = SealedPassage.new()
	s.nav_swap_off = NodePath("../Shut")
	s.nav_swap_on = NodePath("../Open")
	holder.add_child(s)
	var yard: Vector3 = Vector3(13.4, 0.0, 15.1)
	var box: Vector3 = Vector3(-75.0, 0.5, 12.8)
	var foot: Vector3 = Vector3(5.4, 0.0, 42.1)      # Climb_Tower, from the yard to the watchtower's landing
	var landing: Vector3 = Vector3(5.4, 6.2, 43.35)
	var ends: Array[float] = []
	var up_dead: Array[float] = []
	var up_bot: Array[float] = []
	for phase: int in 2:
		if phase == 1:
			s.open()
		# Synchronize regions and links together before querying. The server
		# can publish the cellar mesh a frame before it binds the ladder links.
		await get_tree().physics_frame
		NavigationServer3D.map_force_update(m)
		for f: int in 120:
			await get_tree().process_frame
			if NavigationServer3D.map_get_iteration_id(m) == 0:
				continue
			# A completed region bake may predate the four climb links.
			# Wait for the complete map, then test both masks below.
			if NavigationServer3D.map_get_links(m).size() != 7:
				continue
			var across: float = float(tool.call("path_len", NavigationServer3D.map_get_path(m, Vector3(22.4, -3.2, 19.0), Vector3(25.6, -3.2, 20.25), true)))
			if (phase == 0 and across > 20.0) or (phase == 1 and across > 2.0 and across < 6.0):
				break
		var p: PackedVector3Array = NavigationServer3D.map_get_path(m, yard, box, true)
		ends.append(p[p.size() - 1].distance_to(box) if not p.is_empty() else INF)
		var pd: PackedVector3Array = NavigationServer3D.map_get_path(m, foot, landing, true, 0x7FFFFFFF)
		up_dead.append(pd[pd.size() - 1].distance_to(landing) if not pd.is_empty() else INF)
		var pb: PackedVector3Array = NavigationServer3D.map_get_path(m, foot, landing, true, ClimbLink.WALK_MASK)
		up_bot.append(pb[pb.size() - 1].distance_to(landing) if not pb.is_empty() else INF)
	assert_lt(ends[0], 1.0, "breach shut: the yard's path reaches the airfield ammo box")
	assert_lt(ends[1], 1.0, "breach open: it still does (it ended %.1f m short)" % ends[1])
	assert_lt(up_dead[0], 1.0, "breach shut: the dead's path climbs the watchtower's ladder")
	assert_lt(up_dead[1], 1.0, "breach open: it still does (it ended %.1f m short)" % up_dead[1])
	assert_gt(up_bot[0], 3.0, "breach shut: a bot's path does not take the ladder")
	assert_gt(up_bot[1], 3.0, "breach open: nor then")
	assert_false(NavigationServer3D.region_get_map((holder.get_node("Shut") as NavigationRegion3D).get_rid()).is_valid(), "the shut region is off the navigation map")
	assert_true((holder.get_node("Open") as NavigationRegion3D).enabled and not (holder.get_node("Shut") as NavigationRegion3D).enabled)
	for lid2: RID in link_ids:
		NavigationServer3D.free_rid(lid2)
	holder.remove_child(s)
	s.free()
	for c: Node in holder.get_children():
		holder.remove_child(c)
		c.free()
	NavigationServer3D.free_rid(m)
	map.free()


func test_17_a_map_without_zone_layers_keeps_its_ladders_off_the_bots_walk_layer() -> void:
	# Map 0 has no zone layers: its original climb links were on layer 1,
	# the layer a bot walks, and a bot cannot climb. They stay in the director's mask (every layer on such a map).
	var holder: Node3D = Node3D.new()
	add_child_autofree(holder)
	var links: Array[NavigationLink3D] = ClimbLink.spawn_all(holder, &"map00_crossroads", {})
	assert_eq(links.size(), 5, "two tower climbs, cellar, choir loft and the control tower (T-613)")
	var director: ZombieDirector = ZombieDirector.new()
	director.recompute_nav_mask()
	for l: NavigationLink3D in links:
		assert_eq(l.navigation_layers & ClimbLink.WALK_MASK, 0, "%s is not on a layer a bot walks" % l.name)
		assert_ne(l.navigation_layers & director.nav_mask, 0, "%s is on a layer the dead use" % l.name)
	director.free()
	# a map with zone layers is as it was: the zone's climb bit
	var holder2: Node3D = Node3D.new()
	add_child_autofree(holder2)
	var zoned: Array[NavigationLink3D] = ClimbLink.spawn_all(holder2, &"map01_kaltenbrunn", {"A_MINEHEAD": 3})
	assert_gt(zoned.size(), 0)
	for l2: NavigationLink3D in zoned:
		assert_eq(l2.navigation_layers, ClimbLink.climb_bit(3), "%s on its zone's climb layer" % l2.name)
