extends RefCounted
## The surface service shares the underground train's authoritative ticket,
## clock, passenger and exit protocol. It never relies on the Chapel lock.
const Train := preload("res://gravelight/world/front_train.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const DATA := "res://data/gravelight/front_express.json"

static func build(root: MapRoot) -> Node3D:
	var express := Service.new()
	express.map = root
	express.name = "FrontExpress"
	express.cfg = GLData.load_json(DATA)
	express.link = express.cfg
	express.dock = 1 if root.valley_start else 0
	express.ticket_key = &"front_express"
	express.flag_key = &"front_express"
	root.add_child(express)
	express.install()
	return express


class Service extends Train:
	var engine: Node3D

	func install() -> void:
		add_to_group(&"front_express")
		add_to_group(&"front_train")
		add_to_group(&"play_space")
		process_physics_priority = -1
		path = Train.curve(cfg.points)
		raid.train = self
		Stock.bridge(self, path, cfg)
		for i in 2:
			# T-567: a platform at the coaches' floor with gates at their doors (the ticket lever stood on the ground
			# under the viaduct and lifted the rider 6 m into a coach)
			raise_stage(self, i, cfg.stages[i], Vector3.ZERO, "Inn" if i == 0 else "Minehead")
			art.cars.append(Stock.coach(self, i, cfg, art))
		engine = Stock.locomotive(self, cfg)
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
			return "Hold [%s] to board the %s Express   /   %s Scrip per squad" % [
				Interactable.prompt_key(&"interact"), cfg.names[1-dock], t.price_str(p, int(cfg.cost))]
		return super.prompt(t, p).replace("mine train", "express").replace("Mine train", "Express")

	func _plan_exits() -> void:
		if not riders.is_empty():
			map.front_arrival(dock, false)
		super._plan_exits()

	func _update_cars() -> void:
		var u := smoothstep(0.0, seconds(), elapsed) if state in [&"ride", &"call"] else 0.0
		var centre := lerpf(float(cfg.coach_centre_m[0]), path.get_baked_length() - float(cfg.coach_centre_m[1]), u if dock == 0 else 1.0-u)
		for i in 2:
			art.cars[i].transform = Art.pose(path, centre + (0.5-i)*float(cfg.seat_spacing_m))
		engine.transform = Art.pose(path, centre + float(cfg.engine_offset_m))

	func seat_position(i: int) -> Vector3:
		return art.cars[car_of(i)].to_global(Vector3(0.0, cfg.deck_m, (0.5 - i % 2)*float(cfg.seat_width_m)))

	## The coach's door on the platform's side: north of the track at the Inn, south of it at the Minehead.
	func car_door(c: int) -> Vector3:
		return art.cars[c].to_global(Vector3(0.0, cfg.deck_m, float(cfg.sill_m) * (-1.0 if dock == 0 else 1.0)))
