class_name FirstMan
extends MoonBoss
## T-625: DER ERSTE MANN. Hauptmann Voss flew Wiederkehr 1 up in April 1944 and came down hard; what got up out of his
## grave filled the suit and then some. Three and a half metres of white and gold, a cracked dome with a violet light in
## it, two bottles on his back that still burn, and a fin of his own rocket for a cleaver.
##   sweep   close: the fin goes back (0.65 s), then round in a wide arc: be behind it, or under it with a slide.
##   leap    8 to 24 m off: he sinks, a ring marks the place, the bottles lift him: be out of the ring, and jump over the
##           wave that runs out from where he lands.
##   throw   he tears a boulder out of the ground: a ring where it will land; three of them once the dome is cracked.
## The dome (helmet_glass) takes double. Under two fifths of his health it breaks: he is quicker, and hits hurt him more.

var cracked: bool = false
var _arms: Array[Node3D] = []
var _fore: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _shins: Array[Node3D] = []
var _torso: Node3D
var _head: Node3D
var _dome: Node3D
var _glow: OmniLight3D
var _jets: Array[GPUParticles3D] = []
var _rock: Node3D
var _wave_r: float = -1.0
var _waved: Dictionary = {}


func _init() -> void:
	boss_key = "first_man"


func _joint(on: Node3D, at: Vector3) -> Node3D:
	var n: Node3D = Node3D.new()
	n.position = at
	on.add_child(n)
	return n


func _build_rig() -> void:
	var hips: Node3D = Props.group(rig, "Hips", Vector3(0, 1.42, 0))
	MoonKit.block(hips, Vector3(-0.5, -0.22, -0.34), Vector3(0.5, 0.2, 0.34), "white")
	MoonKit.block(hips, Vector3(-0.54, 0.08, -0.38), Vector3(0.54, 0.24, 0.38), "orange")
	for i: int in 4:
		MoonKit.cyl(hips, Vector3(-0.36 + i * 0.24, 0.16, -0.39), 0.055, 0.05, "gold", Vector3(90, 0, 0))
	Props.bake(hips)
	for s: float in [-1.0, 1.0]:
		var leg: Node3D = _joint(rig, Vector3(s * 0.34, 1.3, 0))
		var lp: Node3D = Props.group(leg, "P", Vector3.ZERO)
		MoonKit.cyl(lp, Vector3(0, -0.28, 0), 0.25, 0.56, "white")
		for k: int in 3:
			MoonKit.cyl(lp, Vector3(0, -0.12 - k * 0.15, 0), 0.268, 0.05, "grey")
		MoonKit.obox(lp, Vector3(0, -0.36, -0.22), Vector3(0.3, 0.36, 0.1), "gold")
		Props.bake(lp)
		var shin: Node3D = _joint(leg, Vector3(0, -0.6, 0))
		var sp: Node3D = Props.group(shin, "P", Vector3.ZERO)
		MoonKit.ball(sp, Vector3(0, 0, -0.03), Vector3(0.46, 0.4, 0.5), "orange")
		MoonKit.cyl(sp, Vector3(0, -0.3, 0), 0.235, 0.5, "grey")
		MoonKit.cyl(sp, Vector3(0, -0.2, 0), 0.25, 0.05, "leather")
		MoonKit.block(sp, Vector3(-0.27, -0.7, -0.46), Vector3(0.27, -0.46, 0.27), "grey")
		MoonKit.block(sp, Vector3(-0.29, -0.72, -0.5), Vector3(0.29, -0.64, 0.3), "dark")
		Props.bake(sp)
		_legs.append(leg)
		_shins.append(shin)
	_torso = _joint(rig, Vector3(0, 1.62, 0))
	var t: Node3D = Props.group(_torso, "P", Vector3.ZERO)
	MoonKit.ball(t, Vector3(0, 0.62, 0), Vector3(1.55, 1.5, 1.08), "white")
	MoonKit.cyl(t, Vector3(0, 0.08, 0), 0.5, 0.3, "grey")
	MoonKit.obox(t, Vector3(0, 0.72, -0.46), Vector3(0.86, 0.62, 0.24), "gold", Vector3(-8, 0, 0))
	MoonKit.obox(t, Vector3(0, 0.36, -0.52), Vector3(0.62, 0.3, 0.16), "dark", Vector3(6, 0, 0))
	for i: int in 4:
		MoonKit.obox(t, Vector3(-0.21 + i * 0.14, 0.37, -0.61), Vector3(0.08, 0.08, 0.03), ["glow_red", "dark", "glow_orange", "glow_teal"][i], Vector3(6, 0, 0))
	MoonKit.obox(t, Vector3(-0.27, 0.86, -0.59), Vector3(0.24, 0.06, 0.03), "red", Vector3(-8, 0, 0))
	for i: int in 9:   # a seam of violet where the suit gave
		MoonKit.obox(t, Vector3(0.12 + i * 0.05 + 0.03 * sin(i * 2.1), 1.05 - i * 0.1, -0.545 + absf(i - 3.5) * 0.012), Vector3(0.028, 0.13, 0.05), "glow_violet", Vector3(-8, 0, 28 + 22 * sin(i * 1.7)))
	for s: float in [-1.0, 1.0]:   # the harness he was strapped in with
		MoonKit.strut(t, Vector3(s * 0.62, 1.12, -0.3), Vector3(s * 0.3, 0.5, -0.62), 0.09, "leather", false)
		MoonKit.strut(t, Vector3(s * 0.3, 0.5, -0.62), Vector3(s * 0.44, 0.06, -0.36), 0.09, "leather", false)
		MoonKit.obox(t, Vector3(s * 0.3, 0.52, -0.66), Vector3(0.15, 0.12, 0.05), "steel", Vector3(6, 0, 0))
	MoonKit.obox(t, Vector3(0, 0.12, -0.46), Vector3(0.95, 0.12, 0.14), "leather")
	MoonKit.cyl(t, Vector3(0, 1.24, 0), 0.5, 0.16, "orange")
	MoonKit.cyl(t, Vector3(0, 1.33, 0), 0.45, 0.08, "steel")
	for s: float in [-1.0, 1.0]:   # shoulders, bottles, hoses
		MoonKit.ball(t, Vector3(s * 0.8, 0.98, 0), Vector3(0.66, 0.6, 0.66), "gold" if s > 0.0 else "white")
		MoonKit.cyl(t, Vector3(s * 0.29, 0.66, 0.66), 0.25, 1.0, "red")
		MoonKit.ball(t, Vector3(s * 0.29, 1.16, 0.66), Vector3(0.5, 0.34, 0.5), "steel")
		MoonKit.cone(t, Vector3(s * 0.29, 0.06, 0.66), 0.2, 0.3, "dark")
		MoonKit.cyl(t, Vector3(s * 0.29, 0.78, 0.66), 0.262, 0.07, "steel")
		MoonKit.strut(t, Vector3(s * 0.32, 1.1, 0.52), Vector3(s * 0.55, 1.34, 0.16), 0.09, "rubber")
		MoonKit.strut(t, Vector3(s * 0.55, 1.34, 0.16), Vector3(s * 0.4, 1.16, -0.36), 0.09, "rubber")
	Props.bake(t)
	for s: float in [-1.0, 1.0]:
		var e: GPUParticles3D = BossFx.emitter("embers", _torso, Vector3(s * 0.29, -0.12, 0.66), 2.4)
		(e.process_material as ParticleProcessMaterial).direction = Vector3(0, -1, 0)
		_jets.append(e)
	_head = _joint(_torso, Vector3(0, 1.66, 0))   # a dome of dark glass, and what is in it
	_dome = Props.group(_head, "Dome", Vector3.ZERO)
	MoonKit.ball(_dome, Vector3.ZERO, Vector3(0.94, 0.96, 0.98), "glass_dark")
	var skull: Node3D = Props.group(_head, "Skull", Vector3.ZERO)
	MoonKit.ball(skull, Vector3(0, 0.05, 0.02), Vector3(0.5, 0.52, 0.56), "cloth")
	MoonKit.obox(skull, Vector3(0, -0.2, -0.1), Vector3(0.3, 0.16, 0.3), "cloth")
	for s: float in [-1.0, 1.0]:
		MoonKit.ball(skull, Vector3(s * 0.12, 0.05, -0.23), Vector3(0.19, 0.18, 0.1), "black")
		MoonKit.ball(skull, Vector3(s * 0.12, 0.05, -0.265), Vector3(0.09, 0.08, 0.06), "glow_violet")
	for i: int in 6:
		MoonKit.obox(skull, Vector3(-0.1 + i * 0.04, -0.17, -0.26), Vector3(0.024, 0.08, 0.02), "white")
	MoonKit.cyl(skull, Vector3(0, -0.4, 0), 0.47, 0.14, "gold")
	Props.bake(skull)
	_glow = MoonKit.lamp(_head, "Glow", Vector3.ZERO, Color(0.66, 0.34, 1.0), 3.0, 6.0)
	_glow.set_meta("no_dim", true)
	for s: float in [-1.0, 1.0]:   # the right arm carries the fin
		var arm: Node3D = _joint(_torso, Vector3(s * 0.92, 0.94, 0))
		var ap: Node3D = Props.group(arm, "P", Vector3.ZERO)
		MoonKit.cyl(ap, Vector3(0, -0.34, 0), 0.2, 0.62, "white")
		for k: int in 3:
			MoonKit.cyl(ap, Vector3(0, -0.2 - k * 0.15, 0), 0.216, 0.045, "grey")
		Props.bake(ap)
		var fore: Node3D = _joint(arm, Vector3(0, -0.68, 0))
		var fp: Node3D = Props.group(fore, "P", Vector3.ZERO)
		MoonKit.ball(fp, Vector3.ZERO, Vector3(0.42, 0.38, 0.42), "orange")
		MoonKit.cyl(fp, Vector3(0, -0.34, 0), 0.215, 0.5, "white")
		MoonKit.cyl(fp, Vector3(0, -0.6, 0), 0.23, 0.08, "gold")
		MoonKit.ball(fp, Vector3(0, -0.78, 0), Vector3(0.44, 0.4, 0.46), "grey")
		for k: int in 4:
			MoonKit.strut(fp, Vector3(-0.15 + k * 0.1, -0.86, -0.14), Vector3(-0.15 + k * 0.1, -1.04, -0.05), 0.09, "grey")
		if s > 0.0:
			MoonKit.strut(fp, Vector3(0, -0.8, 0.34), Vector3(0, -0.8, -0.7), 0.1, "steel")
			MoonKit.obox(fp, Vector3(0, -0.8, -1.55), Vector3(0.09, 1.02, 1.8), "red")
			MoonKit.obox(fp, Vector3(0, -1.26, -1.55), Vector3(0.05, 0.16, 1.84), "chrome")
			MoonKit.obox(fp, Vector3(0, -0.62, -1.25), Vector3(0.11, 0.34, 0.34), "white")
			for k: int in 5:
				MoonKit.ball(fp, Vector3(0.05, -0.42, -0.86 - k * 0.32), Vector3.ONE * 0.07, "steel")
		Props.bake(fp)
		if s > 0.0:
			for side: float in [-1.0, 1.0]:
				MoonKit.text(fore, "1", Vector3(side * 0.06, -0.62, -1.25), side * 90.0, 0.3, Color(0.08, 0.08, 0.1))
		_arms.append(arm)
		_fore.append(fore)
	_rock = _joint(_fore[0], Vector3(0, -1.2, 0))
	var rm: MeshInstance3D = MeshInstance3D.new()
	rm.mesh = MoonBoss.boulder()
	rm.material_override = MoonKit.mat("boulder")
	rm.scale = Vector3.ONE * 1.5
	_rock.add_child(rm)
	_rock.visible = false
	_box(&"torso", Vector3(1.6, 1.5, 1.2), Vector3(0, 0.6, 0.1), _torso)
	_box(&"legs", Vector3(1.2, 1.4, 0.8), Vector3(0, 0.75, 0))
	_box(&"helmet_glass", Vector3(1.0, 0.95, 1.0), Vector3(0, 1.66, 0), _torso)
	for a: Node3D in _arms:
		_box(&"arms", Vector3(0.5, 1.4, 0.5), Vector3(0, -0.7, 0), a)


func _on_spawned() -> void:
	super._on_spawned()
	cracked = false
	_dome.visible = true
	_rock.visible = false
	_wave_r = -1.0
	for e: GPUParticles3D in _jets:
		e.emitting = false
	_fx(&"m_roar", ["first_roar"])


func damage_taken_mult() -> float:
	return 1.35 if cracked else 1.0


func move_speed() -> float:
	return super.move_speed() * (1.3 if cracked else 1.0)


func _fx(what: StringName, a: Array) -> void:
	super._fx(what, a)
	match what:
		&"m_jets":
			for e: GPUParticles3D in _jets:
				e.emitting = bool(a[0])
			if bool(a[0]):
				AudioDirector.play_3d("boss_roar_low", global_position, 2.0, 0.05)
		&"m_crack":
			cracked = true
			_dome.visible = false
			BossFx.burst("chips", _head.global_position, get_tree(), 3.0, 1.6)
			AudioDirector.play_3d("sickle_ring", _head.global_position, 4.0, 0.0)
		&"m_rock_up":
			_rock.visible = bool(a[0])


func _hunt(delta: float) -> void:
	_run_wave(delta)
	if target == null:
		stand(delta, false)
		return
	if not cracked and hp_fraction() < 0.4:
		_tell(&"m_crack")
		_tell(&"m_roar", ["first_roar"])
	var d: float = dist_to(target)
	var lp: Dictionary = _mv("leap")
	var th: Dictionary = _mv("throw")
	if d <= float(_mv("sweep").get("range", 4.4)) and cd_ready("sweep"):
		_begin("sweep")
	elif cd_ready("leap") and d >= float(lp.get("min_range", 8.0)) and d <= float(lp.get("max_range", 24.0)):
		_begin("leap")
	elif cd_ready("throw") and d >= float(th.get("min_range", 7.0)) and d <= float(th.get("max_range", 34.0)) and has_los(target, 2.8):
		_begin("throw")
		_tell(&"m_rock_up", [true])
	elif d > 2.6:
		walk_to(target.global_position, delta)
	else:
		stand(delta)


func _strike() -> void:
	var m: Dictionary = _mv(move_id)
	match move_id:
		"sweep":
			for p: Player in alive_players():
				if in_arc(global_position, _aim, p.global_position, float(m.get("range", 4.4)) + 0.7, 78.0) and absf(p.global_position.y - global_position.y) < 2.4 and not p.sliding:
					hit_player(p, float(m.get("damage", 55)))
					p.apply_knockback(_aim * float(m.get("knock", 11.0)))
			sfx("boss_hit_flesh", 3.0, 0.7)
			_tell(&"m_boom", [global_position + _aim * 2.6, 0.35])
			_rest("sweep")
		"leap":
			_from = global_position
			_to = ground_at((director as ZombieDirector)._snap(_to)) if director is ZombieDirector else _to
			_tell(&"m_mark", [_to, float(m.get("radius", 4.2)), float(m.get("air_s", 1.1))])
			_tell(&"m_jets", [true])
			collision_mask = 0
			_act_now("leap")
		"throw":
			_act_now("throw")


func _act(delta: float) -> void:
	_run_wave(delta)
	var m: Dictionary = _mv(move_id)
	match move_id:
		"leap":
			var k: float = clampf(_bt / float(m.get("air_s", 1.1)), 0.0, 1.0)
			global_position = _from.lerp(_to, k) + Vector3.UP * (float(m.get("height", 6.0)) * 4.0 * k * (1.0 - k))
			if k >= 1.0:
				collision_mask = LAYER_WORLD | LAYER_DOOR
				_hurt_round(_to, float(m.get("radius", 4.2)), float(m.get("damage", 65)), 9.0)
				_tell(&"m_jets", [false])
				_tell(&"m_boom", [_to, 0.8])
				_tell(&"m_wave", [_to, float(m.get("wave_m", 17.0)), float(m.get("wave_mps", 10.0))])
				_wave_r = 0.5
				_waved.clear()
				_rest("leap")
		"throw":
			stand(delta, false)
			_tick_t -= delta
			if _tick_t <= 0.0:
				if _count >= (3 if cracked else 1) or target == null:
					_tell(&"m_rock_up", [false])
					_rest("throw")
					return
				_count += 1
				_tick_t = 0.55
				var fly: float = float(m.get("fly_s", 1.15))
				var at: Vector3 = ground_at(target.global_position + Vector3(target.velocity.x, 0, target.velocity.z) * fly * 0.6)
				_tell(&"m_mark", [at, float(m.get("radius", 3.0)), fly])
				_tell(&"m_rock", [_rock.global_position, at, fly, 0.75])
				_aim = _flat(at - global_position)
				_face(global_position + _aim)
				_later(fly, func() -> void:
					if is_active():
						_hurt_round(at, float(m.get("radius", 3.0)), float(m.get("damage", 50)), 7.0)
						_tell(&"m_boom", [at, 0.45]))


## The wave from his landing: whoever stands on the ground when it passes is hit once; whoever jumps is not.
func _run_wave(delta: float) -> void:
	if _wave_r < 0.0:
		return
	var m: Dictionary = _mv("leap")
	var was: float = _wave_r
	_wave_r += float(m.get("wave_mps", 10.0)) * delta
	for p: Player in alive_players():
		if _waved.has(p.player_id):
			continue
		var d: float = Vector2(p.global_position.x - _to.x, p.global_position.z - _to.z).length()
		if d >= was - 0.3 and d <= _wave_r and absf(p.global_position.y - _to.y) < 5.0:
			_waved[p.player_id] = true
			if on_ground(p):
				hit_player(p, float(m.get("wave_damage", 30)))
				p.apply_knockback(_flat(p.global_position - _to) * 6.0)
	if _wave_r > float(m.get("wave_m", 17.0)):
		_wave_r = -1.0


func _animate_rig(delta: float) -> void:
	var k: float = 1.0 - exp(-delta * 11.0)
	var walk: float = clampf(_pace / 2.0, 0.0, 1.0)
	var ph: float = _stride * 1.75
	var tele: bool = bstate == B.TELEGRAPH
	var act: bool = bstate == B.ACTIVE
	var air: bool = act and move_id == "leap"
	var crouch: float = 1.0 if tele and move_id == "leap" else 0.0
	var dead: float = clampf(_state_t / 1.3, 0.0, 1.0) if state == State.DEAD else 0.0
	var roar: float = 1.0 if _roar_t > 0.0 else 0.0
	for i: int in 2:
		var s: float = sin(ph + PI * i)
		_legs[i].rotation.x = lerpf(_legs[i].rotation.x, -s * 0.6 * walk + crouch * 0.95 + (0.5 if air else 0.0), k)
		_shins[i].rotation.x = lerpf(_shins[i].rotation.x, -maxf(0.0, cos(ph + PI * i)) * 0.8 * walk - crouch * 1.5 - (1.0 if air else 0.0), k)
	rig.position.y = lerpf(rig.position.y, absf(sin(ph)) * 0.09 * walk - crouch * 0.42 - dead * 0.6, k)
	rig.rotation.x = lerpf(rig.rotation.x, dead * 1.35 - (0.25 if air else 0.0), k)
	var swung: bool = bstate == B.RECOVER and move_id == "sweep" and _bt < 0.35
	_torso.rotation.y = lerpf(_torso.rotation.y, 0.95 if tele and move_id == "sweep" else (-1.15 if swung else sin(ph) * 0.13 * walk), 1.0 - exp(-delta * (22.0 if swung else 8.0)))
	_torso.rotation.x = lerpf(_torso.rotation.x, -crouch * 0.45 + roar * 0.3, k)
	var up: float = 2.5 if move_id == "throw" and (tele or act) else 0.0
	_arms[0].rotation.x = lerpf(_arms[0].rotation.x, up + sin(ph) * 0.45 * walk - crouch * 0.6 + roar * 0.9, k)
	_arms[0].rotation.z = lerpf(_arms[0].rotation.z, -0.16 - roar * 0.5, k)
	_fore[0].rotation.x = lerpf(_fore[0].rotation.x, 0.35 + (0.25 if up > 0.0 else 0.0), k)
	var cleave: float = 1.5 if (tele or swung) and move_id == "sweep" else 0.25
	_arms[1].rotation.x = lerpf(_arms[1].rotation.x, cleave - sin(ph) * 0.3 * walk + roar * 0.9, k)
	_arms[1].rotation.z = lerpf(_arms[1].rotation.z, 0.2 + (0.45 if tele and move_id == "sweep" else 0.0), k)
	_fore[1].rotation.x = lerpf(_fore[1].rotation.x, 0.3, k)
	_glow.light_energy = lerpf(_glow.light_energy, 0.0 if dead > 0.0 else (9.0 if tele else (5.0 if cracked else 3.0)), k)
