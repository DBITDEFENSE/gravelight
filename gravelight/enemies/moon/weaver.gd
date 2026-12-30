class_name Weaver
extends MoonBoss
## T-625: DIE WEBERIN. She was in the Rille before the roof fell in. A body of black rock slung between eight legs that
## find their own footing, a back grown over with violet crystal, a cluster of eyes.
##   stab    close: the two front legs go up (0.55 s) and come down where you stood.
##   leap    6 to 20 m off: she sinks, a ring marks the place, she lands on it.
##   sow     her back lights up; crystals go up and come down round everybody, stick, and burst a second and a half later.
##   brood   at two thirds and at one third of her health she calls what she has kept in the walls.
## The crystal on her back (growth) takes double, and she has to turn round to hide it.

const LEGS: int = 8
const HIP_R: float = 0.72
const REACH: float = 3.0
const THIGH: float = 2.0
const SHIN: float = 2.55

var broods: int = 0
var _mid: Node3D
var _legs: Array = []            # {dir, side, row, foot, from, to, t, thigh, shin}
var _eyes: OmniLight3D
var _back: OmniLight3D
var _bob: float = 0.0
var _ride: float = 1.5


func _init() -> void:
	boss_key = "weaver"


func _build_rig() -> void:
	_mid = Node3D.new()
	_mid.position.y = _ride
	rig.add_child(_mid)
	var b: Node3D = Props.group(_mid, "P", Vector3.ZERO)
	MoonKit.ball(b, Vector3(0, 0, -0.35), Vector3(1.35, 0.85, 1.5), "black")
	MoonKit.ball(b, Vector3(0, 0.34, 1.15), Vector3(1.9, 1.5, 2.3), "dark")
	MoonKit.ball(b, Vector3(0, 0.02, -1.1), Vector3(0.95, 0.7, 0.8), "black")
	for i: int in 7:   # plates down the back
		MoonKit.obox(b, Vector3(0, 0.45 + 0.35 * sin(i * 0.5), -0.6 + i * 0.36), Vector3(0.95 - absf(i - 3.0) * 0.1, 0.12, 0.3), "ring_slab", Vector3(-20 + i * 9, 0, 0))
	for i: int in 8:   # eyes
		var a: float = lerpf(-0.95, 0.95, (i % 4) / 3.0)
		MoonKit.ball(b, Vector3(sin(a) * 0.4, 0.1 if i < 4 else 0.24, -1.1 - cos(a) * 0.38), Vector3.ONE * (0.15 if i in [1, 2] else 0.09), "glow_red" if i < 4 else "glow_violet")
	for s: float in [-1.0, 1.0]:   # jaws
		MoonKit.strut(b, Vector3(s * 0.2, -0.14, -1.42), Vector3(s * 0.3, -0.42, -1.72), 0.13, "ring_slab")
		MoonKit.cone(b, Vector3(s * 0.2, -0.56, -1.8), 0.09, 0.42, "chrome", Vector3(-152, 0, s * 16))
	Props.bake(b)
	var c: Node3D = Props.group(_mid, "Crystal", Vector3.ZERO)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 88
	for i: int in 24:
		var a: float = rng.randf_range(0, TAU)
		var r: float = rng.randf_range(0.0, 0.8)
		var out: Vector3 = Vector3(cos(a) * r, 0.0, sin(a) * r * 1.2)
		var h: float = rng.randf_range(0.5, 1.5) * (1.15 - r * 0.6)
		MoonKit.cone(c, Vector3(out.x, 0.86 + 0.24 * (1.0 - r), 1.15 + out.z) + Vector3.UP * h * 0.34 + out * h * 0.3, rng.randf_range(0.1, 0.24), h, "glow_violet" if i % 3 else "violet",
			Vector3(rad_to_deg(out.z) * 0.8, 0, -rad_to_deg(out.x) * 0.8))
	Props.bake(c)
	_eyes = MoonKit.lamp(_mid, "Eyes", Vector3(0, 0.1, -1.9), Color(1.0, 0.25, 0.2), 2.6, 5.5)
	_back = MoonKit.lamp(_mid, "Back", Vector3(0, 1.7, 1.2), Color(0.66, 0.36, 1.0), 3.6, 8.0)
	_eyes.set_meta("no_dim", true)
	_back.set_meta("no_dim", true)
	for i: int in LEGS:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var row: int = i / 2
		var a: float = deg_to_rad([-52.0, -17.0, 20.0, 56.0][row])   # (from straight out: forward to back)
		var th: Node3D = Node3D.new()
		var sh: Node3D = Node3D.new()
		rig.add_child(th)
		rig.add_child(sh)
		var tp: Node3D = Props.group(th, "P", Vector3.ZERO)   # (each lies along its own -Z)
		MoonKit.strut(tp, Vector3.ZERO, Vector3(0, 0, -THIGH), 0.24, "black")
		MoonKit.obox(tp, Vector3(0, 0.1, -THIGH * 0.5), Vector3(0.2, 0.14, THIGH * 0.72), "ring_slab")
		MoonKit.ball(tp, Vector3(0, 0, -THIGH), Vector3.ONE * 0.36, "dark")
		MoonKit.cone(tp, Vector3(0, 0.26, -THIGH), 0.1, 0.42, "glow_violet")
		Props.bake(tp)
		var sp: Node3D = Props.group(sh, "P", Vector3.ZERO)
		MoonKit.strut(sp, Vector3.ZERO, Vector3(0, 0, -SHIN * 0.7), 0.17, "ring_slab")
		MoonKit.cone(sp, Vector3(0, 0, -SHIN * 0.82), 0.1, SHIN * 0.42, "chrome", Vector3(-90, 0, 0))
		for k: int in 3:
			MoonKit.cone(sp, Vector3(0, 0.12, -0.35 - k * 0.42), 0.045, 0.22, "violet", Vector3(-30, 0, 0))
		Props.bake(sp)
		_legs.append({"dir": Vector3(side * cos(a), 0, sin(a)), "side": side, "row": row, "foot": Vector3.INF, "from": Vector3.ZERO, "to": Vector3.ZERO, "t": 1.0, "thigh": th, "shin": sh})
	_box(&"torso", Vector3(1.4, 0.9, 1.6), Vector3(0, 0, -0.3), _mid)
	_box(&"head", Vector3(0.95, 0.75, 0.8), Vector3(0, 0.05, -1.25), _mid)
	_box(&"growth", Vector3(1.9, 1.7, 2.2), Vector3(0, 0.85, 1.25), _mid)


func _on_spawned() -> void:
	super._on_spawned()
	broods = 0
	for l: Dictionary in _legs:
		l["foot"] = Vector3.INF
		l["t"] = 1.0
	_fx(&"m_roar", ["weaver_screech"])


func _fx(what: StringName, a: Array) -> void:
	super._fx(what, a)
	if what == &"m_burst":
		BossFx.burst("motes", (a[0] as Vector3) + Vector3.UP * 0.4, get_tree(), 1.6, 1.4)
		BossFx.burst("sparks", (a[0] as Vector3) + Vector3.UP * 0.4, get_tree(), 1.2, 1.0)
		AudioDirector.play_3d("sickle_ring", a[0], -1.0, 0.2)


## The broods due by a health fraction (pure).
static func broods_due(frac: float) -> int:
	return (1 if frac <= 0.667 else 0) + (1 if frac <= 0.334 else 0)


func _hunt(delta: float) -> void:
	if target == null:
		stand(delta, false)
		return
	if broods < broods_due(hp_fraction()):
		broods += 1
		_begin("brood")
		_tell(&"m_roar", ["weaver_screech"])
		return
	var d: float = dist_to(target)
	var lp: Dictionary = _mv("leap")
	if d <= float(_mv("stab").get("range", 4.0)) and cd_ready("stab"):
		_begin("stab")
	elif cd_ready("sow") and d <= 30.0:
		_begin("sow")
	elif cd_ready("leap") and d >= float(lp.get("min_range", 6.0)) and d <= float(lp.get("max_range", 20.0)):
		_begin("leap")
	elif d > 2.9:
		walk_to(target.global_position, delta)
	else:
		stand(delta)


func _strike() -> void:
	var m: Dictionary = _mv(move_id)
	match move_id:
		"stab":
			for s: float in [-0.7, 0.7]:
				_hurt_round(_to + _aim.cross(Vector3.UP) * s, 1.35, float(m.get("damage", 45)) * 0.5, 4.0)
			_tell(&"m_boom", [_to, 0.3])
			_rest("stab")
		"leap":
			_from = global_position
			_to = ground_at((director as ZombieDirector)._snap(_to)) if director is ZombieDirector else _to
			_tell(&"m_mark", [_to, float(m.get("radius", 3.6)), float(m.get("air_s", 0.9))])
			collision_mask = 0
			_act_now("leap")
		"sow":
			_act_now("sow")
		"brood":
			var dir: ZombieDirector = director as ZombieDirector
			if dir != null:
				var pts: Array = []
				for i: int in 6:
					var a: float = TAU * i / 6.0
					pts.append(dir._snap(global_position + Vector3(cos(a), 0, sin(a)) * 7.0))
				dir.spawn_special(&"ganger", int(m.get("count", 5)) + 2 * maxi(0, RoundManager.players - 1), pts)
			_rest("brood")


func _act(delta: float) -> void:
	var m: Dictionary = _mv(move_id)
	match move_id:
		"leap":
			var k: float = clampf(_bt / float(m.get("air_s", 0.9)), 0.0, 1.0)
			global_position = _from.lerp(_to, k) + Vector3.UP * (float(m.get("height", 4.5)) * 4.0 * k * (1.0 - k))
			if k >= 1.0:
				collision_mask = LAYER_WORLD | LAYER_DOOR
				_hurt_round(_to, float(m.get("radius", 3.6)), float(m.get("damage", 55)), 8.0)
				_tell(&"m_boom", [_to, 0.6])
				_rest("leap")
		"sow":
			stand(delta, false)
			_tick_t -= delta
			if _tick_t <= 0.0:
				_tick_t = 0.34
				_count += 1
				if _count > int(m.get("volleys", 4)):
					_rest("sow")
					return
				for p: Player in alive_players():
					if p.global_position.distance_to(global_position) <= 40.0:
						var a: float = randf() * TAU
						_shard(ground_at(p.global_position + Vector3(cos(a), 0, sin(a)) * (0.0 if _count == 1 else randf_range(1.2, 4.2))), m)


## One crystal: it flies, sticks, and bursts when its ring is full.
func _shard(at: Vector3, m: Dictionary) -> void:
	var fly: float = float(m.get("fly_s", 0.8))
	var fuse: float = float(m.get("fuse_s", 1.5))
	var r: float = float(m.get("radius", 2.1))
	_tell(&"m_rock", [_mid.global_position + Vector3.UP * 1.6, at, fly, 1.0, "glow_violet"])
	_tell(&"m_mark", [at, r, fly + fuse, Color(0.7, 0.3, 1.0)])
	_later(fly + fuse, func() -> void:
		_tell(&"m_burst", [at])
		if is_active():
			_hurt_round(at, r, float(m.get("damage", 32)), 3.0))


## Eight feet that stay where they are put until the body has gone too far from them; then the leg swings.
func _animate_rig(delta: float) -> void:
	var tele: bool = bstate == B.TELEGRAPH
	var air: bool = bstate == B.ACTIVE and move_id == "leap"
	var sow: bool = move_id == "sow" and (tele or bstate == B.ACTIVE)
	var dead: float = clampf(_state_t / 1.0, 0.0, 1.0) if state == State.DEAD else 0.0
	_bob += delta
	var low: float = 0.65 if tele and move_id == "leap" else (0.35 if sow else 0.0)
	_ride = lerpf(_ride, 1.55 - low + 0.05 * sin(_bob * 2.4) - dead * 1.0, 1.0 - exp(-delta * 7.0))
	_mid.position.y = _ride
	_mid.rotation.x = lerpf(_mid.rotation.x, -0.38 if sow else (0.35 if tele and move_id == "stab" else 0.0), 1.0 - exp(-delta * 8.0))
	_mid.rotation.z = 0.03 * sin(_bob * 3.1) + dead * 0.5
	_back.light_energy = lerpf(_back.light_energy, 0.0 if dead > 0.0 else (13.0 if sow else 3.6), 1.0 - exp(-delta * 6.0))
	_eyes.light_energy = 0.0 if dead > 0.0 else (6.0 if tele else 2.6)
	var big: float = _pivot.scale.x
	var lead: Vector3 = velocity * 0.22 if not puppet else Vector3.ZERO
	var busy: int = 0
	for l: Dictionary in _legs:
		if float(l["t"]) < 1.0:
			busy += 1
	for i: int in LEGS:
		var l: Dictionary = _legs[i]
		var want: Vector3 = global_transform * ((l["dir"] as Vector3) * REACH * big) + lead
		want.y = global_position.y
		if MoonGround._built and absf(MoonGround.at(want) - want.y) < 2.5:
			want.y = MoonGround.at(want)
		if not (l["foot"] as Vector3).is_finite():
			l["foot"] = want
		if air or dead > 0.0:
			var tuck: Vector3 = global_transform * ((l["dir"] as Vector3) * (1.7 if air else 1.3) + Vector3.UP * (0.5 if air else 0.35 + 0.5 * dead))
			l["foot"] = (l["foot"] as Vector3).lerp(tuck, 1.0 - exp(-delta * 9.0))
			l["t"] = 1.0
		elif float(l["t"]) < 1.0:
			l["t"] = minf(1.0, float(l["t"]) + delta * 5.5)
			var k: float = float(l["t"])
			l["foot"] = (l["from"] as Vector3).lerp(l["to"], k) + Vector3.UP * 0.75 * sin(PI * k)
			if k >= 1.0:
				AudioDirector.play_3d("weaver_step", l["foot"], -8.0, 0.1)
		elif (l["foot"] as Vector3).distance_to(want) > 1.15 and busy < 4 and float((_legs[(i + 1) % LEGS] as Dictionary)["t"]) >= 1.0:
			l["from"] = l["foot"]
			l["to"] = want + (want - (l["foot"] as Vector3)).limit_length(0.7) * 0.6
			l["t"] = 0.0
			busy += 1
		var foot: Vector3 = l["foot"]
		if int(l["row"]) == 0 and move_id == "stab" and (tele or bstate == B.RECOVER and _bt < 0.25):
			foot = global_transform * Vector3(float(l["side"]) * 0.8, 3.4 if tele else 0.1, -2.4 if tele else -3.4)
		_leg(l, foot)


## Two bones to a foot: the knee rides high.
func _leg(l: Dictionary, foot: Vector3) -> void:
	var hip: Vector3 = _mid.global_transform * ((l["dir"] as Vector3) * HIP_R + Vector3(0, -0.05, -0.2))
	var d: Vector3 = foot - hip
	var big: float = _pivot.scale.x
	var th: float = THIGH * big
	var sh: float = SHIN * big
	var far: float = clampf(d.length(), 0.6 * big, th + sh - 0.05)
	var out: Vector3 = d.normalized() if d.length() > 0.01 else Vector3.DOWN
	var a: float = acos(clampf((th * th + far * far - sh * sh) / (2.0 * th * far), -1.0, 1.0))
	var axis: Vector3 = out.cross(Vector3.UP).normalized() if absf(out.y) < 0.98 else global_basis.x
	var knee: Vector3 = hip + out.rotated(axis, a) * th
	(l["thigh"] as Node3D).global_transform = _along(hip, knee, big)
	(l["shin"] as Node3D).global_transform = _along(knee, hip + out * far, big)


static func _along(a: Vector3, b: Vector3, big: float) -> Transform3D:
	var d: Vector3 = (b - a).normalized()
	return Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.97 else Vector3.RIGHT).scaled(Vector3.ONE * big), a)
