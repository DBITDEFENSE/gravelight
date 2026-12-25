extends GutTest
const Roll := preload("res://gravelight/world/last_roll_call.gd")
var relay: Node
var root: MapRoot
var before: Dictionary

func before_each() -> void:
	before = GameState.flags.duplicate(true)
	GameState.flags.clear()
	root = MapRoot.new()
	root.one_front = true
	relay = Roll.new()
	relay.map = root
	relay.cfg = GLData.load_json(Roll.FILE)

func after_each() -> void:
	GameState.flags.clear()
	GameState.flags.merge(before)
	relay.free()
	root.free()

func test_no_quest_on_separate_maps() -> void:
	root.one_front = false
	assert_true(relay.current().is_empty())
	relay.advance("radio")
	assert_eq(relay.index(), 0)

func test_graph_progresses_in_order_once_and_reloads_every_checkpoint() -> void:
	var names := {}
	for i in relay.cfg.steps.size():
		var row: Dictionary = relay.cfg.steps[i]
		assert_false(names.has(row.id))
		names[row.id] = true
		assert_eq(relay.current(), row)
		relay.advance("bogus")
		assert_eq(relay.index(), i)
		if row.has("service"):
			relay.arrived(row.service, -1)
			assert_eq(relay.index(), i)
			relay.arrived(row.service, int(row.stop))
		elif row.has("target"):
			var site := Vector3(row.target[0], 0, row.target[1])
			relay.landed(site, false)
			assert_eq(relay.index(), i, "a rocket fired early does not count")
			relay.launched()
			relay.landed(site, true)
			assert_eq(relay.index(), i, "a round strike does not count")
			relay.landed(Vector3.ZERO, false)
			assert_eq(relay.index(), i, "a miss consumes the launch")
			relay.landed(site, false)
			assert_eq(relay.index(), i)
			relay.launched()
			relay.landed(site, false)
		else:
			relay.advance(row.id)
		assert_eq(relay.index(), i + 1, row.id)
		relay.advance(row.id)
		assert_eq(relay.index(), i + 1, "duplicate " + str(row.id))
	assert_true(relay.current().is_empty())
	assert_gt(names.size(), 16)

func test_weapons_keep_their_original_base_and_distinct_effects() -> void:
	var seen := {}
	for id: String in relay.cfg.weapons:
		var spec: Dictionary = relay.cfg.weapons[id]
		var w := WeaponInstance.create(StringName(spec.up))
		assert_eq(String(w.base_id()), id)
		assert_true(w.upgraded)
		seen[spec.effect] = true
	assert_eq(seen.size(), 3)
