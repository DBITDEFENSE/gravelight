extends GutTest

const Hall := preload("res://gravelight/world/station_square.gd")
const Train := preload("res://gravelight/world/front_train.gd")
const Sites := preload("res://gravelight/world/transit_site.gd")
const District := preload("res://gravelight/world/front_stream.gd")


func test_signs_and_map_follow_the_actual_ticket_and_platform() -> void:
	# T-567: a square is the ground under a raised platform. Its plot holds the platform's pad, the coach gates and
	# the foot of the stair, the gates are on the side the express stands at (local +Z), and the stair starts on
	# the square's own ground.
	var sites: Array = GLData.load_json(Sites.DATA).sites
	var express := GLData.load_json("res://data/gravelight/front_express.json")
	# T-568: the Express's third stop, the quay halt on the branch, stands on Totenhafen's own quay and has no square.
	# T-584: nor has the fourth, the airfield halt on the ring.
	var halts := (1 if express.has("branch") else 0) + (1 if express.has("ring") else 0)
	assert_eq(sites.size(), express.stations.size() - halts)
	assert_eq(express.stages.size(), express.stations.size())
	for i in sites.size():
		var spec: Dictionary = sites[i]
		var stage: Dictionary = express.stages[i]
		var centre := ClimbLink._v3(spec.center)
		var plot := District.rect(spec.bounds)
		var flat := func(p: Vector3) -> Vector2:
			var v := (p-centre).rotated(Vector3.UP, -deg_to_rad(spec.yaw))
			return Vector2(v.x,v.z)
		var pad: Vector2 = flat.call(ClimbLink._v3(express.platforms[i]))
		var ticket: Vector2 = flat.call(ClimbLink._v3(express.stations[i]))
		var foot := ClimbLink._v3(stage.flights[0].foot)
		assert_true(plot.has_point(pad), "%s: pad in the plot" % spec.name)
		assert_true(plot.has_point(ticket), "%s: gates in the plot" % spec.name)
		assert_true(plot.has_point(flat.call(foot)), "%s: stair foot in the plot" % spec.name)
		assert_gt(ticket.y, pad.y+1.0, "%s: gates on the express side of the pad" % spec.name)
		assert_eq(foot.y, centre.y, "%s: the stair starts on the square" % spec.name)
		assert_almost_eq(float(express.platforms[i][1]), float(stage.top), 0.001)
		assert_almost_eq(float(express.stations[i][1]), float(stage.top), 0.001)


func test_timetable_observes_the_host_without_dispatching_a_train() -> void:
	var hall = autofree(Hall.new())
	var train = autofree(Train.new())
	hall.cfg = GLData.load_json(Sites.DATA)
	train.cfg = GLData.load_json("res://data/gravelight/front_express.json")
	train.link = train.cfg
	hall.line = train
	for i in 2:
		var board := Label3D.new()
		hall.add_child(board)
		hall.boards.append(board)
	for side in 2:
		train.dock = side
		train.goal = 1 - side  # T-568: a board reads the stop the train runs to, which is no longer always "the other end"
		for phase: StringName in [&"idle",&"boarding",&"ride",&"call",&"cooldown"]:
			train.state = phase
			train.elapsed = maxf(0.0, train.seconds()-2.75)
			var elapsed: float = train.elapsed
			hall._process(1.0)
			assert_eq(train.elapsed,elapsed)
			assert_eq(train.state,phase)
			assert_eq(train.dock,side)
			assert_eq(train.goal,1-side)
			var here: String = hall.boards[side].text
			var there: String = hall.boards[1-side].text
			match phase:
				&"idle":
					assert_eq(here,"BOARD NOW")
					assert_eq(there,"CALL FREE")
				&"boarding":
					assert_eq(here,"DEPARTS  03 s")
				&"ride",&"call":
					assert_eq(here,"EN ROUTE")
					assert_eq(there,"ARRIVES  03 s")
				&"cooldown":
					assert_eq(here,"READY IN  03 s")
					assert_eq(there,here)


func test_long_station_tooltip_keeps_one_line_in_the_world() -> void:
	var tag := {"kind":"note","label":"Inn Station\nExpress to Kaltenbrunn\n500 Scrip per squad"}
	var label := WorldMarks.label_text(tag,18)
	assert_string_contains(label,"Inn Station")
	assert_string_contains(label,"18 m")
	assert_false(label.contains("\n"))
	assert_false(label.contains(".."))
