extends RefCounted
## T-565: the coast ropeway, the ride between the Crossroads Inn and Totenhafen. Two open cars on one rope, from a
## mast at the east edge of the Inn's grounds over the churchyard's far wall, the spruces, the dock basin and the
## pen bunker's roof, down to the quay. It is the mine train's service with another vehicle: the same ticket,
## clock, seats, bot boarding, exits and host flag (`front_coast`). Numbers: data/gravelight/front_coast_line.json.
const Train := preload("res://gravelight/world/front_train.gd")
const Batch := preload("res://gravelight/world/detail_batch.gd")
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
		var at := harbour.position
		var pts: Array = (cfg.inn_points as Array).duplicate()
		for p: Array in cfg.harbour_points:
			pts.append([p[0] + at.x, p[1] + at.y, p[2] + at.z])
		path = Train.curve(pts)
		raid.train = self
		scenery = Node3D.new()
		scenery.name = "Art"
		add_child(scenery)
		_ropeway(at)
		for i in 2:
			var shift := Vector3.ZERO if i == 0 else at
			platforms.append(ClimbLink._v3(cfg.platforms[i]) + shift)
			var t := Train.Terminal.new()
			t.name = "Inn" if i == 0 else "Quay"
			t.side = i
			t.train = self
			t.position = ClimbLink._v3(cfg.stations[i]) + shift
			t.rotation.y = deg_to_rad(float(cfg.station_yaw[i]))
			t.interact_offset = Vector3.UP * 1.2
			t.interact_size = ClimbLink._v3(cfg.interaction_size)
			art.station(t, cfg.names[1 - i], "%d SCRIP / SQUAD" % int(cfg.cost))
			add_child(t)
			terminals.append(t)
			art.cars.append(_car(i))
		_rumble = AudioDirector.make_loop_3d("ore_cart_rumble", art.cars[0])
		_update_cars()
		art.signal_state(dock, state)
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

	func _update_cars() -> void:
		var u := smoothstep(0.0, seconds(), elapsed) if state in [&"ride", &"call"] else 0.0
		var length := path.get_baked_length()
		var centre := lerpf(float(cfg.dock_m[0]), length - float(cfg.dock_m[1]), u if dock == 0 else 1.0 - u)
		for i in 2:
			var d := clampf(centre + (0.5 - i) * float(cfg.car_spacing_m), 0.0, length)
			var ahead := path.sample_baked(minf(length, d + 0.6)) - path.sample_baked(maxf(0.0, d - 0.6))
			# A car hangs level whatever the rope's slope: its X axis is the way it travels, flattened.
			var x := Vector3(ahead.x, 0, ahead.z).normalized()
			art.cars[i].transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), path.sample_baked(d))

	func seat_position(i: int) -> Vector3:
		return art.cars[i / 2].to_global(Vector3(0.0, cfg.deck_m, (0.5 - i % 2) * float(cfg.seat_width_m)))

	## One open car: a plank floor, a low rail, a tin roof and the hanger up to the rope.
	func _car(i: int) -> Node3D:
		var car := Node3D.new()
		car.name = "Car%d" % (i + 1)
		add_child(car)
		var b := Batch.new()
		var top := float(cfg.rope_m)
		b.box(Vector3(0, -0.06, 0), Vector3(2.5, 0.12, 1.7), "beam")
		b.box(Vector3(0, -0.16, 0), Vector3(2.56, 0.1, 1.5), "iron")
		b.box(Vector3(0, 2.26, 0), Vector3(2.7, 0.08, 1.9), "loco_black")
		for side: float in [-1.0, 1.0]:
			b.box(Vector3(0, 0.45, side * 0.83), Vector3(2.5, 0.9, 0.06), "red_paint")
			b.box(Vector3(0, 0.94, side * 0.83), Vector3(2.5, 0.07, 0.1), "steel")
			b.box(Vector3(side * 1.22, 0.3, 0), Vector3(0.06, 0.6, 1.7), "red_paint")
			for x: float in [-1.2, 1.2]:
				b.box(Vector3(x, 1.12, side * 0.83), Vector3(0.08, 2.24, 0.08), "iron")
		b.pole(Vector3(0, 2.26, 0), Vector3(0, top - 0.12, 0), 0.11, "iron")
		b.box(Vector3(0, top - 0.02, 0), Vector3(0.9, 0.16, 0.2), "iron")
		for x: float in [-0.34, 0.34]:
			b.pole(Vector3(x, top + 0.02, -0.07), Vector3(x, top + 0.02, 0.07), 0.3, "steel")
		b.box(Vector3(0, 2.18, 0), Vector3(0.5, 0.06, 0.16), "bulb_warm")
		b.emit(car, float(cfg.draw_m))
		return car

	## The rope above the cars' path, its towers and the two end masts.
	func _ropeway(at: Vector3) -> void:
		var b := Batch.new()
		var length := path.get_baked_length()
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
			var head := path.sample_baked(path.get_closest_offset(Vector3(foot.x, 22.0, foot.z))) + lift
			var across := (path.sample_baked(minf(length, path.get_closest_offset(head) + 1.0)) - head).cross(Vector3.UP).normalized()
			for side: float in [-1.0, 1.0]:
				b.span(Vector3(foot.x, foot.y, foot.z) + across * side * 2.1, head + across * side * 0.35 + Vector3.UP * 0.5, 0.3, 0.3, "beam")
				b.span(Vector3(foot.x, lerpf(foot.y, head.y, 0.55), foot.z) + across * side * 1.1, head - across * side * 0.6 - Vector3.UP * 2.6, 0.12, 0.12, "iron")
			b.box(head + Vector3.UP * 0.42, Vector3(0.3, 0.3, 1.9), "beam", Basis(Vector3.UP, atan2(across.x, across.z)))
			b.box(head + Vector3.UP * 0.1, Vector3(0.5, 0.4, 0.3), "iron")
		var blocks := StaticBody3D.new()
		blocks.name = "Masts"
		add_child(blocks)
		for i in 2:
			var m: Array = cfg.masts[i]
			var foot := Vector3(m[0], 0, m[1]) + (Vector3.ZERO if i == 0 else at)
			var end := path.sample_baked(0.0 if i == 0 else length) + lift
			var tip := Vector3(foot.x, end.y + 0.9, foot.z)
			b.span(foot - Vector3.UP * 0.4, tip, 0.34, 0.34, "beam")
			b.span(tip - Vector3.UP * 0.5, end, 0.2, 0.2, "beam")
			b.span(Vector3(foot.x, end.y - 2.4, foot.z), end.lerp(tip, 0.25), 0.12, 0.12, "iron")
			b.box(end, Vector3(0.5, 0.5, 0.5), "iron")
			Train.Art._collision(blocks, Transform3D(Basis.IDENTITY, foot + Vector3.UP * 1.5), Vector3(0.4, 3.0, 0.4))
		b.emit(scenery, float(cfg.draw_m))
