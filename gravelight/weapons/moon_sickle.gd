class_name MoonSickle
extends Node3D
## T-624 (the owner, 30 December: "new moon weapons"): the Moon Sickle's blade in the air. It leaves the rail, runs out in
## a wide bow through everything in its way, turns and comes back to whoever threw it; caught, it is a blade in the
## magazine again, so a thrower who stands his ground never runs dry. FULL MOON (the Crucible) throws three at once and
## each comes home. A wall turns it round early. Numbers: weapons.json "sickle". Bosses take boss_damage a cut.
##
## Every machine that throws flies its own; damage goes through Zombie.take_damage as every shot's does.

const MASK_WALL: int = 1 | (1 << 8)
const CATCH_M: float = 1.35
const BODY_M: float = 0.95

static var _mesh: ArrayMesh
static var _glow: StandardMaterial3D
static var _ribbon_mat: StandardMaterial3D

var by: Player
var gun: WeaponInstance
var cfg: Dictionary = {}
var weapon_id: StringName = &"moon_sickle"
var damage: float = 1.0
var fly_s: float = 1.5
var cuts: int = 0
var _u: float = 0.0
var _from: Vector3
var _fwd: Vector3
var _right: Vector3
var _tilt: float = 0.0
var _side: float = 1.0
var _cut: Dictionary = {}         # Zombie -> the leg it was last cut on
var _spin: Node3D
var _trail: ImmediateMesh
var _past: PackedVector3Array = PackedVector3Array()
var _loop: AudioStreamPlayer3D


## Where the blade is at `u` (0 thrown .. 1 back) in the throw's own frame: metres ahead, metres to the side (pure).
static func bow(u: float, reach: float, wide: float) -> Vector2:
	return Vector2(reach * sin(PI * clampf(u, 0.0, 1.0)), wide * sin(TAU * clampf(u, 0.0, 1.0)))


static func damage_at(round_hp: float, c: Dictionary) -> float:
	return maxf(float(c.get("flat", 900.0)), round_hp * float(c.get("health_mult", 1.1)))


## Throws what `w` carries: one blade, or as many as "count", fanned by "fan_deg".
static func throw(h: WeaponHolder, w: WeaponInstance) -> void:
	var cam: Camera3D = h.player.camera
	var fwd: Vector3 = -cam.global_basis.z
	launch(h.player, w, h.spawn_point(cam.global_position, cam.global_position + fwd * 0.7 - cam.global_basis.y * 0.12), fwd)


## The blades themselves, from `from` along `fwd` (a player's throw, a bot's).
static func launch(p: Player, w: WeaponInstance, from: Vector3, fwd: Vector3) -> void:
	var c: Dictionary = w.data["sickle"]
	var n: int = int(c.get("count", 1))
	for i: int in n:
		var s: MoonSickle = MoonSickle.new()
		s.by = p
		s.gun = w if i == 0 else null
		s.cfg = c
		s.weapon_id = w.id
		s.damage = damage_at(float(RoundManager.current_health()), c) * w.f("damage", 1.0) * PerkManager.shot_mult(p.player_id, false)
		s.fly_s = float(c.get("fly_s", 1.5))
		s._side = 1.0 if i % 2 == 0 else -1.0
		s._tilt = 0.0 if n == 1 else (float(i) / (n - 1) - 0.5) * 0.9
		var a: float = 0.0 if n == 1 else deg_to_rad((float(i) / (n - 1) - 0.5) * float(c.get("fan_deg", 28.0)))
		s._fwd = fwd.rotated(Vector3.UP, a)
		s._from = from
		p.get_parent().add_child(s)


func _ready() -> void:
	_right = _fwd.cross(Vector3.UP).normalized() if absf(_fwd.y) < 0.98 else Vector3.RIGHT
	global_position = _from
	_spin = Node3D.new()
	add_child(_spin)
	var big: bool = int(cfg.get("count", 1)) > 1
	var blade: MeshInstance3D = MeshInstance3D.new()
	blade.mesh = crescent(0.42 if big else 0.36, 0.045)
	blade.material_override = WeaponModels.base_mat("moonsilver")
	_spin.add_child(blade)
	var edge: MeshInstance3D = MeshInstance3D.new()
	edge.mesh = blade.mesh
	edge.scale = Vector3(1.05, 0.4, 1.05)
	edge.material_override = _edge()
	edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin.add_child(edge)
	var l: OmniLight3D = OmniLight3D.new()
	l.light_color = Color(0.72, 0.84, 1.0)
	l.light_energy = 2.4
	l.omni_range = 5.0
	add_child(l)
	var ribbon: MeshInstance3D = MeshInstance3D.new()
	_trail = ImmediateMesh.new()
	ribbon.mesh = _trail
	ribbon.top_level = true
	ribbon.material_override = _ribbon()
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ribbon.custom_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
	add_child(ribbon)
	ribbon.global_transform = Transform3D(Basis.IDENTITY, _from)
	_loop = AudioDirector.make_loop_3d("sickle_fly", self, -2.0)
	if _loop != null:
		_loop.play()


static func _edge() -> StandardMaterial3D:
	if _glow == null:
		_glow = StandardMaterial3D.new()
		_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow.albedo_color = Color(0.5, 0.72, 1.6, 0.85)
	return _glow


static func _ribbon() -> StandardMaterial3D:
	if _ribbon_mat == null:
		_ribbon_mat = _edge().duplicate() as StandardMaterial3D
		_ribbon_mat.albedo_color = Color(1, 1, 1, 1)
		_ribbon_mat.vertex_color_use_as_albedo = true
		_ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _ribbon_mat


## A crescent lying flat: two arcs that meet in points, sharp outside, a back to it inside.
static func crescent(r: float, thick: float) -> ArrayMesh:
	if _mesh != null and is_equal_approx(float(_mesh.get_meta("r", 0.0)), r):
		return _mesh
	const N: int = 26
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var outer: Array = []
	var inner: Array = []
	for i: int in N + 1:
		var a: float = lerpf(-2.2, 2.2, float(i) / N)
		outer.append(Vector3(cos(a) * r, 0, sin(a) * r))
		var b: float = lerpf(-PI * 0.62, PI * 0.62, float(i) / N)
		var t: float = float(i) / N
		var tip: Vector3 = outer[0] if i == 0 else (Vector3(cos(2.2) * r, 0, sin(2.2) * r) if i == N else Vector3.ZERO)
		inner.append(tip if i == 0 or i == N else Vector3(cos(b) * r * 0.74 - r * 0.3, 0, sin(b) * r * 0.88) * Vector3(1, 1, 1.0 - 0.0 * t))
	for i: int in N:
		var k0: float = sin(PI * i / N)
		var k1: float = sin(PI * (i + 1) / N)
		var m0: Vector3 = (outer[i] as Vector3).lerp(inner[i], 0.6)
		var m1: Vector3 = (outer[i + 1] as Vector3).lerp(inner[i + 1], 0.6)
		for s: float in [1.0, -1.0]:
			var u0: Vector3 = m0 + Vector3.UP * s * thick * 0.5 * k0
			var u1: Vector3 = m1 + Vector3.UP * s * thick * 0.5 * k1
			var quads: Array = [[outer[i], outer[i + 1], u1, u0], [u0, u1, inner[i + 1], inner[i]]]
			for q: Array in quads:
				for t: int in ([0, 1, 2, 0, 2, 3] if s > 0.0 else [0, 2, 1, 0, 3, 2]):
					st.add_vertex(q[t])
	st.generate_normals()
	var m: ArrayMesh = st.commit()
	m.set_meta("r", r)
	_mesh = m
	return m


func _physics_process(delta: float) -> void:
	if by == null or not is_instance_valid(by):
		queue_free()
		return
	_u += delta / maxf(0.2, fly_s)
	var home: Vector3 = by.global_position + Vector3.UP * 1.25
	var b: Vector2 = bow(_u, float(cfg.get("reach", 20.0)), float(cfg.get("bow", 3.4)) * _side)
	var to: Vector3 = _from + _fwd * b.x + _right * b.y + Vector3.UP * absf(b.y) * _tilt
	if _u > 0.5:
		to = to.lerp(home, smoothstep(0.5, 1.0, _u))
	if _u < 0.5:
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position, to, MASK_WALL))
		if not hit.is_empty():   # off a wall: the way back begins here
			_u = 1.0 - _u * 0.9
			_from = home
			to = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.2
			BossFx.burst("sparks", to, get_tree(), 1.0, 0.8)
			AudioDirector.play_3d("sickle_ring", to, -2.0, 0.08)
			var struck: Node = WeaponHolder.shootable_of(hit["collider"])
			if struck != null:
				WeaponHolder.notify_shot(struck, weapon_id, String(weapon_id).ends_with("_up"), by.player_id)
	_reap(global_position, to)
	global_position = to
	_spin.rotation.y += delta * 26.0 * _side
	_spin.rotation.x = 0.16 + _tilt
	_draw_trail()
	if _u >= 0.55 and to.distance_to(home) < CATCH_M or _u >= 1.15:
		_home()


## Everybody between two places of the blade is cut, once on the way out and once on the way back.
func _reap(a: Vector3, b: Vector3) -> void:
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir == null:
		return
	var leg: int = 1 if _u < 0.5 else 2
	for z: Zombie in dir.active_zombies():
		if int(_cut.get(z, 0)) == leg:
			continue
		var chest: Vector3 = z.global_position + Vector3.UP * (0.35 if z.is_crawler else 1.1)
		var near: Vector3 = Geometry3D.get_closest_point_to_segment(chest, a, b)
		var d: Vector3 = chest - near
		var boss: bool = Undertow.is_boss(z)
		if Vector2(d.x, d.z).length() > BODY_M + (0.7 if boss else 0.0) or absf(d.y) > (2.4 if boss else 1.2):
			continue
		_cut[z] = leg
		cuts += 1
		var dead: bool = z.take_damage(float(cfg.get("boss_damage", 1600.0)) if boss else damage, &"torso" if cuts % 2 else &"head", weapon_id, by.player_id, &"wonder")
		GLBus.enemy_hit_feedback.emit(by.player_id, dead, false)
		BossFx.burst("sparks", near, get_tree(), 0.4, 0.6)
	if leg == 1 and cuts > 0:
		AudioDirector.play_3d("sickle_cut", b, -8.0, 0.1)


func _draw_trail() -> void:
	var base: Vector3 = (_trail_node()).global_position
	_past.append(global_position - base)
	if _past.size() > 15:
		_past.remove_at(0)
	_trail.clear_surfaces()
	if _past.size() < 3:
		return
	_trail.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in _past.size():
		var k: float = float(i) / (_past.size() - 1)
		var along: Vector3 = (_past[mini(i + 1, _past.size() - 1)] - _past[maxi(0, i - 1)]).normalized()
		var side: Vector3 = along.cross(Vector3.UP).normalized() * 0.34 * k
		_trail.surface_set_color(Color(0.36, 0.55, 1.0, 0.55 * k * k))
		_trail.surface_add_vertex(_past[i] + side)
		_trail.surface_set_color(Color(0.36, 0.55, 1.0, 0.55 * k * k))
		_trail.surface_add_vertex(_past[i] - side)
	_trail.surface_end()


func _trail_node() -> Node3D:
	for c: Node in get_children():
		if c is MeshInstance3D:
			return c as Node3D
	return self


## Caught: a blade in the magazine again (only the first of a fan counts as the round that was fired).
func _home() -> void:
	if gun != null and by.weapons != null and by.weapons.slots.has(gun) and not by.weapons.mirror and gun.mag < gun.mag_size():
		gun.mag += 1
	if by.is_local:
		AudioDirector.play_2d("sickle_catch", -6.0, 0.05)
	queue_free()
