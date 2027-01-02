class_name HoundBoss
extends HomageBoss
## DER HOELLENHUND: a burnt hound as big as a horse with three heads (DogRig "hound"). Every attack is announced and
## has a way out:
##   bite    close in front: the heads draw back (0.45 s), then all three snap.
##   pounce  6 to 17 m off: it sinks, a red ring marks the place, it lands there: be out of the ring.
##   breath  the three heads light up (0.9 s) and burn a wide cone for 1.6 s, sweeping after you: run round it.
##   howl    at two thirds and one third of its health it stands and howls the pack up: hits then count double.
## Numbers: data/gravelight/bosses/hound.json. The framework's human body is hidden.

const BIG: float = 2.55
const FIRE: Color = Color(1.0, 0.42, 0.1)

var rig: DogRig
var hc: Dictionary = {}
var howls: int = 0
var _boxes: Array[Hitbox] = []
var _aim: Vector3 = Vector3.FORWARD
var _from: Vector3 = Vector3.ZERO
var _to: Vector3 = Vector3.ZERO
var _tick_t: float = 0.0
var _glow: OmniLight3D
var _flames: Array[GPUParticles3D] = []
var _last: Vector3 = Vector3.INF
var _yaw: float = 0.0


static func block() -> Dictionary:
	return GLData.load_json("res://data/gravelight/bosses/hound.json")


func _init() -> void:
	boss_key = "hoellenhund"


func _ready() -> void:
	super._ready()
	hc = block()
	bcfg = hc
	if fx != null:
		fx.dread_id = &"hoellenhund"
		for k: Variant in (hc.get("dread", {}) as Dictionary).keys():
			fx.cfg[k] = hc["dread"][k]
	rig = DogRig.new("hound")
	rig.scale = Vector3.ONE * BIG
	_pivot.add_child(rig)
	rig.paw.connect(func(_l: int, at: Vector3) -> void:
		if is_active() and fx != null:
			fx.stomp(at))
	var b: Array = [[&"torso", Vector3(0.8, 0.95, 1.0), Vector3(0, 1.2, -0.35)], [&"torso", Vector3(0.7, 0.85, 1.0), Vector3(0, 1.3, 0.6)], [&"legs", Vector3(0.75, 0.8, 1.6), Vector3(0, 0.4, 0.05)]]
	for h: int in 3:
		var p: Vector3 = DogMesh.head_xf("hound", h) * DogMesh.head_point("hound", 0.08, 0.0, 0.0) * BIG
		b.append([&"head", Vector3(0.45, 0.45, 0.62), p])
	for r: Array in b:
		var hb: Hitbox = Hitbox.new()
		hb.setup(self, r[0], r[1])
		hb.collision_layer = 0
		hb.position = r[2]
		_pivot.add_child(hb)
		_boxes.append(hb)
	_glow = OmniLight3D.new()
	_glow.light_color = FIRE
	_glow.omni_range = 7.0
	_glow.light_energy = 4.0
	_glow.position = Vector3(0, 1.5, -0.6)
	_glow.set_meta("no_dim", true)
	_pivot.add_child(_glow)
	for h: int in 3:
		var e: GPUParticles3D = BossFx.emitter("embers", _pivot, DogMesh.head_xf("hound", h) * DogMesh.head_point("hound", 0.2, 0.0, -0.03) * BIG, 1.6)
		_flames.append(e)


func modelled() -> bool:
	return false


func _on_spawned() -> void:
	enemy_id = &"hoellenhund"
	_skel.hide()
	_skel.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	for g: MeshInstance3D in _gear:
		g.hide()
	for hb: Hitbox in _hitboxes:
		hb.collision_layer = 0
	_hitboxes.assign(_boxes)
	for hb: Hitbox in _hitboxes:
		hb.collision_layer = Hitbox.LAYER_HITBOX
	_marke_layers(false)
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.48
	cap.height = 1.7
	_collision.shape = cap
	_collision.position = Vector3(0, 0.85, 0)
	collision_mask = LAYER_WORLD | LAYER_DOOR
	_look.active = false
	_pivot.scale = Vector3.ONE
	rig.collapse = 0.0
	howls = 0
	_fire(false)
	BossFx.burst("embers", global_position + Vector3.UP, get_tree(), 3.0, 2.0)
	sfx("horse_boss_scream", 4.0, 0.62)


func _fire(on: bool) -> void:
	for e: GPUParticles3D in _flames:
		e.emitting = on


func damage_taken_mult() -> float:
	return 2.0 if bstate == B.ACTIVE and move_id == "howl" else 1.0


func _mv(id: String) -> Dictionary:
	return hc.get(id, {})


static func _flat(v: Vector3) -> Vector3:
	var f: Vector3 = Vector3(v.x, 0, v.z)
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


## The howls due by a health fraction (pure).
static func howls_due(frac: float) -> int:
	return (1 if frac <= 0.667 else 0) + (1 if frac <= 0.334 else 0)


static func in_cone(from: Vector3, dir: Vector3, p: Vector3, reach: float, half_deg: float) -> bool:
	var d: Vector3 = Vector3(p.x - from.x, 0, p.z - from.z)
	return d.length() <= reach and (d.length() < 0.6 or d.normalized().dot(dir) >= cos(deg_to_rad(half_deg)))


func _tick(delta: float) -> void:
	if global_position.y < -40.0:
		_vanish()
		return
	match bstate:
		B.ARRIVE:
			stand(delta)
			if _bt > 1.3:
				_go(B.MOVE)
		B.MOVE:
			_hunt(delta)
		B.TELEGRAPH:
			stand(delta, false)
			var tele: float = tele_len(float(_mv(move_id).get("telegraph", 0.6)))
			if target != null and _bt < tele * 0.7:
				_aim = _flat(target.global_position - global_position)
				if move_id == "pounce":
					_to = target.global_position
			_face(global_position + _aim)
			if _bt >= tele:
				_strike()
		B.ACTIVE:
			_act(delta)
		B.RECOVER, B.STAGGER:
			stand(delta, false)
			if _bt >= float(_mv(move_id).get("recover", 0.7)):
				_go(B.MOVE)


func _hunt(delta: float) -> void:
	if target == null:
		stand(delta, false)
		return
	if howls < howls_due(hp_fraction()):
		howls += 1
		_begin("howl")
		return
	var d: float = dist_to(target)
	var po: Dictionary = _mv("pounce")
	if d <= float(_mv("bite").get("range", 2.9)) and cd_ready("bite"):
		_begin("bite")
	elif cd_ready("breath") and d <= float(_mv("breath").get("range", 9.0)) * 0.85 and has_los(target):
		_begin("breath")
	elif cd_ready("pounce") and d >= float(po.get("min_range", 6.0)) and d <= float(po.get("max_range", 17.0)) and has_los(target) and absf(target.global_position.y - global_position.y) < 1.5:
		_begin("pounce")
	elif d > 2.0:
		walk_to(target.global_position, delta)
	else:
		stand(delta)


func _begin(id: String) -> void:
	_aim = _flat(target.global_position - global_position) if target != null else -global_basis.z
	_to = target.global_position if target != null else global_position
	set_cd(id, float(_mv(id).get("cooldown", 6.0)))
	var t: float = tele_len(float(_mv(id).get("telegraph", 0.6)))
	if fx != null:
		fx.tele(Color(1.0, 0.2, 0.08), 4.5, t)
	if id == "howl":
		sfx("amb_dog_bark", 10.0, 0.45)
		sfx("horse_boss_scream", 6.0, 0.55)
	elif id == "breath":
		sfx("boss_breath", 6.0, 0.7)
	else:
		sfx("dog_snarl", 6.0, 0.5)
	_go(B.TELEGRAPH, id)


func _strike() -> void:
	var m: Dictionary = _mv(move_id)
	match move_id:
		"bite":
			for p: Player in alive_players():
				if in_cone(global_position, _aim, p.global_position, float(m.get("range", 2.9)) + 0.6, 65.0) and absf(p.global_position.y - global_position.y) < 2.2:
					hit_player(p, float(m.get("damage", 45)))
					p.apply_knockback(_aim * 6.0)
			sfx("boss_hit_flesh", 2.0, 0.8)
			_go(B.RECOVER, "bite")
		"pounce":
			_from = global_position
			if director != null:
				_to = (director as ZombieDirector)._snap(_to)
			collision_mask = 0
			_go(B.ACTIVE, "pounce")
		"breath":
			_tick_t = 0.0
			_fire(true)
			sfx("boss_roar_low", 6.0, 1.3)
			_go(B.ACTIVE, "breath")
		"howl":
			if director != null and director.has_method("send_dogs"):
				director.call("send_dogs", int(m.get("dogs", 3)) + maxi(0, RoundManager.players - 1), true)
			_go(B.ACTIVE, "howl")


func _act(delta: float) -> void:
	var m: Dictionary = _mv(move_id)
	match move_id:
		"pounce":
			var k: float = clampf(_bt / float(m.get("air_s", 0.75)), 0.0, 1.0)
			global_position = _from.lerp(_to, k) + Vector3.UP * (2.6 * 4.0 * k * (1.0 - k))
			if k >= 1.0:
				collision_mask = LAYER_WORLD | LAYER_DOOR
				var r: float = float(m.get("radius", 3.4))
				for p: Player in alive_players():
					if Vector2(p.global_position.x - _to.x, p.global_position.z - _to.z).length() <= r and absf(p.global_position.y - _to.y) < 2.0:
						hit_player(p, float(m.get("damage", 55)))
						p.apply_status(&"knockdown", 0.9)
				BossFx.burst("dust", _to + Vector3.UP * 0.1, get_tree(), 3.0, 1.8)
				BossFx.burst("embers", _to + Vector3.UP * 0.3, get_tree(), 2.0, 1.4)
				sfx("boss_stomp", 8.0, 0.7)
				if fx != null:
					fx.shake_all(_to, 0.7, 22.0)
				_go(B.RECOVER, "pounce")
		"breath":
			stand(delta, false)
			if target != null:
				_aim = _flat(_aim.slerp(_flat(target.global_position - global_position), clampf(delta * float(m.get("turn", 1.1)), 0.0, 1.0)))
			_face(global_position + _aim)
			_tick_t -= delta
			if _tick_t <= 0.0:
				_tick_t = 0.25
				for p: Player in alive_players():
					if in_cone(global_position, _aim, p.global_position, float(m.get("range", 9.0)), float(m.get("half_deg", 34.0))) and absf(p.global_position.y - global_position.y) < 2.5 and has_los(p):
						hit_player(p, float(m.get("damage", 9)))
				for h: int in 3:
					var d: Vector3 = _aim.rotated(Vector3.UP, (float(h) - 1.0) * 0.42)
					for s: int in 3:
						BossFx.burst("embers", rig.muzzle(h) + d * (1.0 + 2.6 * float(s)) - Vector3.UP * 0.3 * float(s), get_tree(), 1.6 + 0.6 * float(s), 0.5)
			if _bt >= float(m.get("seconds", 1.6)):
				_fire(false)
				_go(B.RECOVER, "breath")
		_:
			stand(delta, false)
			if _bt >= float(m.get("seconds", 2.4)):
				_go(B.MOVE)


func _process(delta: float) -> void:
	if state == State.INACTIVE:
		return
	if not _last.is_finite() or _last.distance_squared_to(global_position) > 25.0:
		_last = global_position
		_yaw = rotation.y
	var step: Vector3 = global_position - _last
	step.y = 0.0
	_last = global_position
	var air: bool = bstate == B.ACTIVE and move_id == "pounce"
	var tele: bool = bstate == B.TELEGRAPH
	rig.speed = lerpf(rig.speed, step.length() / maxf(delta, 0.001) / BIG if not air else 0.0, 1.0 - exp(-delta * 10.0))
	rig.turn = clampf(wrapf(_yaw - rotation.y, -PI, PI) / maxf(delta, 0.001) * 0.5, -1.0, 1.0)
	_yaw = rotation.y
	rig.crouch = move_toward(rig.crouch, 1.0 if tele and move_id == "pounce" else 0.0, delta * 4.0)
	rig.leap = move_toward(rig.leap, 1.0 if air else 0.0, delta * 6.0)
	rig.bite = move_toward(rig.bite, 1.0 if (bstate == B.ACTIVE and move_id == "breath") or (tele and move_id != "howl") or (bstate == B.RECOVER and move_id == "bite" and _bt < 0.12) else 0.0, delta * 5.0)
	rig.howl = move_toward(rig.howl, 1.0 if move_id == "howl" and (tele or bstate == B.ACTIVE) else 0.0, delta * 3.0)
	if state == State.DEAD:
		rig.collapse = minf(1.0, _state_t / 0.9)
		rig.speed = 0.0
		_glow.light_energy = move_toward(_glow.light_energy, 0.0, delta * 1.2)
	else:
		_glow.light_energy = lerpf(_glow.light_energy, 9.0 if tele or (bstate == B.ACTIVE and move_id == "breath") else 4.0 + 0.7 * sin(_clock * 9.0), 1.0 - exp(-delta * 6.0))
	rig.tick(delta)


func _footstep(_left: bool) -> void:
	pass


func _play_flinch(_limb: StringName, _side: String) -> void:
	pass


func _update_senses(_delta: float) -> void:
	pass


func _update_audio(delta: float) -> void:
	_hum_t -= delta
	if _hum_t <= 0.0:
		_hum_t = randf_range(2.2, 4.0)
		sfx("dog_snarl", 3.0, randf_range(0.42, 0.52))


func _start_authored_death() -> void:
	_fire(false)
	sfx("horse_boss_scream", 4.0, 0.5)
	BossFx.burst("embers", global_position + Vector3.UP, get_tree(), 3.5, 2.5)
