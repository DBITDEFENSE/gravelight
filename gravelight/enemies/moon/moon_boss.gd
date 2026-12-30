class_name MoonBoss
extends HomageBoss
## T-625 (the owner, 30 December: "custom bosses ... to the moon map"): what the Moon's three have in common. They are
## bodies of their own (rigid parts of MoonKit on nodes this class moves), the framework's human one is hidden; the
## moves run on HomageBoss's clock (telegraph, act, recover); whatever a player must see coming is announced to every
## machine with _tell() and drawn by _fx() (a client's puppet gets it as a zombie event). Numbers: bosses/moon.json.
##
##   FirstMan   DER ERSTE MANN    the pilot of Wiederkehr 1, too big for his suit, with a fin for a cleaver
##   Weaver     DIE WEBERIN       eight legs, a back full of crystal
##   TideKing   DER GEZEITENKÖNIG what the Ring of Nine calls: no feet, nine horns, two hands that need no arms

const RED := Color(1.0, 0.16, 0.07)

static var _boulder: ArrayMesh

var mc: Dictionary = {}
var rig: Node3D
var _boxes: Array[Hitbox] = []
var _aim: Vector3 = Vector3.FORWARD
var _to: Vector3 = Vector3.ZERO
var _from: Vector3 = Vector3.ZERO
var _last: Vector3 = Vector3.INF
var _stride: float = 0.0
var _pace: float = 0.0
var _tick_t: float = 0.0
var _count: int = 0
var _roar_t: float = 0.0
var _pip: float = 0.0


## The stone they throw (built once).
static func boulder() -> ArrayMesh:
	if _boulder == null:
		_boulder = MoonGround.rock_mesh(11, true)
	return _boulder


static func block(key: String) -> Dictionary:
	return GLData.load_json("res://data/gravelight/bosses/moon.json").get(key, {})


func _ready() -> void:
	super._ready()
	mc = block(boss_key)
	bcfg = mc
	if fx != null:
		fx.dread_id = StringName(boss_key)
		for k: Variant in (mc.get("dread", {}) as Dictionary).keys():
			fx.cfg[k] = mc["dread"][k]
	rig = Node3D.new()
	rig.name = "MoonRig"
	_pivot.add_child(rig)
	_build_rig()


## Subclasses: the body under `rig`, and its hit boxes (_box).
func _build_rig() -> void:
	pass


## Subclasses: the body as it moves (every machine).
func _animate_rig(_delta: float) -> void:
	pass


func _box(limb: StringName, box_size: Vector3, at: Vector3, on: Node3D = null) -> Hitbox:
	var hb: Hitbox = Hitbox.new()
	hb.setup(self, limb, box_size)
	hb.collision_layer = 0
	hb.position = at
	(on if on != null else rig).add_child(hb)
	_boxes.append(hb)
	return hb


func modelled() -> bool:
	return false


func _on_spawned() -> void:
	enemy_id = StringName(boss_key)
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
	cap.radius = float(mc.get("body_r", 0.5))
	cap.height = float(mc.get("body_h", 1.9))
	_collision.shape = cap
	_collision.position = Vector3(0, cap.height * 0.5, 0)
	collision_mask = LAYER_WORLD | LAYER_DOOR
	_look.active = false
	_pivot.scale = Vector3.ONE
	_last = Vector3.INF
	_count = 0
	BossFx.burst("dust", global_position + Vector3.UP * 0.3, get_tree(), 3.0, 2.4)


func _mv(id: String) -> Dictionary:
	return mc.get(id, {})


static func _flat(v: Vector3) -> Vector3:
	var f: Vector3 = Vector3(v.x, 0, v.z)
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


static func in_arc(from: Vector3, dir: Vector3, p: Vector3, reach: float, half_deg: float) -> bool:
	var d: Vector3 = Vector3(p.x - from.x, 0, p.z - from.z)
	return d.length() <= reach and (d.length() < 0.7 or d.normalized().dot(dir) >= cos(deg_to_rad(half_deg)))


static func on_ground(p: Player) -> bool:
	return p.is_on_floor() or (MoonGround._built and p.global_position.y - MoonGround.at(p.global_position) < 0.55)


static func ground_at(p: Vector3) -> Vector3:
	return Vector3(p.x, maxf(MoonGround.at(p, p.y), p.y - 6.0), p.z)


# ---------------------------------------------------------------- what everybody sees

## Host: draws it here and has every client draw it on its puppet.
func _tell(what: StringName, args: Array = []) -> void:
	_fx(what, args)
	if Net.session != null and Net.replicating():
		Net.session.zombie_event(self, &"fx", [what] + args)


func puppet_fx(what: StringName, args: Array) -> void:
	if String(what).begins_with("m_"):
		_fx(what, args)
	else:
		super.puppet_fx(what, args)


## m_move a move begins (its pose), m_mark a ring on the ground, m_rock a stone in the air, m_wave a wave along the
## ground, m_lift everybody within reach off his feet, m_boom, m_roar. Subclasses add their own.
func _fx(what: StringName, a: Array) -> void:
	match what:
		&"m_move":
			move_id = str(a[0])
			_pip = 0.0
			if puppet:
				bstate = int(a[1]) as B
				_bt = 0.0
		&"m_mark":
			mark(a[0] as Vector3, float(a[1]), float(a[2]), get_parent(), a[3] as Color if a.size() > 3 else RED)
		&"m_rock":
			var r: MoonRock = MoonRock.new()
			r.from = a[0]
			r.to = a[1]
			r.seconds = float(a[2])
			r.size = float(a[3])
			r.paint = str(a[4]) if a.size() > 4 else "rock"
			get_parent().add_child(r)
		&"m_wave":
			wave(a[0] as Vector3, float(a[1]), float(a[2]))
		&"m_lift":
			for p: Player in alive_players():
				if (p.is_local or p.is_bot) and p.global_position.distance_to(a[0]) <= float(a[1]):
					var pull: Vector3 = _flat((a[0] as Vector3) - p.global_position) * float(a[3])
					p.external_push(Vector3(pull.x, float(a[2]), pull.z), float(a[4]), &"pull")
		&"m_boom":
			BossFx.burst("dust", (a[0] as Vector3) + Vector3.UP * 0.2, get_tree(), 3.0, 2.0)
			BossFx.burst("chips", (a[0] as Vector3) + Vector3.UP * 0.3, get_tree(), 1.6, 1.4)
			AudioDirector.play_3d("boss_stomp", a[0], 6.0, 0.08)
			if fx != null:
				fx.shake_all(a[0], float(a[1]), 26.0)
		&"m_roar":
			_roar_t = 1.2
			AudioDirector.play_3d(str(a[0]), global_position + Vector3.UP * 2.0, 4.0, 0.05)


## A ring on the ground that fills: what lands there lands when it is full.
static func mark(at: Vector3, r: float, seconds: float, host: Node, c: Color = RED) -> void:
	if host == null or not host.is_inside_tree():
		return
	var g: Node3D = Node3D.new()
	g.name = "BossMark"
	host.add_child(g)
	var up: Vector3 = MoonGround.normal(at.x, at.z) if MoonGround._built and absf(MoonGround.at(at) - at.y) < 0.6 else Vector3.UP
	g.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), at + up * 0.09)
	for i: int in 2:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(c.r, c.g, c.b, 1.0 if i == 0 else 0.32)
		if i == 0:
			var t: TorusMesh = TorusMesh.new()
			t.inner_radius = r - 0.09
			t.outer_radius = r + 0.09
			t.rings = 48
			t.ring_segments = 6
			mi.mesh = t
		else:
			var cm: CylinderMesh = CylinderMesh.new()
			cm.top_radius = r * 0.97
			cm.bottom_radius = r * 0.97
			cm.height = 0.02
			cm.radial_segments = 40
			mi.mesh = cm
			mi.scale = Vector3(0.05, 1, 0.05)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(mi)
		if i == 1:
			mi.create_tween().tween_property(mi, "scale", Vector3.ONE, seconds)
	g.get_tree().create_timer(seconds + 0.06, false).timeout.connect(g.queue_free)


## A ring of light that runs out along the ground.
func wave(at: Vector3, reach: float, speed_mps: float) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var t: TorusMesh = TorusMesh.new()
	t.inner_radius = 0.93
	t.outer_radius = 1.0
	t.rings = 56
	t.ring_segments = 6
	mi.mesh = t
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.5, 0.2, 0.9)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(mi)
	mi.global_position = at + Vector3.UP * 0.25
	mi.scale = Vector3(0.3, 5.0, 0.3)
	var tw: Tween = mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3(reach, 5.0, reach), reach / speed_mps)
	tw.tween_property(m, "albedo_color:a", 0.0, reach / speed_mps).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


# ---------------------------------------------------------------- moves

func _begin(id: String) -> void:
	_aim = _flat(target.global_position - global_position) if target != null else -global_basis.z
	_to = target.global_position if target != null else global_position
	set_cd(id, float(_mv(id).get("cooldown", 6.0)))
	var t: float = tele_len(float(_mv(id).get("telegraph", 0.7)))
	if fx != null:
		fx.tele(RED, 4.5, t)
	_tell(&"m_move", [id, int(B.TELEGRAPH)])
	_go(B.TELEGRAPH, id)


func _act_now(id: String) -> void:
	_tell(&"m_move", [id, int(B.ACTIVE)])
	_tick_t = 0.0
	_count = 0
	_go(B.ACTIVE, id)


func _rest(id: String) -> void:
	_tell(&"m_move", [id, int(B.RECOVER)])
	_go(B.RECOVER, id)


func _tick(delta: float) -> void:
	if global_position.y < -60.0:
		_vanish()
		return
	match bstate:
		B.ARRIVE:
			stand(delta)
			if _bt > float(mc.get("arrive_s", 1.6)):
				_go(B.MOVE)
		B.MOVE:
			_hunt(delta)
		B.TELEGRAPH:
			stand(delta, false)
			var tele: float = tele_len(float(_mv(move_id).get("telegraph", 0.7)))
			if target != null and _bt < tele * 0.65:
				_aim = _flat(target.global_position - global_position)
				_to = target.global_position
			_face(global_position + _aim)
			if _bt >= tele:
				_strike()
		B.ACTIVE:
			_act(delta)
		B.RECOVER, B.STAGGER:
			stand(delta, false)
			if _bt >= float(_mv(move_id).get("recover", 0.8)):
				_go(B.MOVE)


func _hunt(_delta: float) -> void:
	pass


func _strike() -> void:
	pass


func _act(_delta: float) -> void:
	pass


## Hurts everybody within `r` of `at` (host); how many were.
func _hurt_round(at: Vector3, r: float, damage: float, knock: float = 0.0, ground_only: bool = false) -> int:
	var n: int = 0
	for p: Player in alive_players():
		var d: Vector3 = p.global_position - at
		if Vector2(d.x, d.z).length() > r or absf(d.y) > 3.4 or (ground_only and not on_ground(p)):
			continue
		hit_player(p, damage)
		n += 1
		if knock > 0.0:
			p.apply_knockback(_flat(d) * knock)
	return n


## `what` in `seconds`, if this boss is still there then.
func _later(seconds: float, what: Callable) -> void:
	get_tree().create_timer(seconds, false).timeout.connect(func() -> void:
		if is_inside_tree() and state != State.INACTIVE:
			what.call())


func _process(delta: float) -> void:
	if state == State.INACTIVE:
		return
	if puppet:
		_bt += delta
	_pip += delta
	_roar_t = maxf(0.0, _roar_t - delta)
	if not _last.is_finite() or _last.distance_squared_to(global_position) > 25.0:
		_last = global_position
	var step: Vector3 = global_position - _last
	step.y = 0.0
	_last = global_position
	_pace = lerpf(_pace, step.length() / maxf(delta, 0.001), 1.0 - exp(-delta * 9.0))
	_stride += _pace * delta
	_animate_rig(delta)


func _footstep(_left: bool) -> void:
	pass


func _play_flinch(_limb: StringName, _side: String) -> void:
	pass


func _update_senses(_delta: float) -> void:
	pass


func _update_audio(delta: float) -> void:
	_hum_t -= delta
	if _hum_t <= 0.0:
		_hum_t = randf_range(3.0, 5.5)
		sfx("boss_breath", 2.0, float(mc.get("breath_pitch", 0.7)))


func _start_authored_death() -> void:
	_tell(&"m_boom", [global_position, 1.0])
	BossFx.burst("motes", global_position + Vector3.UP * 1.5, get_tree(), 4.0, 2.4)


# ---------------------------------------------------------------- a stone in the air

class MoonRock:
	extends Node3D
	var from: Vector3
	var to: Vector3
	var seconds: float = 1.2
	var size: float = 0.8
	var paint: String = "rock"
	var _t: float = 0.0
	var _mi: MeshInstance3D

	func _ready() -> void:
		_mi = MeshInstance3D.new()
		if paint == "rock":
			_mi.mesh = MoonBoss.boulder()
			_mi.material_override = MoonKit.mat("boulder")
			_mi.scale = Vector3.ONE * size * 2.0
		else:
			var cm: CylinderMesh = CylinderMesh.new()
			cm.top_radius = 0.0
			cm.bottom_radius = 0.16 * size
			cm.height = 1.3 * size
			cm.radial_segments = 6
			_mi.mesh = cm
			_mi.material_override = MoonKit.mat(paint)
		add_child(_mi)
		global_position = from

	func _process(delta: float) -> void:
		_t += delta
		var k: float = clampf(_t / maxf(0.1, seconds), 0.0, 1.0)
		var high: float = 1.2 + from.distance_to(to) * 0.16
		var p: Vector3 = from.lerp(to, k) + Vector3.UP * high * 4.0 * k * (1.0 - k)
		if paint == "rock":
			_mi.rotate_x(delta * 5.0)
			_mi.rotate_y(delta * 2.3)
		elif p.distance_squared_to(global_position) > 0.0001:
			var d: Vector3 = (p - global_position).normalized()
			_mi.basis = Basis(Quaternion(Vector3.UP, d)) if absf(d.y) < 0.999 else Basis.IDENTITY
		global_position = p
		if k >= 1.0:
			BossFx.burst("dust" if paint == "rock" else "motes", to + Vector3.UP * 0.2, get_tree(), 1.6, 1.4)
			AudioDirector.play_3d("boss_stomp" if paint == "rock" else "sickle_ring", to, 0.0 if paint == "rock" else -6.0, 0.12)
			queue_free()
