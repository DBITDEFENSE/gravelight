extends GutTest
## T-567: the raised platforms of the express and the coast ropeway. Three rows of a service's file have to stay in
## step with its platform's deck (the ticket line, the pad, the places riders are set down), and the walk aboard is
## plain arithmetic that can be checked without a map.
const Train := preload("res://gravelight/world/front_train.gd")
const FILES := ["res://data/gravelight/front_express.json", "res://data/gravelight/front_coast_line.json"]


func _on_walk(stage: Dictionary, at: Array) -> bool:
	for row: Dictionary in stage.walk:
		if row.y is Array:
			continue   # a stair, not the deck
		var r: Array = row.rect
		if absf(float(row.y) - float(at[1])) < 0.01 and at[0] >= r[0] - 0.001 and at[0] <= r[2] + 0.001 and at[2] >= r[1] - 0.001 and at[2] <= r[3] + 0.001:
			return true
	return false


func test_the_ticket_the_pad_and_the_exits_are_on_the_deck() -> void:
	for file: String in FILES:
		var cfg := GLData.load_json(file)
		assert_eq(cfg.stages.size(), cfg.stations.size(), file)
		for i in cfg.stages.size():
			var stage: Dictionary = cfg.stages[i]
			var tag := "%s %s" % [file.get_file(), stage.name]
			var top := float(stage.top)
			assert_true(_on_walk(stage, cfg.platforms[i]), tag + ": the pad is on the deck's walk area")
			assert_almost_eq(float(cfg.stations[i][1]), top, 0.001, tag + ": the ticket line is at the deck's height")
			assert_gte(stage.exits.size(), Train.SEATS, tag + ": a place for every seat")
			for spot: Array in stage.exits:
				assert_true(_on_walk(stage, spot), tag + ": exit %s is on the deck's walk area" % [spot])
			for a in stage.exits.size():
				for b in range(a + 1, stage.exits.size()):
					assert_gt(ClimbLink._v3(stage.exits[a]).distance_to(ClimbLink._v3(stage.exits[b])), 0.95, tag + ": two riders never share a place")
			# both gates stand on the ticket line, inside the stretch of fence that sells the ticket
			assert_eq(stage.gates.size(), 2, tag + ": a gate for each car")
			var line := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(float(stage.ticket.yaw)))
			for gate: Array in stage.gates:
				var off := Vector3(gate[0], top, gate[1]) - ClimbLink._v3(cfg.stations[i])
				assert_lt(absf(off.dot(line)), float(stage.ticket.span) + 0.01, tag + ": gate within the ticket's span")
				assert_lt((off - line * off.dot(line)).length(), 0.01, tag + ": gate on the ticket line")
			# the stair starts on the ground, ends at the deck and is no steeper than a stair
			var flight: Dictionary = stage.flights[0]
			var foot := ClimbLink._v3(flight.foot)
			var head := ClimbLink._v3(flight.head)
			# T-568: an open flight comes down onto another platform's deck, not onto the ground
			var landing := float(stage.seam[1][1]) if bool(flight.get("open", false)) else float(stage.ground)
			assert_almost_eq(foot.y, landing, 0.001, tag + ": the stair's foot is on the ground")
			assert_almost_eq(head.y, top, 0.001, tag + ": the stair's head is at the deck")
			assert_lt((head.y - foot.y) / Vector2(head.x - foot.x, head.z - foot.z).length(), 0.8, tag + ": a stair, not a ladder")
			assert_lt(ClimbLink._v3(stage.seam[0]).distance_to(foot), 0.6, tag + ": the walk mesh joins the ground at the stair's foot")
			# nothing hangs in a standing player's face: the notice and the lanterns clear head height
			assert_gt(float(stage.board.at[1]) - float(stage.board.plate[1]) * 0.5 - top, 2.1, tag + ": the notice hangs over head height")
			for lamp: Array in stage.lamps:
				assert_gt(float(lamp[1]) - top, 2.2, tag + ": a lantern hangs over head height")


func test_the_payers_car_fills_first() -> void:
	var train: Train = autofree(Train.new())
	train.lead = 0
	assert_eq([train.car_of(0), train.car_of(1), train.car_of(2), train.car_of(3)], [0, 0, 1, 1])
	train.lead = 1
	assert_eq([train.car_of(0), train.car_of(1), train.car_of(2), train.car_of(3)], [1, 1, 0, 0])


func test_a_walk_aboard_takes_its_time_and_ends_at_the_seat() -> void:
	for file: String in FILES:
		var train: Train = autofree(Train.new())
		train.cfg = GLData.load_json(file)
		var way := [Vector3(0, 4, 0), Vector3(3, 4, 0), Vector3(3, 4, 0.8), Vector3(3.4, 4, 2.0)]
		assert_almost_eq(train._step_time([Vector3.ZERO, Vector3(0.2, 0, 0)]), float(train.cfg.step_s), 0.001, "a short step is not a jump")
		assert_almost_eq(train._step_time([Vector3.ZERO, Vector3(40, 0, 0)]), float(train.cfg.step_max_s), 0.001, "a long walk does not hold the car")
		assert_almost_eq(train._stride(way, 0.0), way[0], Vector3.ONE * 0.001)
		assert_almost_eq(train._stride(way, 1.0), way[3], Vector3.ONE * 0.001)
		# the walk follows its corners: it never cuts from the first leg across to the last
		var cut := 0.0
		for k in 41:
			var at: Vector3 = train._stride(way, k / 40.0)
			var best := INF
			for leg in way.size() - 1:
				best = minf(best, Geometry3D.get_closest_point_to_segment(Vector3(at.x, 4, at.z), way[leg], way[leg + 1]).distance_to(Vector3(at.x, 4, at.z)))
			cut = maxf(cut, best)
			assert_lt(at.y - 4.0, float(train.cfg.step_lift_m) + 0.001)
		assert_lt(cut, 0.001, "the walk stays on its path")
		assert_lt(float(train.cfg.all_aboard_s) + float(train.cfg.step_max_s), float(train.cfg.boarding_s), "all aboard is the shorter wait")
