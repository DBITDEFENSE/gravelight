extends GutTest
## T-637: the Express's upgrades: prices, levels, who may buy and when, and what each level changes.

const PID: int = 1


class Art extends RefCounted:
	var cars: Array = []


class Map extends Node:
	var players: Dictionary = {}
	var hud: Node = null
	var director: Node = null


class FakeTrain extends Node3D:
	var cfg: Dictionary = {}
	var state: StringName = &"idle"
	var terminals: Array = []
	var platforms: Array = []
	var dock: int = 0
	var art: Art = Art.new()
	var engine: Node3D
	var tail: Node3D
	var map: Map


var _t: FakeTrain
var _w: TrainWorks
var _flag: Variant = null


func before_each() -> void:
	_flag = GameState.flags.get(TrainWorks.FLAG)
	GameState.flags.erase(TrainWorks.FLAG)
	Economy.reset([PID])
	_t = FakeTrain.new()
	_t.cfg = GLData.load_json("res://data/gravelight/front_express.json")
	_t.map = Map.new()
	_t.add_child(_t.map)
	for i: int in 2:
		var car: Node3D = Node3D.new()
		_t.add_child(car)
		_t.art.cars.append(car)
	_t.engine = Node3D.new()
	_t.tail = Node3D.new()
	_t.add_child(_t.engine)
	_t.add_child(_t.tail)
	for i: int in 4:
		var stop: Node3D = Node3D.new()
		_t.add_child(stop)
		_t.terminals.append(stop)
		_t.platforms.append(Vector3.ZERO)
	add_child_autofree(_t)
	_w = TrainWorks.raise(_t)


func after_each() -> void:
	if _flag == null:
		GameState.flags.erase(TrainWorks.FLAG)
	else:
		GameState.flags[TrainWorks.FLAG] = _flag


func test_every_row_has_a_value_for_each_level() -> void:
	var c: Dictionary = _t.cfg.works
	var lists: Dictionary = {"engine": ["time_mult", "cooldown_mult"], "armour": ["hit_mult", "fewer_boarders"], "guns": ["count", "interval_s", "round_frac"], "supply": ["magazines", "heal"]}
	for id: String in TrainWorks.IDS:
		var n: int = TrainWorks.top_level(c, id)
		assert_eq(n, 3, id)
		assert_eq((TrainWorks.row_of(c, id)["lines"] as Array).size(), n, "%s: a line a level" % id)
		for key: String in lists[id]:
			assert_eq((TrainWorks.row_of(c, id)[key] as Array).size(), n, "%s %s" % [id, key])
		for i: int in range(1, n):
			assert_gt(TrainWorks.price(c, id, i), TrainWorks.price(c, id, i - 1), "%s costs more each time" % id)
		assert_eq(TrainWorks.price(c, id, n), 0)
	assert_eq((c["at"] as Array).size(), 4, "a board at every stop")
	assert_eq(_w.boards.size(), 4)


func test_buying_takes_the_scrip_and_raises_the_level() -> void:
	assert_eq(_w.time_mult(), 1.0)
	assert_eq(_w.refusal(PID, "engine"), "scrip")
	Economy.grant_raw(PID, 20000)
	var before: int = Economy.get_scrip(PID)
	_w.buy(PID, "engine")
	assert_eq(_w.level("engine"), 1)
	assert_eq(before - Economy.get_scrip(PID), TrainWorks.price(_t.cfg.works, "engine", 0))
	assert_lt(_w.time_mult(), 1.0)
	_w.buy(PID, "engine")
	_w.buy(PID, "engine")
	assert_eq(_w.cooldown_mult(), 0.0, "ready at once at the top")
	var left: int = Economy.get_scrip(PID)
	_w.buy(PID, "engine")
	assert_eq(Economy.get_scrip(PID), left, "nothing more to sell")
	assert_eq(_w.refusal(PID, "engine"), "fitted")
	assert_eq(_w.refusal(PID, "wings"), "fitted", "and nothing it does not have")
	assert_eq(GameState.flags[TrainWorks.FLAG], [3, 0, 0, 0], "the squad's peers read it there")


func test_nothing_is_fitted_under_way() -> void:
	Economy.grant_raw(PID, 20000)
	_t.state = &"ride"
	_w.buy(PID, "armour")
	assert_eq(_w.level("armour"), 0)
	_t.state = &"dwell"
	_w.buy(PID, "armour")
	_w.buy(PID, "armour")
	assert_lt(_w.hit_mult(), 0.5)
	assert_eq(_w.fewer(), 1)


func test_the_guns_stand_on_the_roofs_and_rest_when_no_trip_is_on() -> void:
	Economy.grant_raw(PID, 20000)
	assert_eq(_w._mounts.size(), 0)
	_w.buy(PID, "guns")
	assert_eq(_w._mounts.size(), 1)
	_w.buy(PID, "guns")
	assert_eq(_w._mounts.size(), 2)
	_w._fire_tick(5.0)
	assert_eq(_w.shots, 0, "idle: silent")


func test_a_train_comes_back_as_it_was() -> void:
	GameState.flags[TrainWorks.FLAG] = [1, 2, 1, 3]
	var w2: TrainWorks = TrainWorks.new()
	w2.train = _t
	w2.cfg = _t.cfg.works
	_t.add_child(w2)
	w2._install()
	assert_eq(w2.levels, [1, 2, 1, 3])
	assert_eq(TrainWorks.read_levels("broken"), [0, 0, 0, 0])
