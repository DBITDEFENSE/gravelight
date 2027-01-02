class_name JetGunnery
extends Node3D
## T-333 (UPDATE 23 §3): the Ho 229's four nose cannon, one stream (JetFlight.fire_cannon_once fires the next muzzle).
## Every round is a short-lived projectile with a real time of flight: it leaves its muzzle at cannon.muzzle_mps on top
## of the jet's own velocity, falls under gravity (a little shell drop), and is swept one physics tick at a time (one
## ray per round per tick against the world and the open country, a line test against the demons and the dead): about
## 14 rounds are in the air at 900 rpm, so a tick costs about 14 rays. A round lives range_m / muzzle_mps seconds.
## The muzzles are laid so their streams meet converge_m out (gun_point(): along the nose from the guns' centre,
## carried by the jet's velocity over the time of flight and dropped by gravity), which is where the HUD's gun marker
## sits. Every round is drawn as a tracer streak (one MultiMesh for the hot cores, one for the glow: two draw calls),
## widened with distance so a burst reads at 400 m. Hits: sparks on a demon, blood on the dead, dust and a mark on the
## ground; the cannon's damage rules are JetRules.cannon_damage (the dead) and cannon.demon_damage, every kill the
## pilot's (a co-op client's hits on the dead go through the host in Zombie.take_damage, as before). Each round kicks
## the nose up a touch (cannon.kick_q rad/s into State.q). The lead indicator (lead_point) is where a round fired now
## meets a demon flying on as it is.
## UPDATE 27 (T-365): every node in the group jet_target (JetTargets: the demons, the V2, the airship's parts, the
## school's drogues) is hit the same way as a demon (its info's pos and radius; the cannon's demon_damage, kind
## &"cannon"); the targets are read once a tick, not once a round. The lead (lead_target, leads) works for every
## hostile air target.

const SPARK: Color = Color(1.0, 0.72, 0.35)
const MAX_ROUNDS: int = 64
const NEAR_REFRESH_TICKS: int = 30       # T-392: the near miss's number is read again this often (the level can change in flight)
const NEAR_NOT_KIND: StringName = &"demon"   # ... and it leaves these alone: a Nachtmahr's hit radius is the level's own already

var flight: JetFlight = null
var cc: Dictionary = {}
var gravity: float = 9.8
var fired: int = 0                       # rounds fired (tests)
var hits_demon: int = 0
var hits_dead: int = 0
var hits_ground: int = 0
var hits_target: int = 0                 # UPDATE 27: rounds into a jet_target that is not one of the flight's demons
var target_kills: int = 0
var last_hits: Array = []                # tests: [{"at": Vector3, "t": seconds flown, "what": &"demon"/&"dead"/&"ground"}], the last few
var _pos: PackedVector3Array = PackedVector3Array()
var _vel: PackedVector3Array = PackedVector3Array()
var _age: PackedFloat32Array = PackedFloat32Array()
var _muzzle_i: int = 0
var _flash_t: PackedFloat32Array = PackedFloat32Array()
var _core: MultiMeshInstance3D = null
var _glow: MultiMeshInstance3D = null
var _flashes: Array[MeshInstance3D] = []
var _tg: Array = []                      # this tick's targets (JetTargets), their centres and hit radii
var _tg_pos: PackedVector3Array = PackedVector3Array()
var _tg_r: PackedFloat32Array = PackedFloat32Array()
var near_k: float = 0.0                  # T-392: the near miss for this flight's level (jet.json cannon.near_miss)
var _near_t: int = 0


func _init(f: JetFlight = null) -> void:
	flight = f
	name = "JetGunnery"
	top_level = true
	var t: Dictionary = GLData.table("jet")
	cc = t.get("cannon", {})
	gravity = float((t.get("aero", {}) as Dictionary).get("gravity", 9.8))


func _ready() -> void:
	global_transform = Transform3D.IDENTITY
	if DisplayServer.get_name() == "headless":
		return   # (no tracers to draw)
	var col: Array = cc.get("tracer_color", [1.0, 0.62, 0.25])
	var core_col: Array = cc.get("tracer_core", [1.8, 1.45, 1.0])
	_core = _make_mm(Color(float(core_col[0]), float(core_col[1]), float(core_col[2]), 1.0))
	_glow = _make_mm(Color(float(col[0]), float(col[1]), float(col[2]), float(cc.get("tracer_glow_alpha", 0.35))))
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2.ONE * float(cc.get("flash_m", 0.9))
	var fm: StandardMaterial3D = _mat(Color(1.6, 1.1, 0.6, 0.9), true)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = fm
	var muz: Array = cc.get("muzzles", [[0.0, 1.4, -2.8]])
	for i: int in muz.size():
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = q
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_flashes.append(mi)
		_flash_t.append(1.0)


func _make_mm(c: Color) -> MultiMeshInstance3D:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	box.material = _mat(c)
	mm.mesh = box
	mm.instance_count = MAX_ROUNDS
	mm.visible_instance_count = 0
	var mi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 3000, 10000))
	add_child(mi)
	return mi


## Mixed, not additive: an additive streak vanishes against the bright snow-cloud sky by day (T-333 capture); a
## saturated mix reads on it and still glows at night.
static func _mat(c: Color, add: bool = false) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if add else BaseMaterial3D.BLEND_MODE_MIX
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_receive_shadows = true
	m.disable_fog = true
	return m


# ================================================================== the ballistics (pure; test_u23_jet_gunnery)

static func muzzle_speed(c: Dictionary) -> float:
	return maxf(50.0, float(c.get("muzzle_mps", 620.0)))


## Seconds a round fired now takes to be `dist` m out (the jet's own speed along the line ignored: the gun marker's
## and the lead's estimate).
static func time_of_flight(dist: float, c: Dictionary) -> float:
	return dist / muzzle_speed(c)


## Metres a round has fallen after `t` seconds.
static func drop(t: float, g: float) -> float:
	return 0.5 * g * t * t


## The guns' centre in the jet's frame (the mean of the muzzles).
static func gun_centre(c: Dictionary) -> Vector3:
	var muz: Array = c.get("muzzles", [[0.0, 1.4, -2.8]])
	var sum: Vector3 = Vector3.ZERO
	for m: Variant in muz:
		var a: Array = m
		sum += Vector3(float(a[0]), float(a[1]), float(a[2]))
	return sum / maxf(1.0, float(muz.size()))


## Where the four streams meet: converge_m out along the nose from the guns' centre, carried by the jet's velocity
## `vel` over the time of flight and dropped by gravity (the HUD's gun marker).
static func converge_point(xf: Transform3D, vel: Vector3, c: Dictionary, g: float) -> Vector3:
	var conv: float = float(c.get("converge_m", 300.0))
	var t: float = time_of_flight(conv, c)
	return xf * gun_centre(c) + (-xf.basis.z) * conv + vel * t + Vector3.DOWN * drop(t, g)


## The direction a round must leave `from` at muzzle speed `mv` (on top of the jet's `vel`) to pass `p` after `t` s.
static func lay(from: Vector3, p: Vector3, vel: Vector3, mv: float, g: float, t: float) -> Vector3:
	var need: Vector3 = (p - from - vel * t + Vector3.UP * drop(t, g)) / maxf(0.001, t)
	var d: Vector3 = need.normalized()
	return d if d.length() > 0.5 else Vector3.FORWARD
	# (|need| is about mv: the lay only turns the round a fraction of a degree toward the meeting point)


## The lead: where to point the gun line from `gun` (the jet flying at `jet_vel`) so a round meets a target at `tgt`
## flying on at `tgt_vel`. [the point to lay the gun line on, the seconds of flight, the point where they meet].
static func lead_point(gun: Vector3, jet_vel: Vector3, tgt: Vector3, tgt_vel: Vector3, c: Dictionary, g: float) -> Array:
	var mv: float = muzzle_speed(c)
	var t: float = gun.distance_to(tgt) / mv
	var aim: Vector3 = tgt
	for _i: int in 6:
		aim = tgt + (tgt_vel - jet_vel) * t + Vector3.UP * drop(t, g)
		t = gun.distance_to(aim) / mv
	return [aim, t, tgt + tgt_vel * t]


## Where a round launched at `from` with velocity `v` is after `t` s.
static func round_at(from: Vector3, v: Vector3, t: float, g: float) -> Vector3:
	return from + v * t + Vector3.DOWN * drop(t, g)


# ================================================================== firing

func life() -> float:
	return float(cc.get("range_m", 600.0)) / muzzle_speed(cc)


## (T-375) the rounds' scatter draws from the flight's weapons object (JetWeapons.rng), or on a flight without one
## from a source of its own seeded once from the global one; never from the global source round by round.
func _scatter_rng() -> RandomNumberGenerator:
	if _rng == null:
		var w: Object = JetMods.find(flight, &"JetWeapons") if flight != null else null
		if w != null and w.get(&"rng") is RandomNumberGenerator:
			_rng = w.get(&"rng")
		else:
			_rng = RandomNumberGenerator.new()
			_rng.seed = randi()
	return _rng


var _rng: RandomNumberGenerator = null


func live() -> int:
	return _pos.size()


## One round from the next muzzle of the jet at `xf` flying at `vel`. Returns its launch velocity.
func fire_next(xf: Transform3D, vel: Vector3) -> Vector3:
	var muz: Array = cc.get("muzzles", [[0.0, 1.4, -2.8]])
	var mi: int = _muzzle_i % muz.size()
	var m: Array = muz[mi]
	_muzzle_i += 1
	var from: Vector3 = xf * Vector3(float(m[0]), float(m[1]), float(m[2]))
	var mv: float = muzzle_speed(cc)
	var conv: float = float(cc.get("converge_m", 300.0))
	var t: float = time_of_flight(conv, cc)
	var dir: Vector3 = lay(from, converge_point(xf, vel, cc, gravity), vel, mv, gravity, t)
	var spread: float = deg_to_rad(float(cc.get("spread_deg", 0.7)))
	if spread > 0.0:
		var r: RandomNumberGenerator = _scatter_rng()
		dir = dir.rotated(xf.basis.y, r.randf_range(-spread, spread)).rotated(xf.basis.x, r.randf_range(-spread, spread)).normalized()
	var v0: Vector3 = vel + dir * mv
	if _pos.size() >= MAX_ROUNDS:
		_remove(0)
	_pos.append(from)
	_vel.append(v0)
	_age.append(0.0)
	fired += 1
	if mi < _flash_t.size():
		_flash_t[mi] = 0.0
	return v0


func _remove(i: int) -> void:
	var last: int = _pos.size() - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_age[i] = _age[last]
	_pos.resize(last)
	_vel.resize(last)
	_age.resize(last)


## One physics tick for every round in the air.
func tick(dt: float) -> void:
	for k: int in _flash_t.size():
		_flash_t[k] = _flash_t[k] + dt
	if _pos.is_empty() or not is_inside_tree():
		return
	var lim: float = life()
	var zs: Array = flight._zombies() if flight != null and is_instance_valid(flight) else []
	_gather_targets()
	var i: int = 0
	while i < _pos.size():
		var p0: Vector3 = _pos[i]
		var v: Vector3 = _vel[i]
		var p1: Vector3 = p0 + v * dt + Vector3.DOWN * (0.5 * gravity * dt * dt)
		var age: float = _age[i] + dt
		if _resolve(p0, p1, zs, age) or age >= lim:
			_remove(i)
			continue
		_pos[i] = p1
		_vel[i] = v + Vector3.DOWN * gravity * dt
		_age[i] = age
		i += 1


## This tick's targets: every jet_target alive (and the flight's demons, should one not be in the group).
func _gather_targets() -> void:
	_tg = JetTargets.all_with(get_tree(), flight.demons if flight != null and is_instance_valid(flight) else [])
	_tg_pos.resize(_tg.size())
	_tg_r.resize(_tg.size())
	# (T-392: the near miss. On Easy and Assisted a round that passes a hostile target within near_miss x its radius
	# of its skin bursts on it, as a shell that strikes the snow beside one of the dead does (hit_wide_m). Not the
	# Nachtmahre: their hit radius is already the level's (jet.json demons.hit_radius). The level's number is looked
	# up every NEAR_REFRESH_TICKS, not every tick.)
	_near_t -= 1
	if _near_t <= 0:
		_near_t = NEAR_REFRESH_TICKS
		near_k = maxf(0.0, float(JetAssist.pick(flight, cc.get("near_miss", 0.0), 0.0))) if flight != null and is_instance_valid(flight) else 0.0
	for k: int in _tg.size():
		var d: Dictionary = JetTargets.info(_tg[k])
		_tg_pos[k] = d["pos"]
		_tg_r[k] = float(d["radius"]) * (1.0 + near_k) if near_k > 0.0 and bool(d["hostile"]) and d["kind"] != NEAR_NOT_KIND else float(d["radius"])


## The segment p0 -> p1 of one round: the first of a demon, the dead, the world it meets. True when it hit.
func _resolve(p0: Vector3, p1: Vector3, zs: Array, age: float) -> bool:
	var seg: Vector3 = p1 - p0
	var seg_len: float = seg.length()
	if seg_len < 0.0001:
		return false
	var dir: Vector3 = seg / seg_len
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p0, p1, JetFlight.MASK_GROUND)
	var pilot: Player = flight.pilot if flight != null and is_instance_valid(flight) and flight.pilot != null and is_instance_valid(flight.pilot) else null
	if pilot != null:
		q.exclude = [pilot.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	var world_d: float = INF
	if not hit.is_empty():
		world_d = p0.distance_to(hit["position"])
	else:
		var th: float = JetHub.terrain_height(get_tree(), p1.x, p1.z)
		if p1.y <= th:
			var th0: float = JetHub.terrain_height(get_tree(), p0.x, p0.z)
			var k: float = clampf((p0.y - th0) / maxf(0.001, (p0.y - th0) - (p1.y - th)), 0.0, 1.0)
			var at: Vector3 = p0.lerp(p1, k)
			hit = {"position": at, "normal": Vector3.UP, "terrain": true}
			world_d = p0.distance_to(at)
	var reach: float = minf(world_d, seg_len)
	# a demon (any jet_target) on the segment?
	var best_d: float = reach
	var best_demon: Node3D = null
	for k: int in _tg.size():
		var tn: Variant = _tg[k]
		if not JetTargets.alive(tn):
			continue
		var hr: float = _tg_r[k]
		var r: Array = JetFlight._along(p0, dir, _tg_pos[k])
		if float(r[0]) >= -hr and float(r[0]) <= best_d + hr and float(r[1]) <= hr:
			best_d = maxf(0.0, float(r[0]))
			best_demon = tn
	var zl: Array = JetFlight.first_on_line(zs, p0, dir, best_d, float(cc.get("hit_wide_m", 1.6)))
	if zl[0] == null and best_demon == null and not hit.is_empty() and world_d <= seg_len:
		# a shell bursting on the ground within hit_wide_m of one of the dead hits it (the 30 mm rounds are explosive; the
		# T-295 hitscan line counted the same width, and a round that strikes the snow a metre short is no miss)
		var at0: Vector3 = hit["position"]
		var wide: float = float(cc.get("hit_wide_m", 1.6))
		for v: Variant in zs:
			var zz: Zombie = (v if is_instance_valid(v) else null) as Zombie
			if zz != null and is_instance_valid(zz) and zz.is_active() and Vector2(zz.global_position.x - at0.x, zz.global_position.z - at0.z).length() <= wide and absf(zz.global_position.y - at0.y) < 2.5:
				zl = [zz, world_d]
				break
	var pid: int = flight.pilot.player_id if flight != null and is_instance_valid(flight) and flight.pilot != null and is_instance_valid(flight.pilot) else 0
	if zl[0] != null:
		var z: Zombie = zl[0]
		var at_z: Vector3 = z.global_position + Vector3.UP
		if z.take_damage(JetRules.cannon_damage(float(RoundManager.current_health()), cc), &"torso", &"jet_cannon", pid, &"bullet", true):
			if flight != null and is_instance_valid(flight):
				flight.kills += 1
		hits_dead += 1
		_note(at_z, age, &"dead")
		if is_instance_valid(Effects):
			Effects.blood(at_z, -dir)
			Effects.dirt_burst(Vector3(at_z.x, z.global_position.y + 0.05, at_z.z), "snow", 1.2, Vector3.UP, 8)
		return true
	if best_demon != null:
		var at_d: Vector3 = p0 + dir * best_d
		var is_demon: bool = flight != null and is_instance_valid(flight) and flight.demons.has(best_demon)
		if JetTargets.hit(best_demon, float(cc.get("demon_damage", 34.0)), pid, &"cannon") and not is_demon:
			target_kills += 1
		if is_demon:
			hits_demon += 1
		else:
			hits_target += 1
		_note(at_d, age, &"demon")
		if is_instance_valid(Effects):
			Effects.shatter(at_d, SPARK, int(cc.get("spark_count", 14)), 9.0)
		return true
	if not hit.is_empty() and world_d <= seg_len:
		var at_g: Vector3 = hit["position"]
		var nrm: Vector3 = hit.get("normal", Vector3.UP)
		hits_ground += 1
		_note(at_g, age, &"ground")
		if is_instance_valid(Effects):
			var surf: String = "snow" if hit.has("terrain") else Effects.surface_of(hit.get("collider"), at_g, nrm, get_world_3d().direct_space_state)
			Effects.impact(at_g, nrm, "" if hit.has("terrain") else surf, hit.get("collider"))
			Effects.dirt_burst(at_g + nrm * 0.05, _dirt_kind(surf), float(cc.get("dust_strength", 1.6)), nrm, int(cc.get("dust_count", 10)))
		return true
	return false


static func _dirt_kind(surface: String) -> String:
	if surface.contains("snow") or surface == "":
		return "snow"
	if surface.contains("stone") or surface.contains("concrete") or surface.contains("brick") or surface.contains("metal"):
		return "stone"
	return "earth"


func _note(at: Vector3, t: float, what: StringName) -> void:
	last_hits.append({"at": at, "t": t, "what": what})
	if last_hits.size() > 16:
		last_hits.pop_front()


## The hostile air target (a demon, any jet_target) nearest the gun line inside cannon.lead_cone_deg and
## lead_range_m, and its lead: {"demon" (= "target"), "target", "pos", "aim" (lay the gun line here), "meet" (where
## round and target meet: the HUD's marker), "t"}; {} if none.
func lead_target(xf: Transform3D, vel: Vector3) -> Dictionary:
	var all_l: Array = leads(xf, vel)
	var best: Dictionary = {}
	var best_ang: float = INF
	for l: Dictionary in all_l:
		if float(l["ang"]) < best_ang:
			best_ang = float(l["ang"])
			best = l
	return best


## Every hostile air target inside cannon.lead_cone_deg and lead_range_m of the gun line, each with its lead (the
## keys of lead_target, plus "ang": radians off the gun line). UPDATE 27: the HUD's lead marker on every one.
func leads(xf: Transform3D, vel: Vector3) -> Array:
	var out: Array = []
	if flight == null or not is_instance_valid(flight) or not is_inside_tree():
		return out
	var gun: Vector3 = xf * gun_centre(cc)
	var fwd: Vector3 = -xf.basis.z
	var cone: float = deg_to_rad(float(cc.get("lead_cone_deg", 35.0)))
	var reach: float = float(cc.get("lead_range_m", 800.0))
	for n: Variant in JetTargets.all_with(get_tree(), flight.demons):
		var d: Dictionary = JetTargets.info(n)
		if not bool(d["hostile"]) or not bool(d["air"]):
			continue
		var tp: Vector3 = d["pos"]
		var to: Vector3 = tp - gun
		if to.length() > reach or to.length() < 5.0:
			continue
		var ang: float = fwd.angle_to(to)
		if ang > cone:
			continue
		var lp: Array = lead_point(gun, vel, tp, d["vel"], cc, gravity)
		out.append({"demon": n, "target": n, "pos": tp, "aim": lp[0], "t": lp[1], "meet": lp[2], "ang": ang})
	return out


# ================================================================== drawing

func _process(_delta: float) -> void:
	if _core == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	var eye: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var ahead: float = Engine.get_physics_interpolation_fraction() / maxf(1.0, float(Engine.physics_ticks_per_second))
	var n: int = mini(_pos.size(), MAX_ROUNDS)
	var length_m: float = float(cc.get("tracer_m", 45.0))
	var w0: float = float(cc.get("tracer_w", 0.03))
	var wk: float = float(cc.get("tracer_w_per_m", 0.0025))
	var gm: float = float(cc.get("tracer_glow_mult", 3.0))
	var skip: float = float(cc.get("tracer_skip_m", 6.0))
	var mv: float = muzzle_speed(cc)
	for i: int in n:
		var v: Vector3 = _vel[i]
		var sp: float = v.length()
		var dir: Vector3 = v / maxf(0.001, sp)
		var head: Vector3 = _pos[i] + v * ahead
		var tail: Vector3 = head - dir * minf(length_m, (_age[i] + ahead) * mv + 0.5)
		# the first metres in front of the camera are left out (a streak passing the lens would fill the gunsight view)
		var de: float = eye.distance_to(tail)
		if de < skip:
			tail += dir * minf(skip - de, tail.distance_to(head))
		var l: float = tail.distance_to(head)
		var mid: Vector3 = (head + tail) * 0.5
		# about the same width on screen near and far (wk radians), never under w0 metres
		var w: float = maxf(w0, wk * eye.distance_to(mid))
		if l < 0.05:
			w = 0.0
			l = 0.001
		var up: Vector3 = Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
		var b: Basis = Basis.looking_at(dir, up)
		_core.multimesh.set_instance_transform(i, Transform3D(b.scaled_local(Vector3(w, w, l)), mid))
		_glow.multimesh.set_instance_transform(i, Transform3D(b.scaled_local(Vector3(w * gm, w * gm, l * 1.02)), mid))
	_core.multimesh.visible_instance_count = n
	_glow.multimesh.visible_instance_count = n
	# the muzzle flashes, on the model where it is drawn this frame
	var model: Node3D = flight.get(&"_model") as Node3D if flight != null and is_instance_valid(flight) else null
	var muz: Array = cc.get("muzzles", [])
	for k: int in _flashes.size():
		var on: bool = _flash_t[k] < 0.045 and model != null and k < muz.size()
		if on:
			var m: Array = muz[k]
			_flashes[k].global_position = model.global_transform * Vector3(float(m[0]), float(m[1]), float(m[2]) - 0.4)
			on = eye.distance_to(_flashes[k].global_position) > float(cc.get("flash_min_cam_m", 4.0))   # (a flash beside the lens would blind the gunsight / cockpit view)
		_flashes[k].visible = on
