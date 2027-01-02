extends RefCounted
## Same platform protocol as the railway. A single paid ticket opens the
## cabin, but each human must operate their own handle at the right apron.
const Train := preload("res://gravelight/world/front_train.gd")
const Airframe := preload("res://gravelight/world/front_bomber_airframe.gd")
const Battery := preload("res://gravelight/world/front_bomber_guns.gd")
const FLIGHT_FLAG := &"front_bomber"


static func build(root: Node3D, links: Dictionary) -> Node3D:
	var shuttle := Flight.new()
	shuttle.name = "FrontBomber"
	shuttle.map = root as MapRoot
	shuttle.link = links.get("bomber", links)
	shuttle.dock = 1 if shuttle.map.valley_start else 0
	shuttle.cfg = GLData.load_json("res://data/gravelight/front_bomber.json")
	root.add_child(shuttle)
	shuttle.install()
	return shuttle


class Flight extends Train:
	var plane: Airframe
	var battery: Battery
	var _payer := 0
	var _paid := 0
	var _prior: Dictionary = {}


	func install() -> void:
		add_to_group(&"front_bomber")
		add_to_group(&"play_space")
		process_physics_priority = -1
		plane = Airframe.new()
		plane.name = "Courier"
		add_child(plane)
		plane.build(link, cfg)
		battery = Battery.new()
		battery.name = "Guns"
		add_child(battery)
		battery.setup(self)
		var strip := GLData.load_json("res://data/gravelight/front_strip.json")
		platforms.append(Airframe.point(link.points[0]) + Airframe.point(cfg.inn_boarding_offset))
		platforms.append(Airframe.point(strip.boarding))
		for i in 2:
			var t := Train.Terminal.new()
			t.name = "West" if i == 0 else "East"
			t.train = self
			t.side = i
			# Park the radio alongside the line of dismounts. A player
			# looking ahead from that line still reaches its handle.
			var shift := 1.15 if i == 0 else -1.15
			t.position = platforms[i] + Vector3(shift,0,-1.35)
			t.interact_offset = Vector3(-shift*.5,1.2,0)
			t.interact_size = Vector3(2.34,1.6,.52)
			plane.station(t, cfg.names[1-i])
			add_child(t)
			terminals.append(t)
		_present()
		if Net.is_authority():
			_publish()
		else:
			_read_host()


	func active_flight() -> bool:
		return state == &"ride" or state == &"call"


	## T-588: the Fortress is flown by `plane.update` on its own clock, not stood on a track: Train._process has
	## nothing of ours to place for a drawn frame.
	func _under_way() -> bool:
		return false


	func seconds() -> float:
		return float(link.duration) if state == &"call" else super.seconds()


	func can_use(t: Train.Terminal, p: Player) -> bool:
		return super.can_use(t,p) and not p.is_bot and GameState.phase == GameState.Phase.PLAYING


	func prompt(t: Train.Terminal, p: Player) -> String:
		if not unlocked():
			return "Squad bomber   /   Airstrip unavailable"
		var key := Interactable.prompt_key(&"interact")
		var left := ceili(seconds() - elapsed)
		if state == &"boarding" and t.side == dock:
			return "Boarding full" if riders.size() >= SEATS else "Hold [%s] to board   /   Already paid   /   %d s" % [key,left]
		if state != &"idle":
			return "Squad bomber   /   %s in %d s" % ["Ready" if state == &"cooldown" else "Arrives", left]
		if t.side != dock:
			return "Hold [%s] to call the bomber   /   Free" % key
		return "Hold [%s] to fly to %s   /   %s Scrip per squad" % [key, cfg.names[1-dock], t.price_str(p,int(link.cost))]


	func request(t: Train.Terminal, p: Player) -> void:
		if not Net.is_authority() or not can_use(t,p):
			return
		if t.side != dock:
			_set_state(&"call")
			return
		if state == &"idle":
			var before := Economy.get_scrip(p.player_id)
			if not t.try_purchase(p, &"front_bomber", int(link.cost)):
				return
			_payer = p.player_id
			_paid = maxi(0,before - Economy.get_scrip(_payer))
			_exits.clear()
			riders.append(p.player_id)
			_set_state(&"boarding")
		else:
			riders.append(p.player_id)
			_publish()
		_seat_riders()


	func _publish() -> void:
		_serial += 1
		_sync = float(cfg.sync_s)
		GameState.flags[FLIGHT_FLAG] = {"n":_serial,"d":dock,"s":state,"t":elapsed,"p":riders.duplicate(),"x":_exits.duplicate()}


	func _read_host() -> void:
		var data: Dictionary = GameState.flags.get(FLIGHT_FLAG,{})
		if data.is_empty() or int(data.n) <= _serial:
			return
		_serial = int(data.n)
		var changed := dock != int(data.d) or state != StringName(data.s)
		dock = int(data.d)
		state = StringName(data.s)
		elapsed = float(data.t)
		riders.assign(data.p)
		_exits = data.x
		if changed:
			if state != &"ride" and state != &"boarding":
				_release()
			_present()


	func _present() -> void:
		plane.moving(active_flight())
		plane.update(dock, elapsed / seconds() if active_flight() else 0.0, active_flight(), 0.0)
		battery.reset()
		if state in [&"boarding", &"cooldown"]:
			AudioDirector.play_3d("cart_bell", platforms[dock]+Vector3.UP)


	func _physics_process(dt: float) -> void:
		if Net.is_client():
			_read_host()
		if state == &"idle":
			return
		if Net.is_authority() and state in [&"boarding", &"ride", &"call"] and not unlocked():
			abort()
			return
		elapsed = minf(seconds(),elapsed+dt)
		if active_flight():
			plane.update(dock, elapsed/seconds(), true, dt)
		if state == &"boarding" or state == &"ride":
			_seat_riders()
			battery.tick(dt)
		if not Net.is_authority():
			return
		if state == &"boarding":
			_invite_bots()
		if elapsed >= seconds():
			match state:
				&"boarding":
					if _human_aboard():
						_set_state(&"ride")
					else:
						abort()
				&"ride", &"call":
					_arrive()
				&"cooldown":
					_set_state(&"idle")
		_sync -= dt
		if _sync <= 0.0 and Net.replicating() and state != &"idle":
			_publish()


	func _human_aboard() -> bool:
		for pid in riders:
			var p := (map.players.get(pid) if is_instance_valid(map.players.get(pid)) else null) as Player
			if is_instance_valid(p) and p.is_alive() and not p.is_bot and not p.spectating:
				return true
		return false


	func _arrive() -> void:
		var paid := state == &"ride"
		dock = 1 - dock
		if paid:
			map.front_arrival(dock, true)
		_paid = 0
		_land(&"cooldown" if paid else &"idle")


	## Host recovery path. Interrupted trips return to their original apron.
	func abort() -> void:
		if not Net.is_authority() or state in [&"cooldown", &"idle"]:
			return
		if _paid > 0:
			Economy.grant_raw(_payer,_paid)
			_paid = 0
		_land(&"idle")


	func _land(next: StringName) -> void:
		_plan_exits()
		_release()
		riders.clear()
		_set_state(next)


	func _exit_spot(p: Player) -> Vector3:
		# Approach the radio from the open side. The other side of this
		# platform belongs to the parked wheel's navmesh clearance.
		var space := get_world_3d().direct_space_state
		var q := PhysicsShapeQueryParameters3D.new()
		var shape := CapsuleShape3D.new()
		shape.radius = .36
		shape.height = 1.8
		q.shape = shape
		q.collision_mask = 1|2|4|(1<<8)
		q.exclude = [p.get_rid()]
		for x: float in [0.0,1.05,2.1,-1.05]:
			for z: float in [0.0,1.05]:
				var at := platforms[dock] + Vector3(x if dock==0 else -x,0,z)
				if terminals[dock].global_position.distance_to(at)>3.2:
					continue
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP,at+Vector3.DOWN,1))
				if hit.is_empty():
					continue
				var foot: Vector3 = hit.position + Vector3.UP*.04
				if _exits.values().has(foot):
					continue
				var nav := NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map,foot)
				# Inn: Recast bakes a 0.50 m walking surface over the solid
				# apron. Keep the measured foot height, not the nav surface.
				if absf(nav.y-foot.y)>.55 or Vector2(nav.x-foot.x,nav.z-foot.z).length()>.35:
					continue
				q.transform = Transform3D(Basis.IDENTITY,foot+Vector3.UP*.9)
				if space.intersect_shape(q,1).is_empty():
					return foot
		return super._exit_spot(p)


	func seat_position(i: int) -> Vector3:
		var local := plane.guns[i].position
		# Keep the body inside the fuselage, with the sight above the mount.
		return plane.to_global(Vector3(clampf(local.x,-.53,.53),2.27,clampf(local.z,-4.3,2.8)))


	func _protect(p: Player, _amount: float, _source: Node) -> bool:
		return play_space_has(p)


	func _seat_riders(_dt: float = 0.0) -> void:
		for i in riders.size():
			var pid := riders[i]
			var p := (map.players.get(pid) if is_instance_valid(map.players.get(pid)) else null) as Player
			if not is_instance_valid(p) or p.spectating or (not p.is_local and not p.is_bot):
				continue
			var fresh: bool = _aboard.get(pid) != p
			if fresh:
				_aboard[pid] = p
				_prior[pid] = [p.camera.far if p.camera != null else 0.0, p.weapons != null and p.weapons.holstered]
				p.begin_carry(self)
				p.carry_no_weapons = true
				p.hit_interceptors.append(_protect)
				if p.weapons != null:
					p.weapons.set_holstered(true)
				if p.camera != null:
					p.camera.far = maxf(p.camera.far,float(cfg.gun.range_m)+100.0)
				p.rotation.y = battery.yaw(i)
				p.set_look_pitch(-0.22)
			p.global_position = seat_position(i)
			# Use the player's normal mouse/controller look. Only the eye is
			# displaced to the gun, with no extra camera or weapon overlay.
			var offset := plane.guns[i].global_position-p.global_position
			p.carry_head = p.global_basis.inverse() * offset - Vector3.UP * p._eye
			if fresh:
				p.reset_physics_interpolation()


	func _release() -> void:
		for pid: int in _aboard:
			var p := (_aboard[pid] if is_instance_valid(_aboard[pid]) else null) as Player
			if not is_instance_valid(p):
				continue
			p.hit_interceptors.erase(_protect)
			if p.camera != null:
				p.camera.far = float(_prior[pid][0])
			if p.weapons != null:
				p.weapons.set_holstered(bool(_prior[pid][1]))
			p.prompt_text = ""
			p.air_grace_t = maxf(p.air_grace_t,1.2)
			p._enemy_grace_t = maxf(p._enemy_grace_t,1.2)
		super._release()
		_prior.clear()
		if is_instance_valid(battery):
			battery.reset()


	func _exit_tree() -> void:
		if not _aboard.is_empty():
			for pid: int in _aboard:
				_exits[pid] = platforms[dock]
			_release()
