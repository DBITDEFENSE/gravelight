extends RefCounted
## The surface service shares the underground train's authoritative ticket,
## clock, passenger and exit protocol. It never relies on the Chapel lock.
## T-568 (the owner: "make the train go in a loop and stop at every map"): with the harbour mounted the Express
## has a third stop and goes round: from the Inn to Kaltenbrunn, Totenhafen and back to the Inn (from Kaltenbrunn
## the Inn comes first, as it always has). A branch leaves the main line in the open country between the two,
## runs north past the rocket site, over the ridge and round the pen bunker to a halt on the sea front beside the
## ropeway's quay platform. One ticket is good for the round: the train waits at each stop
## with its riders aboard, and whoever wants that stop holds Use to get off.
## T-584 (the owner: "make the train tracks better and a full circle ... add a stop near the air field, add more
## detail to the train itself and more carts, add a conductor npc that tells jokes"): the branch runs on from the
## quay round to the Inn, so the track is a ring with Kaltenbrunn on a spur off it, and a ticket is a trip round
## it: from the Inn by Kaltenbrunn, Totenhafen and the airfield halt, and from Kaltenbrunn the other way (the Inn
## comes first from there, as it always has). The train turns only at Kaltenbrunn's buffer stop and never sets
## back in open country. It has an engine at each end, two goods wagons and a conductor (front_conductor.gd).
## T-585 (the owner: "add a route from the spur where the train activates its rocket boosters and blasts to the
## moon map, only after round 37", then T-621: "Make the rocket train available at round 25"): Kaltenbrunn's track runs on past its buffer and up a launch ramp
## (front_moon_line.gd). From round 25 the squad can send the train up it: the match goes on on Mondlicht.
const Train := preload("res://gravelight/world/front_train.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const DATA := "res://data/gravelight/front_express.json"
const STAGES := ["Inn", "Minehead", "Quay", "Airfield"]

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
	const Conductor := preload("res://gravelight/world/front_conductor.gd")
	const MoonLine := preload("res://gravelight/world/front_moon_line.gd")
	var engine: Node3D
	var harbour: Node3D
	## T-568, T-584: the track from Kaltenbrunn's buffer west along the main line, off it at the junction, north to
	## the quay halt and on round the ring: west along the sea front, south past the airfield halt and into the
	## Inn's station, where its last point is the main line's first (null without the harbour: two stops, as
	## before). Where it runs on the main line it is the main line's own curve turned round, so a train is in the
	## same place on either.
	var north: Curve3D
	## T-584: metres along `north` of Kaltenbrunn's stand, the quay's and the airfield halt's; and the length of one
	## round (the main line from the Inn's west end to Kaltenbrunn's stand, then `north` from there to its end).
	var mine := 0.0
	var quay_q := 0.0
	var quay_end := 0.0   # (where the branch's own trestle ends and the ring's begins)
	var halt_q := 0.0
	var lap_m := 0.0
	## T-584: where the coaches' middle stands while the train is at `dock`: metres round the ring, counted on from
	## lap to lap. Kaltenbrunn is a terminus, so the train comes back onto the ring the other way round each lap:
	## which way its stock faces follows from how many laps this number holds (`place`).
	var u_at := 0.0
	var _u_dock := 0
	## T-591: where the line's masts stand, at the rails' height (`_raise_masts`; the sound of each going by).
	## T-592: and the posts of the snow gallery, which go by the same way.
	var mast_feet := PackedVector3Array()
	## T-592: the snow gallery (Stock.gallery): its lines across the track from one portal to the other (the
	## world), the way to its wall at each, how long it is, and where on `north` it begins and ends (`lay_gallery`;
	## all empty or 0 without one).
	var gallery_line := PackedVector3Array()
	var gallery_wall := PackedVector3Array()
	var gallery_m := 0.0
	var gallery_from := 0.0
	var gallery_to := 0.0
	## T-584: the engine at the other end, and the goods wagons: [node, metres from the train's middle].
	var tail: Node3D
	var wagons: Array = []
	## T-593: the bellows between the set's vehicles, from the head to the tail (Stock.gangways).
	var gangways: Array[RideGangway] = []
	## T-594: the set's springs (RideRock: a blast near the train rocks its cars), and what a blast marks: the
	## vehicles' bodies along their own X (Stock.spans), the coaches' lamps ([the light, its energy, which coach]),
	## the glow of their dishes ([the coach's own material, its energy, which coach]) and how long ago each
	## coach's were shaken (under 0: they burn), the dust in the coaches' ceilings, the soot marks (the oldest is
	## used again) and the racks of glass over the benches.
	var rock: RideRock
	var racks: Array[ShatterSet] = []
	var soot: Array[MeshInstance3D] = []
	var _spans: Array = []
	var _lamps: Array = []
	var _glows: Array = []
	var _lamp_t: Array[float] = [-1.0, -1.0]
	var _dust: Array[CPUParticles3D] = []
	var _soot_next := 0
	const PIERS_WALKED := Rect2(-45, 62, 100, 50)
	var _rock_shown := false
	var conductor: Node3D
	## T-585: the Moon line that runs on from Kaltenbrunn's buffer (front_moon_line.gd: its lever); null without
	## the ring. While it launches the train it poses the stock on its own path.
	var moon
	## T-637: the squad's upgrades and the board they are bought at on every platform.
	var works: TrainWorks

	func install() -> void:
		add_to_group(&"front_express")
		add_to_group(&"front_train")
		add_to_group(&"play_space")
		process_physics_priority = -1
		process_priority = -1   # (T-588) the stock is stood for the frame before the player's camera is
		path = main_curve(cfg)
		raid = preload("res://gravelight/world/surface_raid.gd").new()
		raid.train = self
		raid.configure()
		var clear: Array = []
		for span: Array in cfg.clear_spans_x:
			clear.append([span[0], -INF, span[1], INF])
		clear.append_array(cfg.get("clear_rects", []))
		# T-584: the main line runs 6 m further into Kaltenbrunn than it did (room for an engine at that end of the
		# train): the old trestle's piers stand where they stood, and the new end is a short trestle of its own
		var old_end := path.get_closest_offset(ClimbLink._v3(cfg.viaduct_end))
		Stock.bridge(self, path, cfg, 0.0, "Viaduct", clear, Callable(), [], old_end)
		Stock.bridge(self, path, cfg, old_end, "ViaductEnd", clear)
		for c: Node in get_node("Viaduct").get_children():   # T-606: the dead walk round the piers south of the town
			var pier := c as CollisionShape3D
			if pier != null and (pier.shape as BoxShape3D).size.y > 2.0 and PIERS_WALKED.has_point(Vector2(pier.position.x, pier.position.z)):
				# (its outline on the walk mesh is square to the world and on the navigation server's lattice: a slanted
				# one leaves slivers the server cannot join)
				var mark := CollisionShape3D.new()
				var square := BoxShape3D.new()
				var wide: Vector3 = (pier.transform * AABB(-(pier.shape as BoxShape3D).size * 0.5, (pier.shape as BoxShape3D).size)).size
				square.size = Vector3(snappedf(wide.x + 0.9, 0.5) - 0.9, wide.y, snappedf(wide.z + 0.9, 0.5) - 0.9)
				mark.shape = square
				mark.disabled = true
				mark.position = Vector3(snappedf(pier.position.x, 0.25), pier.position.y, snappedf(pier.position.z, 0.25))
				mark.set_meta("aprons", Vector2.ZERO)
				mark.set_meta("stage", true)
				mark.add_to_group(&"transit_footprints")
				pier.add_sibling(mark)
		if harbour != null:
			# T-584: Kaltenbrunn is the ring's terminus: a buffer stop at the end of its track
			var last := Art.pose(path, path.get_baked_length() - 0.2)
			Stock.buffer(self, Transform3D(last.basis * Basis(Vector3.UP, PI), last.origin), cfg)
			_lay_branch()
		for i in mini(stop_count(), 3):
			# T-567: a platform at the coaches' floor with gates at their doors (the ticket lever stood on the ground
			# under the viaduct and lifted the rider 6 m into a coach)
			raise_stage(self, i, cfg.stages[i], harbour.position if i == 2 else Vector3.ZERO, STAGES[i])
		if north != null:
			_raise_halt()
		if not gallery_line.is_empty():
			_raise_gallery()
		if cfg.has("masts"):
			_raise_masts()
		for i in 2:
			art.cars.append(Stock.coach(self, i, cfg, art))
			if (cfg.get("feel", {}) as Dictionary).has("drift"):
				for side: float in [-1.0, 1.0]:
					art.drifts.append(Stock.drift(art.cars[i], cfg, side))
		engine = Stock.locomotive(self, cfg)
		tail = Stock.locomotive(self, cfg)
		tail.name = "ExpressEngineTail"
		var out := float(cfg.wagon_offset_m)
		wagons = [[Stock.wagon(self, "van", cfg), out], [Stock.wagon(self, "flat", cfg), -out]]
		gangways = Stock.gangways(cfg, [engine, wagons[0][0], art.cars[0], art.cars[1], wagons[1][0], tail])
		if cfg.has("rock"):
			_raise_rock()
		conductor = Conductor.board(self, art.cars[1])
		if north != null and cfg.has("moon"):
			moon = MoonLine.raise(self)
		_raise_sound()
		if cfg.has("works"):
			works = TrainWorks.raise(self)
		u_at = stop_u(dock)
		_u_dock = dock
		goal = next_stop(dock)
		_update_cars()
		art.signal_state(dock, state)
		_doors(true)
		if Net.is_authority():
			_publish()
		else:
			_read_host()

	## The main line's curve (the Inn to Kaltenbrunn), baked as finely as the stock that rides it needs (bake_m;
	## `branch_curve` takes the same from it).
	static func main_curve(cfg: Dictionary) -> Curve3D:
		return Train.curve(cfg.points, float(cfg.get("bake_m", 0.1)))

	## The curve of the branch and the ring (see `north`) for the main line `path`, with the harbour's origin at `at`.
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
		if cfg.has("ring"):   # T-584: on from the quay halt, round to the main line's own first point
			for p: Array in cfg.ring.points:
				knots.append(ClimbLink._v3(p))
			knots.append(path.get_point_position(0))
		# off the main line along its own tangent, then as Train.curve lays any track
		track.set_point_out(track.point_count - 1, path.get_point_in(j).normalized() * knots[0].distance_to(knots[1]) / 3.0)
		for i in range(1, knots.size()):
			var a := knots[i - 1]
			var b := knots[mini(i + 1, knots.size() - 1)]
			var tangent := (b - a).normalized()
			if cfg.has("ring") and i == knots.size() - 1:   # the ring runs onto the main line along the main line's own first tangent
				tangent = (path.get_point_position(1) - path.get_point_position(0)).normalized()
			track.add_point(knots[i], -tangent * a.distance_to(knots[i]) / 3.0, tangent * b.distance_to(knots[i]) / 3.0)
		return track

	## Where the stops are on `north` and how long one round is, with the harbour's origin at `at` (from the two
	## curves alone: nothing is built).
	func measure(at: Vector3) -> void:
		var spec: Dictionary = cfg.branch
		mine = float(cfg.coach_centre_m[1])
		var old_end: Vector3 = ClimbLink._v3(spec.harbour_points[spec.harbour_points.size() - 1]) + at
		quay_end = north.get_closest_offset(old_end)
		quay_q = quay_end - float(spec.stand_m)
		halt_q = north.get_closest_offset(ClimbLink._v3(cfg.ring.halt.at) + Vector3.UP * path.get_point_position(0).y)
		lap_m = stop_u(1) + north.get_baked_length() - mine
		lay_gallery()

	## The branch and the ring: `north`'s curve, where the stops are on it, and its two trestles (the branch's, to
	## where its buffer stood on the quay, with its piers where they always were; and the ring's, on from there).
	func _lay_branch() -> void:
		var spec: Dictionary = cfg.branch
		var at := harbour.position
		north = branch_curve(path, cfg, at)
		measure(at)
		var from := north.get_closest_offset(path.get_point_position(int(spec.junction)))
		var sea := at.z + float(spec.sea_z)
		var foot := func(p: Vector3) -> float:
			if p.z < sea:
				return float(spec.sea_base_y) + at.y
			return LandscapeTerrain.ground_height(p.x, p.z) - 0.4
		Stock.bridge(self, north, cfg, from, "Branch", spec.clear, foot, [float(spec.merge_m), float(spec.merge_dip_m)], quay_end)
		Stock.bridge(self, north, cfg, quay_end, "Ring", cfg.ring.clear, foot)

	## T-584: the airfield halt: a platform written for a track that runs east (Kaltenbrunn's rows again), turned
	## and set down beside the ring's track by cfg.ring.halt. Everything the service reads of it (the pad, the
	## places riders are set down, the ticket) goes through the same turn; its zone boxes are turned with it.
	func _raise_halt() -> void:
		var h: Dictionary = cfg.ring.halt
		var spec: Dictionary = cfg.stages[3]
		var holder := Node3D.new()
		holder.name = "AirfieldHalt"
		holder.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(h.yaw))), ClimbLink._v3(h.at)) * Transform3D(Basis.IDENTITY, -ClimbLink._v3(h.pivot))
		add_child(holder)
		var stage := Stage.build(holder, spec, Vector3.ZERO, {"to": str(cfg.names[next_stop(3)]).to_upper(),
			"from": str(cfg.names[3]).to_upper(), "cost": int(link.cost)})
		stages.append(stage)
		for child: Node in stage.get_children():
			var zone := child as ZoneVolume
			if zone != null:   # (an axis-aligned box: turned a quarter, its sides change places)
				zone.size = Vector3(zone.size.z, zone.size.y, zone.size.x)
		platforms.append(holder.transform * ClimbLink._v3(cfg.platforms[3]))
		var spots: Array[Vector3] = []
		for e: Array in spec.exits:
			spots.append(holder.transform * ClimbLink._v3(e))
		exit_spots.append(spots)
		var t := Train.Terminal.new()
		t.name = STAGES[3]
		t.side = 3
		t.train = self
		t.position = holder.transform * ClimbLink._v3(cfg.stations[3])
		t.rotation.y = deg_to_rad(float(spec.ticket.yaw) + float(h.yaw))
		t.span = float(spec.ticket.span)
		t.interact_size = Vector3(t.span * 2.0 + 1.0, 2.2, 0.9)
		t.interact_offset = Vector3(0, 1.1, -0.25)
		add_child(t)
		terminals.append(t)
		var lens := stage.get_meta("signal") as MeshInstance3D
		if lens != null:
			art.signals.append(lens)

	func stop_count() -> int:
		return 4 if north != null else 2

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

	## T-584: where stop `stop` is on one round: metres from the Inn's west end, the way the train goes round.
	func stop_u(stop: int) -> float:
		match stop:
			0: return float(cfg.coach_centre_m[0])
			1: return path.get_baked_length() - float(cfg.coach_centre_m[1])
			2: return stop_u(1) + quay_q - mine
		return stop_u(1) + halt_q - mine

	## How far it is from stop `from` to stop `to` going round the ring by way of Kaltenbrunn's side first (the way
	## the Inn's own round goes).
	func fwd(from: int, to: int) -> float:
		if north == null:
			return stop_u(to) - stop_u(from)
		return fposmod(stop_u(to) - stop_u(from), lap_m)

	## The way the train takes between two stops: the shorter one, signed (+ the way `fwd` counts, - back along the
	## ring). Two stops next to each other on the ring are always joined by the track between them, so a round
	## (cfg.rounds: each stop's neighbour next) never goes the long way; a free call takes the shorter way too.
	func way(from: int, to: int) -> float:
		var d := fwd(from, to)
		return d if north == null or d <= lap_m - d else d - lap_m

	## The stock with its middle `u` metres round the ring: [on `north` (else on the main line), metres along that
	## curve, which way the stock's own +X lies along it (1 or -1)]. Odd laps are run the other way round.
	func place(u: float) -> Array:
		if north == null:
			return [false, u, 1.0]
		var lap := floori(u / lap_m)
		var r := u - float(lap) * lap_m
		var sigma := 1.0 if posmod(lap, 2) == 0 else -1.0
		if r <= stop_u(1):
			return [false, r, sigma]
		return [true, mine + r - stop_u(1), -sigma]

	## The seconds of the leg between `dock` and `goal`: the track between two neighbours on the ring has its own
	## (cfg.legs: a ride's and a call's); a call between two stops that are not neighbours takes its length at
	## ring.call_mps.
	func _leg() -> Dictionary:
		return cfg.legs.get("%d-%d" % [mini(dock, goal), maxi(dock, goal)], {})

	func ride_s() -> float:
		var k: float = works.time_mult() if works != null else 1.0
		if north == null:
			return float(link.duration) * k
		var leg := _leg()
		return k * (float(leg.ride) if leg.has("ride") else clampf(absf(way(dock, goal)) / float(cfg.ring.ride_mps), 8.0, 120.0))

	func call_s() -> float:
		var k: float = works.time_mult() if works != null else 1.0
		if north == null:
			return float(cfg.call_s) * k
		var leg := _leg()
		return k * (float(leg.call) if leg.has("call") else clampf(absf(way(dock, goal)) / float(cfg.ring.call_mps), 5.0, 120.0))

	func seconds() -> float:
		var s := super.seconds()
		return s * works.cooldown_mult() if state == &"cooldown" and works != null else s

	func prompt(t: Train.Terminal, p: Player) -> String:
		var key := Interactable.prompt_key(&"interact")
		var left := ceili(maxf(0.0, seconds() - elapsed))
		if state == &"cooldown":
			var action := "Board" if t.side == dock else "Call"
			return "%s   /   %s in %d s" % [cfg.names[next_stop(t.side)], action, left]
		if state == &"idle":
			var to := next_stop(t.side)
			if t.side != dock:
				return "Hold [%s] to call the Express for %s   /   Free call" % [key, cfg.names[to]]
			if north != null:
				return "Hold [%s] to board the %s Express   /   then %s   /   %s Scrip per squad" % [
					key, cfg.names[to], cfg.names[int(cfg.rounds[dock][2])], t.price_str(p, int(cfg.cost))]
			return "Hold [%s] to board the %s Express   /   %s Scrip per squad" % [
				key, cfg.names[to], t.price_str(p, int(cfg.cost))]
		# A through train at Kaltenbrunn goes on to the quay while a new
		# ticket from this same gate goes straight back to the Inn.
		if state in [&"boarding", &"dwell"] and t.side == dock:
			if p.player_id not in riders and aboard() < SEATS:
				return "Hold [%s] to board for %s   /   Paid   /   %d s" % [key, cfg.names[next_stop(dock)], left]
			return super.prompt(t, p)
		return "Express   /   " + board_text(t.side)

	func _step_off(dt: float) -> void:
		# The marked exits face along the coach. Turn just the local rider
		# toward the ticket gate when the walk across the sill finishes.
		var p := map.player
		var arriving := is_instance_valid(p) and p.carry == self and _step_out.has(p.player_id)
		super._step_off(dt)
		if arriving and p.carry == null and not p.downed:
			var facing := terminals[dock].global_basis.z
			p.rotation.y = atan2(-facing.x, -facing.z)
			p.set_look_pitch(-0.16)
			p.reset_physics_interpolation()

	func _reached(paid: bool) -> void:
		u_at += way(_u_dock, dock)
		_u_dock = dock
		if paid and works != null:
			works.serve(riders)
		if dock < 2:
			map.front_arrival(dock, false)
		elif dock == 3:   # the airfield halt is the Inn's, and inside its airfield
			map.front_arrival(0, paid and not runs_on(dock))

	## T-584: whoever gets off at the airfield halt is inside the airfield: its gate to the Inn's grounds opens for
	## them, as it does for a crew that lands there (MapRoot.front_arrival). A train that only calls there, with
	## everybody staying aboard, opens nothing.
	func alight(pid: int) -> void:
		var aboard_was := aboard()
		super.alight(pid)
		if dock == 3 and aboard() < aboard_was:
			map.front_arrival(0, true)

	func _publish() -> void:
		super._publish()
		(GameState.flags[flag_key] as Dictionary)["u"] = u_at

	func _read_host() -> void:
		var data: Dictionary = GameState.flags.get(flag_key, {})
		if data.has("u") and int(data.get("n", 0)) > _serial:
			u_at = float(data.u)
			_u_dock = int(data.get("d", dock))
		super._read_host()

	## Where the coaches' middle stands at `stop`: [on `north` (or on the main line), metres along it].
	func stand(stop: int) -> Array:
		var at := place(stop_u(stop))
		return [at[0], at[1]]

	## Where the coaches' middle is `t` (0..1) of the shorter way from stop `from` to stop `to`, as `stand` gives it.
	func along(from: int, to: int, t: float) -> Array:
		var at := place(stop_u(from) + way(from, to) * ease_run(t))
		return [at[0], at[1]]

	## T-588: the place on the rails `at` metres along the curve `place` named: where a bogie stands. Past the
	## Inn's west end the two curves are one track (the ring closes there), so a vehicle that hangs over it is on
	## the other curve. Straight between the curve's baked points, which lie `bake_m` apart: the same distance
	## along the track is the same distance through space, so a train at a steady speed moves at one.
	func _rail(on_north: bool, at: float) -> Vector3:
		if north == null:
			return path.sample_baked(at)
		var end := north.get_baked_length()
		if on_north and at > end:
			return path.sample_baked(at - end)
		if not on_north and at < 0.0:
			return north.sample_baked(end + at)
		return (north if on_north else path).sample_baked(at)

	## The track's pose `at` metres along the curve `place` named, with the same hand-over at the Inn's west end
	## (the launcher's films stand their cameras by it, smoke_front_moon -- --film; the stock stands on `_rail`).
	func _spot(on_north: bool, at: float) -> Transform3D:
		if north == null:
			return Art.pose(path, at)
		var end := north.get_baked_length()
		if on_north and at > end:
			return Art.pose(path, at - end)
		if not on_north and at < 0.0:
			return Art.pose(north, end + at)
		return Art.pose(north if on_north else path, at)

	## Every vehicle of the train on the track `rail` describes, the train's middle `mid` metres along it and its
	## own +X lying `dir` (1 or -1) along it. An engine faces away from the coaches. (The Moon line stands the
	## stock on its ramp with this too.)
	func stand_stock(rail: Callable, mid: float, dir: float) -> void:
		var about := Basis(Vector3.UP, PI) if dir < 0.0 else Basis.IDENTITY
		for i in 2:
			art.cars[i].transform = ride(rail, mid + dir * (0.5 - i) * float(cfg.seat_spacing_m), float(cfg.get("coach_wheelbase_m", 4.2)), about)
		for w: Array in wagons:
			(w[0] as Node3D).transform = ride(rail, mid + dir * float(w[1]), float(cfg.get("wagon_wheelbase_m", 3.4)), about)
		for end: float in [1.0, -1.0]:
			var faces := Basis.IDENTITY if dir * end > 0.0 else Basis(Vector3.UP, PI)
			(engine if end > 0.0 else tail).transform = ride(rail, mid + dir * end * float(cfg.engine_offset_m), float(cfg.engine_wheelbase_m), faces)
		if rock != null and not rock.settled():   # (T-594) the bodies on their springs after a blast
			var cars := stock()
			for i in cars.size():
				cars[i].transform *= rock.lean(i)
		for g: RideGangway in gangways:   # (T-593) the bellows follow the two cars they join
			g.pose()

	## The stock `run_s` seconds into the run it is on (see Train._process: once a tick and once a drawn frame).
	func _stand_cars(run_s: float) -> void:
		if moon != null and moon.run_m >= 0.0:   # T-585: on its way up the ramp
			moon.pose_stock()
			return
		var u := u_at
		if state in [&"ride", &"call"] and goal != dock:
			u += way(dock, goal) * ease_run(run_s / maxf(seconds(), 0.01))
		var ref := place(u)
		var on_north: bool = ref[0]
		var rail := func(m: float) -> Vector3: return _rail(on_north, m)
		stand_stock(rail, float(ref[1]), float(ref[2]))

	## Which way the stock goes `run_s` seconds into this run, in its own frame (see Train._way_sign). `place` says
	## which way its +X lies along the track where it is; the run, which way along the track it goes.
	func _way_sign(run_s: float) -> float:
		var along := way(dock, goal)
		return float(place(u_at + along * ease_run(run_s / maxf(seconds(), 0.01)))[2]) * (-1.0 if along < 0.0 else 1.0)

	## T-590: the stretches of the line that carry masts, as `bridge` laid their decks, so that a mast stands at a
	## pier: [curve, from, to, the ground its piers keep off, a name].
	func mast_runs() -> Array:
		var clear: Array = []
		for span: Array in cfg.clear_spans_x:
			clear.append([span[0], -INF, span[1], INF])
		clear.append_array(cfg.get("clear_rects", []))
		var old_end := path.get_closest_offset(ClimbLink._v3(cfg.viaduct_end))
		var runs: Array = [[path, 0.0, old_end, clear, "MastsMain"], [path, old_end, -1.0, clear, "MastsEnd"]]
		if north != null:
			var from := north.get_closest_offset(path.get_point_position(int(cfg.branch.junction)))
			runs.append([north, from, quay_end, cfg.branch.clear, "MastsBranch"])
			var ring: Array = (cfg.ring.clear as Array).duplicate()
			ring.append_array(gallery_clear())   # (T-592) none inside the gallery: the feeders hang from its roof
			runs.append([north, quay_end, -1.0, ring, "MastsRing"])
		return runs

	## T-590: the stops' middles (no mast stands near a platform) and every track a train of this service runs on
	## (no mast stands in one's way): [stops, tracks].
	func mast_bounds() -> Array:
		var stops: Array = []
		for i in stop_count():
			var at: Array = place(stop_u(i))
			stops.append(_spot(at[0], at[1]).origin)
		var tracks: Array = [path]
		if north != null:
			tracks.append(north)
		if cfg.has("moon"):
			tracks.append(MoonLine.lay(path.sample_baked(path.get_baked_length()), cfg.moon, path.bake_interval).flight)
		return [stops, tracks]

	## T-590: the masts along the whole line (Stock.masts). T-591: where each stands, for the sound of its passing.
	func _raise_masts() -> void:
		var bounds := mast_bounds()
		for run: Array in mast_runs():
			var holder := Stock.masts(self, run[0], cfg, float(run[1]), float(run[2]), run[3], bounds[0], bounds[1], str(run[4]))
			mast_feet.append_array(holder.get_meta("feet", PackedVector3Array()))

	func _mast_feet() -> PackedVector3Array:
		return mast_feet

	## T-592: where the snow gallery stands: Stock.gallery_marks on the ring's deck, which begins at the quay
	## (`measure` calls this; nothing without a "gallery" or a ring).
	func lay_gallery() -> void:
		gallery_line.clear()
		gallery_wall.clear()
		gallery_m = 0.0
		if north == null or not cfg.has("gallery"):
			return
		var span := Stock.gallery_span(north, cfg, quay_end)
		gallery_from = span[0]
		gallery_to = span[1]
		for mark: Transform3D in Stock.gallery_marks(north, cfg, quay_end):
			if not gallery_line.is_empty():
				gallery_m += Vector2(mark.origin.x - gallery_line[gallery_line.size() - 1].x, mark.origin.z - gallery_line[gallery_line.size() - 1].z).length()
			gallery_line.append(mark.origin)
			gallery_wall.append(Stock.gallery_wall(mark, cfg))

	## The ground the gallery stands over, as a mast's `clear` ([x0, z0, x1, z1], world): none without one.
	func gallery_clear() -> Array:
		if gallery_line.is_empty():
			return []
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p: Vector3 in gallery_line:
			lo = lo.min(Vector2(p.x, p.z))
			hi = hi.max(Vector2(p.x, p.z))
		return [[lo.x - 0.5, lo.y - 0.5, hi.x + 0.5, hi.y + 0.5]]

	## T-592: the gallery itself, on the ring's deck: the ground under it is the land's.
	func _raise_gallery() -> void:
		var foot := func(p: Vector3) -> float: return LandscapeTerrain.ground_height(p.x, p.z)
		var body := Stock.gallery(self, north, cfg, quay_end, -1.0, foot)
		mast_feet.append_array(body.get_meta("posts", PackedVector3Array()))

	## T-592 (Train.shelter): how far `at` is under the gallery's roof and which way its wall lies from there: a
	## level vector toward the wall, nothing long outside, 1 long from gallery.portal_m/2 inside a portal on (it
	## grows across each portal over portal_m, half at the portal's own line). Inside means between the wall and
	## the posts and between the ground under the deck and the roof.
	func shelter(at: Vector3) -> Vector3:
		var n := gallery_line.size()
		if n < 2:
			return Vector3.ZERO
		var g: Dictionary = cfg.gallery
		var half := float(g.in_m) + 0.3
		var ramp := maxf(0.5, float(g.get("portal_m", 6.0)))
		var run := 0.0
		for i in n - 1:
			var a := gallery_line[i]
			var b := gallery_line[i + 1]
			var d := Vector2(b.x - a.x, b.z - a.z)
			var length := d.length()
			var rel := Vector2(at.x - a.x, at.z - a.z)
			var t := rel.dot(d) / maxf(length * length, 0.0001)
			# a place on the outside of a bend lies past the end of one stretch and before the start of the next:
			# each stretch reaches a little over its ends (the first to take it has it), the outer two half a
			# portal's length
			var lap := half * 0.12 / length
			var before := -ramp * 0.5 / length if i == 0 else -lap
			var past := 1.0 + ramp * 0.5 / length if i == n - 2 else 1.0 + lap
			if t >= before and t <= past and (rel - d * t).length() <= half:
				var rail := lerpf(a.y, b.y, clampf(t, 0.0, 1.0))
				if at.y < rail - 3.0 or at.y > rail + float(g.clear_m):
					return Vector3.ZERO
				var along := run + clampf(t, 0.0 if i > 0 else before, 1.0 if i < n - 2 else past) * length
				var wall := gallery_wall[i].lerp(gallery_wall[i + 1], clampf(t, 0.0, 1.0)).normalized()
				return wall * clampf(minf(along, gallery_m - along) / ramp + 0.5, 0.0, 1.0)
			run += length
		return Vector3.ZERO

	## T-592 (Train.sheltered): true while a coach is in the gallery, or will be within `ahead_s` seconds on the
	## run it is on.
	func sheltered(ahead_s := 0.0) -> bool:
		if gallery_line.is_empty() or not _under_way() or goal == dock:
			return false
		var total := maxf(seconds(), 0.01)
		var reach := float(cfg.seat_spacing_m)
		var lo := INF
		var hi := -INF
		for t: float in [elapsed, elapsed + maxf(ahead_s, 0.0)]:
			var at := place(u_at + way(dock, goal) * ease_run(t / total))
			if bool(at[0]):
				lo = minf(lo, float(at[1]))
				hi = maxf(hi, float(at[1]))
		return hi + reach >= gallery_from and lo - reach <= gallery_to

	## The set's six vehicles from the head to the tail (as Stock.gangway_rows and Stock.spans count them).
	func stock() -> Array[Node3D]:
		return [engine, wagons[0][0] as Node3D, art.cars[0] as Node3D, art.cars[1] as Node3D, wagons[1][0] as Node3D, tail]

	## T-594: the springs under the set, and the things on it that a blast marks (see `blast`).
	func _raise_rock() -> void:
		var c: Dictionary = cfg.rock
		_spans = Stock.spans(cfg)
		rock = RideRock.new(c, _spans.size())
		for i in 2:
			var car: Node3D = art.cars[i]
			for lamp: OmniLight3D in Stock.lanterns(car):
				_lamps.append([lamp, lamp.light_energy, i])
			var glow := Stock.dish_glow(car, cfg)
			if glow != null:
				_glows.append([glow, glow.emission_energy_multiplier, i])
			if c.has("dust"):
				_dust.append(Stock.dust(car, i, cfg))
			if c.has("rack"):
				racks.append(Stock.rack(car, i, cfg))
		if c.has("soot"):
			for j in int(c.soot.count):
				# (kept under the service, out of sight, until `_mark` hangs one on a vehicle)
				var mark := Stock.soot(7.3 * j, c.soot, float(cfg.sign_distance_m))
				add_child(mark)
				soot.append(mark)
		if not Effects.exploded.is_connected(_on_blast):
			Effects.exploded.connect(_on_blast)

	func _on_blast(at: Vector3, radius: float) -> void:
		blast(at, radius)

	## T-594 (the owner's brief: "Explosions / Reactive suspension and environmental damage"): a blast at `at` (the
	## world) of `radius`. Every vehicle in its reach is shoved on its springs (RideRock). One that feels it
	## enough throws the snow off its roof; a coach's lamps go out for a moment and flutter back, and dust falls
	## from its ceiling; the one that feels it the most creaks, and keeps a soot mark on the flank toward the
	## blast; and what the blast reaches of the glass in the racks breaks. Only what is seen and heard: the
	## train's run, its riders' places and the raid do not read any of it. Returns how hard each vehicle felt it
	## (0..1, from the head to the tail; nothing without springs).
	func blast(at: Vector3, radius: float) -> Array[float]:
		var out: Array[float] = []
		if rock == null or engine == null or not engine.is_inside_tree():
			return out
		var c: Dictionary = cfg.rock
		var cars := stock()
		var most := 0.0
		var hit := -1
		for i in cars.size():
			var span := Vector2(float(_spans[i][0]), float(_spans[i][1]))
			var place := cars[i].global_transform * rock.lean(i).affine_inverse()   # where it stands on the rails
			var k := RideRock.felt(at, radius, place, span, c)
			out.append(k)
			if k <= 0.0:
				continue
			rock.shove(i, at, radius, place, span)
			if k > most:
				most = k
				hit = i
			if c.has("snow") and k >= float(c.snow.from):
				Effects.dirt_burst(place * Vector3((span.x + span.y) * 0.5, float(cfg.stock.crown_m) + 0.1, 0.0), "snow", float(c.snow.strength) * k, Vector3.UP, int(c.snow.amount))
			var coach := i - 2
			if coach < 0 or coach > 1:
				continue
			if c.has("lamps") and k >= float(c.lamps.from):
				_lamp_t[coach] = 0.0
			if coach < _dust.size() and k >= float(c.dust.from):
				_dust[coach].restart()
				_dust[coach].emitting = true
		for glass: ShatterSet in racks:
			glass._on_explosion(at, radius)
		if hit < 0:
			return out
		if c.has("creak") and most >= float(c.creak.from) and AudioDirector.has_sound(str(c.creak.key)):
			AudioDirector.play_3d(str(c.creak.key), cars[hit].global_position + Vector3.UP * float(c.body_m), lerpf(float(c.creak.db[0]), float(c.creak.db[1]), most))
		if c.has("soot") and most >= float(c.soot.from):
			_mark(hit, cars[hit], at, most)
		return out

	## A soot mark on vehicle `i`'s flank toward a blast at `at` that it felt `k` hard: on the panel under its
	## waist, on the flat stretch of the flank nearest the blast. None when the blast was over it or under it.
	func _mark(i: int, car: Node3D, at: Vector3, k: float) -> void:
		var c: Dictionary = cfg.rock.soot
		var here := car.global_transform.affine_inverse() * at
		if soot.is_empty() or absf(here.z) < float(c.beside_m):
			return
		var run: Array = []
		for flat: Array in _spans[i][2]:   # the stretch its place along the car is in, or the nearest one
			if run.is_empty() or absf(clampf(here.x, float(flat[0]), float(flat[1])) - here.x) < absf(clampf(here.x, float(run[0]), float(run[1])) - here.x):
				run = flat
		var s: Dictionary = cfg.stock
		var wide := minf(lerpf(float(c.size_m[0]), float(c.size_m[1]), k), float(run[1]) - float(run[0]))
		var low := float(s.sill[0])
		var high := float(cfg.deck_m) + float(s.waist_m)
		var side := signf(here.z)
		var mark := soot[_soot_next]
		_soot_next = (_soot_next + 1) % soot.size()
		if mark.get_parent() != car:
			if mark.get_parent() != null:
				mark.get_parent().remove_child(mark)
			car.add_child(mark)
		mark.transform = Transform3D(
			Basis(Vector3.UP, 0.0 if side > 0.0 else PI) * Basis.from_scale(Vector3(wide, minf(wide, high - low), 1.0)),
			Vector3(clampf(here.x, float(run[0]) + wide * 0.5, float(run[1]) - wide * 0.5), (low + high) * 0.5, side * (float(s.sill[1]) + float(c.off_m))))
		mark.visible = true

	## T-594: one drawn frame of the springs and of the lamps a blast shook (Train._process, before the stock is
	## stood for the frame). While the train stands, the swinging cars are stood for the frame here, and once
	## more when they have come to rest. A rider who has Reduce camera motion on is not rocked.
	func _ride_rock(mine: Player, dt: float) -> void:
		if rock == null:
			return
		rock.share = mine.camera_motion_scale() if mine != null and mine.carry == self else 1.0
		var moving := rock.step(dt)
		for coach in _lamp_t.size():
			if _lamp_t[coach] < 0.0:
				continue
			_lamp_t[coach] += dt
			var left := RideRock.lamp(_lamp_t[coach], cfg.rock.lamps)
			if _lamp_t[coach] >= float(cfg.rock.lamps.dark_s) + float(cfg.rock.lamps.flicker_s):
				_lamp_t[coach] = -1.0
			for row: Array in _lamps:
				if int(row[2]) == coach:
					(row[0] as OmniLight3D).light_energy = float(row[1]) * left
			for row: Array in _glows:
				if int(row[2]) == coach:
					(row[0] as StandardMaterial3D).emission_energy_multiplier = float(row[1]) * left
		if (moving or _rock_shown) and not _under_way():
			_stand_cars(elapsed)
		_rock_shown = moving

	## T-593: the gangways over the rails this drawn frame (RideGangway.ride): each is knocked as the bogie under
	## it crosses a rail joint, the joints counted as the local rider's view and the train's sound count them (from
	## the leading wheelset of the coach he rides in), so he sees the knock he feels and hears.
	func _ride_gangways(mine: Player, run_s: float) -> void:
		if gangways.is_empty():
			return
		var h := 1.0 / 120.0
		var v := absf(_run_m(run_s + h) - _run_m(run_s - h)) / (2.0 * h)
		var way := _way_sign(run_s)
		var c := 0
		if mine != null and mine.carry == self:
			c = maxi(0, art.cars.find(_car_of_rider(mine)))
		var lead := _lead_axle(c, way)
		var m := _run_m(run_s)
		for g: RideGangway in gangways:
			g.ride(m + (g.along - lead) * way, v)

	## T-591: the set's wheelsets (see Train.axles). The coaches, the wagons and the engines stand on bogies they
	## share with their neighbours (T-588), so the set has seven: each is named once, with the first vehicle that
	## stands on it. An engine at the tail faces away from the coaches, so its +X is the train's -X.
	func axles() -> Array:
		var rows: Array = []   # [vehicle, its middle along the train, half its wheelbase, 1 when its +X is the train's]
		for i in art.cars.size():
			rows.append([art.cars[i], (0.5 - i) * float(cfg.seat_spacing_m), float(cfg.get("coach_wheelbase_m", 4.2)) * 0.5, 1.0])
		for w: Array in wagons:
			rows.append([w[0], float(w[1]), float(cfg.get("wagon_wheelbase_m", 3.4)) * 0.5, 1.0])
		rows.append([engine, float(cfg.engine_offset_m), float(cfg.engine_wheelbase_m) * 0.5, 1.0])
		rows.append([tail, -float(cfg.engine_offset_m), float(cfg.engine_wheelbase_m) * 0.5, -1.0])
		var out: Array = []
		for row: Array in rows:
			for end: float in [1.0, -1.0]:
				var at := float(row[1]) + end * float(row[2])
				var shared := false
				for other: Array in out:
					if absf(float(other[2]) - at) < 0.5:
						shared = true
				if not shared:
					out.append([row[0], end * float(row[2]) * float(row[3]), at])
		return out

	func _lead_axle(c: int, way: float) -> float:
		return (0.5 - c) * float(cfg.seat_spacing_m) + way * float(cfg.get("coach_wheelbase_m", 4.2)) * 0.5

	## Metres along the ring the train has run `run_s` seconds into the run it is on (see Train._run_m).
	func _run_m(run_s: float) -> float:
		if not (state in [&"ride", &"call"]) or goal == dock:
			return 0.0
		return absf(way(dock, goal)) * ease_run(run_s / maxf(seconds(), 0.01))

	func seat_position(i: int) -> Vector3:
		return art.cars[car_of(i)].to_global(Vector3(0.0, cfg.deck_m, (0.5 - i % 2)*float(cfg.seat_width_m)))

	## T-584: which of coach `c`'s sides the platform of `dock` is on (1: its own +Z). The train comes round the
	## ring facing the other way every lap, so this is read from where the platform is, not from a table.
	func platform_side(c: int) -> float:
		var car: Node3D = art.cars[c]
		return 1.0 if (platforms[dock] - car.global_position).dot(car.global_transform.basis.z) >= 0.0 else -1.0

	## The coach's door on the platform's side.
	func car_door(c: int) -> Vector3:
		return art.cars[c].to_global(Vector3(0.0, cfg.deck_m, float(cfg.sill_m) * platform_side(c)))

	func _door_dock() -> int:
		return 0 if platform_side(0) < 0.0 else 1

	## A rider taking a seat looks the way the train leaves this stop: toward the coach's -X when that end leads.
	func _faces_back() -> bool:
		if north == null:
			return dock == 1
		var ahead := -1.0 if way(dock, goal) < 0.0 else 1.0
		return float(place(u_at + ahead)[2]) * ahead < 0.0
