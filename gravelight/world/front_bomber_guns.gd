extends Node3D
## Two turrets and a pair of waist guns share one host-authoritative hitscan
## path. The client can request a direction, never an origin, target or damage.
var flight
var spec: Dictionary
var shots := 0
var hits := 0
var bot_shots := 0
var _cool := {}
var _send := 0.0
var _hit := 0.0
var _yaw_before := 0.0


func setup(trip: Node3D) -> void:
	flight = trip
	spec = flight.cfg.gun
	_yaw_before = flight.plane.rotation.y


func reset() -> void:
	_cool.clear()
	if is_instance_valid(flight.plane):
		_yaw_before = flight.plane.rotation.y
	_send = 0.0
	_hit = 0.0


func yaw(index: int) -> float:
	return wrapf(flight.plane.rotation.y + PI + deg_to_rad(float(flight.cfg.seats[index].yaw)), -PI,PI)


func armed() -> bool:
	return flight.state == &"ride" and flight.plane.global_position.y >= float(spec.min_agl_m)


func _in_arc(index: int, aim: Vector3) -> bool:
	var diff := angle_difference(yaw(index), atan2(-aim.x,-aim.z))
	return absf(diff) <= deg_to_rad(float(spec.arc_deg)) and absf(aim.y) < .9999


func tick(dt: float) -> void:
	_send = maxf(0,_send-dt)
	_hit = maxf(0,_hit-dt)
	var turn := angle_difference(_yaw_before,flight.plane.rotation.y)
	_yaw_before = flight.plane.rotation.y
	for i in flight.riders.size():
		var pid: int = flight.riders[i]
		var p := (flight.map.players.get(pid) if is_instance_valid(flight.map.players.get(pid)) else null) as Player
		if not is_instance_valid(p) or p.spectating or not p.is_alive():
			continue
		_cool[pid] = maxf(0,float(_cool.get(pid,0.0))-dt)
		if p.is_bot and Net.is_authority():
			if armed() and _cool[pid] <= 0.0:
				_bot(i,p)
			continue
		if not p.is_local or p.camera == null:
			continue
		var angle := yaw(i)
		var arc := deg_to_rad(float(spec.arc_deg))
		p.rotation.y = angle + clampf(angle_difference(angle,p.rotation.y + turn),-arc,arc)
		var aim := Basis.from_euler(Vector3(p.look_angles().x,p.rotation.y,0.0)) * Vector3.FORWARD
		flight.plane.guns[i].look_at(flight.plane.guns[i].global_position+aim,Vector3.UP)
		var left := ceili(float(flight.seconds()) - float(flight.elapsed))
		if flight.state == &"boarding":
			p.prompt_text = "Bomber   /   %d aboard   /   Takeoff in %d s" % [flight.riders.size(),left]
			continue
		var hint := "[%s] Fire" % Interactable.prompt_key(&"fire") if armed() else "Safety on"
		p.prompt_text = "%s   /   %s   /   Landing in %d s" % [flight.cfg.seats[i].name, "HIT" if _hit > 0 else hint,left]
		if armed() and _send == 0.0 and not GameState.input_blocked and Input.is_action_pressed(&"fire"):
			if Net.is_authority():
				net_by_fire(pid,aim)
			elif Net.session != null:
				Net.session.request_call(self,&"net_by_fire",[aim])
			_send = float(spec.interval_s)


func net_callable() -> Array:
	return ["net_by_fire"]


func net_by_fire(pid: int, aim: Vector3) -> void:
	if not Net.is_authority() or not armed() or GameState.phase != GameState.Phase.PLAYING:
		return
	var i: int = flight.riders.find(pid)
	var p := (flight.map.players.get(pid) if is_instance_valid(flight.map.players.get(pid)) else null) as Player
	if i < 0 or not is_instance_valid(p) or p.spectating or not p.is_alive() or float(_cool.get(pid,0.0)) > 0.0:
		return
	if not aim.is_finite() or not is_equal_approx(aim.length_squared(),1.0) or not _in_arc(i,aim):
		return
	var from: Vector3 = flight.plane.guns[i].global_position
	var shot := _resolve(from,aim)
	var to: Vector3 = shot.to
	if not safe(from,to):
		return
	_cool[pid] = float(spec.bot_interval_s if p.is_bot else spec.interval_s)
	shots += 1
	if p.is_bot:
		bot_shots += 1
	var target: Node = shot.target
	if target is Zombie:
		var dmg := maxf(float(spec.damage),RoundManager.current_health() * float(spec.round_frac))
		(target as Zombie).take_damage(dmg,&"torso",&"m1919",pid,&"bullet")
	elif target != null:
		JetTargets.hit(target,float(spec.air_damage),pid,&"cannon")
	var hit := target != null
	if hit:
		hits += 1
	play_shot(pid,i,from,to,hit)
	if Net.replicating():
		Net.mirror(self,&"play_shot",[pid,i,from,to,hit])


func play_shot(pid: int, i: int, from: Vector3, to: Vector3, hit: bool) -> void:
	if i < 0 or i >= flight.plane.guns.size():
		return
	var gun: Node3D = flight.plane.guns[i]
	var dir := from.direction_to(to)
	gun.look_at(gun.global_position + dir,Vector3.UP)
	var muzzle := from + dir*1.52 - Vector3.UP*.27
	Effects.tracer(muzzle,to,false,&"lmg")
	Effects.muzzle_flash(muzzle,dir,&"m1919",false,0.8,false)
	AudioDirector.play_3d("fire_m1919",muzzle,-5.0)
	if hit and is_instance_valid(flight.map.player) and flight.map.player.player_id == pid:
		_hit = .21


func safe(from: Vector3, to: Vector3) -> bool:
	for p: Player in flight.map.players.values():
		if not is_instance_valid(p) or p.spectating or p.player_id in flight.riders:
			continue
		var at := p.global_position+Vector3.UP
		if at.distance_to(Geometry3D.get_closest_point_to_segment(at,from,to)) < float(spec.safe_m):
			return false
	return true


## World geometry sets the hard stop. An assisted shot still needs its own
## clear line to the target. Never redirect a visible hit through a wall.
func _resolve(from: Vector3, dir: Vector3) -> Dictionary:
	var limit := float(spec.range_m)
	var end := from+dir*limit
	var q := PhysicsRayQueryParameters3D.create(from,end,1|4|(1<<8))
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var victim: Node = null
	if not hit.is_empty():
		end = hit.position
		limit = from.distance_to(end)
		victim = hit.collider as Zombie
	var best := limit
	for n: Node in JetTargets.all(get_tree()):
		var info := JetTargets.info(n)
		if not info.hostile:
			continue
		var d: Vector3 = info.pos-from
		var t := d.dot(dir)
		if t > 0.0 and t < best and (d-dir*t).length() <= float(info.radius):
			best = t
			end = from+dir*t
			victim = n
	if victim == null:
		var score := cos(deg_to_rad(float(spec.assist_deg)))
		for z: Zombie in flight.map.director.active_zombies():
			var aim := z.global_position+Vector3.UP
			var d := aim-from
			if d.length() > limit or dir.dot(d.normalized()) < score:
				continue
			q = PhysicsRayQueryParameters3D.create(from,aim,1|(1<<8))
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				score = dir.dot(d.normalized())
				victim = z
				end = aim
	return {"to":end,"target":victim}


func _bot(i: int, p: Player) -> void:
	var from: Vector3 = flight.plane.guns[i].global_position
	var best := float(spec.range_m)
	var aim := Vector3.ZERO
	var points := PackedVector3Array()
	for n: Node in JetTargets.all(get_tree()):
		var info := JetTargets.info(n)
		if info.hostile:
			points.append(info.pos)
	for z: Zombie in flight.map.director.active_zombies():
		points.append(z.global_position+Vector3.UP)
	for at in points:
		var dist := from.distance_to(at)
		var dir := from.direction_to(at)
		if dist >= best or not _in_arc(i,dir) or not safe(from,at):
			continue
		var q := PhysicsRayQueryParameters3D.create(from,at,1|(1<<8))
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue
		aim = dir
		best = dist
	if not aim.is_zero_approx():
		net_by_fire(p.player_id,aim)
	if _cool[p.player_id] <= 0.0:
		_cool[p.player_id] = float(spec.bot_scan_s)
