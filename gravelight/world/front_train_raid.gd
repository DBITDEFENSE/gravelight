extends RefCounted
## A boarding party owns ordinary pooled actors during the climb and
## swipe. Guns use real limb hitboxes. Death resumes normal corpse physics.
var train: Node3D
var slots: Array[Dictionary] = []
var wave := 0
var landed := 0
var hits := 0


# The surface services extend the mine train's raid with a budget per fare.
var rules: Dictionary = {}
var budget: Dictionary = {}
var departures := 0
var boarded := 0
var alert := {}
var phases := {}

func configure() -> void:
	pass

func new_ticket() -> void:
	pass

func start() -> void:
	wave = 0
	hits = 0
	landed = 0


func tick(dt: float) -> void:
	var cfg: Dictionary = train.cfg
	var windows: Array = cfg.attack_windows
	if wave < windows.size() and train.elapsed >= float(windows[wave]) * float(train.link.duration):
		_board(wave)
		wave += 1
	for i in range(slots.size() - 1, -1, -1):
		var row := slots[i]
		var z := (row.actor if is_instance_valid(row.actor) else null) as Zombie
		if not is_instance_valid(z) or z.life_serial != row.life:
			slots.remove_at(i)
			continue
		if not z.is_active():
			z.set_physics_process(true)
			slots.remove_at(i)
			continue
		row.age += dt
		if row.age >= float(cfg.defend_s):
			_leave(row)
			slots.remove_at(i)
			continue
		var u := smoothstep(0.0, float(cfg.climb_s), row.age)
		var car: Node3D = train.art.cars[row.car]
		var x := float(row.dir) * 1.26
		var side := float(row.side)
		var y := float(cfg.deck_m) + lerpf(-1.25, 0.0, u) + sin(PI * u) * 0.75
		z.global_position = car.to_global(Vector3(x, y, side * lerpf(1.57, 0.48, u)))
		var seat := _nearest_seat(z)
		var victim: Player = train.map.players[train.riders[seat]] if seat >= 0 else null
		z.target = victim
		if victim != null:
			z._face(train.seat_position(seat))
		z._state_t += dt
		if u >= 1.0:
			if row.age >= row.next:
				row.next += float(cfg.attack_delay_s)
				z._enter(Zombie.State.ATTACK)
			if z.state == Zombie.State.ATTACK and not z._attack_hit_done and z._state_t >= float(z._cfg.attack_windup):
				z._attack_hit_done = true
				if victim != null and z.global_position.distance_to(train.seat_position(seat)) < 1.95:
					victim.take_hit(float(cfg.hit_damage), z)
					hits += 1
		z._animate(dt)


## At speed, interpolated remote bodies lag by more than a swipe's reach.
## Aim all attacks at authoritative seat positions instead of old packets.
func _nearest_seat(z: Zombie) -> int:
	var best := -1
	var distance := INF
	for i in train.riders.size():
		var p := (train.map.players.get(train.riders[i]) if is_instance_valid(train.map.players.get(train.riders[i])) else null) as Player
		if is_instance_valid(p) and p.is_alive() and not p.downed and not p.spectating:
			var d := z.global_position.distance_squared_to(train.seat_position(i))
			if d < distance:
				distance = d
				best = i
	return best


func _board(index: int) -> void:
	var director: ZombieDirector = train.map.director
	var count := mini(int(train.cfg.max_boarders), train.riders.size())
	for i in count:
		var seat: int = (index + i) % train.riders.size()
		var car: int = seat / 2
		var root: Node3D = train.art.cars[car]
		var z := director.activate_reserved(RoundManager.take_extra_spawn(), root.global_position)
		if z == null:
			RoundManager.release_alive(1)
			continue
		z.set_physics_process(false)
		z._pivot.position.y = 0.0
		z._enter(Zombie.State.CLIMB_LINK)
		var sign_x := 1 if train.dock == 0 else -1
		slots.append({"actor":z,"life":z.life_serial,"age":0.0,"next":float(train.cfg.climb_s),
			"car":car,"dir":sign_x,"side":1 if seat % 2 == 0 else -1})
		landed += 1


func _leave(row: Dictionary) -> void:
	var z := (row.actor if is_instance_valid(row.actor) else null) as Zombie
	if not is_instance_valid(z) or z.life_serial != row.life:
		return
	z.set_physics_process(true)
	if z.is_active():
		if Net.replicating():
			Net.session.zombie_event(z, &"gone", [])
		z.deactivate()
		train.map.director.on_zombie_returned(z)
		RoundManager.release_alive(1)


func finish() -> void:
	for row: Dictionary in slots:
		_leave(row)
	slots.clear()
