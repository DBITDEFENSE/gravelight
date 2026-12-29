extends "res://gravelight/tools_src/smoke_parade.gd"
## T-607: the shots of the 30 second town film, One Front, recorded as 24 fps JPEGs in .smoke_logs/film/<shot>/
## (tools/trailer/town.py cuts them). In a window, never headless:
##   godot --fixed-fps 60 --resolution 1920x1080 --audio-driver Dummy --path . res://gravelight/tools_src/film_town.tscn -- --front [--takes=a,b]

const FILM := "res://.smoke_logs/film/"
const FILM_LAYER := 2   # the root draws only this canvas layer: no HUD, no banner

var _eye: Camera3D
var _town: InnTown


func _go() -> void:
	tag = "film"
	await _frames(90)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	_town = _map.get_node("InnTown") as InnTown
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if not (n as BuyDoor).requires_power:
			(n as BuyDoor).open(0)
	get_tree().root.canvas_cull_mask = FILM_LAYER
	_put_marks_away()
	_eye = Camera3D.new()
	_eye.fov = 58.0
	_eye.far = 3000.0
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	_map.add_child(_eye)
	RoundManager.stop()
	_dir.kill_all()
	var w: Weather = Weather.of(_map)
	if w != null:
		w.hold("snow")
	await _tp(Vector3(26.0, 0.1, 124.0))
	await _still("square", 4.5, Vector3(15.5, 2.2, 60.0), Vector3(14.6, 7.5, 90.0), Vector3(12, 3.5, 108.0), Vector3(8.5, 2.4, 108.0))
	await _still("tree", 3.5, Vector3(15.6, 1.2, 106.8), Vector3(13.2, 1.7, 106.4), Vector3(9.6, 3.4, 101.4), Vector3(4.0, 3.6, 102.0))
	await _still("shops", 3.0, Vector3(17.6, 1.6, 100.6), Vector3(21.2, 1.8, 99.6), Vector3(27.0, 3.4, 104.6), Vector3(27.4, 3.4, 97.0))
	await _train()
	await _bruno()
	await _boss("hound", "hoellenhund", 4.0)
	await _dogs()
	await _boss("cousin_hammer", "hammer", 3.0)
	await _boss("cousin_reach", "reach", 3.0)
	await _boss("cousin_alix", "alix", 3.0)
	await _boss("horse", "totenross", 3.5)
	await _horde()
	_finish()


func _want(n: String) -> bool:
	var l: String = _arg("takes", "")
	return l == "" or n in l.split(",")


func _put_marks_away() -> void:
	if MapState.current() != null:
		MapState.current().clear_markers()
	for node: Node in get_tree().root.find_children("*", "Node3D", true, false):
		if node is WorldMarks or node is BotPings:
			(node as Node3D).visible = false


func _up(from: Vector3, to: Vector3) -> void:
	_eye.global_position = from
	_eye.look_at(to)
	_eye.make_current()
	_eye.reset_physics_interpolation()
	await _frames(45)


func _roll(shot: String, seconds: float, each: Callable) -> void:
	_put_marks_away()
	var dir: String = FILM + shot
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var frame: int = 0
	for i: int in int(round(seconds * 60.0)):
		await get_tree().physics_frame
		_p.hp = _p.max_hp if "max_hp" in _p else 100.0
		each.call(float(i) / maxf(1.0, seconds * 60.0 - 1.0))
		_eye.make_current()
		if i == floori(frame * 2.5):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg(dir.path_join("%04d.jpg" % frame), 0.95)
			frame += 1
	print("[film] %s: %d frames" % [shot, frame])


func _still(shot: String, s: float, a: Vector3, b: Vector3, la: Vector3, lb: Vector3) -> void:
	if not _want(shot):
		return
	await _up(a, la)
	await _roll(shot, s, func(k: float) -> void:
		var e: float = smoothstep(0.0, 1.0, k)
		_eye.global_position = a.lerp(b, e)
		_eye.look_at(la.lerp(lb, e)))


## The Express pulls out of the new station, over the town's side of the line.
func _train() -> void:
	if not _want("train"):
		return
	var ex: Node = _map.get_node("FrontExpress")
	var lap: float = float(ex.get("lap_m"))
	var u0: float = float(ex.call("stop_u", 0))
	var a: Vector3 = Vector3(45.0, 8.6, 121.5)
	var b: Vector3 = Vector3(49.0, 9.4, 120.0)
	ex.set("u_at", u0)
	ex.call("_update_cars")
	await _up(a, Vector3(30, 7.0, 130.5))
	await _roll("train", 4.0, func(k: float) -> void:
		ex.set("u_at", fposmod(u0 + 58.0 * pow(k, 1.6), lap))
		ex.call("_update_cars")
		_eye.global_position = a.lerp(b, k)
		_eye.look_at(Vector3(30, 7.4, 130.5).lerp(Vector3(62.0, 7.2, 124.5), smoothstep(0.1, 1.0, k))))
	ex.set("u_at", u0)
	ex.call("_update_cars")


## Bruno, called, going for the dead beside the player.
func _bruno() -> void:
	if not _want("bruno"):
		return
	var dog: FarmDog = _map.find_child("Bruno", true, false) as FarmDog
	await _tp(Vector3(12.0, 0.1, 86.0))
	dog.apply_state(dog.max_level(), _p.player_id)
	dog.global_position = Vector3(13.5, 0.1, 86.5)
	await _secs(1.0)
	var at: Array[Vector3] = [Vector3(18.6, 0.1, 90.0), Vector3(17.0, 0.1, 92.5), Vector3(20.0, 0.1, 88.0)]
	_dir.spawn_burst(at, 3)
	var c: Vector3 = dog.global_position + Vector3(-2.2, 0.75, -1.6)
	await _up(c, dog.global_position + Vector3.UP * 0.5)
	await _roll("bruno", 3.5, func(_k: float) -> void:
		var d: Vector3 = dog.global_position
		var want: Vector3 = d + (_eye.global_position - d).normalized() * 2.9
		want.y = 0.8
		_eye.global_position = _eye.global_position.lerp(want, 0.06)
		_look_soft(d + Vector3.UP * 0.55, 0.2))
	_dir.kill_all()
	dog.apply_state(0, 0)   # home: he is not in the bosses' pictures
	await _secs(4.0)


func _look_soft(at: Vector3, k: float) -> void:
	var t: Transform3D = _eye.global_transform.looking_at(at)
	_eye.global_basis = _eye.global_basis.orthonormalized().slerp(t.basis.orthonormalized(), k)


## A boss on the square: called up, put at the tree's side, filmed coming at the camera.
func _boss(shot: String, id: String, s: float) -> void:
	if not _want(shot):
		return
	RoundManager.stop()
	_dir.kill_all()
	await _secs(0.5)
	RoundManager.current_round = 8
	RoundManager.state = RoundManager.State.ROUND
	RoundManager.to_spawn = 0
	RoundManager.round_total = 1
	RoundManager.alive = 0
	var bp: BossParade = _map.get_node("BossParade") as BossParade
	bp._clear_bodies()
	bp.cfg["spawn_after_s"] = 0.2
	await _tp(Vector3(17.6, 0.1, 97.0))
	bp.call_up(id)
	if not await _until(func() -> bool: return not bp.up.is_empty(), 10.0):
		_check(false, "%s came" % id)
		return
	var b: Zombie = bp.up[0][0] as Zombie
	b.hp = 1.0e7
	var big: bool = shot == "hound" or shot == "horse"
	var stand: Vector3 = Vector3(12.0, 0.2, 113.0) if big else Vector3(16.0, 0.2, 104.6)
	var eye: Array[Vector3] = [Vector3(18.6, 1.15, 99.4) if big else Vector3(18.2, 1.25, 100.2)]
	_eye.fov = 58.0 if big else 46.0
	b.global_position = stand
	await _up(eye[0], b.global_position + Vector3.UP * 1.3)
	b.global_position = stand
	await _roll(shot, s, func(k: float) -> void:
		if not is_instance_valid(b):
			return
		var d: Vector3 = b.global_position
		var side: Vector3 = (eye[0] - d) * Vector3(1, 0, 1)
		var keep: float = 4.8 if big else 3.0
		if side.length() < keep:   # it is on us: give way
			eye[0] += side.normalized() * (keep - side.length())
		_eye.global_position = eye[0] + Vector3(0.05 * sin(k * 21.0), 0.04 * sin(k * 33.0), 0)
		_look_soft(d + Vector3.UP * (1.3 if shot != "horse" else 1.9), 0.16))
	for e: Array in bp.up:
		if is_instance_valid(e[0]):
			(e[0] as Zombie).hp = 1.0
			(e[0] as Zombie).take_damage(1.0e7, &"torso", &"kar98k", 1)
	for z: Zombie in _dir.active_zombies():
		if not z is HomageBoss:
			z.kill_silently()
	_eye.fov = 58.0
	await _secs(9.0)   # (the fallen are gone before the next take)


## The pack, low and fast past the pump.
func _dogs() -> void:
	if not _want("dogs"):
		return
	RoundManager.stop()
	_dir.kill_all()
	await _tp(Vector3(14.4, 0.1, 92.0))
	RoundManager.state = RoundManager.State.ROUND
	_dir.send_dogs(6)
	await _frames(4)
	_eye.global_position = Vector3(15.6, 0.5, 96.6)
	_eye.look_at(Vector3(13.4, 0.7, 106.0))
	_eye.make_current()
	await _frames(20)
	var n: int = 0
	for z: Zombie in _dir.active_zombies():
		if z is ZombieDog:
			z.global_position = Vector3(11.4 + 1.7 * float(n % 3), 0.2, 91.5 + 2.2 * float(n / 3))
			n += 1
	await _roll("dogs", 3.0, func(_k: float) -> void:
		_look_soft(Vector3(14.0, 0.75, 102.0), 0.02))
	for z: Zombie in _dir.active_zombies():
		z.kill_silently()


## The last picture: the dead in the lit square, all of them coming.
func _horde() -> void:
	if not _want("horde"):
		return
	RoundManager.stop()
	_dir.kill_all()
	await _tp(Vector3(14.4, 0.1, 86.0))
	RoundManager.state = RoundManager.State.ROUND
	var at: Array[Vector3] = []
	for i: int in 24:
		at.append(Vector3(5.5 + 2.1 * float(i % 8) + 0.5 * float(i / 8), 0.1, 90.0 + 2.6 * float(i / 8)))
	_dir.spawn_burst(at, 24)
	await _secs(2.6)
	var a: Vector3 = Vector3(14.6, 1.5, 89.0)
	await _up(a, Vector3(12.0, 1.6, 104.0))
	await _roll("horde", 4.0, func(k: float) -> void:
		_eye.global_position = a.lerp(Vector3(14.6, 4.6, 69.5), smoothstep(0.0, 1.0, k))
		_eye.look_at(Vector3(12.0, 1.6, 104.0)))
