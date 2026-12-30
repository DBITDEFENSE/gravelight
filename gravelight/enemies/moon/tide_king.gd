class_name TideKing
extends MoonBoss
## T-625: DER GEZEITENKÖNIG. What the Ring of Nine calls when all nine stones are lit: a trunk of moon rock round a violet
## heart, a head like a hollow stone with nine horns, no feet, and two hands that hang in the air where hands should be.
## Six boulders go round him; while they do, little gets through. He throws them, and then he is open until he has
## gathered them again.
##   stones  he throws what circles him, one after another: a ring where each will land.
##   hand    a hand rises over somebody (a ring under it) and comes down.
##   tide    the ground lets go: everybody near is lifted and drawn to him; his heart lies bare, hits count double.
## The Suncatcher burns through his stones as if they were not there.

const STONES: int = 6

var stones: int = STONES
var _trunk: Node3D
var _heart: MeshInstance3D
var _heart_light: OmniLight3D
var _head: Node3D
var _hands: Array[Node3D] = []
var _hand_at: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _orbit: Array[Node3D] = []
var _turn: float = 0.0
var _rise: float = 0.0
var _gather: float = -1.0
var _slam: int = 0
var _open: float = 0.0


func _init() -> void:
	boss_key = "tide_king"


func _build_rig() -> void:
	var rock: StandardMaterial3D = MoonGround.rock_material()
	rock.albedo_color = Color(0.5, 0.48, 0.58)
	_trunk = Node3D.new()
	_trunk.position.y = 2.3
	rig.add_child(_trunk)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9
	for e: Array in [[0.0, 9, 0.95, 0.9], [0.95, 9, 1.15, 0.95], [-0.95, 7, 0.75, 0.75], [-1.75, 5, 0.42, 0.55], [1.75, 8, 0.8, 0.7]]:   # five rings of slabs, broken open in front
		for i: int in int(e[1]):
			var a: float = TAU * (i + 0.5) / int(e[1]) + float(e[0])
			var out: Vector3 = Vector3(cos(a), 0, sin(a))
			if out.z < -0.72 and absf(float(e[0])) < 1.0:
				continue   # (the gap the heart shows through)
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = MoonWest.stone_mesh(700 + i + int(float(e[0]) * 40.0), 0.62)
			mi.material_override = rock
			mi.position = out * float(e[2]) + Vector3(0, float(e[0]) - 0.3, 0)
			mi.rotation = Vector3(rng.randf_range(-0.12, 0.12), -a + PI * 0.5, rng.randf_range(-0.1, 0.1))
			mi.scale = Vector3(0.72, float(e[3]) * 1.25, 0.5)
			_trunk.add_child(mi)
	_heart = MeshInstance3D.new()
	_heart.mesh = MoonGround.rock_mesh(23, true)
	_heart.material_override = MoonKit.mat("glow_violet")
	_heart.scale = Vector3.ONE * 1.35
	_heart.position = Vector3(0, 0.3, 0)
	_trunk.add_child(_heart)
	_heart_light = MoonKit.lamp(_trunk, "Heart", Vector3(0, 0.3, -1.0), Color(0.68, 0.36, 1.0), 7.0, 15.0)
	_heart_light.set_meta("no_dim", true)
	_head = Node3D.new()
	_head.position = Vector3(0, 2.75, -0.1)
	_trunk.add_child(_head)
	var face_: MeshInstance3D = MeshInstance3D.new()
	face_.mesh = MoonWest.stone_mesh(777, 1.35)
	face_.material_override = rock
	face_.scale = Vector3(1.0, 1.0, 0.62)
	face_.position.y = -0.5
	face_.rotation.y = PI * 0.5
	_head.add_child(face_)
	var h: Node3D = Props.group(_head, "Crown", Vector3.ZERO)
	for i: int in 9:
		var a: float = lerpf(-2.3, 2.3, i / 8.0)
		var long: float = 1.5 - absf(i - 4.0) * 0.17
		MoonKit.cone(h, Vector3(sin(a) * 0.55, 0.75 + long * 0.34, cos(a) * 0.32), 0.13, long, "ring_slab", Vector3(cos(a) * 14.0, 0, -sin(a) * 34.0))
		MoonKit.ball(h, Vector3(sin(a) * (0.55 + long * 0.42), 0.75 + long * 0.8, cos(a) * (0.32 + long * 0.12)), Vector3.ONE * 0.13, "glow_violet")
	for s: float in [-1.0, 1.0]:
		MoonKit.obox(h, Vector3(s * 0.22, 0.2, -0.62), Vector3(0.26, 0.09, 0.16), "glow_white", Vector3(0, 0, s * 18.0))
	MoonKit.obox(h, Vector3(0, -0.16, -0.62), Vector3(0.36, 0.04, 0.14), "glow_violet")
	Props.bake(h)
	for s: float in [-1.0, 1.0]:
		var hand: Node3D = Node3D.new()
		hand.position = Vector3(s * 2.7, 2.6, -1.0)
		rig.add_child(hand)
		var hp_: Node3D = Props.group(hand, "P", Vector3.ZERO)
		MoonKit.obox(hp_, Vector3.ZERO, Vector3(0.95, 0.42, 1.05), "ring_slab", Vector3(8, 0, 0))
		for k: int in 4:
			MoonKit.strut(hp_, Vector3(-0.36 + k * 0.24, 0, -0.5), Vector3(-0.42 + k * 0.28, -0.12, -1.1), 0.21, "ring_slab")
			MoonKit.strut(hp_, Vector3(-0.42 + k * 0.28, -0.12, -1.1), Vector3(-0.4 + k * 0.27, -0.55, -1.42), 0.17, "ring_slab_dark")
		MoonKit.strut(hp_, Vector3(-s * 0.45, -0.05, 0.1), Vector3(-s * 0.85, -0.35, -0.35), 0.22, "ring_slab")
		MoonKit.obox(hp_, Vector3(0, 0.22, 0.05), Vector3(0.12, 0.05, 0.8), "glow_violet", Vector3(8, 0, 0))
		MoonKit.cyl(hp_, Vector3(0, 0.02, 0.6), 0.42, 0.14, "gold", Vector3(90, 0, 0))
		Props.bake(hp_)
		_hands.append(hand)
	for i: int in STONES:
		var o: MeshInstance3D = MeshInstance3D.new()
		o.mesh = MoonGround.rock_mesh([11, 23, 37, 58][i % 4], true)
		o.material_override = rock
		o.scale = Vector3.ONE * (1.25 + 0.3 * (i % 3))
		rig.add_child(o)
		_orbit.append(o)
	var skirt: Node3D = Props.group(_trunk, "Skirt", Vector3(0, -2.0, 0))
	for i: int in 12:
		var a: float = i * 2.4
		MoonKit.obox(skirt, Vector3(cos(a) * 0.5, -0.1 - (i % 4) * 0.14, sin(a) * 0.5) * (1.0 - i * 0.04), Vector3.ONE * (0.32 - i * 0.012), "ring_slab" if i % 2 else "ring_slab_dark", Vector3(i * 31.0, i * 47.0, 0))
	Props.bake(skirt)
	_box(&"torso", Vector3(2.3, 3.4, 2.0), Vector3(0, 0.1, 0.1), _trunk)
	_box(&"growth", Vector3(1.0, 1.4, 0.5), Vector3(0, 0.3, -1.0), _trunk)
	_box(&"head", Vector3(1.3, 1.3, 1.1), Vector3(0, 0.1, 0), _head)


func _on_spawned() -> void:
	super._on_spawned()
	stones = STONES
	_gather = -1.0
	_open = 0.0
	_rise = 0.0
	_hand_at = [Vector3.INF, Vector3.INF]
	collision_mask = LAYER_WORLD
	_fx(&"m_roar", ["king_roar"])


## What gets through his stones (pure): all of it once they are thrown, double while the tide runs.
static func guard(stones_up: int, tide: bool) -> float:
	return 2.0 if tide else lerpf(1.0, 0.3, clampf(stones_up / float(STONES), 0.0, 1.0))


func damage_taken_mult() -> float:
	return guard(stones, bstate == B.ACTIVE and move_id == "tide")


func take_damage(amount: float, limb: StringName, weapon_id: StringName, by_player: int, kind: StringName = &"bullet", armor_piercing: bool = false) -> bool:
	if String(weapon_id).begins_with("suncatcher") and not puppet:
		amount /= minf(1.0, damage_taken_mult())   # light does not care about stones
	return super.take_damage(amount, limb, weapon_id, by_player, kind, armor_piercing)


func _fx(what: StringName, a: Array) -> void:
	super._fx(what, a)
	match what:
		&"m_stones":
			stones = int(a[0])
		&"m_hand":
			_hand_at[int(a[0])] = a[1] as Vector3
			_slam = int(a[0])


func _hunt(delta: float) -> void:
	if stones <= 0:
		if _gather < 0.0:
			_gather = float(mc.get("gather_s", 11.0))
		_gather -= delta
		if _gather < 0.0:
			_tell(&"m_stones", [STONES])
			AudioDirector.play_3d("ring_wrong", global_position, 0.0)
	if target == null:
		stand(delta, false)
		return
	var d: float = dist_to(target)
	if cd_ready("tide") and d < float(_mv("tide").get("reach", 26.0)) and hp_fraction() < 0.85:
		_begin("tide")
		_tell(&"m_roar", ["king_roar"])
	elif cd_ready("hand") and d < float(_mv("hand").get("reach", 20.0)):
		_begin("hand")
	elif cd_ready("stones") and stones > 0:
		_begin("stones")
	elif d > 7.0:
		walk_to(target.global_position, delta)
	else:
		stand(delta)


func _strike() -> void:
	var m: Dictionary = _mv(move_id)
	match move_id:
		"tide":
			_act_now("tide")
			_tell(&"m_lift", [global_position, float(m.get("reach", 26.0)), float(m.get("lift", 6.5)), float(m.get("draw", 5.0)), float(m.get("seconds", 3.4)) * 0.75])
		"hand":
			_slam = 1 - _slam
			_act_now("hand")
			_to = ground_at(target.global_position if target != null else _to)
			_tell(&"m_mark", [_to, float(m.get("radius", 3.4)), float(m.get("fall_s", 1.0))])
			_tell(&"m_hand", [_slam, _to])
		"stones":
			_act_now("stones")


func _act(delta: float) -> void:
	var m: Dictionary = _mv(move_id)
	stand(delta)
	match move_id:
		"tide":
			if _bt >= float(m.get("seconds", 3.4)):
				_hurt_round(global_position, 5.0, float(m.get("damage", 45)), 12.0)
				_tell(&"m_wave", [ground_at(global_position), 20.0, 14.0])
				_tell(&"m_boom", [ground_at(global_position), 0.9])
				_rest("tide")
		"hand":
			if _bt >= float(m.get("fall_s", 1.0)):
				_hurt_round(_to, float(m.get("radius", 3.4)), float(m.get("damage", 60)), 8.0)
				_tell(&"m_boom", [_to, 0.6])
				_rest("hand")
				var which: int = _slam
				_later(0.5, func() -> void: _tell(&"m_hand", [which, Vector3.INF]))
		"stones":
			_tick_t -= delta
			if _tick_t <= 0.0:
				var ps: Array[Player] = alive_players()
				if stones <= 0 or ps.is_empty():
					_rest("stones")
					return
				_tick_t = float(m.get("gap_s", 0.42))
				var p: Player = ps[stones % ps.size()]
				var fly: float = float(m.get("fly_s", 1.1))
				var at: Vector3 = ground_at(p.global_position + Vector3(p.velocity.x, 0, p.velocity.z) * fly * (0.7 if stones % 2 else 0.0))
				_tell(&"m_mark", [at, float(m.get("radius", 2.8)), fly])
				_tell(&"m_rock", [_orbit[stones - 1].global_position, at, fly, 0.8])
				_tell(&"m_stones", [stones - 1])
				_later(fly, func() -> void:
					if is_active():
						_hurt_round(at, float(m.get("radius", 2.8)), float(m.get("damage", 40)), 6.0))


func _update_audio(delta: float) -> void:
	_hum_t -= delta
	if _hum_t <= 0.0:
		_hum_t = randf_range(5.0, 8.0)
		sfx("king_roar", -9.0, 0.8)


func _animate_rig(delta: float) -> void:
	var tide: bool = move_id == "tide" and (bstate == B.TELEGRAPH or bstate == B.ACTIVE)
	var dead: float = clampf(_state_t / 2.2, 0.0, 1.0) if state == State.DEAD else 0.0
	_rise = minf(1.0, _rise + delta / 1.8)
	_turn += delta * (0.9 + (2.4 if tide else 0.0))
	_open = move_toward(_open, 1.0 if tide else 0.0, delta * 1.6)
	rig.position.y = lerpf(-4.5, 0.0, smoothstep(0.0, 1.0, _rise)) + 0.22 * sin(_turn * 1.3) + _open * 0.8 - dead * 2.2
	_trunk.rotation.z = 0.05 * sin(_turn * 0.9) + dead * 0.7
	_trunk.rotation.x = lerpf(_trunk.rotation.x, 0.22 if tide else (-0.2 if bstate == B.TELEGRAPH else 0.0), 1.0 - exp(-delta * 5.0))
	_head.rotation.x = lerpf(_head.rotation.x, 0.4 if _roar_t > 0.0 else -0.08, 1.0 - exp(-delta * 6.0))
	_heart.rotate_y(delta * 1.4)
	_heart.scale = Vector3.ONE * (1.35 + 0.5 * _open + 0.07 * sin(_turn * 6.0)) * (1.0 - dead * 0.8)
	_heart_light.light_energy = lerpf(_heart_light.light_energy, 0.0 if dead > 0.0 else (22.0 if tide else (12.0 if stones <= 0 else 7.0)), 1.0 - exp(-delta * 5.0))
	for i: int in 2:
		var s: float = -1.0 if i == 0 else 1.0
		var want: Vector3 = Vector3(s * (2.7 + 0.7 * _open), 2.6 + 0.25 * sin(_turn * 1.7 + i * 2.0) + 1.3 * _open, -1.0)
		var fast: float = 5.0
		if _hand_at[i].is_finite() and dead <= 0.0:
			var fall: float = float(_mv("hand").get("fall_s", 1.0))
			var up: bool = bstate == B.ACTIVE and _pip < fall * 0.72
			want = rig.global_transform.affine_inverse() * (_hand_at[i] + Vector3.UP * (6.5 if up else 0.5))
			fast = 9.0 if up else 22.0
		_hands[i].position = _hands[i].position.lerp(want, 1.0 - exp(-delta * fast))
		_hands[i].rotation = Vector3(0.9 * _open - dead, 0, s * -0.12)
	for i: int in STONES:
		var o: Node3D = _orbit[i]
		var a: float = _turn + TAU * i / STONES
		o.visible = i < stones and dead < 0.5
		o.position = Vector3(cos(a) * 3.6, 2.3 + 0.9 * sin(a * 2.0 + i), sin(a) * 3.6)
		o.rotation += Vector3(0.6, 0.9, 0.2) * delta
