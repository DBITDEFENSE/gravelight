extends "res://gravelight/world/front_train_raid.gd"
## A paid round trip shares one purse and damage allowance, including dwell
## and a change of passengers. Only the host drives the actors. Peers get the
## existing pooled spawn, animation, hit and corpse snapshots.
const Leap := preload("res://gravelight/world/ride_leap.gd")
const Battles := preload("res://gravelight/world/front_battles.gd")
var launch_sites: Array[Vector3] = []
var passed := {}
var previous := Vector3.ZERO
var forward := 1
var battle_cfg: Dictionary

func configure() -> void:
	if train.cfg.has("boarding_raid"):
		rules = train.cfg.boarding_raid
		for anchor: Array in rules.anchors:
			var i := int(anchor[1])
			var pos: Vector3
			if anchor[0] == "cliff":
				pos = ClimbLink._v3(rules.cliff.lip)
			elif anchor[0] == "tower":
				var post: Array = train.cfg.pylons[i]
				var offset: float = train._over(Vector2(post[0],post[1]))
				pos = train.path.sample_baked(offset)
				pos += Vector3(float(anchor[2]) * rules.tower_side_m,rules.tower_height_m,0)
			else:
				pos = ClimbLink._v3(train.cfg.harbour_pylons[i]) + train.harbour.position
				pos.x += float(anchor[2]) * rules.roof_side_m
			launch_sites.append(pos)
	else:
		rules = GLData.load_json("res://data/gravelight/front_train.json").express_raid
	battle_cfg = GLData.load_json("res://data/gravelight/front_war.json").far_battles

func new_ticket() -> void:
	departures = 0
	boarded = 0
	phases.clear()
	budget = {"damage":float(rules.damage_cap), "remaining":int(rules.point_cap)}

func start() -> void:
	super.start()
	if budget.is_empty():
		new_ticket()
	departures += 1
	passed.clear()
	previous = train.art.cars[0].global_position

static func damage_left(ledger: Dictionary, hit: float) -> float:
	var paid := minf(ledger.damage, hit)
	ledger.damage -= paid
	return paid

static func wave_size(c: Dictionary, round_no: int, leg: int, broken: bool) -> int:
	return mini(c.max_wave, 1 + floori(float(round_no)/c.round_step) + (leg-1) * int(c.leg_bonus) + (int(c.broken_extra) if broken else 0))

## Gameplay must be independent of the host's graphics setting. Reconstruct
## the line's location from the track, even when visuals are switched off.
func _broken(at: Vector3) -> bool:
	var time: float = train.map.session.host_clock_seconds() if train.map.session != null else GameState.elapsed_seconds()
	for row: Dictionary in battle_cfg.sites:
		if row.kind != "line" or row.route == "rope":
			continue
		var path: Curve3D = train.path if row.route == "main" else train.north
		if path == null:
			continue
		var along := path.sample_baked(row.m + 1.0) - path.sample_baked(row.m - 1.0)
		var site := path.sample_baked(row.m) + along.cross(Vector3.UP).normalized() * float(row.right)
		if Vector2(site.x-at.x,site.z-at.z).length() <= rules.broken_m and Battles.battle_state(battle_cfg,Net.match_seed,row.id,time,0).broken:
			return true
	return false

func tick(dt: float) -> void:
	var head: Node3D = train.art.cars[0]
	var motion := head.global_position - previous
	if not motion.is_zero_approx():
		forward = 1 if motion.dot(head.global_basis.x) > 0.0 else -1
	previous = head.global_position
	if rules.rope:
		for i in launch_sites.size():
			if passed.has(i):
				continue
			var delta := launch_sites[i] - previous
			var trigger: float = rules.cliff.range_m if rules.anchors[i][0] == "cliff" else rules.tower_range_m
			if Vector2(delta.x,delta.z).length() < trigger and slots.size() < int(rules.max_active):
				passed[i] = true
				_wave(i)
				wave += 1
	elif wave < rules.attack_windows.size() and train.elapsed >= float(rules.attack_windows[wave]) * train.ride_s() \
			and not train.sheltered(float(rules.get("shelter_ahead_s", 0.0))):   # (T-592) not at a coach under the gallery
		_wave(wave)
		wave += 1
	for i in range(slots.size()-1,-1,-1):
		var row := slots[i]
		var z := (row.actor if is_instance_valid(row.actor) else null) as Zombie
		if not is_instance_valid(z) or row.life != z.life_serial or not z.is_active():
			slots.remove_at(i)
		elif not _advance(row,z,dt):
			_leave(row)
			slots.remove_at(i)

func _wave(index: int) -> void:
	var count := wave_size(rules,RoundManager.current_round,departures,not rules.rope and _broken(previous))
	var works: TrainWorks = train.get("works")   # T-637: the plates keep some of them off
	if works != null:
		count = maxi(1,count - works.fewer())
	var seats := []
	for n in train.riders.size():
		if train.riders[n] > 0:
			seats.append(n)
	if seats.is_empty():
		return
	for i in mini(count,int(rules.max_active) - slots.size()):
		var seat: int = seats[(index+i)%seats.size()]
		var car_id: int = train.car_of(seat)
		var car: Node3D = train.art.cars[car_id]
		var pattern: String = rules.patterns[(index+i)%rules.patterns.size()]
		var side := 1 if (index+i)%2 == 0 else -1
		if rules.rope:
			side = int(rules.anchors[index][2])
			pattern = rules.anchors[index][3]
		var x := 0.0 if pattern == "door" else float(rules.window_m) * (1 if i < 2 else -1)
		var start := Vector3(x - forward * float(rules.run_m),0,side * float(rules.approach_m))
		if rules.rope:
			start = car.to_local(launch_sites[index])
		else:
			start = _field(car,start)
		var spawn := car.to_global(start)
		var z: Zombie = train.map.director.activate_reserved({"tier": &"sprint","health":RoundManager.current_health()},spawn)
		if z == null:
			return
		z.set_physics_process(false)
		z._pivot.position.y = 0.0
		z.global_position = spawn
		z.reset_physics_interpolation()
		z.boarding = {"grip":false,"budget":budget,"launch":Vector3.ZERO}
		z._enter(Zombie.State.CHASE)
		var grip := Vector3(x,float(train.cfg.deck_m) - float(rules.grab_below_m),side * (float(rules.side_m) + z._collision.shape.radius + float(rules.skin_m)))
		var row := {"actor":z,"life":z.life_serial,"car":car_id,"side":side,"pattern":pattern,"start":start,"grip":grip,
			"source":rules.anchors[index][0] if rules.rope else "track",
			"phase":"run","age":0.0,"next":0.0,"hit":false, "path":PackedVector3Array()}
		slots.append(row)
		landed += 1
		phases.run = true
		if i == 0:
			_warn(car,side,z.global_position)

func _warn(car: Node3D, side: int, at: Vector3) -> void:
	var right := side * forward > 0
	var label := "RIGHT" if right else "LEFT"
	var speaker := "Boarders"
	for pid in train.riders:
		var p := train.map.players.get(pid) as Player
		if p != null and p.is_bot and car.to_local(p.global_position).z * side > 0:
			speaker = "Squadmate"
			break
	alert = {"text":"%s  /  %s side!" % [speaker,label], "at":at, "duration":rules.callout_s, "db":rules.scream_db}
	AudioDirector.play_3d("sprinter_scream",at,rules.scream_db)
	if train.map.player.player_id in train.riders and train.map.hud != null:
		train.map.hud.show_banner(alert.text, rules.callout_s)
	train._publish()

func _field(car: Node3D, p: Vector3) -> Vector3:
	var point := car.to_global(p)
	point.y = LandscapeTerrain.ground_height(point.x,point.z) + float(rules.ground_pad_m)
	return car.to_local(point)

func _phase(row: Dictionary, z: Zombie, phase: String, state: Zombie.State) -> void:
	row.phase = phase
	phases[phase] = true
	row.age = 0.0
	row.next = 0.0
	row.hit = false
	z.boarding.grip = phase in ["cling","window","door","climb"]
	z._enter(state)

func _advance(row: Dictionary, z: Zombie, dt: float) -> bool:
	var car: Node3D = train.art.cars[row.car]
	var grip: Vector3 = row.grip
	var pos := grip
	var c := rules
	var side := float(row.side)
	var roof := Vector3(grip.x,c.roof_m,side * float(c.aisle_m))
	var running := false
	var striking := false
	row.age += dt
	var t := float(row.age)
	z._state_t += dt
	match row.phase:
		"run":
			running = true
			pos = row.start
			if c.rope:
				pos = car.to_local(z.global_position)
			else:
				pos.x = lerpf(pos.x,grip.x,minf(t/c.run_s,1.0))
				pos = _field(car,pos)
			if t >= c.run_s:
				row.path = Leap.checked(z,car,c,pos,grip,row.side)
				if row.path.is_empty():
					return false
				z._climb_clip = "vault_a"
				_phase(row,z,"leap",Zombie.State.VAULT)
		"leap":
			pos = Leap.sample(row.path,t/c.leap_s)
			if not Leap.clear(z,z.global_position,car.to_global(pos)):
				return false
			if t >= c.leap_s:
				boarded += 1
				phases["from_" + str(row.source)] = true
				_phase(row,z,"cling",Zombie.State.CLIMB_LINK)
		"cling":
			if t >= c.cling_s:
				_phase(row,z,"climb" if row.pattern == "roof" else row.pattern,Zombie.State.CLIMB_LINK)
		"climb":
			var u := clampf(t/c.climb_s,0,1)
			pos.y = lerpf(grip.y,roof.y,smoothstep(0,.7,u))
			pos.z = lerpf(grip.z,roof.z,smoothstep(.7,1,u))
			if u >= 1:
				_phase(row,z,"roof",Zombie.State.CHASE)
		"roof":
			running = true
			pos = roof
			pos.x = lerpf(roof.x,(1 if row.car == 1 else -1) * float(c.end_m),minf(1,t/c.roof_run_s))
			if t >= c.roof_run_s:
				row.edge = pos
				_phase(row,z,"drop",Zombie.State.CLIMB_LINK)
		"drop":
			var u := clampf(t/c.drop_s,0,1)
			pos = row.edge
			var end_z := grip.z if c.rope else 0.0
			var end_y := grip.y if c.rope else float(train.cfg.deck_m)
			pos.z = lerpf(pos.z,end_z,smoothstep(0,.35,u))
			pos.y = lerpf(roof.y,end_y,smoothstep(.35,1,u))
			if t >= c.drop_s:
				row.grip = pos
				_phase(row,z,"window" if c.rope else "aisle",Zombie.State.CLIMB_LINK if c.rope else Zombie.State.CHASE)
		"door":
			var u := clampf(t/c.climb_s,0,1)
			pos.z = lerpf(grip.z,side * float(c.door_in_m),smoothstep(.3,.8,u))
			pos.y = lerpf(grip.y,float(train.cfg.deck_m),u) + sin(PI*u)*float(c.door_lift_m)
			if u >= 1:
				row.grip = pos
				_phase(row,z,"aisle",Zombie.State.CHASE)
		"window","aisle":
			if t >= (c.window_s if row.phase == "window" else c.aisle_s):
				return false
			striking = true
			if row.phase == "aisle":
				pos.x = move_toward(grip.x,0,t*float(c.aisle_speed_mps))
	z.global_position = car.to_global(pos)
	z.boarding.launch = car.global_basis * Vector3(-forward*float(c.launch_back_mps),c.launch_up_mps,side*float(c.launch_out_mps))
	z.velocity = car.global_basis.x * forward * z.speed if running else Vector3.ZERO
	if running:
		z._face(z.global_position + z.velocity)
	else:
		z._face(car.to_global(Vector3(pos.x,pos.y,0)))
	if striking:
		_attack(row,z)
	z._animate(dt)
	return true

## The host already receives each walking guest's position. Project the newest
## sample onto the nearer deck. A delayed packet cannot move a rider outside.
func _rider_position(p: Player, seat: int) -> Vector3:
	if p.is_local or p.is_bot:
		return p.global_position
	var fallback: Vector3 = train.seat_position(seat)
	if train.map.session == null:
		return fallback
	var packet: Array = train.map.session._latest.get(p.player_id, [])
	if packet.is_empty():
		return fallback
	var estimate := fallback
	var best := float(rules.remote_tolerance_m)
	for car: Node3D in train.art.cars:
		var local := car.to_local(packet[1])
		local.x = clampf(local.x,-rules.end_m,rules.end_m)
		local.y = train.cfg.deck_m
		local.z = clampf(local.z,-rules.aisle_m,rules.aisle_m)
		var point := car.to_global(local)
		var gap := point.distance_to(packet[1])
		if gap < best:
			best = gap
			estimate = point
	return estimate

func _attack(row: Dictionary, z: Zombie) -> void:
	var nearest: Player
	var best := INF
	for seat in train.riders.size():
		var p := train.map.players.get(train.riders[seat]) as Player
		if p == null or not p.is_alive() or p.downed or p.spectating:
			continue
		var target := _rider_position(p,seat)
		var distance := z.global_position.distance_to(target)
		if distance < best:
			best = distance
			nearest = p
	if nearest == null:
		return
	z.target = nearest
	if row.age >= row.next:
		row.next = row.age + rules.recover_s
		row.hit = false
		z._enter(Zombie.State.ATTACK)
	if not row.hit and z._state_t >= rules.windup_s:
		row.hit = true
		if best <= rules.reach_m and budget.damage > 0:
			var works: TrainWorks = train.get("works")
			nearest.take_hit(damage_left(budget,rules.hit_damage * (works.hit_mult() if works != null else 1.0)),z)
			hits += 1

func _leave(row: Dictionary) -> void:
	var z := (row.actor if is_instance_valid(row.actor) else null) as Zombie
	if not is_instance_valid(z) or z.life_serial != row.life:
		return
	z.set_physics_process(true)
	if z.is_active():
		if Net.replicating():
			Net.session.zombie_event(z,&"gone",[])
		z.deactivate()
		train.map.director.on_zombie_returned(z)

func finish() -> void:
	super.finish()
	alert = {}
