extends "res://gravelight/tools_src/smoke_m4d_u10_base.gd"
## T-617 to T-620: the film of the rebuilt Moon, recorded by the engine's movie writer (off screen, silent device):
##   godot --write-movie <file>.avi --fixed-fps 30 --position -4000,-4000 --resolution 1920x1080 --audio-driver Dummy
##         --path . res://gravelight/tools_src/film_moon.tscn
## Prints the movie frame each take begins and ends at (tools/trailer cut lists read them).

const FILM_LAYER: int = 2   # the root draws only this canvas layer: no HUD, no banner

var _eye: Camera3D


func _init() -> void:
	TAG = "film"


func _body() -> void:
	for n: Node in _map.get_node("Gameplay").get_children():
		if n is BuyDoor:
			(n as BuyDoor).open(0)
	get_tree().root.canvas_cull_mask = FILM_LAYER
	_eye = Camera3D.new()
	_eye.far = 3000.0
	_eye.fov = 70.0
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	_map.add_child(_eye)
	for l: Node in _map.get_tree().root.find_children("*", "Node3D", true, false):
		if l is WorldMarks or l is BotPings:
			(l as Node3D).visible = false
	await _tp(Vector3(4, 0.1, 2))
	await _secs(1.0)
	await _shot("dome", 3.6, Vector3(3.5, 1.5, 3.0), Vector3(-1.5, 2.0, 6.0), Vector3(-1, 7.5, 24), Vector3(0, 3.2, 24))
	await _shot("garden", 4.2, Vector3(0, 1.3, 26.5), Vector3(0, 2.0, 35.6), Vector3(0, 5.5, 58), Vector3(0, 3.0, 58))
	await _shot("store", 3.4, Vector3(14.8, 2.4, 30.2), Vector3(24.0, 3.0, 30.2), Vector3(34, 4.2, 46), Vector3(40, 4.4, 44))
	await _shot("hall", 2.4, Vector3(28, 1.6, 21.0), Vector3(28, 2.2, 14.0), Vector3(28, 4.4, -14), Vector3(28, 3.6, -14))
	await _tp(MoonGround.on(-3, 70, 0.1))
	await _shot("door", 4.0, Vector3(0, 1.7, 61.2), Vector3(0.6, 3.6, 69.0), Vector3(3, 4.0, 90), Vector3(-6, 9.0, 130))
	await _drive()
	await _ram()
	await _shot("drill", 3.4, MoonGround.on(40, 113, 2.6), MoonGround.on(33, 114.5, 2.2), Vector3(34, 0, 131), Vector3(34, 5, 131))
	await _shot("lander", 3.2, MoonGround.on(61, 113, 1.6), MoonGround.on(64, 111.5, 1.8), Vector3(73, 4, 124), Vector3(73, 4.6, 124))
	await _fly()
	await _shot("halt", 3.8, MoonGround.on(-26, 153, 2.0), MoonGround.on(-38, 151.5, 2.4), Vector3(-40, 3.0, 166), Vector3(-60, 3.0, 166))
	await _shot("sun", 2.4, MoonGround.on(-42, 100, 2.6), MoonGround.on(-47, 98, 3.4), Vector3(-62, 2, 113), Vector3(-62, 2, 116))
	await _dead()
	await _shot("above", 5.0, Vector3(34, 30, 66), Vector3(14, 52, 44), Vector3(4, 0, 130), Vector3(0, 6, 150))


func _begin(shot: String) -> void:
	for i: int in 6:
		await get_tree().process_frame
	print("[film] cut %s frame %d" % [shot, Engine.get_process_frames()])


func _end(shot: String) -> void:
	print("[film] end %s frame %d" % [shot, Engine.get_process_frames()])


func _shot(shot: String, s: float, a: Vector3, b: Vector3, la: Vector3, lb: Vector3) -> void:
	_eye.global_position = a
	_eye.look_at(la)
	_eye.make_current()
	for i: int in 24:
		await get_tree().process_frame
	await _begin(shot)
	var t: float = 0.0
	while t < s:
		var k: float = smoothstep(0.0, 1.0, t / s) * 0.6 + t / s * 0.4
		_eye.global_position = a.lerp(b, k)
		_eye.look_at(la.lerp(lb, k))
		_eye.make_current()
		await get_tree().process_frame
		t += get_process_delta_time()
	_end(shot)


## The rover out over the plain and through the great crater: first from beside it, then from the seat.
func _drive() -> void:
	var m: MoonBuggy = _first(&"moon_buggies") as MoonBuggy
	m.on_use(_p)
	await _until(func() -> bool: return m.seated(), 3.0)
	for take: Array in [["rover", 5.0, [Vector2(16, 98), Vector2(26, 112), Vector2(37, 122)]], ["seat", 5.0, [Vector2(42, 134), Vector2(52, 142), Vector2(58, 156)]]]:
		var marks: Array = take[2]
		var i: int = 0
		var t: float = 0.0
		_steer(m, marks[0])
		_look(m, str(take[0]), 1.0)
		for k: int in (30 if str(take[0]) == "rover" else 2):
			_steer(m, marks[0])
			_look(m, str(take[0]), 0.2)
			await get_tree().process_frame
		await _begin(str(take[0]))
		while t < float(take[1]):
			var goal: Vector2 = marks[i]
			if Vector2(m.global_position.x, m.global_position.z).distance_to(goal) < 5.0 and i < marks.size() - 1:
				i += 1
			_steer(m, marks[i])
			_look(m, str(take[0]), 0.1)
			await get_tree().process_frame
			t += get_process_delta_time()
		_end(str(take[0]))


func _steer(m: MoonBuggy, goal: Vector2) -> void:
	var to: Vector2 = goal - Vector2(m.global_position.x, m.global_position.z)
	var turn: float = wrapf(atan2(-to.x, -to.y) - m.rotation.y, -PI, PI)
	m.input_override = Vector3(clampf(-turn * 1.8, -1.0, 1.0), 1.0 if absf(turn) < 0.7 else 0.4, 0)


func _look(m: MoonBuggy, how: String, k: float) -> void:
	var f: Vector3 = -m.vis.global_basis.z
	if how == "seat":
		_eye.global_transform = m.vis.global_transform * Transform3D(Basis(Vector3.RIGHT, -0.06), Vector3(-0.2, 1.66, 0.62))
	else:
		var want: Vector3 = m.vis.global_position - f * 6.4 + Vector3(f.z, 0, -f.x) * -3.0 + Vector3.UP * 2.3
		want.y = maxf(want.y, MoonGround.height(want.x, want.z) + 1.0)
		_eye.global_position = want if k >= 1.0 else _eye.global_position.lerp(want, k)
		_eye.look_at(m.vis.global_position + f * 3.0 + Vector3.UP * 0.9)
	_eye.make_current()


## Through the dead with it.
func _ram() -> void:
	var m: MoonBuggy = _first(&"moon_buggies") as MoonBuggy
	m.input_override = Vector3.ZERO
	await _until(func() -> bool: return absf(m.speed) < 0.3, 8.0)
	m.global_position = MoonGround.on(-14, 143, 0.1)
	m.rotation.y = atan2(-(26.0), -(8.0))
	m._last_ok = m.global_position
	var f: Vector3 = -m.global_basis.z
	var at: Array[Vector3] = []
	for i: int in 9:
		at.append(MoonGround.lie(m.global_position + f * (15.0 + 2.1 * i) + Vector3(f.z, 0, -f.x) * (float(i % 3) - 1.0) * 1.3) + Vector3.UP * 0.1)
	_dir.spawn_burst(at, 9)
	await _secs(3.0)
	var side: Vector3 = Vector3(f.z, 0, -f.x)
	_eye.global_position = MoonGround.lie(m.global_position + f * 11.0 + side * 5.0) + Vector3.UP * 1.5
	_eye.look_at(m.global_position + Vector3.UP)
	_eye.make_current()
	await _begin("ram")
	var t: float = 0.0
	while t < 3.6:
		m.input_override = Vector3(0, 1, 1)
		var see: Transform3D = _eye.global_transform.looking_at(m.vis.global_position + Vector3.UP * 0.9)
		_eye.global_basis = _eye.global_basis.orthonormalized().slerp(see.basis.orthonormalized(), 0.25)
		await get_tree().process_frame
		t += get_process_delta_time()
	_end("ram")
	m.input_override = Vector3.ZERO
	await _until(func() -> bool: return absf(m.speed) < 0.3, 10.0)
	m.dismount_wanted = true
	await _until(func() -> bool: return m.rider == null, 4.0)
	_dir.kill_all(true)
	await _secs(1.0)


## Off a long plate and over the crater, through the jumper's eyes.
func _fly() -> void:
	var pad: JumpPad = _map.find_child("YardPad_Crater", true, false) as JumpPad
	await _tp(pad.global_position + Vector3(-3.0, 0.1, -1.2))
	var on: Array = [Vector3.ZERO]
	_eye.global_position = _p.global_position + Vector3.UP * 1.65
	_eye.look_at(pad.target + Vector3.UP * 5.0)
	_eye.make_current()
	await _begin("fly")
	_p.global_position = pad.global_position + Vector3(0, 0.06, 0)
	var t: float = 0.0
	while t < 4.1:
		on[0] = _p.global_position + Vector3.UP * 1.65
		_eye.global_position = _eye.global_position.lerp(on[0], 0.6)
		var see: Transform3D = _eye.global_transform.looking_at(pad.target.lerp(Vector3(34, -4, 131), clampf(1.2 - t * 0.4, 0.0, 0.8)) + Vector3.UP * 1.5)
		_eye.global_basis = _eye.global_basis.orthonormalized().slerp(see.basis.orthonormalized(), 0.12)
		await get_tree().process_frame
		t += get_process_delta_time()
	_end("fly")


## The dead come over the plain with the Earth behind them.
func _dead() -> void:
	await _tp(MoonGround.on(2, 88, 0.1))
	var at: Array[Vector3] = []
	for i: int in 22:
		at.append(MoonGround.on(-9.0 + 2.4 * float(i % 9), 116.0 + 3.2 * float(i / 9), 0.1))
	_dir.spawn_burst(at, 22)
	await _secs(3.4)
	var a: Vector3 = MoonGround.on(1, 92, 1.1)
	await _shot("dead", 2.7, a, a + Vector3(0, 0.6, -5), Vector3(0, 9.0, 130), Vector3(0, 8.0, 130))
	_dir.kill_all(true)
	await _secs(0.5)
