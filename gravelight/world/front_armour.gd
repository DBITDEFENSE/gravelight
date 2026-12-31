extends StaticBody3D
## One persistent address for the host and reconnecting peers. This is a
## hazard, never a pooled zombie, a round hold or a second boss.
const Bell := preload("res://gravelight/world/bell_guardian.gd")
const GROUP := &"hostile_armour"
const BODY := 1
var cfg: Dictionary
var map: MapRoot
var state := &"idle"
var kind := ""
var hp := 0.0
var turn := 0.0
var age := 0.0
var cooldown := 0.0
var shell := Vector3.INF
var tell := 0.0
var target: Node3D
var last_round := -1000
var pending := false
var roll := 0.0
var point := Vector3.ZERO
var _scan := 0.0
var _sync := 0.0
var _focus := 0
var _speed := 0.0
var _engine: AudioStreamPlayer3D
var _shape: BoxShape3D
var _turret: CylinderShape3D
var _hit: CollisionShape3D
var _body: CollisionShape3D
var art: Node3D
var _marker: MeshInstance3D
var _material: StandardMaterial3D
var _last_net := {}
var _next := Vector3.ZERO
var shots := 0
var payouts := 0

static func attach(root: MapRoot) -> void:
	var heavy = new()
	heavy.name = "FrontArmour"
	heavy.map = root
	root.add_child(heavy)

static func eligible(round_n: int, previous: int, blocked: bool, draw: float, rules: Dictionary) -> bool:
	return rules.enabled and not blocked and round_n >= int(rules.first_round) and round_n - previous > int(rules.rest_rounds) and draw < float(rules.odds)

func _ready() -> void:
	cfg = GLData.load_json("res://data/gravelight/front_armour.json")
	add_to_group(GROUP)
	add_to_group(JetTargets.GROUP)
	collision_layer = 0
	collision_mask = 0
	_shape = BoxShape3D.new()
	_body = CollisionShape3D.new()
	_body.shape = _shape
	add_child(_body)
	_turret = CylinderShape3D.new()
	_hit = CollisionShape3D.new()
	_hit.shape = _turret
	add_child(_hit)
	_marker = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = float(cfg.radius_m)-float(cfg.mark_thickness)
	ring.outer_radius = float(cfg.radius_m)
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color("ff5528")
	_marker.mesh = ring
	_marker.material_override = _material
	_marker.top_level = true
	_marker.hide()
	add_child(_marker)
	if Net.is_authority():
		GLBus.round_started.connect(_round)
	set_physics_process(false)

func _round(number: int, special: bool) -> void:
	if not eligible(number,last_round,special or state!=&"idle" or RoundManager.is_reserved(number) or RoundManager.boss_due(),randf(),cfg):
		return
	if blocked():
		return
	pending = true
	roll = float(cfg.roll_delay_s)
	set_physics_process(true)

func blocked() -> bool:
	if Bell.current() >= 0 or FlakLine.ship_of(get_tree()) != null:
		return true
	var ex := map.get_node_or_null("Extraction")
	if map.departure != null or (ex != null and ex.stage not in [&"idle",&"done"]):
		return true
	var transport := get_tree().get_first_node_in_group(&"front_bomber")
	if transport != null and (transport.state==&"boarding" or transport.active_flight()):
		return true
	if RoundManager.director != null:
		for z: Zombie in RoundManager.director.active_zombies():
			if z.is_active() and (CloseQuarters.is_boss(z) or z.has_meta(&"bell_stage")):
				return true
	return false

func _players() -> Array:
	return map.players.values()

func _safe_from(spot: Vector3, distance: float) -> bool:
	for p: Player in _players():
		if not is_instance_valid(p) or p.spectating:
			continue
		var d := spot.distance_to(p.global_position)
		if d < distance or (p.downed and d<float(cfg.down_clear_m)):
			return false
	for n: Node in map.get_node("Gameplay").get_children():
		if n is Node3D and String(n.name).begins_with("PlayerSpawn") and n.global_position.distance_to(spot)<float(cfg.spawn_guard_m):
			return false
	for pos: Array in map.links.valley_spawns:
		if ClimbLink._v3(pos).distance_to(spot)<float(cfg.spawn_guard_m):
			return false
	return true

func _world(from: Vector3, to: Vector3, include_self := false) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from,to,JetTargets.MASK_LOS)
	if not include_self:
		q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)

func _clear(xf: Transform3D, size: Vector3) -> bool:
	var height := float(cfg.entry_slop)
	for i in [-1,1]:
		for j in [-1,1]:
			var pt := xf*Vector3(i*size.x*0.5,0,j*size.z*0.5)
			if _world(pt+Vector3.UP*height,pt-Vector3.UP*height).is_empty():
				return false
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = size
	q.shape = b
	q.transform = xf.translated(Vector3.UP*(size.y*0.5+float(cfg.sweep_gap)))
	q.exclude = [get_rid()]
	q.collision_mask = JetTargets.MASK_LOS|2|4
	return get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()

func start(model: String) -> bool:
	if not Net.is_authority() or state!=&"idle" or not cfg.models.has(model) or blocked():
		return false
	var size := ClimbLink._v3(cfg.models[model].size)
	var best := float(cfg.max_front_m)
	var selected := -1
	for index in cfg.lanes.size():
		var lane: Array = cfg.lanes[index]
		var at := ClimbLink._v3(lane[0])
		var finish := ClimbLink._v3(lane[1])
		var xf := Transform3D(Basis.looking_at(finish-at),at)
		if not _safe_from(at,float(cfg.spawn_clear_m)) or not _clear(xf,size):
			continue
		for p: Player in _players():
			if not is_instance_valid(p) or p.downed or p.spectating or p.carry != null or absf(p.global_position.y-at.y)>float(cfg.height_max_m):
				continue
			var score := at.distance_to(p.global_position)
			if score<best:
				best = score
				selected = index
	if selected < 0:
		return false
	last_round = RoundManager.current_round
	pending = false
	net_arrive(model,selected)
	Net.mirror(self,&"net_arrive",[model,selected])
	return true

func _build(model: String) -> void:
	var spec: Dictionary = cfg.models[model]
	_shape.size = ClimbLink._v3(spec.size)
	_body.position.y = _shape.size.y*0.5
	_turret.radius = float(spec.turret_d)*0.5
	_turret.height = float(spec.turret_h)
	_hit.position = ClimbLink._v3(spec.pivot)
	if kind==model and is_instance_valid(art):
		return
	kind = model
	if is_instance_valid(art):
		art.hide()
		art.queue_free()
	art = preload("res://gravelight/world/front_armour_art.gd").build(self,model)

func _banner(title: String, detail: String) -> void:
	if is_instance_valid(map.hud):
		map.hud.show_banner(title+"\n"+detail, float(cfg.tell_s))

func net_arrive(model: String,index: int) -> void:
	_build(model)
	var row: Array = cfg.lanes[index]
	point = ClimbLink._v3(row[1])
	global_position = ClimbLink._v3(row[0])
	look_at(point)
	_next = global_position
	_speed = 0
	turn = 0.0
	age = 0.0
	hp = float(cfg.models[model].health)
	cooldown = 0
	_focus = 0
	target = null
	shell = Vector3.INF
	state = &"warning"
	art.hide()
	collision_layer = 0
	set_physics_process(true)
	_engine = AudioDirector.make_loop_3d("sherman_engine",self)
	GLVO.play_local(StringName(cfg.voice))
	_banner("HOSTILE "+str(cfg.models[model].title),"Seek cover   /   Aim for the rear plate")
	ShermanEvent.shake_players(get_tree(),global_position,float(cfg.shake),float(cfg.shake_m))

func _physics_process(dt: float) -> void:
	if pending:
		roll -= dt
		if roll<=0:
			pending = false
			if RoundManager.state!=RoundManager.State.ROUND or not start(cfg.models.keys().pick_random()):
				set_physics_process(false)
		return
	# A queued or instrumented tick can run after a cancelled roll.
	# Idle armour has no selected model, motion or firing loop.
	if state == &"idle":
		return
	age += dt
	_scan -= dt
	if state==&"wreck":
		if age>float(cfg.wreck_s):
			_stop(false)
		return
	if not Net.is_authority():
		global_position = global_position.move_toward(_next,dt*float(cfg.models[kind].speed))
		_visual(dt)
		return
	if _scan<=0:
		_scan = float(cfg.scan_s)
		if blocked() or not _safe_from(global_position,0):
			_finish(false)
			return
		if is_alive():
			target = _choose()
	if state==&"warning":
		if age<float(cfg.arrival_s):
			return
		if not _safe_from(global_position,float(cfg.stand_off_m)) or not _clear(global_transform,_shape.size) or blocked():
			_finish(false)
			return
		state = &"live"
		collision_layer = BODY
		art.show()
		age = 0
		_sync = 0
	if age>float(cfg.retire_s):
		_finish(false)
		return
	cooldown = maxf(0,cooldown-dt)
	_speed = 0
	if shell.is_finite():
		tell -= dt
		if tell<=0:
			_impact()
	else:
		_engage(dt)
	_visual(dt)
	_sync -= dt
	if _sync<=0:
		_sync = float(cfg.sync_s)
		Net.mirror(self,&"net_state",[_snapshot()])

func _visual(dt: float) -> void:
	if is_instance_valid(art) and art.visible:
		art.drive(_speed,dt)
		art.get("turret").rotation.y = turn
	_marker.visible = shell.is_finite()
	if _marker.visible:
		_marker.global_position = shell+Vector3.UP*float(cfg.mark_y)
		_material.albedo_color = Color("ff5528").lerp(Color("fffac2"),absf(sin(age*PI*float(cfg.mark_hz))))

func _snapshot() -> Dictionary:
	return {"model":kind,"s":state,"x":global_transform,"t":turn,"hp":hp,"at":shell,"v":_speed,"age":age}

func resync_peer(peer: int) -> void:
	if state!=&"idle":
		Net._rpc_world.rpc_id(peer,String(map.get_path_to(self)),&"net_state",[_snapshot()])

func net_state(row: Dictionary) -> void:
	if Net.is_authority():
		return
	if state!=row.s or row.model!=kind:
		_build(row.model)
		global_transform = row.x
		state = row.s
		art.visible = state!=&"warning"
		collision_layer = BODY if state==&"live" else 0
		set_physics_process(true)
	_next = row.x.origin
	turn = row.t
	hp = row.hp
	shell = row.at
	_speed = row.v
	age = row.age

func _eye() -> Vector3:
	return global_position+Vector3.UP*float(cfg.barrel_y)

func _rolled() -> ShermanTank:
	var tank := get_tree().get_first_node_in_group(&"sherman") as ShermanTank
	return tank if tank!=null and not tank.is_wreck() and tank.visible else null

func _open_hit(from: Vector3, to: Vector3, allowed: Node = null) -> bool:
	var obstacle := _world(from,to)
	if obstacle.is_empty():
		return true
	return allowed!=null and (obstacle.collider==allowed or allowed.is_ancestor_of(obstacle.collider))

func _cover(at: Vector3) -> bool:
	# Require a nearby solid players can actually run behind.
	var centre := at+Vector3.UP*float(cfg.crew_focus)
	for i in int(cfg.cover_probes):
		var dir := Vector3.FORWARD.rotated(Vector3.UP,TAU*i/float(cfg.cover_probes))
		if not _world(centre,centre+dir*float(cfg.cover_m)).is_empty():
			return true
	return false

func _can_fire(n: Node3D) -> bool:
	if not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	var at := n.global_position
	var d := global_position.distance_to(at)
	if d<float(cfg.stand_off_m) or d>float(cfg.range_m) or not _safe_from(at,0):
		return false
	if n is Player:
		if n.downed or n.spectating or n.carry!=null or not n.is_alive() or not _cover(at):
			return false
	if n is Zombie and (not n.is_active() or CloseQuarters.is_boss(n)):
		return false
	if n is ShermanTank and n.is_wreck():
		return false
	return _open_hit(_eye(),at+Vector3.UP*float(cfg.crew_focus),n)

func _choose() -> Node3D:
	var groups: Array = [_players(),[_rolled()],RoundManager.director.active_zombies() if RoundManager.director!=null else []]
	for i in groups.size():
		var pick: Node3D
		for n: Node3D in groups[(_focus+i)%groups.size()]:
			if not is_instance_valid(n) or (pick!=null and pick.global_position.distance_squared_to(global_position)<=n.global_position.distance_squared_to(global_position)):
				continue
			if _can_fire(n):
				pick = n
		if pick!=null:
			return pick
	return null

func _engage(dt: float) -> void:
	if is_instance_valid(target):
		var local := to_local(target.global_position)
		var yaw := atan2(-local.x,-local.z)
		turn = rotate_toward(turn,yaw,deg_to_rad(float(cfg.turn_deg_s))*dt)
		if cooldown<=0 and absf(angle_difference(turn,yaw))<=deg_to_rad(float(cfg.aim_deg)) and _can_fire(target):
			shell = target.global_position
			tell = float(cfg.tell_s)
			_focus += 1
			net_tell(shell)
			Net.mirror(self,&"net_tell",[shell])
		return
	# Sweep the full hull. Stop at obstacles and let infantry pass.
	var motion := global_position.move_toward(point,float(cfg.models[kind].speed)*dt)-global_position
	if motion.is_zero_approx():
		return
	if _scan >= float(cfg.scan_s)-dt:
		var ahead := global_position.move_toward(point,float(cfg.models[kind].speed)*float(cfg.scan_s))
		_can_roll = _safe_from(ahead,float(cfg.stand_off_m)) and _clear(Transform3D(global_basis,ahead),_shape.size)
	if _can_roll:
		var query := PhysicsTestMotionParameters3D.new()
		query.from = global_transform
		query.motion = motion
		if not PhysicsServer3D.body_test_motion(get_rid(),query):
			global_position += motion
			_speed = float(cfg.models[kind].speed)

var _can_roll := false

func net_tell(at: Vector3) -> void:
	shell = at
	AudioDirector.play_3d("sherman_clang",_eye())
	var p := map.player
	if is_instance_valid(p) and p.global_position.distance_to(at)<float(cfg.radius_m):
		_banner("INCOMING SHELL","Move outside the red ring")

func _impact() -> void:
	var at := shell
	shell = Vector3.INF
	cooldown = float(cfg.reload_s)
	target = null
	if blocked() or not _safe_from(at,0):
		return
	var from: Vector3 = art.get("muzzle").global_position
	var end := at + Vector3.UP*float(cfg.crew_focus)
	var strike := _world(_eye(),end)
	var impact: Vector3 = strike.get("position",at)
	net_burst(from,impact)
	Net.mirror(self,&"net_burst",[from,impact])
	shots += 1
	var radius := float(cfg.radius_m)
	var source := impact+Vector3.UP*float(cfg.crew_focus)
	for p: Player in _players():
		if not is_instance_valid(p) or p.downed or p.spectating or p.carry!=null:
			continue
		var d := impact.distance_to(p.global_position)
		if d<radius and _open_hit(source,p.global_position+Vector3.UP*float(cfg.crew_focus)):
			p.take_hit(float(cfg.player_damage)*(1-d/radius),self)
	var tank := _rolled()
	if tank!=null and tank.global_position.distance_to(impact)<radius and _open_hit(source,tank.global_position+Vector3.UP,tank):
		tank.take_damage(float(cfg.tank_damage))
	if RoundManager.director!=null:
		for z: Zombie in RoundManager.director.active_zombies():
			if z.is_active() and not CloseQuarters.is_boss(z) and z.global_position.distance_to(impact)<radius and _open_hit(source,z.global_position+Vector3.UP*float(cfg.crew_focus),z):
				z.take_blast(z.hp,&"torso",&"hostile_armour",0,z.global_position-impact)

func net_burst(from: Vector3,at: Vector3) -> void:
	shell = Vector3.INF
	_marker.hide()
	Effects.muzzle_flash(from,(at-from).normalized(),&"m1_garand",false,float(cfg.radius_m),true)
	Effects.tracer(from,at,false,&"launcher")
	Effects.explosion(at,float(cfg.radius_m))
	AudioDirector.play_3d("sherman_gun",from)
	AudioDirector.play_3d("war_artillery_near",at)
	ShermanEvent.shake_players(get_tree(),at,float(cfg.shake),float(cfg.shake_m))

func is_alive() -> bool:
	return state==&"live" and hp>0

func jet_target_info() -> Dictionary:
	return {"pos":_eye(),"vel":-global_basis.z*_speed,"radius":float(cfg.jet_radius),"kind":&"armour","label":kind.to_upper(),"air":false,"hostile":true,"remote":Net.is_client()}

func take_hit(amount: float,by_player: int,source: StringName) -> bool:
	if not cfg.damage.has(source) or not source in [&"missile",&"rocket",&"bomb",&"cannon"]:
		return false
	return _damage(amount*float(cfg.damage[source]),by_player)

func near_plate(at: Vector3, radius: float) -> bool:
	if not is_alive():
		return false
	var local := to_local(at)-_body.position
	return local.distance_to(local.clamp(-_shape.size*0.5,_shape.size*0.5))<=radius

func main_gun(at: Vector3,by_player: int) -> void:
	if near_plate(at,float(cfg.shot_margin)):
		_damage(float(cfg.damage.sherman_75),by_player)

func ground_hit(at: Vector3, amount: float, by_player: int, radius: float, weapon: StringName) -> void:
	if not is_alive():
		return
	if Net.is_client():
		if Net.session!=null:
			Net.session.request_call(self,&"net_by_plate",[at,amount,radius,String(weapon)])
		return
	var source := "bullet"
	if radius>0:
		if not near_plate(at,radius) or not _open_hit(at+Vector3.UP*float(cfg.sweep_gap),_eye()):
			return
		source = "launcher" if weapon in [&"panzerschreck",&"bazooka"] else "explosive"
	var rear := to_local(at).z>=_shape.size.z*float(cfg.rear_depth)*0.5
	_damage(amount*float(cfg.damage[source])*(float(cfg.rear_mult) if rear else 1.0),by_player)

func net_callable() -> Array:
	return ["net_by_plate"]

func net_by_plate(pid: int,at: Vector3,amount: float,radius: float,weapon: String) -> void:
	if not is_alive() or not Net.is_authority() or not at.is_finite() or not is_finite(amount) or not is_finite(radius):
		return
	var p: Player = map.players.get(pid)
	if not is_instance_valid(p) or p.downed or p.spectating:
		return
	var row: Dictionary = GLData.table("weapons").weapons.get(weapon,{})
	if row.is_empty() and not weapon in ["frag","grenade"]:
		return
	var blast: float = minf(float(cfg.max_net_radius),float(row.get("projectile",{}).get("radius",cfg.max_net_radius if row.is_empty() else 0)))
	if radius<0 or radius>blast or not near_plate(at,maxf(radius,float(cfg.shot_margin))):
		return
	var from := p.global_position+Vector3.UP*float(cfg.crew_focus)
	if not _open_hit(from,at,self):
		return
	var now := Time.get_ticks_msec()
	if now<int(_last_net.get(pid,0)):
		return
	_last_net[pid] = now+int(60000.0/maxf(1,float(row.get("rpm",60))))
	ground_hit(at,minf(amount,minf(float(cfg.max_net_blast),float(row.get("damage",cfg.max_net_blast))*int(row.get("pellets",1)))),pid,radius,StringName(weapon))

func _damage(amount: float, pid: int) -> bool:
	if not Net.is_authority() or not is_alive() or amount<=0 or not is_finite(amount):
		return false
	hp = maxf(0,hp-amount)
	if hp>0:
		return false
	var killer := pid if Economy.has_account(pid) else map.player.player_id
	Economy.grant_raw(killer,int(cfg.scrip))
	for p: Player in _players():
		if is_instance_valid(p) and not p.spectating and p.weapons!=null:
			p.weapons.refill_all()
	payouts += 1
	_finish(true)
	return true

func _finish(killed: bool) -> void:
	_stop(killed)
	Net.mirror(self,&"_stop",[killed])

func _stop(killed: bool) -> void:
	if is_instance_valid(_engine):
		_engine.stop()
		_engine.queue_free()
		_engine = null
	collision_layer = 0
	shell = Vector3.INF
	_marker.hide()
	target = null
	age = 0.0
	hp = 0.0
	state = &"wreck" if killed else &"idle"
	if is_instance_valid(art):
		art.visible = killed
	if killed:
		Effects.explosion(_eye(),float(cfg.radius_m))
		AudioDirector.play_3d("sherman_cookoff",_eye())
		_banner("ARMOUR DESTROYED","+%d Scrip   /   Squad ammunition restored"%int(cfg.scrip))
	else:
		set_physics_process(false)
