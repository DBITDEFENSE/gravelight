extends RefCounted
## T-565: the coast ropeway, the ride between the Crossroads Inn and Totenhafen. Two open cars on one rope, from a
## mast at the east edge of the Inn's grounds over the churchyard's far wall, the spruces, the dock basin and the
## pen bunker's roof (30 m up: the cars cross 3 m above its snow), down the quay face to the quay. It is the mine train's service with another vehicle: the same ticket,
## clock, seats, bot boarding, exits and host flag (`front_coast`). Numbers: data/gravelight/front_coast_line.json.
const Train := preload("res://gravelight/world/front_train.gd")
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Look := preload("res://gravelight/world/front_coast_line_art.gd")
const DATA := "res://data/gravelight/front_coast_line.json"

static func build(root: MapRoot, harbour: Node3D) -> Node3D:
	var line := Service.new()
	line.map = root
	line.name = "FrontCoastLine"
	line.cfg = GLData.load_json(DATA)
	line.link = line.cfg
	line.harbour = harbour
	line.dock = 1 if str(root.start_row.get("id", "")) == str(line.cfg.district) else 0
	line.ticket_key = &"front_coast"
	line.flag_key = &"front_coast"
	root.add_child(line)
	line.install()
	return line


class Service extends Train:
	var harbour: Node3D
	## The fixed parts (rope, towers, masts): the sail hides them for a viewer on U-1047's deck.
	var scenery: Node3D

	func install() -> void:
		add_to_group(&"front_coast_line")
		add_to_group(&"front_train")
		add_to_group(&"play_space")
		process_physics_priority = -1
		process_priority = -1   # (T-588) the cabins are stood for the frame before the player's camera is
		var at := harbour.position
		var pts: Array = (cfg.inn_points as Array).duplicate()
		for p: Array in cfg.harbour_points:
			pts.append([p[0] + at.x, p[1] + at.y, p[2] + at.z])
		path = Train.curve(pts, float(cfg.get("bake_m", 0.1)))
		raid = preload("res://gravelight/world/surface_raid.gd").new()
		raid.train = self
		raid.configure()
		scenery = Node3D.new()
		scenery.name = "Art"
		add_child(scenery)
		_ropeway(at)
		for i in 2:
			# T-567: a platform beside the cabins with gates at their doors (the lever stood on the ground under them)
			raise_stage(self, i, cfg.stages[i], Vector3.ZERO if i == 0 else at, "Inn" if i == 0 else "Quay")
			art.cars.append(Look.car(self, cfg, i, art))
		_rumble = AudioDirector.make_loop_3d("ore_cart_rumble", art.cars[0])
		_update_cars()
		art.signal_state(dock, state)
		_doors(true)
		if Net.is_authority():
			_publish()
		else:
			_read_host()

	func prompt(t: Train.Terminal, p: Player) -> String:
		if state == &"idle" and t.side == dock:
			return "Hold [%s] to ride the ropeway to %s   /   %s Scrip per squad" % [
				Interactable.prompt_key(&"interact"), cfg.names[1 - dock], t.price_str(p, int(cfg.cost))]
		return super.prompt(t, p).replace("mine train", "ropeway").replace("Mine train", "Ropeway").replace("Train leaves", "Ropeway leaves")

	func _plan_exits() -> void:
		if not riders.is_empty() and dock == 0:
			map.front_arrival(0, false)
		super._plan_exits()

	## The cabins `run_s` seconds into the run they are on (T-588: once a tick and once a drawn frame, see
	## Train._process; they gain and lose their speed as Train.glide has it).
	func _stand_cars(run_s: float) -> void:
		var u := ease_run(run_s / maxf(seconds(), 0.01)) if state in [&"ride", &"call"] else 0.0
		var length := path.get_baked_length()
		var centre := lerpf(float(cfg.dock_m[0]), length - float(cfg.dock_m[1]), u if dock == 0 else 1.0 - u)
		for i in 2:
			var d := clampf(centre + (0.5 - i) * float(cfg.car_spacing_m), 0.0, length)
			var ahead := path.sample_baked(minf(length, d + 0.6)) - path.sample_baked(maxf(0.0, d - 0.6))
			# A car hangs level whatever the rope's slope: its X axis is the way it travels, flattened.
			var x := Vector3(ahead.x, 0, ahead.z).normalized()
			art.cars[i].transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), path.sample_baked(d))

	## Two riders a cabin, one each side of the lantern and a step apart along it, so nobody rides inside a
	## squadmate's shoulder (`seats`: [along, across] metres from the cabin's middle).
	func seat_position(i: int) -> Vector3:
		var seat: Array = cfg.seats[i % 2]
		return art.cars[car_of(i)].to_global(Vector3(seat[0], cfg.deck_m, seat[1]))

	## The cabin's door: on the side away from the towers' sheave arms, where both platforms stand.
	func car_door(c: int) -> Vector3:
		return art.cars[c].to_global(Vector3(0.0, cfg.deck_m, -float(cfg.sill_m)))

	## How far along the path the cars pass over the ground point `p` (the rope climbs and drops steeply: the nearest
	## point in space is not always the one overhead).
	func _over(p: Vector2) -> float:
		var length := path.get_baked_length()
		var best := 0.0
		var least := INF
		var d := 0.0
		while d <= length:
			var at := path.sample_baked(d)
			var gap := Vector2(at.x, at.z).distance_squared_to(p)
			if gap < least:
				least = gap
				best = d
			d += 0.5
		return best

	## The rope above the cars' path, its towers and the two end masts.
	func _ropeway(at: Vector3) -> void:
		var b := Batch.new()
		var length := path.get_baked_length()
		# The same lip supplies the launch point and the art. This spur
		# stays east of the cabins and has no influence on ground navigation.
		var cliff: Dictionary = cfg.boarding_raid.cliff
		var lip := ClimbLink._v3(cliff.lip)
		for spur: Array in cliff.spurs:
			var top := lip + Vector3(spur[0],spur[2],spur[1])
			var foot := Vector3(top.x,cliff.base_y,top.z)
			var stone := top - Vector3.UP * float(cliff.snow_m)
			b.pole(foot,stone,spur[3],"rock_dark")
			b.pole(stone,top,spur[3],"snow")
		var lift := Vector3.UP * float(cfg.rope_m)
		var n := ceili(length / float(cfg.rope_step_m))
		for i in n:
			b.pole(path.sample_baked(length * i / n) + lift, path.sample_baked(length * (i + 1) / n) + lift, 0.07, "steel")
		var towers: Array[Vector3] = []
		for p: Array in cfg.pylons:
			towers.append(Vector3(p[0], -12.0, p[1]))
		for p: Array in cfg.harbour_pylons:
			towers.append(Vector3(p[0], p[1], p[2]) + at)
		for foot: Vector3 in towers:
			var offset := _over(Vector2(foot.x, foot.z))
			var head := path.sample_baked(offset) + lift
			var along := (path.sample_baked(minf(length, offset + 1.0)) - path.sample_baked(maxf(0.0, offset - 1.0)))
			along = Vector3(along.x, 0, along.z).normalized()
			var across := along.cross(Vector3.UP).normalized()
			Look.tower(b, foot, head, across, along)
			Look.tower_lamp(scenery, head + Vector3.UP * 0.62 - across * 1.2, cfg)
		var blocks := StaticBody3D.new()
		blocks.name = "Masts"
		add_child(blocks)
		for i in 2:
			var m: Array = cfg.masts[i]
			var foot := Vector3(m[0], 0, m[1]) + (Vector3.ZERO if i == 0 else at)
			Look.mast(b, foot, path.sample_baked(0.0 if i == 0 else length) + lift)
			Train.Art._collision(blocks, Transform3D(Basis.IDENTITY, foot + Vector3.UP * 1.5), Vector3(0.4, 3.0, 0.4))
		b.emit(scenery, float(cfg.draw_m))
