extends GutTest
## UPDATE 25 (T-353): the gun's motion layers. Every spring layer stepped at 30, 60 and 144 frames a second gives
## the same peak and settle time (TickSpring's 60 Hz grid), no NaN and no jitter once settled; each layer's switch
## zeroes only that layer; Classic's numbers are the ones the code had before UPDATE 25; Heavy's sway travel and
## turn, strafe tilt, jump lift and ADS times measure what the work order asks; no Heavy layer moves an aimed sight.

const H: float = 720.0
const FPS: Array[float] = [30.0, 60.0, 144.0]


class PosePlayer extends Player:
	var wr: float = 0.0
	var gu: float = 0.0

	func wallrun_side() -> float:
		return wr

	func getup_k() -> float:
		return gu


var _p: Player


func before_each() -> void:
	_p = PosePlayer.new()
	add_child_autofree(_p)
	_p.set_physics_process(false)
	_p.set_process_unhandled_input(false)
	_p.bot_driven = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func after_each() -> void:
	GLFeel.reset()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _hold(id: String) -> WeaponHolder:
	var h: WeaponHolder = _p.weapons
	h.set_process(false)
	h.set_physics_process(false)
	h.slots.clear()
	h.give_weapon(StringName(id))
	h.current_index = h.slots.find(h.find_weapon(StringName(id)))
	h.call("_rebuild_gun")
	h.set("_swap_t", 0.0)
	h.ads_t = 0.0
	h.steady = false
	_zero(h)
	return h


func _zero(h: WeaponHolder) -> void:
	for n: String in ["_vk_p", "_vk_pv", "_vk_r", "_vk_rv", "_jl_p", "_jl_pv", "_jl_r", "_jl_rv", "_inertia", "_inertia_v"]:
		h.set(n, Vector3.ZERO)
	for n2: String in ["_vk_p_acc", "_vk_r_acc", "_jl_p_acc", "_jl_r_acc", "_inertia_acc", "_strafe", "_strafe_v", "_strafe_acc", "_sway_acc"]:
		h.set(n2, 0.0)
	h.set("_sway", Vector2.ZERO)
	h.set("_sway_v", Vector2.ZERO)
	h.set("_look_in", Vector2.ZERO)


## Steps `h` for `seconds` at `fps`, calling `kick` once at the start, sampling `read` each frame.
## Returns {peak, settle, nan, flips}: the biggest |value|, the time after which it stays inside 5 % of the peak,
## a NaN seen, the sign changes after settling (jitter).
func _run(h: WeaponHolder, fps: float, seconds: float, kick: Callable, read: Callable) -> Dictionary:
	_zero(h)
	kick.call()
	var dt: float = 1.0 / fps
	var vals: PackedFloat32Array = []
	var nan: bool = false
	for i: int in int(seconds * fps):
		h.call("_animate", dt, false)
		var v: float = float(read.call())
		nan = nan or is_nan(v)
		vals.append(v)
	var peak: float = 0.0
	for v2: float in vals:
		peak = maxf(peak, absf(v2))
	var settle: float = 0.0
	for j: int in vals.size():
		if absf(vals[j]) > peak * 0.05:
			settle = float(j + 1) * dt
	var flips: int = 0
	var start: int = int(settle / dt) + 1
	for k: int in range(start + 1, vals.size()):
		if signf(vals[k]) != signf(vals[k - 1]) and absf(vals[k]) > peak * 0.01:
			flips += 1
	return {"peak": peak, "settle": settle, "nan": nan, "flips": flips}


func _same_at_every_rate(h: WeaponHolder, what: String, kick: Callable, read: Callable) -> void:
	var r60: Dictionary = _run(h, 60.0, 1.5, kick, read)
	assert_gt(float(r60["peak"]), 0.0, "%s moves" % what)
	for fps: float in FPS:
		var r: Dictionary = _run(h, fps, 1.5, kick, read)
		assert_false(bool(r["nan"]), "%s at %d fps: no NaN" % [what, int(fps)])
		assert_almost_eq(float(r["peak"]) / float(r60["peak"]), 1.0, 0.06, "%s at %d fps peaks as at 60 (%.4f / %.4f)" % [what, int(fps), float(r["peak"]), float(r60["peak"])])
		assert_almost_eq(float(r["settle"]), float(r60["settle"]), 1.0 / 30.0 + 0.02, "%s at %d fps settles as at 60" % [what, int(fps)])
		assert_eq(int(r["flips"]), 0, "%s at %d fps: no jitter once settled" % [what, int(fps)])


func test_every_spring_layer_is_the_same_at_30_60_and_144_fps_in_both_presets() -> void:
	for preset: String in ["classic", "heavy"]:
		GLFeel.apply_preset(preset)
		var h: WeaponHolder = _hold("m1_garand")
		_same_at_every_rate(h, preset + " shot kick (back)", func() -> void: h._vm_kick(1.0), func() -> float: return (h.get("_vk_p_show") as Vector3).z)
		_same_at_every_rate(h, preset + " landing jolt", func() -> void: h.on_landed(7.0), func() -> float: return (h.get("_vk_p_show") as Vector3).y)
		_same_at_every_rate(h, preset + " jump", func() -> void: h.on_jump(), func() -> float: return (h.get("_vk_p_show") as Vector3).y)
		if preset == "heavy":
			_p.velocity = Vector3.ZERO
			_same_at_every_rate(h, "heavy strafe tilt (let go)", func() -> void: h.set("_strafe", deg_to_rad(7.0)), func() -> float: return float(h.get("_strafe_show")))
		GLFeel.reset()


func test_the_heavy_sway_is_the_same_at_every_rate_and_capped() -> void:
	GLFeel.apply_preset("heavy")
	var h: WeaponHolder = _hold("thompson")
	var shows: Dictionary = {}
	for fps: float in FPS:
		_zero(h)
		var dt: float = 1.0 / fps
		var peak: float = 0.0
		for i: int in int(0.5 * fps):
			h.set("_look_in", Vector2(6.0 * dt, 0.0))   # a fast turn: 6 rad/s
			h.call("_animate", dt, false)
			peak = maxf(peak, (h.get("_sway_show") as Vector2).length())
		shows[fps] = peak
	var cap: float = GLFeel.f("gunfeel.sway.cap") * GLFeel.f("gunfeel.sway.out_cap")
	for fps2: float in FPS:
		assert_lt(float(shows[fps2]), cap + 0.00001, "the drawn lag never passes the cap at %d fps" % int(fps2))
		assert_almost_eq(float(shows[fps2]) / float(shows[60.0]), 1.0, 0.03, "the Heavy sway at %d fps is the 60 fps sway" % int(fps2))


func test_heavy_sway_travel_and_turn_are_the_work_orders() -> void:
	GLFeel.apply_preset("heavy")
	var cap: float = GLFeel.f("gunfeel.sway.cap")
	var travel: float = cap * GLFeel.f("gunfeel.sway.pos_x")
	var turn: float = rad_to_deg(cap * GLFeel.f("gunfeel.sway.rot_yaw"))
	assert_almost_eq(travel, 0.025, 0.003, "about 2.5 cm of travel at the cap (%.4f m)" % travel)
	assert_almost_eq(turn, 3.0, 0.4, "about 3 degrees of turn at the cap (%.2f deg)" % turn)
	GLFeel.reset()
	assert_almost_eq(GLFeel.f("gunfeel.sway.cap") * GLFeel.f("gunfeel.sway.pos_x"), 0.0034, 0.0002, "Classic: 3.4 mm, as before")


func test_strafe_tilt_measures_6_to_8_degrees_in_heavy_and_none_in_classic() -> void:
	for preset: String in ["classic", "heavy"]:
		GLFeel.apply_preset(preset)
		var h: WeaponHolder = _hold("thompson")
		var walk: float = float(GLData.table("player")["walk_speed"])
		_p.velocity = h.global_basis * Vector3(walk, 0.0, 0.0)   # a full walk-speed strafe to the right
		for i: int in 90:
			h.call("_animate", 1.0 / 60.0, false)
		var deg: float = rad_to_deg(float(h.get("_strafe_show")))
		if preset == "heavy":
			assert_true(absf(deg) >= 6.0 and absf(deg) <= 8.0, "Heavy strafe tilt %.2f deg" % deg)
			assert_lt(deg, 0.0, "a strafe to the right rolls the gun's top to the right (a negative roll about +Z)")
		else:
			assert_almost_eq(deg, 0.0, 0.0001, "Classic has no strafe tilt")
		_p.velocity = Vector3.ZERO
		GLFeel.reset()


func test_heavy_jump_lifts_the_gun_and_classic_dips_it() -> void:
	for preset: String in ["classic", "heavy"]:
		GLFeel.apply_preset(preset)
		var h: WeaponHolder = _hold("mp40")
		h.on_jump()
		var hi: float = -1.0
		var lo: float = 1.0
		for i: int in 30:
			h.call("_animate", 1.0 / 60.0, false)
			var y: float = (h.get("_vk_p_show") as Vector3).y
			hi = maxf(hi, y)
			lo = minf(lo, y)
		if preset == "heavy":
			assert_gt(hi, 0.005, "Heavy: the gun lifts on a jump (%.4f m)" % hi)
		else:
			assert_lt(lo, -0.003, "Classic: the gun dips on a jump, as before (%.4f m)" % lo)
		GLFeel.reset()


func _pose(h: WeaponHolder) -> Transform3D:
	h.set("_idle_t", 1.0)
	h.call("_animate", 1.0 / 60.0, false)
	return (h.get("_vm") as Node3D).transform


func test_each_layer_switch_zeroes_only_its_layer() -> void:
	var h: WeaponHolder = _hold("kar98k")
	var base: Transform3D = _pose(h)
	# the kick off: a shot leaves the pose as it was; the jump / landing spring still moves it
	GLFeel.set_live("gunfeel.layers.kick.on", false)
	_zero(h)
	h._vm_kick(1.0)
	var k_off: Transform3D = _pose(h)
	assert_true(k_off.origin.is_equal_approx(base.origin), "kick off: a shot does not move the gun")
	_zero(h)
	h.on_landed(8.0)
	var land: Transform3D = _pose(h)
	assert_false(land.origin.is_equal_approx(base.origin), "kick off: the landing jolt still shows (its own layer)")
	GLFeel.set_live("gunfeel.layers.jump_land.on", false)
	_zero(h)
	h.on_landed(8.0)
	assert_true(_pose(h).origin.is_equal_approx(base.origin), "jump_land off: the landing jolt is gone too")
	GLFeel.reset()
	# breathing off: the idle sway stops; sway, bob and kick unaffected (nothing moves them here)
	_zero(h)
	var b1: Transform3D = _pose(h)
	h.set("_idle_t", 2.3)
	h.call("_animate", 1.0 / 60.0, false)
	var b2: Transform3D = (h.get("_vm") as Node3D).transform
	assert_false(b1.origin.is_equal_approx(b2.origin), "breathing on: the idle gun moves over time")
	GLFeel.set_live("gunfeel.layers.breathing.on", false)
	_zero(h)
	var c1: Transform3D = _pose(h)
	h.set("_idle_t", 2.3)
	h.call("_animate", 1.0 / 60.0, false)
	var c2: Transform3D = (h.get("_vm") as Node3D).transform
	assert_true(c1.origin.is_equal_approx(c2.origin), "breathing off: the idle gun is still")
	GLFeel.reset()


func test_classic_is_the_code_before_update_25() -> void:
	# the numbers that were literals in weapon_holder.gd before T-353, and the new layers off
	var expect: Dictionary = {"gunfeel.sway.gain": 0.000045, "gunfeel.sway.cap": 0.075, "gunfeel.sway.w": 13.0, "gunfeel.sway.z": 0.55,
		"gunfeel.sway.pos_x": 0.045, "gunfeel.sway.pos_y": 0.04, "gunfeel.sway.rot_pitch": 0.8, "gunfeel.sway.rot_yaw": 0.8,
		"gunfeel.sway.rot_roll": 0.6, "gunfeel.sway.inertia_w": 11.0, "gunfeel.sway.inertia_z": 0.7, "gunfeel.sway.inertia_impulse": 40.0,
		"gunfeel.bob.speed_ref": 5.0, "gunfeel.bob.amt_cap": 1.2, "gunfeel.bob.ramp": 5.0, "gunfeel.bob.pos_x": 0.009, "gunfeel.bob.pos_y": 0.011,
		"gunfeel.bob.pos_lift": 0.005, "gunfeel.bob.sprint_pos_mult": 0.9, "gunfeel.bob.ads_walk8_amp": 0.028,
		"gunfeel.sprint_pose.in_rate": 4.5, "gunfeel.sprint_pose.out_rate": 6.5, "gunfeel.breathing.move_cut": 0.7,
		"gunfeel.breathing.ads_idle8_amp": 0.005, "gunfeel.jump_land.impulse_mult": 2.0, "gunfeel.jump_land.rot_w_mult": 0.9,
		"gunfeel.jump_land.land_min_speed": 2.0, "gunfeel.jump_land.land_full_speed": 10.0, "gunfeel.poses.crouch_rate": 4.0,
		"gunfeel.poses.cook_rate": 7.0, "gunfeel.ads.default_time": 0.25, "gunfeel.ads.min_time": 0.05, "gunfeel.ads.sway_keep": 0.3,
		"gunfeel.ads.bob_keep": 0.12, "gunfeel.recoil.amp": 1.15, "gunfeel.recoil.rot_w_mult": 0.9, "gunfeel.recoil.side": 0.15,
		"gunfeel.recoil.yaw_jitter": 0.4, "gunfeel.recoil.roll_jitter": 1.0, "gunfeel.wall.reach": 0.85, "gunfeel.wall.full": 0.4,
		"gunfeel.wall.ramp": 4.0, "gunfeel.wall.ads_back": 0.35,
		# the new layers are off in Classic
		"gunfeel.tilt.deg": 0.0, "gunfeel.tilt.lag_m": 0.0, "gunfeel.bob.fig8": 0.0, "gunfeel.sway.out_cap": 0.0, "gunfeel.poses.slide_own": 0.0,
		"gunfeel.breathing.ads_k": 1.0, "gunfeel.jump_land.w": 0.0, "gunfeel.jump_land.z": 0.0, "gunfeel.recoil.recover": 0.0}
	for path: String in expect.keys():
		assert_true(GLFeel.has_path(path), path + " exists")
		assert_almost_eq(GLFeel.f(path, -999.0), float(expect[path]), 0.0000001, path)
	for v: String in ["gunfeel.sprint_pose.extra_pos", "gunfeel.poses.slide_pos", "gunfeel.poses.slide_rot_deg", "gunfeel.poses.dive_pos",
			"gunfeel.poses.dive_rot_deg", "gunfeel.poses.getup_pos", "gunfeel.poses.getup_rot_deg", "gunfeel.poses.wallrun_pos", "gunfeel.poses.wallrun_rot_deg"]:
		assert_eq(WeaponHolder._v3(GLFeel.value(v)), Vector3.ZERO, v + " is zero in Classic")
	assert_eq(WeaponHolder.layers_mask(GLFeel.value("gunfeel.wall.mask_layers")), 1, "Classic's wall pull sees the world only, as before")
	assert_false(bool(GLData.table("weapons")["weapons"]["m1911"]["feel"].get("one_handed", false)), "Classic: the M1911 two-handed")


func test_every_key_the_layers_read_exists() -> void:
	# a missing key reads 0 (WeaponHolder._gn): every key the code reads must be in gunfeel.json
	var need: Dictionary = {
		"sway": ["gain", "cap", "w", "z", "pos_x", "pos_y", "rot_pitch", "rot_yaw", "rot_roll", "out_cap", "inertia_w", "inertia_z", "inertia_weights", "inertia_impulse"],
		"tilt": ["deg", "speed_cap", "w", "z", "ads_keep", "lag_m"],
		"bob": ["speed_ref", "amt_cap", "ramp", "pos_x", "pos_y", "pos_lift", "rot_rad", "sprint_pos_mult", "sprint_rot_rad", "ads_walk8_amp", "ads_walk8_y_share", "fig8", "fig8_phase_deg", "fig8_x", "fig8_y", "fig8_rot_rad"],
		"sprint_pose": ["in_rate", "out_rate", "extra_pos", "extra_rot_deg"],
		"breathing": ["pos_freq", "pos_amp", "rot_freq", "rot_amp_rad", "move_cut", "ads_idle8_freq", "ads_idle8_amp", "ads_idle8_y_share", "ads_idle8_move_cut", "ads_k", "ads_classes"],
		"jump_land": ["w", "z", "rot_w_mult", "impulse_mult", "jump_pos", "jump_rot_rad", "land_min_speed", "land_full_speed", "land_pos", "land_rot_rad"],
		"poses": ["crouch_rate", "crouch_pos", "crouch_rot_rad", "mantle_pos", "mantle_rot_rad", "swap_pos", "swap_rot_rad", "cook_rate", "cook_pos", "cook_rot_rad",
			"slide_own", "slide_rate", "slide_pos", "slide_rot_deg", "dive_rate", "dive_pos", "dive_rot_deg", "getup_pos", "getup_rot_deg", "wallrun_rate", "wallrun_pos", "wallrun_rot_deg"],
		"ads": ["default_time", "min_time", "default_sway", "sway_keep", "bob_keep"],
		"recoil": ["amp", "rot_w_mult", "side", "yaw_jitter", "roll_jitter", "recover", "settle_k", "w_min", "w_max"],
		"wall": ["reach", "full", "ramp", "pos", "ads_back", "rot_rad", "mask_layers", "spawn_mask_layers", "spawn_gap", "projectile_ahead"],
		"offhand": ["over_melee_priority", "blend_in", "blend_out", "interact_priority", "watch_priority", "one_handed_priority", "watch_in", "watch_out", "reach_depth", "reach_max", "poses", "kinds", "actions"],
		"watch": ["on", "y", "strap_r", "strap_w", "case_r", "case_h", "match_base_hour"]}
	var gf: Dictionary = GLData.table("gunfeel")
	for sec: String in need.keys():
		for key: String in (need[sec] as Array):
			assert_true((gf.get(sec, {}) as Dictionary).has(key), "gunfeel.json %s.%s" % [sec, key])
	for layer: String in ["sway", "inertia", "strafe_tilt", "bob", "sprint_pose", "breathing", "jump_land", "move_poses", "kick", "wall_pull", "offhand"]:
		assert_true((gf["layers"] as Dictionary).has(layer), "layer switch " + layer)


func test_heavy_ads_times_and_the_keep_list() -> void:
	var keep: Array = ["shotgun", "sniper", "launcher", "special", "wonder"]
	var want: Dictionary = {"pistol": 0.2, "smg": 0.2, "rifle": 0.3, "bolt": 0.3, "assault": 0.3, "lmg": 0.3}
	var t: Dictionary = GLData.table("weapons")
	var classic: Dictionary = {}
	for table: String in ["weapons", "upgraded"]:
		for id: String in (t[table] as Dictionary).keys():
			classic[table + "." + id] = float(t[table][id].get("ads_time", -1.0))
	GLFeel.apply_preset("heavy")
	var n: int = 0
	for table2: String in ["weapons", "upgraded"]:
		for id2: String in (t[table2] as Dictionary).keys():
			var w: WeaponInstance = WeaponInstance.create(StringName(id2))
			var cls: String = String(w.weapon_class())
			var now: float = float(t[table2][id2].get("ads_time", -1.0))
			if keep.has(cls):
				assert_almost_eq(now, float(classic[table2 + "." + id2]), 0.0001, "%s (%s) keeps its ads_time" % [id2, cls])
			else:
				assert_true(want.has(cls), "%s: a class the Heavy rule names (%s)" % [id2, cls])
				assert_almost_eq(now, float(want.get(cls, -1.0)), 0.0001, "%s (%s): Heavy ads_time" % [id2, cls])
				n += 1
	assert_eq(n, 54, "27 guns and their upgraded rows get a Heavy ads_time (T-628: five more)")


func test_no_heavy_layer_moves_an_aimed_sight() -> void:
	GLFeel.apply_preset("heavy")
	for id: String in (GLData.table("weapons")["weapons"] as Dictionary).keys():
		var h: WeaponHolder = _hold(id)
		h.ads_t = 1.0
		if h.scoped():
			continue
		var walk: float = float(GLData.table("player")["walk_speed"])
		_p.velocity = h.global_basis * Vector3(walk * 0.6, 0.0, 0.0)   # strafing while aimed (the tilt is about the sight line)
		var worst: float = 0.0
		for i: int in 150:
			h.call("_animate", 1.0 / 60.0, false)
			var eye: Vector3 = Vector3(_p.camera.h_offset, _p.camera.v_offset, 0.0)
			for p: Vector3 in h.sight_marks_camera(true):
				worst = maxf(worst, WeaponHolder.project_offset_px(p - eye, _p.camera.fov, H).length())
		assert_lt(worst, 2.0, "%s aimed under Heavy, strafing: the sights stay within 2 px (%.2f)" % [id, worst])
		_p.velocity = Vector3.ZERO


func test_heavy_movement_poses_follow_the_player() -> void:
	GLFeel.apply_preset("heavy")
	var pp: PosePlayer = _p as PosePlayer
	var h: WeaponHolder = _hold("stg44")
	var base: Transform3D = _pose(h)
	pp.wr = 1.0
	for i: int in 40:
		h.call("_animate", 1.0 / 60.0, false)
	var wr_r: Transform3D = (h.get("_vm") as Node3D).transform
	pp.wr = -1.0
	for i2: int in 60:
		h.call("_animate", 1.0 / 60.0, false)
	var wr_l: Transform3D = (h.get("_vm") as Node3D).transform
	assert_gt(wr_r.origin.distance_to(base.origin), 0.005, "a wall run on the right moves the gun")
	assert_lt((wr_r.origin.x - base.origin.x) * (wr_l.origin.x - base.origin.x), 0.0, "and the other side mirrors it")
	pp.wr = 0.0
	pp.gu = 1.0
	for i3: int in 60:
		h.call("_animate", 1.0 / 60.0, false)
	assert_gt((h.get("_vm") as Node3D).transform.origin.distance_to(base.origin), 0.02, "the get-up pose lowers the gun")
	pp.gu = 0.0
	pp.diving = true
	for i4: int in 60:
		h.call("_animate", 1.0 / 60.0, false)
	assert_gt((h.get("_vm") as Node3D).transform.origin.distance_to(base.origin), 0.02, "the dive pose")
	pp.diving = false
	for i5: int in 90:
		h.call("_animate", 1.0 / 60.0, false)
	h.set("_idle_t", 1.0)
	h.call("_animate", 1.0 / 60.0, false)
	assert_almost_eq((h.get("_vm") as Node3D).transform.origin.distance_to(base.origin), 0.0, 0.001, "and back to the hip pose")


func test_no_layer_literal_is_left_in_the_holder() -> void:
	# the numbers T-353 lifted into gunfeel.json must not come back as literals (the work order's straggler check)
	var src: String = FileAccess.get_file_as_string("res://gravelight/weapons/weapon_holder.gd")
	for lit: String in ["0.000045", "limit_length(0.075)", "13.0, 0.55", "11.0, 0.7", "WALL_PULL_REACH", "WALL_PULL_FULL",
			"sw * 0.009", "dip * 0.011", "Vector3(0.0, -0.03, 0.006)", "Vector3(0.0, -0.045, 0.01)", "Vector3(-0.05, 0.0, -0.02)",
			"(fall_speed - 2.0) / 8.0", "wv * 1.15", "randf_range(-0.15, 0.15)", "randf_range(-0.4, 0.4)", "delta * 4.5", "delta * 6.5",
			"lerpf(1.0, 0.12, ads_e)", "0.3 * ads_sway", "sin(_idle_t * 0.83)", "Vector3(0.015, -0.07, 0.03)", "Vector3(-0.012, -0.008, 0.008)",
			"Vector3(0.22, 0.12, 0.08)", "Vector3(0.0, -0.09, 0.03)", "Vector3(0.02, -0.17, 0.05)", "* 40.0"]:
		assert_false(src.contains(lit), "weapon_holder.gd has no '%s' (gunfeel.json has it)" % lit)
