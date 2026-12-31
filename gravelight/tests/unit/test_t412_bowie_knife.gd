extends GutTest
## T-412 (the owner, 2026-12-10: "add bowie knife and more gore with knife take downs", "a good chance to work on
## knifing animation"): the Bowie (weapons.json melee "bowie", melee.json upgrade.order, WeaponModels._w_bowie, its
## chalk from map00.json wall_buy_spawns, buying it at a WallBuy and the co-op forward of set_melee), the knife swings
## (KnifeAnim: slash / backhand / stab, light and heavy sets; the swing's rules untouched), the swing on the perk, and
## the knife's gore by the Gore setting (KnifeGore: Off nothing, Low the decal only, Full the cut, the spray, the
## artery, the lens; the takedown's pull-out).

const DT: float = 1.0 / 60.0

var _gore0: String
var _host: Node3D
var _sp: ZombieSpawn
var _p: Player


func before_each() -> void:
	_gore0 = str(GLSettings.values.get("gore", "full"))
	GLSettings.values["gore"] = "full"
	_host = Node3D.new()
	add_child_autofree(_host)
	_sp = ZombieSpawn.new()
	_host.add_child(_sp)
	GameState.player_ids = [1]
	PerkManager.reset_match()
	Economy.reset(GameState.player_ids)


func after_each() -> void:
	GLSettings.values["gore"] = _gore0
	PerkManager.reset_match()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _zombie(at: Vector3 = Vector3(0, 0, -1.5), health: float = 5000.0) -> Zombie:
	var z: Zombie = Zombie.new()
	_host.add_child(z)
	_sp.global_position = at
	z.activate({"enemy_id": "ganger", "tier": "walk", "health": health, "variant": "soldier"}, _sp, null)
	z.global_position = at
	z.state = Zombie.State.CHASE
	return z


func _player() -> Player:
	_p = Player.new()
	_p.player_id = 1
	add_child_autofree(_p)
	_p.set_physics_process(false)
	_p.set_process_unhandled_input(false)
	_p.bot_driven = false
	_p.is_local = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return _p


static func _shown(list: Array[MeshInstance3D]) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for d: MeshInstance3D in list:
		if is_instance_valid(d) and d.visible and d.is_inside_tree():
			out.append(d)
	return out


# ---------------------------------------------------------------- the Bowie

func test_the_row_sits_between_the_trench_knife_and_the_etool() -> void:
	var m: Dictionary = GLData.table("weapons")["melee"]
	var b: Dictionary = m["bowie"]
	var t: Dictionary = m["trench_knife"]
	var e: Dictionary = m["etool"]
	assert_gt(float(b["damage"]), float(t["damage"]), "harder than the trench knife")
	assert_lt(float(b["damage"]), float(e["damage"]), "softer than the E-Tool")
	assert_eq(int(b["wall_price"]), 3000)
	assert_eq(int(b["targets"]), 1)
	for k: String in ["swing", "lunge_range", "lunge_distance", "reach", "arc_deg"]:
		assert_true(b.has(k), "bowie has %s" % k)
	assert_eq(GLData.table("melee")["upgrade"]["order"], ["trench_knife", "bowie", "etool"], "the upgrade order")
	assert_eq(CloseQuarters.best_melee(["trench_knife", "bowie"]), &"bowie")
	assert_eq(CloseQuarters.best_melee(["trench_knife", "bowie", "etool"]), &"etool", "the E-Tool still tops it")
	assert_true(AudioDirector.has_sound(str(b["sound_swing"])) and AudioDirector.has_sound(str(b["sound_hit"])), "its own swing and hit")
	assert_true(AudioDirector.has_sound("knife_slash") and AudioDirector.has_sound("knife_gush"), "the knife gore's sounds")


func test_the_model() -> void:
	assert_true(WeaponModels.known_ids().has("bowie"))
	var mdl: Node3D = WeaponModels.build(&"bowie")
	add_child_autofree(mdl)
	var mis: Array[Node] = mdl.find_children("*", "MeshInstance3D", true, false)
	assert_gt(mis.size(), 0, "a built model")
	var surfaces: int = 0
	var span: AABB = AABB()
	for n: Node in mis:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			surfaces += mi.mesh.get_surface_count()
			span = span.merge(mi.transform * mi.mesh.get_aabb())
	assert_gte(surfaces, 4, "several materials (steel, brass, leather, wood; the builder merges by material): %d" % surfaces)
	assert_gt(span.size.z, 0.38, "a long knife, guard to point (%.2f m)" % span.size.z)
	var muzzle: Node3D = mdl.find_child("Muzzle", true, false) as Node3D
	assert_not_null(muzzle, "its point marker")
	if muzzle != null:
		assert_lt(muzzle.position.z, -0.25, "a long blade, point to -Z")
	var chalk: Node3D = WeaponModels.build_chalk(&"bowie", 1.05)
	add_child_autofree(chalk)
	assert_gt(chalk.find_children("*", "MeshInstance3D", true, false).size(), 0, "the chalk outline is traced from it")


func test_the_chalk_on_map_0_is_data() -> void:
	var rows: Array = GLData.load_json(ClimbLink.json_path_for(&"map00_crossroads")).get("wall_buy_spawns", [])
	var row: Dictionary = {}
	for r: Dictionary in rows:
		if str(r.get("weapon", "")) == "bowie":
			row = r
	assert_false(row.is_empty(), "map00.json lists the Bowie's chalk")
	var spot: Array = load("res://gravelight/tools_src/gen_map00_church.gd").WALL_SPOT
	assert_almost_eq(ClimbLink._v3(row["pos"]), spot[0] as Vector3, Vector3(0.01, 0.01, 0.01), "on the T-411 tunnel's chalk wall")
	assert_almost_eq(float(row.get("yaw", 0.0)), float(spot[1]), 0.01, "facing into the store chamber")
	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	var made: Array[WallBuy] = WallBuy.spawn_all(root, &"map00_crossroads")
	assert_eq(made.size(), rows.size())
	var wb: WallBuy = null
	for w: WallBuy in made:
		if w.weapon_id == &"bowie":
			wb = w
	assert_not_null(wb)
	if wb != null:
		assert_eq(String(wb.name), str(row["name"]), "named from the row: the same node path on every peer")
		assert_almost_eq(wb.position, ClimbLink._v3(row["pos"]), Vector3(0.001, 0.001, 0.001))
		assert_eq(wb.price(), 3000)
	assert_eq(WallBuy.spawn_all(root, &"map04d_mondlicht").size(), 0, "a map whose 'wall_buys' is the old id list builds nothing")


func test_buying_it_and_the_step_down_rule() -> void:
	var p: Player = _player()
	var wb: WallBuy = WallBuy.new()
	wb.weapon_id = &"bowie"
	add_child_autofree(wb)
	p.weapons.melee_id = &"trench_knife"
	assert_true(wb.can_interact(p), "a trench knife can buy the Bowie")
	assert_string_contains(wb.get_prompt(p), "Bowie Knife")
	Economy.grant_raw(1, 5000)
	var before: int = Economy.get_scrip(1)
	wb.interact(p)
	assert_eq(p.weapons.melee_id, &"bowie", "set_melee: the knife is the Bowie now")
	assert_eq(before - Economy.get_scrip(1), 3000, "for 3000")
	assert_false(wb.can_interact(p), "owned: the chalk is closed")
	p.weapons.melee_id = &"etool"
	assert_false(wb.can_interact(p), "no buying a step down from the E-Tool")
	assert_true(WallBuy.melee_owned(&"etool", &"bowie"))
	assert_false(WallBuy.melee_owned(&"trench_knife", &"bowie"))
	assert_false(WallBuy.melee_owned(&"bowie", &"etool"), "the E-Tool's chalk still sells to a Bowie")
	assert_false(WallBuy.melee_owned(&"coal_shovel", &"bowie"), "a weapon outside the order buys")


func test_set_melee_is_forwarded_by_a_coop_client() -> void:
	# a client's inventory changes are the host's to decide: set_melee goes through the forwarded inventory ops (INV_OPS)
	assert_true(NetMatch.INV_OPS.has("set_melee"), "set_melee is one of the host-decided inventory ops")
	var src: String = (load("res://gravelight/weapons/weapon_holder.gd") as GDScript).source_code
	var at: int = src.find("func set_melee(")
	assert_gt(at, 0)
	assert_true(src.substr(at, 160).contains("_forward_op(&\"set_melee\""), "and set_melee forwards itself")


# ---------------------------------------------------------------- the swings

func test_the_swings_alternate_and_a_lunge_stabs() -> void:
	assert_eq(KnifeAnim.next_variant(KnifeAnim.BACKHAND, 0.2, false), KnifeAnim.SLASH, "after a backhand, a slash")
	assert_eq(KnifeAnim.next_variant(KnifeAnim.SLASH, 0.2, false), KnifeAnim.BACKHAND, "after a slash, the backhand")
	assert_eq(KnifeAnim.next_variant(KnifeAnim.SLASH, 3.0, false), KnifeAnim.SLASH, "a pause starts again on a slash")
	assert_eq(KnifeAnim.next_variant(KnifeAnim.SLASH, 0.2, true), KnifeAnim.STAB, "a lunge is a stab")
	assert_eq(KnifeAnim.set_for(&"trench_knife"), "light")
	assert_eq(KnifeAnim.set_for(&"bowie"), "heavy", "the Bowie swings the heavier set")


func test_the_keys_cross_the_view_the_right_way() -> void:
	for set_name: String in ["light", "heavy"]:
		var sl: Array = KnifeAnim.keys(set_name, KnifeAnim.SLASH)
		var bh: Array = KnifeAnim.keys(set_name, KnifeAnim.BACKHAND)
		var st: Array = KnifeAnim.keys(set_name, KnifeAnim.STAB)
		assert_gte(sl.size(), 4)
		# anticipation left then follow-through right for the slash; the mirror for the backhand; the stab goes out
		assert_lt(KnifeAnim.sample(sl, 0.15)[0], KnifeAnim.sample(sl, 0.42)[0], "%s slash: left to right" % set_name)
		assert_gt(KnifeAnim.sample(bh, 0.15)[0], KnifeAnim.sample(bh, 0.42)[0], "%s backhand: right to left" % set_name)
		assert_lt(KnifeAnim.sample(st, 0.3)[2], KnifeAnim.sample(st, 0.0)[2] - 0.2, "%s stab: thrust out" % set_name)
		# it starts and ends at rest, low right, where the gun comes back
		for ks: Array in [sl, bh, st]:
			var a: PackedFloat32Array = KnifeAnim.sample(ks, 0.0)
			var b: PackedFloat32Array = KnifeAnim.sample(ks, 1.0)
			assert_gt(a[0], 0.1)
			assert_gt(b[0], 0.1)
			assert_lt(b[1], -0.2)
	# the heavy set draws back further than the light one
	assert_gt(absf(KnifeAnim.sample(KnifeAnim.keys("heavy", KnifeAnim.SLASH), 0.2)[4]), absf(KnifeAnim.sample(KnifeAnim.keys("light", KnifeAnim.SLASH), 0.15)[4]) - 0.01)
	var hk_l: Array = KnifeAnim.hit_kick(&"trench_knife")
	var hk_h: Array = KnifeAnim.hit_kick(&"bowie")
	assert_gt(float(hk_h[0]), float(hk_l[0]), "the Bowie lands with the bigger nudge")


func test_the_curve_is_smooth() -> void:
	var ks: Array = KnifeAnim.keys("light", KnifeAnim.SLASH)
	var prev: PackedFloat32Array = KnifeAnim.sample(ks, 0.0)
	var worst: float = 0.0
	for i: int in range(1, 121):
		var cur: PackedFloat32Array = KnifeAnim.sample(ks, float(i) / 120.0)
		worst = maxf(worst, Vector3(cur[0] - prev[0], cur[1] - prev[1], cur[2] - prev[2]).length())
		prev = cur
	assert_lt(worst, 0.045, "no jump between frames (%.3f m at most per 1/120 of the swing: the strike itself is the fastest stretch)" % worst)


func test_the_swing_rules_are_untouched_without_the_tonic() -> void:
	var p: Player = _player()
	var h: WeaponHolder = p.weapons
	h.set_process(false)
	h.set_physics_process(false)
	h.melee_id = &"trench_knife"
	h.call("_tick_melee", DT, true)
	var md: Dictionary = GLData.table("weapons")["melee"]["trench_knife"]
	assert_almost_eq(float(h.get("_melee_swing")), float(md["swing"]), 0.0001, "the row's swing")
	assert_almost_eq(float(h.get("_melee_delay")), float(CloseQuarters.knife()["strike_delay_s"]), 0.0001, "the strike at melee.json's moment")
	h.set("_melee_t", 0.0)
	PerkManager.grant(1, &"cutthroat_kirsch")
	h.call("_tick_melee", DT, true)
	assert_almost_eq(float(h.get("_melee_swing")), float(md["swing"]) * 0.8, 0.0001, "Cutthroat Kirsch: the swing a fifth quicker")
	assert_almost_eq(float(h.get("_melee_delay")), float(CloseQuarters.knife()["strike_delay_s"]) * 0.8, 0.0001, "and its strike with it")


func test_the_viewmodel_poses_the_knife_from_the_keys() -> void:
	var p: Player = _player()
	var h: WeaponHolder = p.weapons
	h.set_process(false)
	h.set_physics_process(false)
	h.set_melee(&"bowie")
	h.set("_melee_swing", 0.5)
	h.set("_melee_t", 0.5 * (1.0 - 0.27))
	h.melee_variant = KnifeAnim.SLASH
	h.call("_animate", DT, false)
	var knife: Node3D = h.get("_knife")
	assert_true(knife.visible, "the knife is out")
	var want: Transform3D = KnifeAnim.pose(&"bowie", KnifeAnim.SLASH, 0.27)
	assert_almost_eq(knife.transform.origin, want.origin, Vector3(0.001, 0.001, 0.001), "at the key curve's point")


# ---------------------------------------------------------------- the gore, by the setting

func test_gore_off_draws_nothing() -> void:
	GLSettings.values["gore"] = "off"
	var z: Zombie = _zombie()
	var drew: PackedStringArray = KnifeGore.on_hit(z, true, null, Vector3.FORWARD, &"bowie", KnifeAnim.SLASH)
	assert_eq(drew.size(), 0, "Off: nothing")
	assert_eq(_shown(z._craters).size(), 0)
	assert_eq(KnifeGore.pull_out(z, null, &"bowie").size(), 0)


func test_gore_low_keeps_to_the_decal() -> void:
	GLSettings.values["gore"] = "low"
	var z: Zombie = _zombie()
	z.take_damage(10.0, &"torso", &"bowie", 0, &"melee")
	var drew: PackedStringArray = KnifeGore.on_hit(z, true, null, Vector3.FORWARD, &"bowie", KnifeAnim.SLASH)
	assert_eq(drew, PackedStringArray([KnifeGore.DECAL]), "Low: the body's wound decal, nothing thrown")
	assert_eq(_shown(z._craters).size(), 0, "no cut")
	assert_gt(_shown(z._decals).size(), 0, "the old decal")
	assert_eq(KnifeGore.pull_out(z, null, &"bowie").size(), 0, "no gush on Low")


func test_gore_full_opens_a_cut_along_the_blade() -> void:
	var z: Zombie = _zombie(Vector3(0, 0, -1.5))
	await get_tree().process_frame
	var drew: PackedStringArray = KnifeGore.on_hit(z, false, null, Vector3.FORWARD, &"bowie", KnifeAnim.SLASH)
	assert_true(drew.has(KnifeGore.WOUND), "the cut")
	assert_true(drew.has(KnifeGore.SPRAY), "the spray")
	assert_false(drew.has(KnifeGore.SPURT), "no artery on a hit that did not kill")
	var cuts: Array[MeshInstance3D] = _shown(z._craters)
	assert_eq(cuts.size(), 1)
	if cuts.size() == 1:
		var b: Basis = cuts[0].global_basis
		assert_gt(b.x.length(), b.y.length() * 3.0, "long and narrow: a slash, not a bullet hole")
		assert_gt(absf(b.x.normalized().dot(Vector3.RIGHT)), 0.9, "laid across the body the way the blade went")
		assert_gt(b.z.normalized().dot(Vector3.BACK), 0.9, "its face toward the swinger")
	var bowie_r: float = cuts[0].global_basis.x.length() if cuts.size() == 1 else 0.0
	var z2: Zombie = _zombie(Vector3(3, 0, -1.5))
	await get_tree().process_frame
	KnifeGore.on_hit(z2, false, null, Vector3.FORWARD, &"trench_knife", KnifeAnim.SLASH)
	var c2: Array[MeshInstance3D] = _shown(z2._craters)
	if c2.size() == 1:
		assert_gt(bowie_r, c2[0].global_basis.x.length(), "the Bowie's cut is the longer")


func test_gore_full_a_kill_opens_the_artery_and_the_pull_out_gushes() -> void:
	var z: Zombie = _zombie()
	await get_tree().process_frame
	var spurts0: int = int(Effects.gore.stats.get("spurts", 0))
	var drew: PackedStringArray = KnifeGore.on_hit(z, true, null, Vector3.FORWARD, &"trench_knife", KnifeAnim.STAB)
	assert_true(drew.has(KnifeGore.SPURT), "the artery")
	assert_true(drew.has(KnifeGore.DROPS), "drops off the wound")
	assert_eq(int(Effects.gore.stats.get("spurts", 0)), spurts0 + 1)
	assert_true(KnifeGore.pull_out(z, null, &"trench_knife").has(KnifeGore.GUSH), "the blade out: a gush")


func test_the_lens_takes_blood_only_for_a_local_human_close_by() -> void:
	var p: Player = _player()
	var scr: GoreScreen = Effects.gore.screen
	if scr == null:
		pass_test("no lens overlay in this run")
		return
	scr.clear()
	assert_true(KnifeGore.lens(p, p.camera.global_position + Vector3(0, 0, -1.0), 0.3), "close: on the lens")
	assert_gt(scr.amount(), 0.0)
	scr.clear()
	assert_false(KnifeGore.lens(p, p.camera.global_position + Vector3(0, 0, -12.0), 0.3), "far: not")
	p.is_bot = true
	assert_false(KnifeGore.lens(p, p.camera.global_position + Vector3(0, 0, -1.0), 0.3), "a bot has no lens")
	scr.clear()


func test_the_budgets_are_data() -> void:
	var k: Dictionary = KnifeGore.cfg()
	assert_false(k.is_empty(), "vfx.json gore.knife")
	for key: String in ["r_m", "stretch", "across", "mist", "drops", "kill_drops", "screen_kill", "screen_pull"]:
		assert_true(k.has(key), "knife gore %s" % key)
	assert_lte(float(k["screen_pull"]), float(Effects.vfx["gore"]["screen"]["max"]), "inside the lens's own cap")
	assert_lte(int(k["kill_drops"]), 24, "a kill throws no more drops than a heavy round")
