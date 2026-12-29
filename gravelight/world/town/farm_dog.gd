class_name FarmDog
extends Node3D
## T-604: Bruno, the inn's dog. The host moves him (over the navmesh, on the director's open zones) and bites; a client
## is told where he is. He keeps near whoever called him, goes for the dead that come close to them, and goes home
## when they are down. No collider and no health: nothing hunts him. Levels: dog.json.

enum S { HOME, FOLLOW, HUNT }

var cfg: Dictionary = {}
var director: ZombieDirector
var rig: DogRig
var level: int = 0
var owner_pid: int = 0
var state: S = S.HOME
var prey: Zombie = null
var bites: int = 0
var kills: int = 0
var _path: PackedVector3Array = PackedVector3Array()
var _pi: int = 0
var _repath: float = 0.0
var _think: float = 0.0
var _bite_cd: float = 0.0
var _howl_cd: float = 5.0
var _fetch_t: float = -1.0
var _snap_t: float = 0.0
var _bite_t: float = 1.0
var _howl_t: float = 9.0
var _vel: Vector3 = Vector3.ZERO
var _to: Vector3 = Vector3.INF
var _bark: float = 6.0
var _ground_n: int = 0
var _ground_y: float = NAN
var _pose_dt: float = 0.0


static func table() -> Dictionary:
	return GLData.load_json("res://data/gravelight/dog.json")


func _ready() -> void:
	cfg = table()
	rig = DogRig.new("shepherd")
	add_child(rig)
	global_position = ClimbLink._v3(cfg["home"])
	rotation.y = deg_to_rad(float(cfg["yaw"]))
	GLBus.round_started.connect(func(_r: int, _s: bool) -> void:
		if bool(lv().get("fetch", false)) and owner_pid > 0:
			_fetch_t = float(cfg.get("fetch_after_s", 14.0)))


func lv(l: int = -1) -> Dictionary:
	var ls: Array = cfg["levels"]
	return ls[clampi(level if l < 0 else l, 0, ls.size() - 1)]


func max_level() -> int:
	return (cfg["levels"] as Array).size() - 1


func owner_player() -> Player:
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.player_id == owner_pid and p.is_alive():
			return p
	return null


func apply_state(l: int, pid: int) -> void:
	if l != level:
		level = l
		rig.set_gear(level)
	owner_pid = pid
	rig.wag = 1.0
	AudioDirector.play_3d("dog_bark", global_position + Vector3.UP * 0.6, 0.0)


func _physics_process(delta: float) -> void:
	if not Net.is_authority():
		return
	_bite_cd = maxf(0.0, _bite_cd - delta)
	_howl_cd = maxf(0.0, _howl_cd - delta)
	_think -= delta
	_repath -= delta
	var who: Player = owner_player()
	if _think <= 0.0:
		_think = 0.25
		_choose(who)
	var goal: Vector3 = ClimbLink._v3(cfg["home"])
	var stop: float = 0.3
	if state == S.HUNT and is_instance_valid(prey) and prey.is_active():
		goal = prey.global_position
		stop = 0.9
		_try_bite()
	elif who != null:
		goal = who.global_position + who.global_basis * Vector3(1.0, 0, 0.9)
		stop = 0.7 if global_position.distance_to(goal) > float(cfg["follow_m"]) or _vel.length() > 0.5 else 99.0
		if global_position.distance_to(who.global_position) > float(cfg["leash_m"]):
			_catch_up(who)
	_walk(goal, stop, delta, who)
	if _fetch_t >= 0.0:
		_fetch_t -= delta
		if _fetch_t < 0.0:
			_fetch()
	if who != null and bool(lv().get("howl", false)) and _howl_cd <= 0.0:
		_try_howl(who)
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 0.12
		Net.mirror(self, &"_net_at", [global_position, rotation.y])


func _choose(who: Player) -> void:
	prey = null
	if who == null or director == null:
		state = S.HOME
		return
	state = S.FOLLOW
	var best: float = float(cfg["sense_m"])
	for z: Zombie in director.active_zombies():
		if z.state == Zombie.State.EMERGE or z.state == Zombie.State.HELD or z.state == Zombie.State.TAKEDOWN or z.is_turned() or absf(z.global_position.y - who.global_position.y) > 2.0:
			continue
		var d: float = z.global_position.distance_to(who.global_position) + 0.4 * z.global_position.distance_to(global_position)
		if d < best:
			best = d
			prey = z
	if prey != null:
		state = S.HUNT


func _walk(goal: Vector3, stop: float, delta: float, who: Player) -> void:
	var nav: RID = get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(nav) == 0:
		return   # the walk mesh is not up yet
	var left: float = Vector2(goal.x - global_position.x, goal.z - global_position.z).length()
	if left <= stop and _vel.length_squared() < 0.0001:
		_turn(delta, who)   # T-606: at rest: no path, no walk mesh to ask
		return
	if _repath <= 0.0:
		_repath = 0.3
		_path = NavigationServer3D.map_get_path(nav, global_position, goal, true, director.nav_mask if director != null else 1)
		_pi = 1
	var want: Vector3 = Vector3.ZERO
	if left > stop and _path.size() > 1:
		while _pi < _path.size() - 1 and Vector2(_path[_pi].x - global_position.x, _path[_pi].z - global_position.z).length() < 0.35:
			_pi += 1
		var to: Vector3 = _path[mini(_pi, _path.size() - 1)] - global_position
		to.y = 0.0
		var top: float = float(lv()["speed"]) * (1.0 if state == S.HUNT or left > 6.0 else clampf(left / 4.0, 0.35, 0.8))
		if to.length() > 0.05:
			want = to.normalized() * minf(top, to.length() / maxf(delta, 0.001))
	_vel = _vel.move_toward(want, delta * 22.0)
	global_position += _vel * delta
	_ground_n += 1
	if _ground_n % 4 == 0:   # (asked every fourth tick; he runs along the path between)
		var on: Vector3 = NavigationServer3D.map_get_closest_point(nav, global_position)
		if on.distance_to(global_position) < 2.5:
			global_position = Vector3(on.x, global_position.y, on.z)
			_ground_y = on.y - 0.2
	if is_finite(_ground_y) and absf(_ground_y - global_position.y) < 2.5:
		global_position.y = lerpf(global_position.y, _ground_y, clampf(delta * 12.0, 0.0, 1.0))
	_turn(delta, who)


func _turn(delta: float, who: Player) -> void:
	var face: Vector3 = _vel
	if _vel.length() < 0.3:
		face = (prey.global_position if state == S.HUNT and is_instance_valid(prey) else (who.global_position if who != null else global_position + Vector3.RIGHT)) - global_position
	if Vector2(face.x, face.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-face.x, -face.z), clampf(delta * 9.0, 0.0, 1.0))


func _catch_up(who: Player) -> void:
	if NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) == 0:
		return
	var at: Vector3 = NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, who.global_position + who.global_basis.z * 5.0)
	if at.distance_to(who.global_position) < 9.0:
		global_position = at
		_ground_y = NAN
		_path = PackedVector3Array()
		_repath = 0.0


func _try_bite() -> void:
	if _bite_cd > 0.0 or global_position.distance_to(prey.global_position) > float(cfg["bite_m"]):
		return
	_bite_cd = float(cfg["bite_every_s"])
	bites += 1
	var boss: bool = CloseQuarters.is_boss(prey) or prey is HomageBoss
	var dmg: float = float(lv()["boss"]) if boss else maxf(60.0, float(lv()["bite"]) * float(RoundManager.current_health()))
	var died: bool = prey.take_damage(dmg, &"torso", &"dog", owner_pid, &"dog")
	if died:
		kills += 1
	elif not boss and bool(lv().get("knock", false)):
		prey.knock_down(global_position)
	_net_bite()
	Net.mirror(self, &"_net_bite", [])


func _try_howl(who: Player) -> void:
	var near: Array[Zombie] = []
	for z: Zombie in director.active_zombies():
		if z.global_position.distance_to(who.global_position) <= float(cfg["howl_m"]):
			near.append(z)
	if near.size() < int(cfg["howl_min"]):
		return
	_howl_cd = float(cfg["howl_s"])
	for z: Zombie in near:
		if not z.apply_freeze(float(cfg["howl_stun_s"])):
			z.force_stagger()
	_net_howl()
	Net.mirror(self, &"_net_howl", [])


func _fetch() -> void:
	var all: Array = cfg["fetch"]
	PowerupManager.spawn(StringName(str(all[RoundManager.current_round % all.size()])), global_position + global_basis * Vector3(0, 0.3, -1.0))
	AudioDirector.play_3d("dog_bark", global_position + Vector3.UP * 0.6, 2.0)
	Net.sfx_all("dog_bark", global_position + Vector3.UP * 0.6, 2.0)


func _net_bite() -> void:
	_bite_t = 0.0
	AudioDirector.play_3d("dog_snarl", global_position + Vector3.UP * 0.6, 0.0)


func _net_howl() -> void:
	_howl_t = 0.0
	var p: AudioStreamPlayer3D = AudioDirector.play_3d("dog_bark", global_position + Vector3.UP * 0.6, 8.0)
	if p != null:
		p.pitch_scale = 0.62
	BossFx.burst("motes", global_position + Vector3.UP * 0.6, get_tree(), 3.0, 1.6)


func _net_at(at: Vector3, yaw: float) -> void:
	if _to.is_finite():
		_vel = (at - _to) / 0.12
	_to = at
	rotation.y = lerp_angle(rotation.y, yaw, 0.7)
	if global_position.distance_to(at) > 6.0:
		global_position = at


func _process(delta: float) -> void:
	if not Net.is_authority() and _to.is_finite():
		global_position = global_position.lerp(_to, 1.0 - exp(-delta * 10.0))
	var cam: Camera3D = get_viewport().get_camera_3d()
	_pose_dt += delta
	if cam != null:   # T-606: posed as often as he can be seen
		var d2: float = cam.global_position.distance_squared_to(global_position)
		if d2 > 3600.0:
			return
		var hidden: bool = Zombie.view_camera(get_viewport()) and Zombie.out_of_view(global_position + Vector3.UP * 0.5 - Zombie.vl_pos, Zombie.vl_fwd, Zombie.vl_cos)
		if hidden and _pose_dt < 0.12 or d2 > 225.0 and _pose_dt < 0.032:
			return
	delta = minf(_pose_dt, 0.25)
	_pose_dt = 0.0
	_bite_t += delta
	_howl_t += delta
	var spd: float = Vector2(_vel.x, _vel.z).length()
	rig.speed = lerpf(rig.speed, spd, 1.0 - exp(-delta * 12.0))
	rig.bite = move_toward(rig.bite, 1.0 if _bite_t < 0.22 else 0.0, delta * 9.0)
	rig.leap = move_toward(rig.leap, 0.7 if _bite_t < 0.25 and spd > 2.0 else 0.0, delta * 7.0)
	rig.howl = move_toward(rig.howl, 1.0 if _howl_t < 2.0 else 0.0, delta * 3.0)
	rig.sit = move_toward(rig.sit, 1.0 if spd < 0.2 and _howl_t > 2.0 and _bite_t > 2.5 else 0.0, delta * 1.6)
	rig.wag = move_toward(rig.wag, 0.8 if spd < 0.5 and _bite_t > 3.0 else 0.15, delta)
	rig.pant = 0.7 if spd < 1.0 else 0.2
	if cam != null and spd < 0.5:
		var to: Vector3 = to_local(cam.global_position)
		rig.look_yaw = lerpf(rig.look_yaw, clampf(atan2(-to.x, -to.z), -0.9, 0.9) if to.z < 1.0 else 0.0, 1.0 - exp(-delta * 4.0))
	else:
		rig.look_yaw = lerpf(rig.look_yaw, 0.0, 1.0 - exp(-delta * 6.0))
	rig.tick(delta)
	_bark -= delta
	if _bark <= 0.0:
		_bark = randf_range(9.0, 22.0)
		AudioDirector.play_3d("dog_bark", global_position + Vector3.UP * 0.6, -8.0)
