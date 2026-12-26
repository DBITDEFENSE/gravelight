extends Node3D
## One Front, two coupled ore cars. Host validates every ticket. Structured
## world flags also restore an in-progress crossing to a reconnecting rider.
const FLAG := &"front_train"
const Art := preload("res://gravelight/world/front_train_art.gd")
const Raid := preload("res://gravelight/world/front_train_raid.gd")
const Stage := preload("res://gravelight/world/transit_stage.gd")
const SEATS := 4

var map: MapRoot
# Surface and underground services have separate departures and tickets.
var flag_key: StringName = FLAG
var ticket_key: StringName = &"mine_train"
var link: Dictionary
var cfg: Dictionary
var platforms: Array[Vector3] = []
var terminals: Array[Interactable] = []
var path := Curve3D.new()
var art := Art.new()
var raid := Raid.new()
var dock := 0
var state := &"idle"
var elapsed := 0.0
var riders: Array[int] = []
var _aboard := {}
var _exits := {}
var _sync := 0.0
var _serial := 0
var _rumble: AudioStreamPlayer3D
var _last_distance := 0.0
## T-567: the raised platforms of a surface service, one per dock (none for the mine train, which keeps its
## levers). With stages a rider steps aboard through a gate and steps out on the far platform (`step_s`), the gates
## and the car doors follow the car, and the train leaves early once everyone is aboard (`all_aboard_s`).
var stages: Array[Node3D] = []
## Where arriving riders may be set down on each stage (world), nearest their own car's door first.
var exit_spots: Array = []
## The car that fills first this trip: the one whose door the payer stood nearer (0 for a lever service).
var lead := 0
var _step_in := {}
var _step_out := {}
var _board_t := 0.0
var _called := false
## T-568: a service may have more than two stops (the Express goes round three). `goal`: the stop the car is on
## its way to; `home`: the stop the running trip's ticket was bought at. A paid car that `runs_on` at a stop waits
## there (`dwell`) with its riders aboard, who may get off, and goes on to the next. Seats keep their riders: one
## who gets off leaves a VACANT seat, so nobody is moved to another car.
const VACANT := -1
var goal := 1
var home := 0
var _seat_no := {}
var _hold := 0.0
var _use_released := false

class Terminal extends Interactable:
	var train
	var side: int
	## Half the length of a platform's gate line (the ticket is sold anywhere along it); 0 for a lever.
	var span := 0.0

	func get_prompt(p: Player) -> String:
		return train.prompt(self, p)

	func can_interact(p: Player) -> bool:
		return train.can_use(self, p)

	func interact(p: Player) -> void:
		train.request(self, p)


static func build(root: Node3D, cfg_link: Dictionary) -> Node3D:
	var train := new()
	train.name = "FrontTrain"
	train.map = root as MapRoot
	train.link = cfg_link
	train.cfg = GLData.load_json("res://data/gravelight/front_train.json")
	root.add_child(train)
	train.install()
	return train


static func curve(points: Array) -> Curve3D:
	var track := Curve3D.new()
	track.bake_interval = 0.35
	var knots: Array[Vector3] = []
	for p: Array in points:
		knots.append(Vector3(p[0], p[1], p[2]))
	for i in knots.size():
		var a := knots[maxi(0, i - 1)]
		var b := knots[mini(i + 1, knots.size() - 1)]
		var tangent := (b - a).normalized()
		track.add_point(knots[i], -tangent * a.distance_to(knots[i]) / 3.0, tangent * b.distance_to(knots[i]) / 3.0)
	return track


func install() -> void:
	add_to_group(&"front_train")
	add_to_group(&"play_space")
	process_physics_priority = -1
	path = curve(link.points)
	for i in 2:
		var point := path.get_point_position(0 if i == 0 else path.point_count - 1)
		var off: Array = cfg.platform_offsets[i]
		var at := point + Vector3(off[0], off[1], off[2])
		platforms.append(at)
		var t := Terminal.new()
		t.name = "Galleries" if i == 0 else "Chapel"
		t.side = i
		t.train = self
		t.position = at + Vector3.RIGHT * (1.3 if i == 0 else -1.6)
		t.rotation.y = PI * 0.5 if i == 0 else -PI * 0.5
		t.interact_size = Vector3(2.6, 2.1, 0.8)
		t.interact_offset = Vector3.UP * 1.2
		art.station(t, cfg.names[1 - i])
		add_child(t)
		terminals.append(t)
	art.build(self)
	raid.train = self
	_rumble = AudioDirector.make_loop_3d("ore_cart_rumble", art.cars[0])
	_update_cars()
	if Net.is_authority():
		_publish()
	else:
		_read_host()


## T-567: the platform at dock `side` and the ticket along its gates. `spec` is a `stages` row of the service's
## file, in the frame `shift` (the world, or a mounted district); `holder` takes the stage's node. The ticket's
## line and the pad riders are guided to are the service's `stations` and `platforms` rows, as for a lever.
func raise_stage(holder: Node3D, side: int, spec: Dictionary, shift: Vector3, label: String) -> Terminal:
	var stage := Stage.build(holder, spec, shift, {"to": str(cfg.names[next_stop(side)]).to_upper(),
		"from": str(cfg.names[side]).to_upper(), "cost": int(link.cost)})
	stages.append(stage)
	platforms.append(ClimbLink._v3(cfg.platforms[side]) + shift)
	var spots: Array[Vector3] = []
	for e: Array in spec.exits:
		spots.append(ClimbLink._v3(e) + shift)
	exit_spots.append(spots)
	var t := Terminal.new()
	t.name = label
	t.side = side
	t.train = self
	t.position = ClimbLink._v3(cfg.stations[side]) + shift
	t.rotation.y = deg_to_rad(float(spec.ticket.yaw))
	t.span = float(spec.ticket.span)
	t.interact_size = Vector3(t.span * 2.0 + 1.0, 2.2, 0.9)
	t.interact_offset = Vector3(0, 1.1, -0.25)
	add_child(t)
	terminals.append(t)
	var lens := stage.get_meta("signal") as MeshInstance3D
	if lens != null:
		art.signals.append(lens)
	return t


## The stop a paid car runs to from `from`: the other end (the Express: the next of its round).
func next_stop(from: int) -> int:
	return 1 - from


## True when a paid trip does not end at `stop`: the car waits there `dwell_s` and runs on.
func runs_on(_stop: int) -> bool:
	return false


func ride_s() -> float:
	return float(link.duration)


func call_s() -> float:
	return float(cfg.call_s)


## Riders aboard (a seat somebody left on the way is not one).
func aboard() -> int:
	return riders.size() - riders.count(VACANT)


func _take_seat(pid: int) -> void:
	var free := riders.find(VACANT)
	if free >= 0:
		riders[free] = pid
	else:
		riders.append(pid)


## The car seat `i` is in (the lead car takes the first two riders).
func car_of(i: int) -> int:
	return (i / 2 + lead) % 2


## Where a rider crosses the sill of car `c` (its door, on the side of the platform it stands at).
func car_door(c: int) -> Vector3:
	return art.cars[c].global_position


## The place on the platform a rider turns in at for car `c`: `gate_front_m` out from its door, squarely in front
## of the gate, so the walk goes through the gate's opening and not across the fence beside it.
func car_step(c: int) -> Vector3:
	var door := car_door(c)
	var out := door - (art.cars[c] as Node3D).global_position
	out.y = 0.0
	return door + out.normalized() * float(cfg.get("gate_front_m", 0.0))


func step_s() -> float:
	return float(cfg.get("step_s", 0.0)) if not stages.is_empty() else 0.0


## How far `p` stands from a ticket: a lever is a point, a platform's gate line a stretch of fence.
func reach(t: Terminal, p: Player) -> float:
	var local := t.to_local(p.global_position)
	local.x -= clampf(local.x, -t.span, t.span)
	return local.length()


## What a departure board at dock `i` says now (the Express's station boards and every platform's notice).
func board_text(i: int) -> String:
	var left := ceili(maxf(0.0, seconds() - elapsed))
	match state:
		&"boarding", &"dwell":
			return ("DEPARTS  %02d s" if dock == i else "BOARDING  %02d s") % left
		&"call", &"ride":
			return "ARRIVES  %02d s" % left if goal == i else "EN ROUTE"
		&"cooldown":
			return "READY IN  %02d s" % left
	return "BOARD NOW" if dock == i else "CALL FREE"


## The moving cars have no nav polygons. Host-assigned seats also cover remote
## proxies, whose local carry state belongs to their owning client.
func play_space_has(p: Player) -> bool:
	return (state in [&"boarding", &"ride", &"dwell"] and p.player_id in riders) or _step_out.has(p.player_id)


func unlocked() -> bool:
	for key: String in link.requires:
		if key == "power":
			if not GameState.power_on:
				return false
		elif not GameState.is_zone_open(StringName(key)):
			return false
	return true


func can_use(t: Terminal, p: Player) -> bool:
	if not is_instance_valid(p) or not p.is_alive() or p.downed:
		return false
	if state == &"dwell" and p.player_id in riders:
		return t.side == dock   # T-568: a rider gets off through the ticket line of the stop the car stands at
	if not p.can_be_caught() or not unlocked():
		return false
	if reach(t, p) > 3.25 or p.player_id in riders:
		return false
	return state == &"idle" or (state in [&"boarding", &"dwell"] and t.side == dock and aboard() < SEATS)


func seconds() -> float:
	match state:
		&"boarding": return float(cfg.boarding_s)
		&"ride": return ride_s()
		&"call": return call_s()
		&"dwell": return float(cfg.get("dwell_s", 0.0))
		&"cooldown": return float(link.cooldown)
	return 0.0


func prompt(t: Terminal, p: Player) -> String:
	if not unlocked():
		return "Mine railway  /  Restore power and open Salt Chapel"
	var key := Interactable.prompt_key(&"interact")
	var left := maxi(0, ceili(seconds() - elapsed))
	if state in [&"boarding", &"dwell"] and t.side == dock:
		if p.player_id in riders or aboard() == SEATS:
			return "Train leaves in %d s   •   %d/%d aboard" % [left, aboard(), SEATS]
		return "Hold [%s] to board   •   Paid   •   %d s" % [key, left]
	if state != &"idle":
		return "Mine train   •   %s in %d s" % ["Ready" if state == &"cooldown" else "Arrives", left]
	if t.side != dock:
		return "Hold [%s] to call the mine train   •   Free" % key
	return "Hold [%s] to travel to %s   •   %s Scrip per train" % [key, cfg.names[next_stop(dock)], t.price_str(p, int(link.cost))]


func request(t: Terminal, p: Player) -> void:
	if not Net.is_authority() or not can_use(t, p):
		return
	if state == &"dwell" and p.player_id in riders:
		alight(p.player_id)
		return
	if t.side != dock:
		goal = t.side
		_set_state(&"call")
		return
	if state == &"idle":
		if not t.try_purchase(p, ticket_key, int(link.cost)):
			return
		_exits.clear()
		raid.new_ticket()
		home = dock
		goal = next_stop(dock)
		if not stages.is_empty():   # T-567: the payer's nearer car takes the first riders
			lead = 0 if p.global_position.distance_squared_to(car_door(0)) <= p.global_position.distance_squared_to(car_door(1)) else 1
		riders.clear()
		riders.append(p.player_id)
		_set_state(&"boarding")
	else:
		_take_seat(p.player_id)
		_publish()
	_seat_riders()


## T-568: a rider gets off at the stop the car stands at on its way round. The seat stays empty; the rider walks
## out of the car's door to a free place on the platform, as at the end of a trip.
func alight(pid: int) -> void:
	var seat := riders.find(pid)
	if not Net.is_authority() or state != &"dwell" or seat < 0:
		return
	var p := map.players.get(pid) as Player
	if is_instance_valid(p) and not p.spectating:
		_exits[pid] = _exit_spot(p)
	riders[seat] = VACANT
	_release_gone()
	_publish()


## Riders of this peer whom the host no longer lists step out where they are.
func _release_gone() -> void:
	for pid: int in _aboard.keys():
		if pid not in riders:
			_release_one(pid)


## T-568: at a stop on the way round, the rider this peer plays reads how to get off and holds Use to do it (a
## carried player has no Use of its own; the request goes to the host through the stop's ticket line).
func _alight_input(dt: float) -> void:
	var p := map.player
	if not is_instance_valid(p) or p.player_id not in riders or _aboard.get(p.player_id) != p or _step_in.has(p.player_id):
		_hold = 0.0
		return
	p.prompt_text = "Hold [%s] to get off at %s   /   Leaves for %s in %d s" % [Interactable.prompt_key(&"interact"),
		cfg.names[dock], cfg.names[next_stop(dock)], maxi(0, ceili(seconds() - elapsed))]
	if GameState.phase != GameState.Phase.PLAYING or GameState.input_blocked or p.bot_driven:
		return
	if not Input.is_action_pressed(&"interact"):
		_use_released = true
		_hold = 0.0
		p.interact_progress = 0.0
	elif _use_released:
		_hold += dt
		var need := float(cfg.get("alight_hold_s", 0.4))
		p.interact_progress = clampf(_hold / need, 0.0, 1.0)
		if _hold >= need:
			_use_released = false
			_hold = 0.0
			p.interact_progress = 0.0
			p.use_interactable(terminals[dock])


## A bot gets off with the player it follows.
func _bots_follow() -> void:
	if map.squad == null:
		return
	for b: BotBrain in map.squad.brains:
		var bot := b.player
		if not is_instance_valid(bot) or not bot.is_bot or bot.player_id not in riders or _step_in.has(bot.player_id):
			continue
		var leader := b.squad.leader_for(b)
		if leader != null and leader != bot and leader.player_id not in riders:
			alight(bot.player_id)


## T-567: the last `all_aboard_s` before the car leaves, a rider of this peer reads where it is going.
func _last_call() -> void:
	var due := cfg.has("all_aboard_s") and seconds() - elapsed <= float(cfg.all_aboard_s)
	if due and not _called and is_instance_valid(map.player) and map.player.player_id in riders and map.hud != null:
		map.hud.show_banner("ALL ABOARD   /   %s" % str(cfg.names[next_stop(dock)]), float(cfg.all_aboard_s))
	_called = due


func _set_state(next: StringName) -> void:
	state = next
	elapsed = 0.0
	_present()
	_publish()


func _present() -> void:
	art.signal_state(dock, state)
	_doors()
	var mine := map.player if is_instance_valid(map.player) and map.player.player_id in riders else null
	if mine != null and state != &"dwell" and _aboard.get(mine.player_id) == mine:
		mine.prompt_text = ""
		mine.interact_progress = 0.0
	if state == &"dwell":   # T-568: a stop on the way round
		_use_released = false
		_hold = 0.0
		if _rumble != null and _rumble.playing:
			_rumble.stop()
		AudioDirector.play_3d("cart_bell", platforms[dock] + Vector3.UP)
		if mine != null and map.hud != null:
			map.hud.show_banner("%s   /   Hold [%s] to get off   /   Next stop %s" % [str(cfg.names[dock]).to_upper(),
				Interactable.prompt_key(&"interact"), cfg.names[next_stop(dock)]], float(cfg.get("arrive_banner_s", 4.0)))
	elif state in [&"call", &"ride"]:
		AudioDirector.play_3d("cart_bell", platforms[dock] + Vector3.UP)
		if cfg.has("depart_sound") and AudioDirector.has_sound(str(cfg.depart_sound)):   # T-567: the engine's whistle
			AudioDirector.play_3d(str(cfg.depart_sound), platforms[dock] + Vector3.UP * 2.0)
		if _rumble != null:
			_rumble.play()
	elif state == &"cooldown" or state == &"idle":
		if _rumble != null and _rumble.playing:
			_rumble.stop()
			AudioDirector.play_3d("cart_bell", platforms[dock] + Vector3.UP)
	elif state == &"boarding":
		AudioDirector.play_3d("cart_bell", platforms[dock] + Vector3.UP)


func _publish() -> void:
	_serial += 1
	_sync = float(cfg.sync_s)
	GameState.flags[flag_key] = {"alert":raid.alert, "n":_serial, "d":dock, "s":state, "t":elapsed, "p":riders.duplicate(), "x":_exits.duplicate(), "f":lead, "g":goal, "h":home}


func _read_host() -> void:
	var data: Dictionary = GameState.flags.get(flag_key, {})
	if data.is_empty() or int(data.n) <= _serial:
		return
	_serial = int(data.n)
	var warning: Dictionary = data.get("alert", {})
	if not warning.is_empty() and raid.alert != warning and map.player.player_id in data.p:
		raid.alert = warning
		AudioDirector.play_3d("sprinter_scream", warning.at, warning.db)
		if map.hud != null:
			map.hud.show_banner(warning.text, warning.duration)
	var changed := state != StringName(data.s) or dock != int(data.d)
	dock = int(data.d)
	state = StringName(data.s)
	goal = int(data.get("g", 1 - dock))
	home = int(data.get("h", 0))
	lead = int(data.get("f", 0))
	elapsed = float(data.t)
	riders.assign(data.p)
	_exits = data.get("x", {})
	if changed:
		_present()
		if state not in [&"ride", &"boarding", &"dwell"]:
			_release()
		_update_cars()
	_release_gone()


func _physics_process(dt: float) -> void:
	if not Net.is_authority():
		_read_host()
	if not stages.is_empty():
		_step_off(dt)
		_board_t -= dt
		if _board_t <= 0.0:
			_board_t = float(cfg.get("board_refresh_s", 0.4))
			_write_boards()
	if state == &"idle":
		return
	elapsed = minf(seconds(), elapsed + dt)
	if state == &"boarding":
		_seat_riders(dt)
		_last_call()
	elif state == &"dwell":
		_seat_riders(dt)
		_last_call()
		_alight_input(dt)
	elif state == &"ride" or state == &"call":
		_update_cars()
		if state == &"ride":
			_seat_riders(dt)
			if Net.is_authority():
				raid.tick(dt)
	if not Net.is_authority():
		return
	if state == &"boarding":
		_invite_bots()
		# T-567: nobody left to wait for: the bell goes and the car leaves in `all_aboard_s`
		if cfg.has("all_aboard_s") and elapsed < seconds() - float(cfg.all_aboard_s) and _all_aboard():
			elapsed = seconds() - float(cfg.all_aboard_s)
			AudioDirector.play_3d("cart_bell", platforms[dock] + Vector3.UP)
			_publish()
	elif state == &"dwell":
		_invite_bots()
		_bots_follow()
		if aboard() == 0:   # everybody got off: the trip ends here
			riders.clear()
			_set_state(&"cooldown")
			return
	if elapsed >= seconds():
		match state:
			&"boarding", &"dwell":
				if state == &"dwell":
					_exits.clear()
					goal = next_stop(dock)
				raid.start()
				_set_state(&"ride")
				_update_cars()
				_seat_riders()
			&"ride", &"call":
				var paid := state == &"ride"
				raid.finish()
				dock = goal
				_reached(paid)
				if paid and runs_on(dock) and aboard() > 0:
					_set_state(&"dwell")
					_update_cars()
					return
				_plan_exits()
				_release()
				riders.clear()
				_set_state(&"cooldown" if paid else &"idle")
			&"cooldown":
				_set_state(&"idle")
	_sync -= dt
	if _sync <= 0.0 and Net.replicating() and state != &"idle":
		_publish()


## The car has just come to rest at `dock` (`paid`: on a ticket, not on a free call).
func _reached(_paid: bool) -> void:
	pass


func _invite_bots() -> void:
	if map.squad == null:
		return
	for b: BotBrain in map.squad.brains:
		var bot := b.player
		if not is_instance_valid(bot) or bot.player_id in riders or aboard() >= SEATS or not bot.is_bot:
			continue
		var leader := b.squad.leader_for(b)
		if leader == null or leader.player_id not in riders or not bot.can_be_caught() or bot.downed:
			continue
		var d := bot.global_position.distance_to(platforms[dock])
		# T-567: with a raised platform a bot boards from the deck, not from the stair under it (bot_board_rise_m)
		if d <= float(cfg.bot_board_m) and absf(bot.global_position.y - platforms[dock].y) < float(cfg.get("bot_board_rise_m", 1.4)):
			_take_seat(bot.player_id)
			bot.remove_meta(&"front_board")
			_seat_riders()
			_publish()
		elif d < float(cfg.bot_call_m):
			bot.set_meta(&"front_board", self)


func _update_cars() -> void:
	var length := path.get_baked_length()
	var u := 0.0
	if state == &"ride" or state == &"call":
		u = smoothstep(0.0, seconds(), elapsed)
	var centre := lerpf(float(cfg.clearance_m), length - float(cfg.clearance_m), u if dock == 0 else 1.0 - u)
	for i in 2:
		var at := centre + (0.5 - i) * float(cfg.car_spacing_m)
		art.cars[i].transform = Art.pose(path, at)
	art.turn_axles(centre - _last_distance)
	_last_distance = centre


func seat_position(i: int) -> Vector3:
	var car: Node3D = art.cars[car_of(i)]
	return car.to_global(Vector3(0.0, cfg.deck_m, 0.5 if i % 2 == 0 else -0.5))


## Holds every rider this peer owns at its place in a car. `dt`: the time since the last call that moved them
## (0 from a call that only seats a newcomer). With stages a newcomer walks from where it stood through its car's
## door to its place instead of appearing there, and keeps the way it was looking.
func _seat_riders(dt: float = 0.0) -> void:
	for i in riders.size():
		var pid := riders[i]
		var p := map.players.get(pid) as Player
		if not is_instance_valid(p) or p.spectating or (not p.is_local and not p.is_bot):
			continue
		var car: Node3D = art.cars[car_of(i)]
		var at := seat_position(i)
		if state == &"ride" and not raid.rules.is_empty() and p.is_local and not p.is_bot and not p.downed and not _step_in.has(pid):
			at = _walk(p, i, dt)
		elif state != &"ride":
			_walking.erase(pid)
		if _aboard.get(pid) != p:
			var from := p.global_position
			p.begin_carry(self)
			p.carry_fire = true
			_aboard[pid] = p
			_seat_no[pid] = i
			if step_s() > 0.0 and state in [&"boarding", &"dwell"]:
				_step_in[pid] = {"from": from, "t": 0.0, "s": _step_time([from, car_step(car_of(i)), car_door(car_of(i)), at])}
				if p.is_bot:
					p.rotation.y = atan2(-car.basis.x.x, -car.basis.x.z) + (PI if _faces_back() else 0.0)
			else:
				p.rotation.y = atan2(-car.basis.x.x, -car.basis.x.z) + (PI if _faces_back() else 0.0)
				p.global_position = at
				p.reset_physics_interpolation()
		if _step_in.has(pid):
			var step: Dictionary = _step_in[pid]
			step.t = float(step.t) + dt
			var u := clampf(float(step.t) / float(step.s), 0.0, 1.0)
			p.global_position = _stride([step.from, car_step(car_of(i)), car_door(car_of(i)), at], u)
			if u >= 1.0:
				_step_in.erase(pid)
		else:
			p.global_position = at


var _walking := {}

## The seat remains reserved for dismount. Only the local owner moves their
## body, in the moving car frame, through the open ends and never out a side.
func _walk(p: Player, seat: int, dt: float) -> Vector3:
	var c := raid.rules
	var id := p.player_id
	var origin: Node3D = art.cars[car_of(seat)]
	var prev: Dictionary = _walking.get(id, {"car":car_of(seat), "at":origin.to_local(seat_position(seat))})
	var car: Node3D = art.cars[prev.car]
	var move := Input.get_vector("move_left","move_right","move_forward","move_back")
	var wish := car.global_basis.inverse() * (p.global_basis * Vector3(move.x,0,move.y))
	var at: Vector3 = prev.at + wish * dt * float(c.walk_mps)
	at.y = cfg.deck_m
	at.z = clampf(at.z, -c.aisle_m, c.aisle_m)
	var dir := 1 if prev.car == 1 else -1
	var limit := float(c.end_m)
	if not c.rope and at.x * dir > limit and absf(at.z) <= float(c.door_in_m):
		# Cross the centre gangway. Preserve the world heading on bends.
		var next: Node3D = art.cars[1 - prev.car]
		at = next.to_local(car.to_global(at))
		at.x = -dir * (limit - absf(at.x + dir * limit))
		at.y = cfg.deck_m
		at.z = clampf(at.z,-c.door_in_m,c.door_in_m)
		car = next
		prev.car = 1 - prev.car
	at.x = clampf(at.x, -limit, limit)
	prev.at = at
	_walking[id] = prev
	return car.to_global(at)


## Whether a rider taking a seat looks toward the car's -X (the way it leaves this stop) or its +X.
func _faces_back() -> bool:
	return dock == 1


## The dock whose side of the cars has its doors open.
func _door_dock() -> int:
	return dock


## How long a walk along `points` takes: `step_speed` metres a second, never under `step_s` nor over `step_max_s`.
func _step_time(points: Array) -> float:
	var length := 0.0
	for k in points.size() - 1:
		length += (points[k] as Vector3).distance_to(points[k + 1])
	return clampf(length / float(cfg.step_speed), float(cfg.step_s), float(cfg.step_max_s))


## The place `u` (0..1) of the way along `points`: eased, with the lift of a foot over the sill in the middle.
func _stride(points: Array, u: float) -> Vector3:
	var total := 0.0
	for k in points.size() - 1:
		total += (points[k] as Vector3).distance_to(points[k + 1])
	var left := smoothstep(0.0, 1.0, u) * total
	var at: Vector3 = points[points.size() - 1]
	for k in points.size() - 1:
		var a: Vector3 = points[k]
		var c: Vector3 = points[k + 1]
		var leg := a.distance_to(c)
		if left <= leg or k == points.size() - 2:
			at = a.lerp(c, clampf(left / maxf(leg, 0.001), 0.0, 1.0))
			break
		left -= leg
	return at + Vector3.UP * sin(u * PI) * float(cfg.get("step_lift_m", 0.0))


## T-567: riders this peer owns walk out of the car's door to the place the host reserved for them.
func _step_off(dt: float) -> void:
	for pid: int in _step_out.keys():
		var step: Dictionary = _step_out[pid]
		var p := step.p as Player
		if not is_instance_valid(p) or p.carry != self:
			_step_out.erase(pid)
			continue
		step.t = float(step.t) + dt
		var u := clampf(float(step.t) / float(step.s), 0.0, 1.0)
		p.global_position = _stride(step.path, u)
		if u >= 1.0:
			p.global_position = step.path[step.path.size() - 1]
			p.end_carry(self)
			p.reset_physics_interpolation()
			_step_out.erase(pid)


## True once nobody is left to wait for: every living human of the match is aboard, and no bot is still on its
## way to the car.
func _all_aboard() -> bool:
	if aboard() == 0:
		return false
	for p: Player in map.players.values():
		if not is_instance_valid(p) or p.spectating or p.player_id in riders:
			continue
		if p.is_bot:
			if p.has_meta(&"front_board") and p.get_meta(&"front_board") == self:
				return false
		elif p.is_alive() and not p.downed and p.global_position.distance_to(platforms[dock]) < float(cfg.get("wait_for_m", 0.0)):
			return false   # a squad mate close enough to be on the way; one elsewhere on the map is not waited for
	return true


## The gates of the platform a car stands at are open while it stands there, and so is the car's door on that side.
func _doors(at_once := false) -> void:
	if stages.is_empty():
		return
	var seconds_ := 0.0 if at_once else float(cfg.get("gate_s", 0.7))
	var standing := state in [&"idle", &"boarding", &"cooldown", &"dwell"]
	for i in stages.size():
		Stage.swing(stages[i], standing and i == dock, seconds_)
	art.doors(_door_dock(), standing, seconds_)


func _write_boards() -> void:
	for i in stages.size():
		var notice := board_text(i)
		for words: Label3D in stages[i].get_meta("boards"):
			if words.text != notice:
				words.text = notice


## Reserve all landing spots together on the host. Independently probing on
## each client would place the entire squad in the same free capsule.
func _plan_exits() -> void:
	_exits.clear()
	for pid in riders:
		var p := map.players.get(pid) as Player
		if is_instance_valid(p) and not p.spectating:
			_exits[pid] = _exit_spot(p)


func _release() -> void:
	for pid: int in _aboard.keys():
		_release_one(pid)
	_aboard.clear()
	_step_in.clear()
	_seat_no.clear()


func _release_one(pid: int) -> void:
	var p := _aboard.get(pid) as Player
	_walking.erase(pid)
	_aboard.erase(pid)
	_step_in.erase(pid)
	if not is_instance_valid(p) or not (p.carry == self or (p.downed and p.carry == null)):
		return
	if p == map.player:
		p.prompt_text = ""
		p.interact_progress = 0.0
	var to: Vector3 = _exits[pid] if _exits.has(pid) else _exit_spot(p)
	if step_s() > 0.0 and p.carry == self and not p.downed:
		var c := car_of(int(_seat_no.get(pid, maxi(0, riders.find(pid)))))
		var way := [p.global_position, car_door(c), car_step(c), to]
		_step_out[pid] = {"p": p, "path": way, "t": 0.0, "s": _step_time(way)}
		return
	p.global_position = to
	p.end_carry(self)
	p.reset_physics_interpolation()


func _exit_spot(p: Player) -> Vector3:
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var body := CapsuleShape3D.new()
	body.height = 1.8
	body.radius = 0.36
	q.shape = body
	q.collision_mask = 1 | 2 | 4 | (1 << 8)
	q.exclude = [p.get_rid()]
	var spots: Array[Vector3] = []
	if stages.is_empty():
		for x: float in [0.0, -1.0, 1.0, -2.0]:
			for z: float in [0.0, -1.15, 1.15, -2.1, 2.1]:
				spots.append(platforms[dock] + Vector3(x if dock == 0 else -x, 0, z))
	else:   # T-567: the places marked on the platform, the ones by this rider's door first
		var door := car_door(car_of(maxi(0, riders.find(p.player_id))))
		spots.assign(exit_spots[dock])
		spots.sort_custom(func(a: Vector3, c: Vector3) -> bool: return a.distance_squared_to(door) < c.distance_squared_to(door))
	for at: Vector3 in spots:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN, 1))
		if hit.is_empty():
			continue
		var foot: Vector3 = hit.position + Vector3.UP * 0.04
		var occupied := false
		for chosen: Vector3 in _exits.values():
			if chosen.distance_squared_to(foot) < 0.95 * 0.95:
				occupied = true
				break
		if occupied:
			continue
		q.transform = Transform3D(Basis.IDENTITY, foot + Vector3.UP * 0.9)
		if space.intersect_shape(q, 1).is_empty():
			return foot
	return platforms[dock] + Vector3.UP * 0.1
