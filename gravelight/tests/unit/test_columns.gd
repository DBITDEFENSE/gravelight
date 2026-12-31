extends GutTest
## Operation Funkstille transmitters, bunker interlock and command radio.

var _flags: Dictionary


func before_each() -> void:
	_flags = GameState.flags.duplicate()
	GameState.flags.clear()
	GameState.map_id = &"map04d_mondlicht"


func after_each() -> void:
	GameState.flags = _flags
	GameState.map_id = &""


func test_sign_stages() -> void:
	var stages: Array = GLData.load_json("res://data/gravelight/map04d.json").columns.sign.stages
	assert_eq(CancelSign.stage_text(stages, 0), "SENDER  3/3")
	assert_eq(CancelSign.stage_text(stages, 1), "SENDER  2/3")
	assert_eq(CancelSign.stage_text(stages, 2), "SENDER  1/3")
	assert_eq(CancelSign.stage_text(stages, 3), "FUNKSTILLE")
	assert_eq(CancelSign.stage_text(stages, 9), "FUNKSTILLE", "clamped")
	assert_eq(CancelSign.stage_text([], 2), "")
	var sign := CancelSign.new()
	sign.stages = stages
	add_child_autofree(sign)
	sign.set_stage(3)
	assert_eq(sign._display.text, "FUNKSTILLE")
	sign.lights_out()
	assert_eq(sign._lamp.light_energy, 0.0)


func test_controller_rules() -> void:
	assert_false(MondlichtController.account_opens(2, 3))
	assert_true(MondlichtController.account_opens(3, 3))
	assert_almost_eq(MondlichtController.clock_after(-1.0, 5.0), -1.0, 0.001, "an idle clock stays idle")
	assert_almost_eq(MondlichtController.clock_after(10.0, 4.0), 6.0, 0.001)
	assert_almost_eq(MondlichtController.clock_after(2.0, 4.0), 0.0, 0.001, "never below zero")
	assert_eq(MondlichtController.warning_due(200.0, [180.0, 60.0], []), -1, "not yet")
	assert_eq(MondlichtController.warning_due(170.0, [180.0, 60.0], []), 0, "three minutes")
	assert_eq(MondlichtController.warning_due(170.0, [180.0, 60.0], [0]), -1, "given")
	assert_eq(MondlichtController.warning_due(50.0, [180.0, 60.0], [0]), 1, "one minute")


func test_ray_near_the_cap() -> void:
	assert_true(RetentionColumn.ray_near(Vector3.ZERO, Vector3.FORWARD, Vector3(0.3, 0, -6), 1.4))
	assert_false(RetentionColumn.ray_near(Vector3.ZERO, Vector3.FORWARD, Vector3(3.0, 0, -6), 1.4), "wide")
	assert_false(RetentionColumn.ray_near(Vector3.ZERO, Vector3.BACK, Vector3(0, 0, -6), 1.4), "behind")
	assert_false(RetentionColumn.ray_near(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, -30), 1.4), "too far")


func test_intercept_unlocks_fuses_and_lodestone_speeds_up_sabotage() -> void:
	GLVO.reset_match()
	var col: RetentionColumn = RetentionColumn.new()
	col.index = 2
	col.column_id = &"column_2"
	col.panel_key = "FALKE"
	add_child_autofree(col)
	col.global_position = Vector3(50, 0, 50)
	await wait_physics_frames(1)
	assert_false(col.dark)
	assert_false(col.can_interact(null))
	GameState.set_flag(&"callsigns_known")
	assert_true(col.can_interact(null))
	assert_almost_eq(col.hold_time(null), 4.0, 0.001, "a 4 s pull")
	col.lift_cap()
	assert_true(col.cap_lifted and GameState.has_flag(&"cap_lifted_2"))
	assert_almost_eq(col.hold_time(null), 1.0, 0.001, "the cap lifted: 1 s")
	col.interact(null)
	assert_true(col.dark)
	assert_true(GameState.has_flag(&"column_2_dark"))
	assert_false(col.can_interact(null), "cannot pull twice")
	col.interact(null)
	assert_true(col.dark, "stays off")


func test_console_state_machine_and_vote() -> void:
	assert_eq(AccountConsole.state_for(false, false, false, false), AccountConsole.C.DARK)
	assert_eq(AccountConsole.state_for(true, false, false, false), AccountConsole.C.READY)
	assert_eq(AccountConsole.state_for(true, true, false, false), AccountConsole.C.TUNING)
	assert_eq(AccountConsole.state_for(true, false, true, false), AccountConsole.C.VOTE)
	assert_eq(AccountConsole.state_for(true, true, true, true), AccountConsole.C.DONE)
	assert_true(AccountConsole.vote_complete([1], [1]), "solo: one vote")
	assert_false(AccountConsole.vote_complete([1], [1, 2]), "co-op: everyone")
	assert_true(AccountConsole.vote_complete([2, 1], [1, 2]))
	assert_false(AccountConsole.vote_complete([], []), "nobody alive: no vote")


func test_replicated_flags_update_the_equipment() -> void:
	var col := RetentionColumn.new()
	add_child_autofree(col)
	GameState.set_flag(&"cap_lifted_1")
	GameState.set_flag(&"column_1_dark")
	assert_true(col.cap_lifted and col.dark)
	assert_false(col._fuse.visible)
	assert_eq(col._number.text, "AUS")
