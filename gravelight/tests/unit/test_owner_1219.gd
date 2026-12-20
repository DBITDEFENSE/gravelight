extends GutTest
## The owner's pass of 2026-12-19:
##   the knife kept in the hand while its key is held (WeaponHolder.knife_out, movement.json knife_hold), the Bowie's
##   bite in a wall and the haul off it (Player.wall_grip, _knife_grip_tick);
##   the second map's crate handing its guns out already through the Crucible (MysteryCrate.gives_upgraded / granted_id);
##   Blastproof Bock's shockwave a little stronger, wider and its own colour each tier, tier IV ringing twice
##   (perks.json slide_blast_*, PerkFx, Effects.perk_blast), shown to the squad (NetMatch._show_fx perk_blast);
##   the tags and rings that say which tonic just fired (perk_fx.json cues, PerkHud.tag_text, PerkManager._cue).
## The body is a player in bot mode with pk_test on, in a world of its own (as test_t294_rocket_man).

const DT: float = 1.0 / 60.0
const PID: int = 1
const PerkHud := preload("res://gravelight/ui/perk_hud.gd")

var _vp: SubViewport
var _host: Node3D
var _p: Player
var _mi: MoveIntent
var _map0: StringName
var _links0: Dictionary


func before_each() -> void:
	_map0 = GameState.map_id
	_links0 = GameState.world_links
	GameState.gravity_scale = 1.0
	GameState.player_ids = [PID]
	PerkManager.reset_match()
	PerkManager.meta_gate_override = 0
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.size = Vector2i(8, 8)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child_autofree(_vp)
	_host = Node3D.new()
	_vp.add_child(_host)
	_box(Vector3(-40, -1, -40), Vector3(40, 0, 40))   # the floor
	_p = Player.new()
	_p.player_id = PID
	_p.bot_driven = true
	_p.pk_test = true
	_host.add_child(_p)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_mi = MoveIntent.new()
	_p.global_position = Vector3(0, 0.02, 0)
	await _tick(10)


func after_each() -> void:
	GameState.map_id = _map0
	GameState.world_links = _links0
	PerkManager.meta_gate_override = -1
	PerkManager.reset_match()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _box(a: Vector3, b: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	var cs: CollisionShape3D = CollisionShape3D.new()
	var bs: BoxShape3D = BoxShape3D.new()
	bs.size = (b - a).abs()
	cs.shape = bs
	body.add_child(cs)
	_host.add_child(body)
	body.global_position = (a + b) * 0.5


func _tick(n: int = 1) -> void:
	for i: int in n:
		await get_tree().physics_frame
		_p.drive_bot(DT, _mi)
		_mi.jump_pressed = false


func _knife(id: StringName, out: bool = true) -> void:
	_p.weapons.melee_id = id
	_p.weapons.knife_out = out


## A wall 0.3 m ahead of the body (it faces -Z), 6 m tall; the body 1.5 m off the floor it left, falling.
func _at_the_wall() -> void:
	_box(Vector3(-4, 0, -2.0), Vector3(4, 6, -0.7))
	_p.rotation.y = 0.0
	_p.global_position = Vector3(0, 1.5, 0)
	_p.velocity = Vector3(0, -2.0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame


# ---------------------------------------------------------------- the knife held

func test_the_numbers_are_data() -> void:
	var H: Dictionary = GLData.table("movement")["knife_hold"]
	for k: String in ["draw_s", "sheath_s", "sprint_mult", "walk_mult", "grip_weapons", "grip_reach", "grips", "hang_s", "haul_m", "haul_forward", "pose"]:
		assert_true(H.has(k), "knife_hold has %s" % k)
	assert_eq(H["grip_weapons"], ["bowie"], "only the Bowie bites a wall")
	assert_between(float(H["haul_m"]), 0.5, 1.0, "a couple of feet")
	assert_lte(int(H["grips"]) * float(H["haul_m"]), 1.6, "two hauls is the most one wall gives: leverage, not a ladder")
	for pose: String in ["ready", "run", "air", "grip", "haul"]:
		assert_eq(((H["pose"] as Dictionary)[pose] as Array).size(), 6, "pose %s is [x, y, z, rx, ry, rz]" % pose)


func test_holding_the_key_keeps_the_knife_out_and_letting_go_puts_it_away() -> void:
	var w: WeaponHolder = _p.weapons
	var H: Dictionary = WeaponHolder.knife_hold_cfg()
	assert_false(w.knife_out, "not out to begin with")
	w._tick_knife_hold(DT, {"melee_held": true}, false)
	assert_false(w.knife_out, "a tap is still only the swing")
	var need: int = ceili(float(H["draw_s"]) / DT) + 1
	for i: int in need:
		w._tick_knife_hold(DT, {"melee_held": true}, false)
	assert_true(w.knife_out, "held past draw_s: the knife stays in the hand")
	assert_true(w.is_busy(), "the hands are busy")
	assert_eq(w.knife_rest_key(), "ready", "standing: the ready pose")
	w._tick_knife_hold(DT, {"melee_held": false}, false)
	assert_false(w.knife_out, "let go: away")
	assert_gt(w._sheath_t, 0.0, "the gun shoots again a beat later")


func test_a_swing_in_progress_finishes_before_the_knife_rests() -> void:
	var w: WeaponHolder = _p.weapons
	w._melee_t = 0.4   # mid-swing
	for i: int in 30:
		w._tick_knife_hold(DT, {"melee_held": true}, false)
	assert_false(w.knife_out, "the swing owns the knife")
	w._melee_t = 0.0
	w._tick_knife_hold(DT, {"melee_held": true}, false)
	assert_true(w.knife_out, "then it stays out")


func test_an_action_block_or_a_grenade_takes_the_hands() -> void:
	var w: WeaponHolder = _p.weapons
	for i: int in 30:
		w._tick_knife_hold(DT, {"melee_held": true}, false)
	assert_true(w.knife_out)
	w._tick_knife_hold(DT, {"melee_held": true}, true)
	assert_false(w.knife_out, "a dive or a shove puts it away")


func test_knife_out_runs_a_little_faster_and_only_on_the_sprint() -> void:
	var w: WeaponHolder = _p.weapons
	var base: float = w.move_mult()
	w.knife_out = true
	w._sprinting = false
	assert_almost_eq(w.move_mult(), maxf(base, 1.0) * float(WeaponHolder.knife_hold_cfg()["walk_mult"]), 0.0001, "the walk as data says")
	w._sprinting = true
	assert_almost_eq(w.move_mult(), maxf(base, 1.0) * float(WeaponHolder.knife_hold_cfg()["sprint_mult"]), 0.0001, "the sprint a touch quicker")
	assert_eq(w.knife_rest_key(), "run", "and the runner's pose")
	w.knife_out = false
	assert_almost_eq(w.move_mult(), base, 0.0001, "nothing changes with the knife away")


func test_the_rest_pose_eases_and_stays_finite() -> void:
	var w: WeaponHolder = _p.weapons
	w.knife_out = true
	var first: Transform3D = w._knife_rest_pose(DT)
	w._sprinting = true
	var last: Transform3D = first
	for i: int in 40:
		last = w._knife_rest_pose(DT)
	assert_true(last.origin.is_finite() and last.basis.is_finite(), "a finite pose")
	assert_gt(first.origin.distance_to(last.origin) + first.basis.x.distance_to(last.basis.x), 0.01, "it moved to the run pose")


# ---------------------------------------------------------------- the Bowie in the wall

func test_the_bowie_bites_a_wall_in_the_air_and_holds_the_body() -> void:
	_knife(&"bowie")
	await _at_the_wall()
	_p._floor_y = 0.0
	_p._grips_left = 2
	await _tick(2)
	assert_true(_p.wall_grip, "the blade is in")
	assert_eq(_p.wall_grips, 1)
	var y0: float = _p.global_position.y
	await _tick(30)
	assert_true(_p.wall_grip, "still hanging half a second on")
	assert_almost_eq(_p.global_position.y, y0, 0.02, "no fall while the grip is fresh")
	assert_eq(_p.velocity, Vector3.ZERO)
	assert_eq(_p.weapons.knife_rest_key(), "grip", "the arm is up on the blade")


func test_the_trench_knife_does_not_grip_and_neither_does_a_sheathed_bowie() -> void:
	_knife(&"trench_knife")
	await _at_the_wall()
	_p._floor_y = 0.0
	_p._grips_left = 2
	await _tick(3)
	assert_false(_p.wall_grip, "the trench knife is too short for it")
	_knife(&"bowie", false)
	_p.global_position = Vector3(0, 1.5, 0)
	_p.velocity = Vector3(0, -1.0, 0)
	await _tick(3)
	assert_false(_p.wall_grip, "the Bowie has to be out in the hand")


func test_jump_on_the_blade_hauls_up_a_couple_of_feet() -> void:
	_knife(&"bowie")
	await _at_the_wall()
	_p._floor_y = 0.0
	_p._grips_left = 2
	await _tick(2)
	assert_true(_p.wall_grip)
	var y0: float = _p.global_position.y
	_mi.jump_pressed = true
	await _tick(1)
	assert_false(_p.wall_grip, "off the blade")
	assert_eq(_p.wall_hauls, 1)
	assert_gt(_p.velocity.y, 2.0, "thrown upward")
	_p.weapons.knife_out = false   # (no second bite: this measures one haul)
	var top: float = y0
	for i: int in 60:
		await _tick(1)
		top = maxf(top, _p.global_position.y)
	var H: Dictionary = WeaponHolder.knife_hold_cfg()
	assert_between(top - y0, float(H["haul_m"]) * 0.7, float(H["haul_m"]) * 1.35, "about haul_m higher (%.2f m)" % (top - y0))


func test_grips_are_counted_per_airtime_and_come_back_on_the_floor() -> void:
	_knife(&"bowie")
	await _at_the_wall()
	_p._floor_y = 0.0
	var grips: int = int(WeaponHolder.knife_hold_cfg()["grips"])
	for n: int in grips:
		await _tick(2)
		assert_true(_p.wall_grip, "bite %d" % (n + 1))
		_p._grip_release()
		_p._grip_cd = 0.0
		_p.velocity = Vector3(0, -1.0, 0)
	assert_eq(_p._grips_left, 0, "all spent")
	await _tick(2)
	assert_false(_p.wall_grip, "none left this airtime")
	# down to the floor: the budget is back
	_p.weapons.knife_out = false
	_p.global_position = Vector3(0, 0.02, 4.0)
	_p.velocity = Vector3.ZERO
	await _tick(12)
	assert_true(_p.is_on_floor(), "landed")
	assert_eq(_p._grips_left, int(WeaponHolder.knife_hold_cfg()["grips"]), "the floor gives the grips back")


func test_the_grip_slips_and_lets_go_in_time_and_putting_the_knife_away_drops_you() -> void:
	_knife(&"bowie")
	await _at_the_wall()
	_p._floor_y = 0.0
	_p._grips_left = 2
	await _tick(2)
	assert_true(_p.wall_grip)
	_p.weapons.put_knife_away()
	assert_false(_p.wall_grip, "the key let go: nothing holds the body")
	# and the clock: a fresh grip ends by itself after hang_s
	_p.weapons.knife_out = true
	_p._grip_cd = 0.0
	_p.global_position = Vector3(0, 2.5, 0)
	_p.velocity = Vector3(0, -1.0, 0)
	await _tick(2)
	assert_true(_p.wall_grip, "a second bite")
	var y0: float = _p.global_position.y
	var hang: float = float(WeaponHolder.knife_hold_cfg()["hang_s"])
	await _tick(ceili(hang / DT) + 4)
	assert_false(_p.wall_grip, "the arm gives out after hang_s")
	assert_lt(_p.global_position.y, y0 - 0.1, "and it slid down first")


func test_a_caught_fall_does_not_keep_its_height_for_fall_damage() -> void:
	_knife(&"bowie")
	await _at_the_wall()
	_p._floor_y = 0.0
	_p._grips_left = 2
	_p._fall_top_y = 30.0   # as if it had fallen a long way to here
	await _tick(2)
	assert_true(_p.wall_grip)
	assert_almost_eq(_p._fall_top_y, _p.global_position.y, 0.05, "the fall starts again from the blade")


# ---------------------------------------------------------------- the second map's crate

func _crate() -> MysteryCrate:
	var c: MysteryCrate = MysteryCrate.new()
	add_child_autofree(c)
	return c


func test_the_second_maps_crate_hands_out_the_crucible_row() -> void:
	assert_eq(GLData.table("crate")["upgraded_maps"], ["map01_kaltenbrunn"], "the second map")
	GameState.world_links = {}
	GameState.map_id = &"map01_kaltenbrunn"
	var c: MysteryCrate = _crate()
	c.phase = MysteryCrate.Phase.CLOSED
	assert_true(c.gives_upgraded(), "Kaltenbrunn's crate")
	assert_eq(c.granted_id(&"mp40"), &"mp40_up")
	assert_eq(c.granted_id(&"gramophone"), &"gramophone", "a tactical comes as rolled")
	assert_eq(c.granted_id(&"undertow"), &"undertow", "a gun with no Crucible row comes as rolled")
	var up: Dictionary = GLData.table("weapons")["upgraded"]
	for e: Dictionary in GLData.table("crate")["pool"]:
		var id: String = str(e["id"])
		if (GLData.table("weapons")["weapons"] as Dictionary).has(id):
			assert_true(up.has(id + "_up"), "%s has a Crucible row to hand out" % id)
	assert_true(c.get_prompt(_p).contains(str(GLData.table("crate")["upgraded_prompt"])), "the prompt says so")


func test_every_other_crate_is_as_it_was() -> void:
	GameState.world_links = {}
	for map_id: StringName in [&"map00_crossroads", &"map02_totenhafen"]:
		GameState.map_id = map_id
		var c: MysteryCrate = _crate()
		c.phase = MysteryCrate.Phase.CLOSED
		assert_false(c.gives_upgraded(), String(map_id))
		assert_eq(c.granted_id(&"mp40"), &"mp40")
		assert_false(c.get_prompt(_p).contains(str(GLData.table("crate")["upgraded_prompt"])))


func test_in_the_joined_map_only_the_valleys_spots_upgrade() -> void:
	# (a spot outside the Kaltenbrunn mount: the Inn's; the mount itself is checked in smoke_bell_client_online)
	GameState.map_id = &"map00_crossroads"
	GameState.world_links = {"valley_map": "map01_kaltenbrunn"}
	var c: MysteryCrate = _crate()
	assert_false(c.gives_upgraded(), "the Inn's crate in the joined map")
	assert_eq(c.granted_id(&"thompson"), &"thompson")


func test_taking_the_gun_gives_the_upgraded_one() -> void:
	GameState.world_links = {}
	GameState.map_id = &"map01_kaltenbrunn"
	var c: MysteryCrate = _crate()
	c._result = &"thompson"
	c._owner_player = PID
	c.phase = MysteryCrate.Phase.OFFERED
	watch_signals(GLBus)
	c._give(_p)
	assert_not_null(_p.weapons.find_weapon(&"thompson_up"), "the Crucible's Thompson is in the hands")
	assert_true(_p.weapons.current().upgraded)
	assert_signal_emitted_with_parameters(GLBus, "weapon_acquired", [PID, &"thompson_up", &"crate"])


# ---------------------------------------------------------------- Blastproof Bock's tiers

func _own(tier: int) -> void:
	GameState.power_on = true
	PerkManager.grant(PID, &"blastproof_bock")
	if tier > 1:
		PerkManager.set_tier(PID, &"blastproof_bock", tier)


func test_each_tier_is_a_little_stronger_and_wider() -> void:
	var power: Array = []
	var reach: Array = []
	for t: int in range(1, 5):
		PerkManager.reset_match()
		_own(t)
		power.append(float(PerkManager.stat(PID, "slide_blast_power", 1.0)))
		reach.append(float(PerkManager.stat(PID, "slide_shockwave_radius", 3.0)) + float(PerkManager.stat(PID, "slide_blast_radius_add", 0.0)))
	assert_eq(power[0], 1.0, "tier I is the blast it always was")
	assert_almost_eq(float(reach[0]), 3.3, 0.001)
	for t: int in range(1, 4):
		assert_gt(float(power[t]), float(power[t - 1]), "tier %d hits harder than %d" % [t + 1, t])
		assert_gt(float(reach[t]), float(reach[t - 1]), "tier %d reaches further than %d" % [t + 1, t])
	assert_lte(float(power[3]), 1.5, "a little, not a new weapon")
	assert_lte(float(reach[3]), 6.0)
	PerkManager.reset_match()
	_own(3)
	assert_eq(float(PerkManager.stat(PID, "slide_blast_aftershock", 0.0)), 0.0, "no second ring before tier IV")
	PerkManager.set_tier(PID, &"blastproof_bock", 4)
	assert_gt(float(PerkManager.stat(PID, "slide_blast_aftershock", 0.0)), 0.0, "tier IV rings twice")


func test_each_tier_has_its_own_colour() -> void:
	var seen: Dictionary = {}
	for t: int in range(1, 5):
		var look: Dictionary = PerkFx.blast_look(t)
		assert_true(look.has("color") and look.has("sparks") and look.has("light"), "tier %d has a look" % t)
		seen[str(look["color"])] = true
		if t > 1:
			assert_gte(int(look["sparks"]), int(PerkFx.blast_look(t - 1)["sparks"]), "more sparks each tier")
			assert_gte(float(look["blast_scale"]), float(PerkFx.blast_look(t - 1)["blast_scale"]), "a bigger fireball each tier")
	assert_eq(seen.size(), 4, "four tiers, four colours")
	assert_eq(PerkFx.blast_look(9), PerkFx.blast_look(4), "a tier out of range reads as the nearest")


func test_the_shockwave_draws_its_tiers_ring_at_the_real_reach_and_says_so() -> void:
	var fx: PerkFx = Effects.perk_fx
	assert_not_null(fx, "Effects owns the tonics' effects")
	for t: int in [1, 3]:
		PerkManager.reset_match()
		_own(t)
		watch_signals(PerkManager)
		var before: int = int(fx.stats["blasts"])
		_p._shockwave(450.0, float(PerkManager.stat(PID, "slide_shockwave_radius", 3.0)))
		assert_eq(int(fx.stats["blasts"]), before + 1, "one blast drawn at tier %d" % t)
		assert_eq(int(fx.stats["last_tier"]), t)
		var want: float = float(PerkManager.stat(PID, "slide_shockwave_radius", 3.0)) + float(PerkManager.stat(PID, "slide_blast_radius_add", 0.0))
		assert_almost_eq(float(fx.stats["last_radius"]), want, 0.001, "the ring runs to what the shockwave reaches")
		assert_eq(fx.stats["last_color"], Color(str(PerkFx.blast_look(t)["color"])))
		assert_signal_emitted_with_parameters(PerkManager, "perk_proc", [PID, &"blastproof_bock", &"shockwave"])
	assert_gt(fx.live_count(), 0, "the rings are running")


func test_a_session_already_freed_is_never_called() -> void:
	# (the full suite caught this: a NetMatch freed by an earlier test was still Net.session)
	var keep: NetMatch = Net.session
	var gone: NetMatch = NetMatch.new()
	Net.session = gone
	gone.free()
	_own(1)
	_p.is_local = true
	_p._shockwave(450.0, 3.3)
	_p.add_to_group(&"players")
	PerkManager.note_proc(PID, &"ironhide_stout", &"iron_skin")
	assert_true(true, "no call on a freed session (an error here fails the test)")
	Net.session = keep if is_instance_valid(keep) else null


func test_no_perk_no_blast() -> void:
	var fx: PerkFx = Effects.perk_fx
	var before: int = int(fx.stats["blasts"])
	_p._shockwave(0.0, 3.0)
	assert_eq(int(fx.stats["blasts"]), before, "a slide without the tonic draws nothing")


func test_tier_four_rings_a_second_time() -> void:
	_own(4)
	var fx: PerkFx = Effects.perk_fx
	var before: int = int(fx.stats["blasts"])
	_p._shockwave(450.0, 5.0)
	assert_eq(int(fx.stats["blasts"]), before + 1)
	var wait: float = float(PerkManager.stat(PID, "slide_blast_aftershock_delay", 0.35))
	await get_tree().create_timer(wait + 0.15).timeout
	assert_eq(int(fx.stats["blasts"]), before + 2, "the aftershock came")


func test_a_squadmates_blast_is_drawn_from_the_wire() -> void:
	var fx: PerkFx = Effects.perk_fx
	var nm: NetMatch = NetMatch.new()
	add_child_autofree(nm)
	var before: int = int(fx.stats["blasts"])
	nm._show_fx(&"perk_blast", [Vector3(1, 0, 2), 4.5, 3, false])
	assert_eq(int(fx.stats["blasts"]), before + 1)
	assert_eq(int(fx.stats["last_tier"]), 3)
	nm._show_fx(&"perk_blast", [Vector3(1, 0, 2), 9999.0, 77, false])
	assert_eq(int(fx.stats["last_tier"]), 4, "a tier off the table is clamped")
	assert_lte(float(fx.stats["last_radius"]), 12.0, "and so is a reach a client names")
	nm._show_fx(&"perk_blast", ["not a place", 3.0, 1])
	assert_eq(int(fx.stats["blasts"]), before + 2, "a malformed message draws nothing")


# ---------------------------------------------------------------- the cues

## Every effect name the game announces (PerkManager._proc / note_proc / perk_proc.emit): each has its tag.
const PROCS: Array = [
	["blastproof_bock", "shockwave"], ["blastproof_bock", "aftershock"], ["blastproof_bock", "blast_heal"],
	["ironhide_stout", "iron_skin"], ["ironhide_stout", "last_stand"],
	["second_wind", "revive"], ["second_wind", "refill"],
	["trigger_tonic", "shock"], ["twin_barrel", "double"],
	["marathon_malt", "dodge"], ["marathon_malt", "knockdown"],
	["hawkeye_brandy", "patience"], ["hawkeye_brandy", "refund"], ["hawkeye_brandy", "chain"],
	["packmule_porter", "resupply"],
	["overclock_cordial", "burst"], ["overclock_cordial", "aftershock"], ["overclock_cordial", "arcs"],
	["skyhook_sekt", "hop"], ["skyhook_sekt", "stomp"],
	["magpie_mead", "ammo"], ["magpie_mead", "scrip"], ["magpie_mead", "grenade"], ["magpie_mead", "powerup"],
	["rocket_man", "rocket_jump"], ["rocket_man", "blast_jump"],
	["cutthroat_kirsch", "execute"], ["cutthroat_kirsch", "knife_kill"], ["cutthroat_kirsch", "terror"],
]


func test_every_announced_effect_has_a_tag() -> void:
	var perks: Dictionary = GLData.table("perks")["perks"]
	for row: Array in PROCS:
		assert_true(perks.has(str(row[0])), "%s is a tonic" % row[0])
		var text: String = PerkHud.tag_text(StringName(str(row[0])), StringName(str(row[1])))
		assert_ne(text, "", "%s.%s says what it did" % [row[0], row[1]])
		assert_lte(text.length(), 18, "'%s' fits beside a cap" % text)
	for key: String in (PerkFx.cfg()["cues"] as Dictionary).keys():
		assert_true(perks.has(key.get_slice(".", 0)), "cue %s names a real tonic" % key)
	assert_eq(PerkHud.tag_text(&"blastproof_bock", &"no_such_effect"), "", "an unknown effect has no tag (the cap just pops)")


func test_a_proc_draws_the_tonics_ring_round_the_feet_when_its_cue_has_one() -> void:
	var fx: PerkFx = Effects.perk_fx
	_p.add_to_group(&"players")
	var before: int = int(fx.stats["cues"])
	PerkManager.note_proc(PID, &"ironhide_stout", &"iron_skin")
	assert_eq(int(fx.stats["cues"]), before + 1, "Iron Skin shows round the feet")
	PerkManager.note_proc(PID, &"hawkeye_brandy", &"refund")
	assert_eq(int(fx.stats["cues"]), before + 1, "a cue with no ring draws none")


func test_the_host_passes_a_clients_proc_on_and_the_client_shows_it() -> void:
	watch_signals(PerkManager)
	PerkManager.proc_from_host(&"second_wind", &"revive")
	assert_signal_emitted_with_parameters(PerkManager, "perk_proc", [maxi(1, Net.local_player_id()), &"second_wind", &"revive"])


func test_the_hud_tags_the_cap_that_fired() -> void:
	PerkManager.grant(PID, &"blastproof_bock")
	var hud: CanvasLayer = PerkHud.new() as CanvasLayer
	hud.set("player_id", PID)
	add_child_autofree(hud)
	await get_tree().process_frame
	assert_eq(int(hud.get("tags_shown")), 0)
	PerkManager.perk_proc.emit(PID, &"blastproof_bock", &"shockwave")
	assert_eq(int(hud.get("tags_shown")), 1, "SHOCKWAVE over the cap")
	var tags: Control = hud.get_node("ProcTags") as Control
	assert_eq((tags.get_child(tags.get_child_count() - 1) as Label).text, "SHOCKWAVE")
	PerkManager.perk_proc.emit(PID, &"blastproof_bock", &"shockwave")
	assert_eq(int(hud.get("tags_shown")), 1, "not again within tag_gap_s: a streak does not flood the row")
	PerkManager.perk_proc.emit(PID + 1, &"blastproof_bock", &"blast_heal")
	assert_eq(int(hud.get("tags_shown")), 1, "another player's proc is not this HUD's")
	# the tag fades and frees itself; the next proc of the same tonic must not trip over it (the full suite caught this)
	tags.get_child(tags.get_child_count() - 1).free()
	(hud.get("_tag_at") as Dictionary).clear()
	PerkManager.perk_proc.emit(PID, &"blastproof_bock", &"aftershock")
	assert_eq(int(hud.get("tags_shown")), 2, "a new tag after the old one is gone")
	assert_eq((tags.get_child(tags.get_child_count() - 1) as Label).text, "AFTERSHOCK")
	assert_gt((hud.get_node("ProcEdge") as TextureRect).modulate.a, 0.0, "the screen's edge takes the colour")
