extends RefCounted
## The surface service shares the underground train's authoritative ticket,
## clock, passenger and exit protocol. It never relies on the Chapel lock.
## T-568 (the owner: "make the train go in a loop and stop at every map"): with the harbour mounted the Express
## has a third stop and goes round: from the Inn to Kaltenbrunn, Totenhafen and back to the Inn (from Kaltenbrunn
## the Inn comes first, as it always has). A branch leaves the main line in the open country between the two,
## runs north past the rocket site, over the ridge and round the pen bunker to a halt on the sea front beside the
## ropeway's quay platform. One ticket is good for the round: the train waits at each stop
## with its riders aboard, and whoever wants that stop holds Use to get off.
const Train := preload("res://gravelight/world/front_train.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const DATA := "res://data/gravelight/front_express.json"
const STAGES := ["Inn", "Minehead", "Quay"]

static func build(root: MapRoot) -> Node3D:
	var express := Service.new()
	express.map = root
	express.name = "FrontExpress"
	express.cfg = GLData.load_json(DATA)
	express.link = express.cfg
	var district := str(express.cfg.branch.district)
	express.harbour = root.districts.get(district) as Node3D
	express.dock = 1 if root.valley_start else 0
	if express.harbour != null and str(root.start_row.get("id", "")) == district:
		express.dock = 2
	express.ticket_key = &"front_express"
	express.flag_key = &"front_express"
	root.add_child(express)
	express.install()
	return express


class Service extends Train:
	var engine: Node3D
	var harbour: Node3D
	## T-568: the track from Kaltenbrunn's buffer west along the main line, off it at the junction and north to the
	## quay halt (null without the harbour: two stops, as before). Where it runs on the main line it is the main
	## line's own curve turned round, so a train is in the same place on either.
	var north: Curve3D
	## The place east of the junction where a train between the Inn and the quay sets back: metres along `path`
	## (x) and along `north` (y).
	var turn := Vector2.ZERO

	func install() -> void:
		add_to_group(&"front_express")
		add_to_group(&"front_train")
		add_to_group(&"play_space")
		process_physics_priority = -1
		path = Train.curve(cfg.points)
		raid = preload("res://gravelight/world/surface_raid.gd").new()
		raid.train = self
		raid.configure()
		var clear: Array = []
		for span: Array in cfg.clear_spans_x:
			clear.append([span[0], -INF, span[1], INF])
		Stock.bridge(self, path, cfg, 0.0, "Viaduct", clear)
		if harbour != null:
			_lay_branch()
		for i in stop_count():
			# T-567: a platform at the coaches' floor with gates at their doors (the ticket lever stood on the ground
			# under the viaduct and lifted the rider 6 m into a coach)
			raise_stage(self, i, cfg.stages[i], harbour.position if i == 2 else Vector3.ZERO, STAGES[i])
		for i in 2:
			art.cars.append(Stock.coach(self, i, cfg, art))
		engine = Stock.locomotive(self, cfg)
		_rumble = AudioDirector.make_loop_3d("ore_cart_rumble", art.cars[0])
		goal = next_stop(dock)
		_update_cars()
		art.signal_state(dock, state)
		_doors(true)
		if Net.is_authority():
			_publish()
		else:
			_read_host()

	## The curve of the branch (see `north`) for the main line `path`, with the harbour's origin at `at`.
	static func branch_curve(path: Curve3D, cfg: Dictionary, at: Vector3) -> Curve3D:
		var spec: Dictionary = cfg.branch
		var j := int(spec.junction)
		var track := Curve3D.new()
		track.bake_interval = path.bake_interval
		for k in range(path.point_count - 1, j - 1, -1):
			track.add_point(path.get_point_position(k), path.get_point_out(k), path.get_point_in(k))
		var knots: Array[Vector3] = [path.get_point_position(j)]
		for p: Array in spec.points:
			knots.append(ClimbLink._v3(p))
		for p: Array in spec.harbour_points:
			knots.append(ClimbLink._v3(p) + at)
		# off the main line along its own tangent, then as Train.curve lays any track
		track.set_point_out(track.point_count - 1, path.get_point_in(j).normalized() * knots[0].distance_to(knots[1]) / 3.0)
		for i in range(1, knots.size()):
			var a := knots[i - 1]
			var b := knots[mini(i + 1, knots.size() - 1)]
			var tangent := (b - a).normalized()
			track.add_point(knots[i], -tangent * a.distance_to(knots[i]) / 3.0, tangent * b.distance_to(knots[i]) / 3.0)
		return track

	## The branch: `north`'s curve, the place trains set back at, its trestle and its buffer.
	func _lay_branch() -> void:
		var spec: Dictionary = cfg.branch
		var at := harbour.position
		north = branch_curve(path, cfg, at)
		var junction := path.get_point_position(int(spec.junction))
		var from := north.get_closest_offset(junction)
		turn.x = path.get_closest_offset(junction) + float(spec.turn_m)
		turn.y = north.get_closest_offset(path.sample_baked(turn.x))
		var clear: Array = spec.clear
		var sea := at.z + float(spec.sea_z)
		var foot := func(p: Vector3) -> float:
			if p.z < sea:
				return float(spec.sea_base_y) + at.y
			return LandscapeTerrain.ground_height(p.x, p.z) - 0.4
		Stock.bridge(self, north, cfg, from, "Branch", clear, foot, [float(spec.merge_m), float(spec.merge_dip_m)])
		Stock.buffer(self, Art.pose(north, north.get_baked_length() - 0.2), cfg)

	func stop_count() -> int:
		return 3 if north != null else 2

	## The round a ticket bought at `from` runs (cfg.rounds); while a paid trip is under way, the round of the stop
	## its ticket was bought at.
	func next_stop(from: int) -> int:
		if north == null:
			return 1 - from
		var order: Array = cfg.rounds[home if state in [&"boarding", &"ride", &"dwell"] else from]
		for i in order.size():
			if int(order[i]) == from:
				return int(order[(i + 1) % order.size()])
		return int(order[0])

	func runs_on(stop: int) -> bool:
		return north != null and stop != home

	func _leg() -> Dictionary:
		return cfg.legs.get("%d-%d" % [mini(dock, goal), maxi(dock, goal)], cfg.legs["0-1"])

	func ride_s() -> float:
		return float(_leg().ride) if north != null else float(link.duration)

	func call_s() -> float:
		return float(_leg().call) if north != null else float(cfg.call_s)

	func prompt(t: Train.Terminal, p: Player) -> String:
		if state == &"idle" and t.side == dock:
			var to := next_stop(dock)
			if north != null:
				return "Hold [%s] to board the %s Express   /   then %s   /   %s Scrip per squad" % [
					Interactable.prompt_key(&"interact"), cfg.names[to], cfg.names[int(cfg.rounds[dock][2])], t.price_str(p, int(cfg.cost))]
			return "Hold [%s] to board the %s Express   /   %s Scrip per squad" % [
				Interactable.prompt_key(&"interact"), cfg.names[to], t.price_str(p, int(cfg.cost))]
		return super.prompt(t, p).replace("mine train", "express").replace("Mine train", "Express")

	func _reached(_paid: bool) -> void:
		if dock < 2:
			map.front_arrival(dock, false)

	## Where the coaches' middle stands at `stop`: [on `north` (or on the main line), metres along it].
	func stand(stop: int) -> Array:
		match stop:
			0: return [false, float(cfg.coach_centre_m[0])]
			1: return [false, path.get_baked_length() - float(cfg.coach_centre_m[1])]
		return [true, north.get_baked_length() - float(cfg.branch.stand_m)]

	## Where the coaches' middle is `t` (0..1) of the way from stop `from` to stop `to`, as `stand` gives it.
	func along(from: int, to: int, t: float) -> Array:
		var ease := smoothstep(0.0, 1.0, t)
		if from + to == 1:   # the Inn and Kaltenbrunn: the main line
			return [false, lerpf(stand(from)[1], stand(to)[1], ease)]
		var quay := float(stand(2)[1])
		if from + to == 3:   # Kaltenbrunn and the quay: the branch, from the main line's far end
			var mine := float(cfg.coach_centre_m[1])
			return [true, lerpf(mine, quay, ease) if to == 2 else lerpf(quay, mine, ease)]
		# the Inn and the quay: the junction faces Kaltenbrunn, so the train runs past it and sets back
		var inn := float(stand(0)[1])
		var first := absf(turn.x - inn) if from == 0 else absf(quay - turn.y)
		var second := absf(quay - turn.y) if from == 0 else absf(turn.x - inn)
		var pause := clampf(float(cfg.branch.reverse_s) / maxf(seconds(), 0.01), 0.0, 0.5)
		var share := first / (first + second) * (1.0 - pause)
		if t < share:
			var u := smoothstep(0.0, 1.0, t / share)
			return [false, lerpf(inn, turn.x, u)] if from == 0 else [true, lerpf(quay, turn.y, u)]
		if t < share + pause:
			return [false, turn.x]
		var v := smoothstep(0.0, 1.0, (t - share - pause) / (1.0 - share - pause))
		return [true, lerpf(turn.y, quay, v)] if from == 0 else [false, lerpf(turn.x, inn, v)]

	func _update_cars() -> void:
		var at := stand(dock)
		if state in [&"ride", &"call"] and goal != dock:
			at = along(dock, goal, clampf(elapsed / maxf(seconds(), 0.01), 0.0, 1.0))
		# the engine is on Kaltenbrunn's side of the coaches: up the main line, down the branch. On the branch's
		# curve the stock is turned round, so it faces the same way where the two curves are one track.
		var track := north if at[0] else path
		var way := -1.0 if at[0] else 1.0
		var facing := Basis(Vector3.UP, PI) if at[0] else Basis.IDENTITY
		for i in 2:
			var pose := Art.pose(track, float(at[1]) + way * (0.5-i)*float(cfg.seat_spacing_m))
			art.cars[i].transform = Transform3D(pose.basis * facing, pose.origin)
		var mid := float(at[1]) + way * float(cfg.engine_offset_m)
		var half := float(cfg.engine_wheelbase_m) * 0.5
		var rear := track.sample_baked(mid - half, true)
		var fore := track.sample_baked(mid + half, true)
		var x := (fore - rear).normalized()
		var z := x.cross(Vector3.UP).normalized()
		engine.transform = Transform3D(Basis(x, z.cross(x), z) * facing, (rear + fore) * 0.5)

	func seat_position(i: int) -> Vector3:
		return art.cars[car_of(i)].to_global(Vector3(0.0, cfg.deck_m, (0.5 - i % 2)*float(cfg.seat_width_m)))

	## The coach's door on the platform's side (`door_side`: north of the track at the Inn, south of it at the
	## Minehead and at the quay).
	func car_door(c: int) -> Vector3:
		return art.cars[c].to_global(Vector3(0.0, cfg.deck_m, float(cfg.sill_m) * float(cfg.door_side[dock])))

	func _door_dock() -> int:
		return 0 if float(cfg.door_side[dock]) < 0.0 else 1
