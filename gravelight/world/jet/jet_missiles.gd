class_name JetMissiles
extends Node3D
## UPDATE 27 (T-365): the Ho 229's missiles (Irrlicht, guided) and rockets (Hagel, unguided) in flight, one pool per
## flight (and one "ghost" pool per map for the missiles other machines fired: drawn, never hurting). Numbers:
## data/gravelight/jet_weapons.json `missile`, `rocket`, `trail`.
##
## Every projectile is a few numbers in parallel packed arrays (no node each), stepped once a physics tick:
##   missile   accelerates from its launch speed to missile.speed_mps (move_toward: exact at any tick length); with a
##             target, turns at most turn rad/s toward the target's intercept point (pure pursuit of the lead) and
##             bursts when its path passes within fuse_m of it (the relative motion over the tick: a closest
##             approach, not a point test, so a fast tick never steps through the fuse); without one it flies on
##             straight. Bursts on the world (one ray a tick against the jet's ground mask, and the open country), on
##             touching any other jet_target, or at the end of its life.
##   rocket    the jet's velocity plus speed_mps along its line, dropped by gravity like the cannon's rounds; bursts on
##             the world or on touching a jet_target (its radius + fuse_m); gone at range_m.
## A burst: JetTargets.hit on the target the missile was guided to, JetTargets.burst on every other target inside
## burst_radius_m + its radius (kinds &"missile" / &"rocket"), and Explosion.detonate for the dead on the ground (the
## bombs' path: kills credited to the pilot, a co-op client's hits on the dead go through the host, no harm to the
## players: self damage 0, the bomb's friendly-fire rule), which also shows and mirrors the blast.
## The trails: one MultiMesh of smoke puffs in a ring buffer (trail.pool), each set once when it is laid (its place
## and its birth in the instance's custom data) and aged, grown and faded by a shader on a clock uniform: nothing is
## uploaded per frame. The bodies and their flames: two small MultiMeshes moved each drawn frame (at most a few dozen).
## Headless: no drawing at all.

const MAX: int = 64
const MISSILE: int = 0
const ROCKET: int = 1

const PUFF_SHADER: String = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float now = 0.0;
uniform float grow = 3.0;
uniform vec4 tint : source_color = vec4(0.6, 0.59, 0.56, 0.85);
varying float k;
void vertex() {
	float age = now - INSTANCE_CUSTOM.x;
	float life = max(0.01, INSTANCE_CUSTOM.z);
	k = clamp(age / life, 0.0, 1.0);
	float size = INSTANCE_CUSTOM.y * (1.0 + k * grow);
	if (age < 0.0 || age > life) { size = 0.0; }
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX *= size;
}
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float a = smoothstep(1.0, 0.25, d) * (1.0 - k) * (1.0 - k * 0.3) * tint.a;
	ALBEDO = mix(tint.rgb, tint.rgb * 0.82, k);
	ALPHA = a;
}
"""

var flight: Node = null                  # the JetFlight that fires (null for the ghost pool)
var ghost: bool = false                  # other machines' missiles: drawn, never hurting
var manual: bool = false                 # tests: tick() is called by hand
var orphaned: bool = false               # the flight ended: free once the last one is gone
var mc: Dictionary = {}                  # jet_weapons.json missile
var rc: Dictionary = {}                  # ... rocket
var tc: Dictionary = {}                  # ... trail
var gravity: float = 9.8
var shooter_pid: int = 0
# stats (tests, the smokes, the note)
var launched: int = 0
var bursts: int = 0
var target_hits: int = 0
var target_kills: int = 0
var guided_hits: int = 0                 # missiles that burst inside the fuse of the target they were guided to
var last_bursts: Array = []              # [{"at", "kind", "guided", "t", "target"}], the last few
var puffs_laid: int = 0
var tick_usec: int = 0                   # the last tick's cost (the note's headless measure)

var _pos: PackedVector3Array = PackedVector3Array()
var _vel: PackedVector3Array = PackedVector3Array()
var _age: PackedFloat32Array = PackedFloat32Array()
var _kind: PackedInt32Array = PackedInt32Array()
var _id: PackedInt32Array = PackedInt32Array()
var _pid: PackedInt32Array = PackedInt32Array()
var _turn: PackedFloat32Array = PackedFloat32Array()
var _trail_d: PackedFloat32Array = PackedFloat32Array()
var _tgt: Array = []
var _clock: float = 0.0
var _space: PhysicsDirectSpaceState3D = null
var _q: PhysicsRayQueryParameters3D = null
var _terrain: bool = false
# this tick's targets
var _tg: Array = []
var _tg_pos: PackedVector3Array = PackedVector3Array()
var _tg_vel: PackedVector3Array = PackedVector3Array()
var _tg_r: PackedFloat32Array = PackedFloat32Array()
# drawing
var _puffs: MultiMeshInstance3D = null
var _puff_mat: ShaderMaterial = null
var _puff_i: int = 0
var _bodies: MultiMeshInstance3D = null
var _flames: MultiMeshInstance3D = null


func _init() -> void:
	name = "JetMissiles"
	top_level = true
	var t: Dictionary = GLData.table("jet_weapons")
	mc = t.get("missile", {})
	rc = t.get("rocket", {})
	tc = t.get("trail", {})
	gravity = float((GLData.table("jet").get("aero", {}) as Dictionary).get("gravity", 9.8))
	_q = PhysicsRayQueryParameters3D.new()
	_q.collision_mask = JetFlight.MASK_GROUND


func _ready() -> void:
	global_transform = Transform3D.IDENTITY
	_terrain = JetHub.find(get_tree()) != null and JetHub.find(get_tree()).terrain
	if DisplayServer.get_name() == "headless":
		return
	_build_draw()


func _physics_process(delta: float) -> void:
	if not manual:
		tick(delta)
	if orphaned and _pos.is_empty():
		queue_free()


func live() -> int:
	return _pos.size()


func live_kind(kind: int) -> int:
	var n: int = 0
	for k: int in _kind.size():
		if _kind[k] == kind:
			n += 1
	return n


# ================================================================== launching

## A missile from `from` with velocity `v0`, guided to `target` (null: the dumb-fire) at `turn` rad/s.
func launch_missile(from: Vector3, v0: Vector3, target: Node, turn: float, pid: int, id: int = -1) -> int:
	return _add(MISSILE, from, v0, target, turn, pid, id)


## A rocket from `from` with velocity `v0`.
func launch_rocket(from: Vector3, v0: Vector3, pid: int, id: int = -1) -> int:
	return _add(ROCKET, from, v0, null, 0.0, pid, id)


func _add(kind: int, from: Vector3, v0: Vector3, target: Node, turn: float, pid: int, id: int) -> int:
	if _pos.size() >= MAX:
		_remove(0)
	launched += 1
	var nid: int = id if id >= 0 else launched
	_pos.append(from)
	_vel.append(v0)
	_age.append(0.0)
	_kind.append(kind)
	_id.append(nid)
	_pid.append(pid)
	_turn.append(turn)
	_trail_d.append(0.0)
	_tgt.append(target)
	return nid


## Ghost pool: the projectile `id` of player `pid` burst on its own machine: it goes here too.
func end_id(pid: int, id: int) -> void:
	for i: int in _id.size():
		if _id[i] == id and _pid[i] == pid:
			_remove(i)
			return


func _remove(i: int) -> void:
	var last: int = _pos.size() - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_age[i] = _age[last]
		_kind[i] = _kind[last]
		_id[i] = _id[last]
		_pid[i] = _pid[last]
		_turn[i] = _turn[last]
		_trail_d[i] = _trail_d[last]
		_tgt[i] = _tgt[last]
	_pos.resize(last)
	_vel.resize(last)
	_age.resize(last)
	_kind.resize(last)
	_id.resize(last)
	_pid.resize(last)
	_turn.resize(last)
	_trail_d.resize(last)
	_tgt.resize(last)


# ================================================================== the tick

func tick(dt: float) -> void:
	_clock += dt
	if _pos.is_empty() or not is_inside_tree() or dt <= 0.0:
		return
	var t0: int = Time.get_ticks_usec()
	_space = get_world_3d().direct_space_state
	_set_exclude()
	_gather()
	var i: int = 0
	while i < _pos.size():
		if _step_one(i, dt):
			_remove(i)
			continue
		i += 1
	tick_usec = Time.get_ticks_usec() - t0


var _excl_pilot: Object = null


## The pilot's own body is not the world (set when it changes, not every tick).
func _set_exclude() -> void:
	var pl: Object = null
	if flight != null and is_instance_valid(flight):
		var v: Variant = flight.get(&"pilot")
		if v is Player and is_instance_valid(v):
			pl = v
	if pl != _excl_pilot:
		_excl_pilot = pl
		_q.exclude = [(pl as Player).get_rid()] if pl != null else []


func _gather() -> void:
	_tg = JetTargets.all(get_tree())
	var n: int = _tg.size()
	if _tg_pos.size() != n:
		_tg_pos.resize(n)
		_tg_vel.resize(n)
		_tg_r.resize(n)
	for k: int in n:
		var d: Dictionary = JetTargets.info(_tg[k])
		_tg_pos[k] = d["pos"]
		_tg_vel[k] = d["vel"]
		_tg_r[k] = float(d["radius"])


## One projectile, one tick. True when it is gone.
func _step_one(i: int, dt: float) -> bool:
	var p0: Vector3 = _pos[i]
	var v: Vector3 = _vel[i]
	var kind: int = _kind[i]
	var age: float = _age[i] + dt
	var c: Dictionary = mc if kind == MISSILE else rc
	var guided: Node = null
	var g_k: int = -1
	var p1: Vector3
	if kind == MISSILE:
		var sp: float = move_toward(v.length(), float(c.get("speed_mps", 190.0)), float(c.get("accel_mps2", 140.0)) * dt)
		var dir: Vector3 = v.normalized() if v.length() > 0.01 else Vector3.FORWARD
		var tn: Variant = _tgt[i]
		if tn != null:
			g_k = _tg.find(tn)
			if g_k < 0:
				_tgt[i] = null   # (dead, or gone from the tree: it flies on straight)
			else:
				guided = tn
				var tp: Vector3 = _tg_pos[g_k]
				var tv: Vector3 = _tg_vel[g_k]
				var aim: Vector3 = tp
				for _n: int in 2:
					aim = tp + tv * (p0.distance_to(aim) / maxf(1.0, sp))
				var want: Vector3 = aim - p0
				if want.length() > 0.01:
					want = want.normalized()
					var ang: float = dir.angle_to(want)
					if ang > 0.00001:
						var axis: Vector3 = dir.cross(want)
						if axis.length() < 0.000001:
							axis = Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
						dir = dir.rotated(axis.normalized(), minf(ang, _turn[i] * dt)).normalized()
		v = dir * sp
		p1 = p0 + v * dt
	else:
		p1 = p0 + v * dt + Vector3.DOWN * (0.5 * gravity * dt * dt)
		v = v + Vector3.DOWN * gravity * dt
	# the guided missile's fuse: the closest approach to its target over this tick (relative motion)
	if guided != null:
		var tp0: Vector3 = _tg_pos[g_k]
		var r0: Vector3 = p0 - tp0
		var dr: Vector3 = (p1 - p0) - _tg_vel[g_k] * dt
		var s: float = clampf(-r0.dot(dr) / maxf(0.000001, dr.dot(dr)), 0.0, 1.0)
		var dmin: float = (r0 + dr * s).length()
		if dmin <= maxf(float(c.get("fuse_m", 6.0)), _tg_r[g_k]):
			_burst(i, p0.lerp(p1, s), guided, age)
			return true
	# touching any (other) target on the segment
	var seg: Vector3 = p1 - p0
	var seg_len: float = seg.length()
	var sdir: Vector3 = seg / maxf(0.000001, seg_len)
	var touch: float = float(c.get("fuse_m", 1.0)) if kind == ROCKET else 0.0
	var best_a: float = INF
	var best_k: int = -1
	for k: int in _tg.size():
		if k == g_k:
			continue
		var off: Vector3 = _tg_pos[k] - p0
		var a: float = clampf(off.dot(sdir), 0.0, seg_len)
		if (off - sdir * a).length() <= _tg_r[k] + touch and a < best_a:
			best_a = a
			best_k = k
	# the world
	var world_a: float = INF
	var world_at: Vector3 = Vector3.INF
	_q.from = p0
	_q.to = p1
	var hit: Dictionary = _space.intersect_ray(_q)
	if not hit.is_empty():
		world_at = hit["position"]
		world_a = p0.distance_to(world_at)
	elif _terrain:
		var th: float = LandscapeTerrain.ground_height(p1.x, p1.z)
		if p1.y <= th:
			var th0: float = LandscapeTerrain.ground_height(p0.x, p0.z)
			var kk: float = clampf((p0.y - th0) / maxf(0.001, (p0.y - th0) - (p1.y - th)), 0.0, 1.0)
			world_at = p0.lerp(p1, kk)
			world_a = p0.distance_to(world_at)
	if best_k >= 0 and best_a <= world_a:
		var at := p0 + sdir * best_a
		var struck: Node = _tg[best_k]
		if kind == MISSILE and struck is TotenvogelPart:
			var ship := ((struck as TotenvogelPart).ship if is_instance_valid((struck as TotenvogelPart).ship) else null) as TotenvogelShip
			if is_instance_valid(ship) and ship.phase < TotenvogelRules.DOWN:
				struck = ship.missile_recipient(at, guided)
		_burst(i, at, struck, age)
		return true
	if world_at.is_finite():
		# Solid for aircraft, parachutes and bombs, but also part of the
		# airship. Only the first world contact can deliver this hit.
		var struck: Node = null
		if kind == MISSILE:
			var body := hit.get("collider") as AnimatableBody3D
			var ship := body.get_parent() as TotenvogelShip if body != null else null
			if ship != null and body == ship.hull:
				struck = ship.missile_recipient(world_at, guided)
		_burst(i, world_at, struck, age)
		return true
	var life: float = float(c.get("life_s", 6.0)) if kind == MISSILE else float(c.get("range_m", 1300.0)) / maxf(1.0, float(c.get("speed_mps", 300.0)))
	if age >= life:
		if kind == MISSILE:
			_burst(i, p1, null, age)   # (the end of its motor: it destroys itself in the air)
		return true
	_trail(i, p0, p1, kind)
	_pos[i] = p1
	_vel[i] = v
	_age[i] = age
	return false


## A burst where projectile `i` ended (on `struck`, the target it touched or was guided to, if any).
func _burst(i: int, at: Vector3, struck: Node, age: float) -> void:
	var kind: int = _kind[i]
	var was_guided: bool = struck != null and struck == _tgt[i]
	bursts += 1
	last_bursts.append({"at": at, "kind": kind, "guided": was_guided, "t": age, "target": struck, "id": _id[i]})
	if last_bursts.size() > 32:
		last_bursts.pop_front()
	if ghost:
		return   # (presentation only: the shooter's machine bursts it for real and its blast is mirrored)
	var c: Dictionary = mc if kind == MISSILE else rc
	var wk: StringName = &"missile" if kind == MISSILE else &"rocket"
	var pid: int = _pid[i]
	var dmg: float = float(c.get("target_damage", 300.0))
	if was_guided:
		guided_hits += 1
	if struck != null and JetTargets.alive(struck):
		target_hits += 1
		if JetTargets.hit(struck, dmg, pid, wk):
			target_kills += 1
	var r: Vector2i = JetTargets.burst(get_tree(), at, float(c.get("burst_radius_m", 4.0)), dmg, pid, wk, struck)
	target_hits += r.x
	target_kills += r.y
	Explosion.detonate(self, at, ground_cfg(c), pid, &"jet_missile" if kind == MISSILE else &"jet_rocket")
	if kind == MISSILE and flight != null and is_instance_valid(flight):
		var h: Variant = flight.get(&"hub")
		if h is JetHub and is_instance_valid(h):
			(h as JetHub).send_burst(_id[i], at)


## The blast on the dead (Explosion.detonate's cfg): no harm to any player (the bombs' rule, JetRules.bomb_cfg).
func ground_cfg(c: Dictionary) -> Dictionary:
	var rh: float = float(RoundManager.current_health())
	var snd: Dictionary = GLData.table("jet_weapons").get("sound", {})
	return {
		"damage": maxf(float(c.get("ground_damage_min", 700.0)), float(c.get("ground_damage_frac", 1.0)) * rh),
		"radius": float(c.get("burst_radius_m", 4.0)),
		"edge_mult": float(c.get("edge_mult", 0.4)),
		"self_near_m": 0.0, "self_damage_near": 0.0, "self_damage_far": 0.0,
		"sound": "jet_missile_burst" if AudioDirector.has_sound("jet_missile_burst") else "explosion_large",
		"sound_db": float(snd.get("burst_db", 4.0)), "fx": str(c.get("fx", "")),
	}


# ================================================================== the trails

func _trail(i: int, p0: Vector3, p1: Vector3, kind: int) -> void:
	var gap: float = float(tc.get("missile_gap_m", 2.5)) if kind == MISSILE else float(tc.get("rocket_gap_m", 5.0))
	var d: float = _trail_d[i] + p0.distance_to(p1)
	var seg: float = p0.distance_to(p1)
	while d >= gap:
		d -= gap
		var back: float = d / maxf(0.0001, seg)
		_puff(p1.lerp(p0, clampf(back, 0.0, 1.0)), kind)
	_trail_d[i] = d


func _puff(at: Vector3, kind: int) -> void:
	puffs_laid += 1
	if _puffs == null:
		return
	var mm: MultiMesh = _puffs.multimesh
	var size: float = float(tc.get("missile_size_m", 2.0)) if kind == MISSILE else float(tc.get("rocket_size_m", 0.8))
	var life: float = float(tc.get("missile_life_s", 2.6)) if kind == MISSILE else float(tc.get("rocket_life_s", 0.9))
	mm.set_instance_transform(_puff_i, Transform3D(Basis.IDENTITY, at))
	mm.set_instance_custom_data(_puff_i, Color(_clock, size, life, float(kind)))
	_puff_i = (_puff_i + 1) % mm.instance_count


# ================================================================== drawing

func _build_draw() -> void:
	var pool: int = int(tc.get("pool", 1536))
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2.ONE
	_puff_mat = ShaderMaterial.new()
	var sh: Shader = Shader.new()
	sh.code = PUFF_SHADER
	_puff_mat.shader = sh
	var col: Array = tc.get("color", [0.6, 0.59, 0.56, 0.85])
	_puff_mat.set_shader_parameter(&"tint", Color(float(col[0]), float(col[1]), float(col[2]), float(col[3])))
	_puff_mat.set_shader_parameter(&"grow", float(tc.get("grow", 3.0)))
	q.material = _puff_mat
	mm.mesh = q
	mm.instance_count = pool
	for k: int in pool:
		mm.set_instance_transform(k, Transform3D(Basis.IDENTITY, Vector3(0, -10000, 0)))
		mm.set_instance_custom_data(k, Color(-1000.0, 0.0, 0.01, 0.0))
	_puffs = MultiMeshInstance3D.new()
	_puffs.multimesh = mm
	_puffs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puffs.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_puffs.custom_aabb = AABB(Vector3(-6000, -1000, -6000), Vector3(12000, 4000, 12000))
	add_child(_puffs)
	# the bodies: a slim dark cylinder; the flames: an additive billboard
	var body: CylinderMesh = CylinderMesh.new()
	body.top_radius = 0.14
	body.bottom_radius = 0.14
	body.height = 1.8
	body.radial_segments = 8
	var bm: StandardMaterial3D = StandardMaterial3D.new()
	bm.albedo_color = Color(0.16, 0.17, 0.16)
	bm.roughness = 0.7
	body.material = bm
	_bodies = _mm_inst(body)
	var fq: QuadMesh = QuadMesh.new()
	var fl: float = float(tc.get("flame_m", 1.3))
	fq.size = Vector2(fl, fl)
	var fmat: StandardMaterial3D = StandardMaterial3D.new()
	var fc: Array = tc.get("flame_color", [1.6, 1.0, 0.45, 1.0])
	fmat.albedo_color = Color(float(fc[0]), float(fc[1]), float(fc[2]), float(fc[3]))
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fmat.billboard_keep_scale = true
	fmat.disable_fog = true
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var gt: GradientTexture2D = GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	fmat.albedo_texture = gt   # (a soft round glow, not a square)
	fq.material = fmat
	_flames = _mm_inst(fq)


func _mm_inst(mesh: Mesh) -> MultiMeshInstance3D:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	var mi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.custom_aabb = AABB(Vector3(-6000, -1000, -6000), Vector3(12000, 4000, 12000))
	add_child(mi)
	return mi


func _process(_delta: float) -> void:
	if _puffs == null:
		return
	var ahead: float = Engine.get_physics_interpolation_fraction() / maxf(1.0, float(Engine.physics_ticks_per_second))
	_puff_mat.set_shader_parameter(&"now", _clock + ahead)
	var n: int = mini(_pos.size(), MAX)
	for i: int in n:
		var v: Vector3 = _vel[i]
		var at: Vector3 = _pos[i] + v * ahead
		var dir: Vector3 = v.normalized() if v.length() > 0.1 else Vector3.FORWARD
		var up: Vector3 = Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
		# (a CylinderMesh stands along +y: lay it along the flight)
		var b: Basis = Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, -PI * 0.5)
		var k: float = 1.0 if _kind[i] == MISSILE else 0.7
		_bodies.multimesh.set_instance_transform(i, Transform3D(b.scaled_local(Vector3(k, k, k)), at))
		_flames.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * k), at - dir * 1.1 * k))
	_bodies.multimesh.visible_instance_count = n
	_flames.multimesh.visible_instance_count = n
