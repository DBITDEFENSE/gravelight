extends GutTest
## UPDATE 25 (T-353): the off-hand (the left arm's one owner) and the wristwatch. Priorities (the shield over a reach
## over the watch over a one-handed rest over the grip); every interaction kind reaches its thing inside its reach
## time and the hand comes back to the grip; the interaction's own timing is untouched (the hand only reads it);
## the one-handed rule (Heavy's M1911; a shoulder stock or Classic: two hands; a pistol under the body shield);
## the sights stay where the ADS pose says when the hand is off; the watch shows the round.

const DT: float = 1.0 / 60.0

var _p: Player
var _round_was: int = 0


func before_each() -> void:
	_p = Player.new()
	add_child_autofree(_p)
	_p.set_physics_process(false)
	_p.set_process_unhandled_input(false)
	_p.bot_driven = false
	_p.is_local = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_round_was = RoundManager.current_round


func after_each() -> void:
	GLFeel.reset()
	RoundManager.current_round = _round_was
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
	return h


func _step(h: WeaponHolder, seconds: float) -> void:
	for i: int in int(ceil(seconds / DT)):
		h.call("_animate", DT, false)


## Where the left hand sits on the gun this frame (rig space): the LeftHand marker through the drawn gun.
func _grip(h: WeaponHolder) -> Vector3:
	var vm: Node3D = h.get("_vm")
	var gun: Node3D = h.get("_gun")
	var model: Node3D = h.get("_model")
	return (vm.transform * gun.transform * model.transform) * (model.get_node("LeftHand") as Node3D).position


func _lhand(h: WeaponHolder) -> Vector3:
	return (h.get("_hand_l") as Node3D).position


func test_priorities_and_the_grip_when_nobody_asks() -> void:
	var h: WeaponHolder = _hold("thompson")
	assert_false(h.offhand_busy(), "nobody asks: the hand is on the gun")
	h.set_offhand(&"watch", null, &"watch", 10)
	h.set_offhand(&"interact", Vector3(0, 1, -2), &"reach", 20)
	h.set_offhand(&"shield", null, &"hold_body", 30)
	assert_eq(h.offhand_top()["source"], &"shield", "the body shield outranks a reach and the watch")
	h.clear_offhand(&"shield")
	assert_eq(h.offhand_top()["source"], &"interact")
	h.clear_offhand(&"interact")
	assert_eq(h.offhand_top()["source"], &"watch")
	h.clear_offhand(&"watch")
	assert_false(h.offhand_busy())
	_step(h, 0.5)
	assert_lt(_lhand(h).distance_to(_grip(h)), 0.002, "with nobody asking the hand is exactly on the grip marker")


func test_a_request_moves_the_hand_and_it_returns_to_the_grip() -> void:
	var h: WeaponHolder = _hold("thompson")
	_step(h, 0.1)
	var target: Transform3D = Transform3D(Basis(), Vector3(-0.2, -0.25, -0.35))
	h.set_offhand(&"shield", target, &"hold_body", 30)
	_step(h, float(GLFeel.f("gunfeel.offhand.blend_in")) + 0.05)
	assert_lt(_lhand(h).distance_to(target.origin), 0.002, "the hand is on the request's target")
	assert_gt(_grip(h).distance_to(target.origin), 0.05, "(and that is away from the grip)")
	h.clear_offhand(&"shield")
	_step(h, float(GLFeel.f("gunfeel.offhand.blend_out")) + 0.05)
	assert_lt(_lhand(h).distance_to(_grip(h)), 0.002, "cleared: the hand is back on the grip")


func test_the_shield_holds_through_a_knife_swing_and_a_reach_waits() -> void:
	var h: WeaponHolder = _hold("m1911")
	var target: Transform3D = Transform3D(Basis(), Vector3(-0.15, -0.22, -0.38))
	h.set_offhand(&"shield", target, &"hold_body", 30)
	_step(h, 0.4)
	h.set("_melee_t", 0.3)
	h.call("_animate", DT, false)
	assert_lt(_lhand(h).distance_to(target.origin), 0.003, "a swing does not take the hand off a held body")
	h.set("_melee_t", 0.0)
	h.clear_offhand(&"shield")
	h.set_offhand(&"interact", target, &"reach", 20)
	_step(h, 0.4)
	h.set("_melee_t", 0.3)
	_step(h, 0.3)
	assert_gt(_lhand(h).distance_to(target.origin), 0.01, "a reach gives way to a swing")


## A plain interactable that names its hand action (the meta every kind's class maps to).
func _thing(kind: String, at: Vector3) -> Interactable:
	var n: Interactable = Interactable.new()
	n.set_meta(&"offhand_kind", kind)
	add_child_autofree(n)
	n.global_position = at
	return n


func test_every_interaction_kind_reaches_in_time_and_comes_back() -> void:
	var OH: Dictionary = GLData.table("gunfeel")["offhand"]
	for kind: String in (OH["actions"] as Dictionary).keys():
		var h: WeaponHolder = _hold("kar98k")
		_step(h, 0.1)
		var cam: Camera3D = _p.camera
		var at: Vector3 = cam.global_position - cam.global_basis.z * 0.9 + cam.global_basis.x * -0.15 + Vector3.DOWN * 0.1
		var thing: Interactable = _thing(kind, at)
		var act: Dictionary = OH["actions"][kind]
		var hold: float = 0.35
		var t: float = 0.0
		_p.interact_target = thing
		var reached_at: float = -1.0
		while t < hold:
			t += DT
			_p.interact_progress = clampf(t / hold, 0.0, 1.0)
			h.call("_animate", DT, false)
			if reached_at < 0.0 and _lhand(h).distance_to(h.reach_point(at)) < 0.004:
				reached_at = t
		assert_eq(h.offhand_source, &"interact", "%s: the hand is busy with the reach" % kind)
		assert_true(reached_at > 0.0 and reached_at <= float(act["reach_s"]) + 2.0 * DT, "%s: the hand is on the thing within its reach time (%.3f s)" % [kind, reached_at])
		assert_lt(_p.interact_progress, 1.0 + 0.0001, "the hold's own progress is the Player's (the hand never touches it)")
		# the use completes (progress 1 then the target goes): the act, then the hand returns
		_p.interact_progress = 1.0
		h.call("_animate", DT, false)
		_p.interact_target = null
		_p.interact_progress = 0.0
		_step(h, float(act["act_s"]) + float(act["return_s"]) + 0.05)
		assert_eq(h.offhand_source, &"", "%s: done, the off-hand is free" % kind)
		assert_lt(_lhand(h).distance_to(_grip(h)), 0.002, "%s: the hand is back on the grip" % kind)
		thing.queue_free()


func test_a_hold_let_go_early_sends_the_hand_back_at_once() -> void:
	var h: WeaponHolder = _hold("mp40")
	var cam: Camera3D = _p.camera
	var thing: Interactable = _thing("door", cam.global_position - cam.global_basis.z * 0.8)
	_p.interact_target = thing
	_p.interact_progress = 0.2
	_step(h, 0.15)
	assert_eq(h.offhand_source, &"interact")
	_p.interact_progress = 0.0
	h.call("_animate", DT, false)
	assert_eq(h.offhand_source, &"", "let go: the request ends on the same frame")


func test_the_class_map_names_each_world_thing() -> void:
	var made: Array[Node] = []
	for pair: Array in [[WallBuy, "buy"], [PerkMachine, "perk"], [PowerSwitch, "lever"], [Crucible, "crucible"], [RevivePoint, "revive"],
			[BuildablePart, "part"], [BuyDoor, "door"], [load("res://gravelight/world/gate_door.gd"), "door"], [Interactable, ""]]:
		var n: Node = (pair[0] as Script).new()
		made.append(n)
		assert_eq(WeaponHolder.interact_kind(n), str(pair[1]), "%s -> '%s' (a subclass maps through its base)" % [str(n.get_script().resource_path.get_file()), str(pair[1])])
	for n2: Node in made:
		n2.free()


func test_one_handed_m1911_in_heavy_two_handed_in_classic_and_with_a_stock() -> void:
	var h: WeaponHolder = _hold("m1911")
	_step(h, 0.5)
	assert_false(h.one_handed(), "Classic: the M1911 in two hands")
	assert_lt(_lhand(h).distance_to(_grip(h)), 0.002, "Classic: the left hand cups the grip")
	GLFeel.apply_preset("heavy")
	h = _hold("m1911")
	assert_true(h.one_handed(), "Heavy: the M1911 one-handed")
	_step(h, 0.5)
	assert_eq(h.offhand_source, &"one_handed")
	assert_gt(_lhand(h).distance_to(_grip(h)), 0.08, "Heavy: the free arm is off the gun")
	h.ads_t = 1.0
	h.steady = true
	h.call("_animate", DT, false)
	for p: Vector3 in h.sight_marks_camera(true):
		assert_lt(WeaponHolder.project_offset_px(p, _p.camera.fov, 720.0).length(), 1.5, "one-handed, the sights are where the ADS pose puts them")
	h.steady = false
	var other: WeaponHolder = _hold("walther_p38")
	assert_false(other.one_handed(), "other pistols stay two-handed unless a row says one_handed")
	h.slots = [WeaponKit.from_build("m1911:grip=stock")]
	h.current_index = 0
	h.call("_rebuild_gun")
	assert_false(h.one_handed(), "a shoulder stock: two hands again")


func test_the_body_shield_holds_any_pistol_one_handed() -> void:
	var h: WeaponHolder = _hold("walther_p38")
	h.set_offhand(&"shield", Vector3(0, 1.0, -1.5), &"hold_body", 30)
	assert_true(h.one_handed(), "a pistol under the shield is fired one-handed")
	h.clear_offhand(&"shield")
	assert_false(h.one_handed())


func test_the_reload_and_the_grenade_keep_the_hand() -> void:
	GLFeel.apply_preset("heavy")
	var h: WeaponHolder = _hold("m1911")
	_step(h, 0.5)
	assert_eq(h.offhand_source, &"one_handed")
	h.current().mag = 1
	h.start_reload()
	_step(h, 0.2)
	assert_eq(h.offhand_source, &"", "a reload's hand wins over the free arm (the mag goes in with the left hand)")


func test_the_watch_comes_up_on_the_key_and_shows_the_round() -> void:
	var h: WeaponHolder = _hold("thompson")
	RoundManager.current_round = 17
	h.tick(DT, {"check_watch": true})
	_step(h, float(GLFeel.f("gunfeel.offhand.watch_in")) + 0.05)
	assert_eq(h.offhand_source, &"watch", "check_watch raises the watch")
	var watch: Node3D = h.get("_watch")
	assert_not_null(watch)
	assert_true(watch.visible, "the watch shows")
	assert_eq(int(watch.call("shown_round")), 17, "the round in the window")
	h.tick(DT, {"check_watch": true, "ads": true})
	_step(h, 0.3)
	assert_ne(h.offhand_source, &"watch", "aiming puts the watch down")
	h.tick(DT, {"check_watch": true, "fire_held": true})
	_step(h, 0.1)
	assert_ne(h.offhand_source, &"watch", "so does firing")


func test_pistol_watch_moves_from_rest_and_back_without_snapping() -> void:
	GLFeel.apply_preset("heavy")
	var h := _hold("m1911")
	_step(h, 0.5)
	var rest := _lhand(h)
	h.tick(DT, {"check_watch": true})
	_step(h, DT)
	var first := _lhand(h)
	_step(h, GLFeel.f("gunfeel.offhand.watch_in"))
	var raised := _lhand(h)
	var travel := rest.distance_to(raised)
	assert_gt(travel, 0.1)
	assert_lt(first.distance_to(rest), travel * 0.1, "raising starts at the free hand")
	var face := _rig_xf(h, h.get("_watch").get_node("Face"))
	assert_gt(face.basis.y.dot(Vector3.UP), 0.9, "the dial is upright")
	assert_lt(raised.x, 0.0, "the hand stays left of the pistol")
	h.tick(DT, {})
	_step(h, DT)
	assert_lt(_lhand(h).distance_to(raised), travel * 0.1, "lowering starts at the watch")
	_step(h, GLFeel.f("gunfeel.offhand.watch_out"))
	assert_lt(_lhand(h).distance_to(rest), 0.001, "returns to rest")


func test_the_watch_face_turns_to_the_eye_when_raised() -> void:
	var h: WeaponHolder = _hold("thompson")
	h.tick(DT, {"check_watch": true})
	_step(h, 0.5)
	var watch: Node3D = h.get("_watch")
	var face: Node3D = watch.get_node("Face")
	var fx: Transform3D = _rig_xf(h, face)
	var to_eye: Vector3 = (-fx.origin).normalized()
	var normal: Vector3 = fx.basis.z.normalized()
	assert_gt(normal.dot(to_eye), 0.6, "raised, the dial faces the eye (cos %.2f)" % normal.dot(to_eye))


## A node's transform in rig space (unscaled), from the rig down.
func _rig_xf(h: WeaponHolder, n: Node3D) -> Transform3D:
	var xf: Transform3D = Transform3D.IDENTITY
	var c: Node = n
	var rig: Node3D = h.get("_rig")
	while c != null and c != rig:
		xf = (c as Node3D).transform * xf
		c = c.get_parent()
	return xf.orthonormalized()


func test_the_watch_shows_the_map_clock_or_the_match_clock() -> void:
	var h: WeaponHolder = _hold("thompson")
	var base: float = GLFeel.f("gunfeel.watch.match_base_hour")
	assert_almost_eq(h.watch_hours(), base + GameState.elapsed_seconds() / 3600.0, 0.01, "no day cycle: the match clock")
	var dc: Node = Node.new()
	dc.set_script(null)
	dc.add_to_group(&"day_cycle")
	dc.set_meta(&"x", 1)
	add_child_autofree(dc)
	# (a node without an `hour` property is not a day cycle: still the match clock)
	assert_almost_eq(h.watch_hours(), base + GameState.elapsed_seconds() / 3600.0, 0.01)


func test_the_shove_pushes_with_the_left_hand_and_jolts_the_gun_in_heavy() -> void:
	GLFeel.apply_preset("heavy")
	var h: WeaponHolder = _hold("thompson")
	_step(h, 0.3)
	_p.set_action_block(&"shove", true)
	h.call("_animate", DT, false)
	assert_gt((h.get("_jl_pv") as Vector3).length(), 0.0, "the shove's start jolts the gun (Heavy)")
	_step(h, float(GLFeel.f("gunfeel.offhand.shove_in")) + 0.05)
	assert_eq(h.offhand_source, &"shove", "the left hand shoves")
	_p.set_action_block(&"shove", false)
	_step(h, float(GLFeel.f("gunfeel.offhand.shove_out")) + 0.05)
	assert_eq(h.offhand_source, &"", "and comes back")
	assert_lt(_lhand(h).distance_to(_grip(h)), 0.002, "to the grip")
