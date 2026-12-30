class_name Suncatcher
extends RefCounted
## T-624 (the owner, 30 December: "new moon weapons"): the SUNCATCHER, built on the Moon out of a mirror, a lens and a
## cell. Held, it lets the Sun out again: a beam that goes through everybody in its line to the first wall. It drinks
## light: whoever stands in the open with the Sun on him fills it, nobody else does. HIGH NOON (the Crucible) is wider,
## hotter and drinks faster. Numbers: weapons.json "sunbeam". One instance per WeaponHolder (made on first use), as the
## Lodestone's and the Undertow's are; the pure rules are static.

const MASK_WALL: int = 1 | (1 << 8)
const SUN_M: float = 160.0

var holder: WeaponHolder
var lit: bool = false            # the Sun is on the holder
var burning: bool = false
var _cd: float = 0.0
var _look: float = 0.0
var _fill: float = 0.0
var _tell: float = 0.0
var _beam: SunBeam
var _loop: AudioStreamPlayer3D
var _said: bool = false


func _init(h: WeaponHolder) -> void:
	holder = h


# ---------------------------------------------------------------- rules

static func cfg(w: WeaponInstance) -> Dictionary:
	return w.data.get("sunbeam", {})


static func tick_damage(round_hp: float, c: Dictionary) -> float:
	return maxf(float(c.get("flat", 90.0)), round_hp * float(c.get("health_frac", 0.11)))


## Charges after `delta` seconds of light: [into the magazine, into the reserve, what is left over of one] (pure).
static func drink(delta: float, rate: float, over: float, mag: int, mag_max: int, reserve: int, reserve_max: int) -> Array:
	var have: float = over + delta * rate
	var n: int = int(floorf(have))
	var into_mag: int = mini(n, maxi(0, mag_max - mag))
	var into_res: int = mini(n - into_mag, maxi(0, reserve_max - reserve))
	return [into_mag, into_res, have - n if mag < mag_max or reserve < reserve_max else 0.0]


## Is the Sun on `p`? The map's sun stands clear of everything over his head, and it is day where he is.
static func in_sun(p: Player) -> bool:
	if p == null or not p.is_inside_tree():
		return false
	var t: Terminator = p.get_tree().get_first_node_in_group(&"terminator") as Terminator
	if t != null and t.night_at(p.global_position):
		return false
	var map: Node = p.get_parent()
	var sun: DirectionalLight3D = map.get_node_or_null("Moon") as DirectionalLight3D
	if sun == null or sun.light_energy < 0.15 or not sun.visible:
		return false
	var eye: Vector3 = p.global_position + Vector3.UP * 1.9
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, eye + sun.global_basis.z * SUN_M, 1, [p.get_rid()])
	return p.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## A bot's beam: one tick of it from `from` along `fwd` (BotAim.fire paces them), drawn as the player's is; with the Sun
## on him he drinks between ticks.
static func bot_burn(p: Player, w: WeaponInstance, from: Vector3, fwd: Vector3) -> void:
	var c: Dictionary = cfg(w)
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var far: float = float(c.get("range", 48.0))
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + fwd * far, MASK_WALL, [p.get_rid()]))
	var reach: float = far if hit.is_empty() else from.distance_to(hit["position"])
	var dir: Array = []
	var d: ZombieDirector = p.get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if d != null:
		dir.append_array(d.active_zombies())
	strike(p, w, from, fwd, reach, dir, 1.0)
	if Engine.get_physics_frames() % 5 == 0 and in_sun(p):
		w.reserve = mini(w.reserve_max(), w.reserve + int(ceilf(float(c.get("fill_per_s", 6.0)) * 0.5)))
	var beam: SunBeam = p.get_meta("bot_beam", null) as SunBeam if is_instance_valid(p.get_meta("bot_beam", null)) else null
	if beam == null:
		beam = SunBeam.new()
		beam.wide = float(c.get("wide", 1.0))
		p.get_parent().add_child(beam)
		p.set_meta("bot_beam", beam)
	beam.left = 0.22
	beam.lay(from + fwd * 0.7 + Vector3.DOWN * 0.18, from + fwd * reach)


## Everybody in the beam's corridor burns for one tick.
static func strike(p: Player, w: WeaponInstance, from: Vector3, fwd: Vector3, reach: float, dir: Array, mult: float) -> void:
	var c: Dictionary = cfg(w)
	var pts: Array = []
	for z: Zombie in dir:
		pts.append(z.global_position + Vector3.UP * (0.35 if z.is_crawler else (1.6 if Undertow.is_boss(z) else 1.1)))
	var dmg: float = tick_damage(float(RoundManager.current_health()), c) * w.f("damage", 1.0) * mult
	for i: int in Undertow.pierce_line(from, fwd, pts, reach + 0.6, float(c.get("corridor_m", 0.62)), 99):
		var z: Zombie = dir[i] as Zombie
		var boss: bool = Undertow.is_boss(z)
		var dead: bool = z.take_damage(float(c.get("boss_dps", 1500.0)) / float(c.get("ticks_per_s", 10.0)) if boss else dmg, &"torso", w.id, p.player_id, &"wonder")
		if not dead and not boss:
			z.ignite(dmg * 1.5, 1.6, p.player_id, 0)
		GLBus.enemy_hit_feedback.emit(p.player_id, dead, false)


# ---------------------------------------------------------------- the tick

func tick(w: WeaponInstance, delta: float, held: bool, pressed: bool) -> void:
	var c: Dictionary = cfg(w)
	_cd -= delta
	_look -= delta
	if _look <= 0.0:
		_look = 0.4
		lit = in_sun(holder.player)
		if lit and not _said and holder.player.is_local and not holder.player.is_bot and w.mag < w.mag_size():
			_said = true
			AudioDirector.play_2d("sun_drink", -8.0)
	if pressed and w.mag <= 0:
		if w.reserve > 0:
			holder.start_reload()
		else:
			AudioDirector.play_2d("gun_dry", -4.0)
	var on: bool = held and w.mag > 0 and not holder._reloading
	if on:
		while _cd <= 0.0 and w.mag > 0:
			_cd += 1.0 / maxf(1.0, float(c.get("ticks_per_s", 10.0)))
			_burn(w, c)
	else:
		_cd = maxf(_cd, 0.0)
		if lit:
			var got: Array = drink(delta, float(c.get("fill_per_s", 6.0)), _fill, w.mag, w.mag_size(), w.reserve, w.reserve_max())
			w.mag += int(got[0])
			w.reserve += int(got[1])
			_fill = float(got[2])
	_show(on, w, c)


func _burn(w: WeaponInstance, c: Dictionary) -> void:
	var p: Player = holder.player
	var cam: Camera3D = p.camera
	if not PerkManager.round_saved(p.player_id, w):
		w.mag -= 1
	holder._fired_this_frame = true
	var fwd: Vector3 = -cam.global_basis.z
	var reach: float = _reach(cam, fwd, float(c.get("range", 48.0)))
	strike(p, w, cam.global_position, fwd, reach, holder._director_zombies(), PerkManager.shot_mult(p.player_id, holder.ads_t >= 0.95))
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + fwd * (reach + 0.4), MASK_WALL | (1 << 3), [p.get_rid()])
	q.collide_with_areas = true
	var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and not hit["collider"] is Hitbox:
		var struck: Node = WeaponHolder.shootable_of(hit["collider"])
		if struck != null:
			WeaponHolder.notify_shot(struck, w.id, w.upgraded, p.player_id)
	p.add_recoil(0.05)
	_tell -= 1.0
	if _tell <= 0.0:
		_tell = 3.0
		GLBus.mark_shot(p.player_id, false)
		GLBus.weapon_fired.emit(p.player_id, w.id, w.upgraded, cam.global_position, fwd)
		holder._report_fire(0, w.id, cam.global_position, cam.global_position + fwd * reach)
	holder._ammo_warnings(w)
	if w.mag <= 0 and w.reserve > 0:
		holder.start_reload()


func _reach(cam: Camera3D, fwd: Vector3, far: float) -> float:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + fwd * far, MASK_WALL, [holder.player.get_rid()])
	var hit: Dictionary = holder.player.get_world_3d().direct_space_state.intersect_ray(q)
	return far if hit.is_empty() else cam.global_position.distance_to(hit["position"])


func _show(on: bool, w: WeaponInstance, c: Dictionary) -> void:
	burning = on
	if on and _beam == null:
		_beam = SunBeam.new()
		_beam.wide = float(c.get("wide", 1.0))
		holder.player.get_parent().add_child(_beam)
		_loop = AudioDirector.make_loop_3d("sun_beam", _beam, -3.0)
		if _loop != null:
			_loop.play()
	if _beam == null:
		return
	if not is_instance_valid(_beam):
		_beam = null
		return
	if not on:
		_beam.fade()
		_beam = null
		return
	var cam: Camera3D = holder.player.camera
	var fwd: Vector3 = -cam.global_basis.z
	var muzzle: Vector3 = cam.global_position + cam.global_basis * Vector3(lerpf(0.17, 0.0, holder.ads_t), lerpf(-0.15, -0.09, holder.ads_t), -0.75)
	_beam.lay(muzzle, cam.global_position + fwd * _reach(cam, fwd, float(c.get("range", 48.0))))
	if w.mag % 9 == 0:
		_beam.wide = float(c.get("wide", 1.0))


## The gun is put away or its holder is gone.
func stop() -> void:
	burning = false
	if _beam != null and is_instance_valid(_beam):
		_beam.fade()
	_beam = null


# ---------------------------------------------------------------- what is seen of it

class SunBeam:
	extends Node3D
	var wide: float = 1.0
	var left: float = INF            # a bot's: seconds until it goes out unless it is laid again
	var _parts: Array[MeshInstance3D] = []
	var _mats: Array[StandardMaterial3D] = []
	var _end: OmniLight3D
	var _flare: MeshInstance3D
	var _t: float = 0.0
	var _gone: float = -1.0
	var _spark: float = 0.0

	func _ready() -> void:
		# (narrow at the muzzle: seen from behind the gun a wide open end is a disc in the holder's face)
		for e: Array in [[0.022, Color(1.0, 0.98, 0.9, 1.0), 0.01], [0.07, Color(1.0, 0.75, 0.3, 0.5), 0.016], [0.17, Color(1.0, 0.45, 0.1, 0.16), 0.024]]:
			var cm: CylinderMesh = CylinderMesh.new()
			cm.top_radius = float(e[0])
			cm.bottom_radius = float(e[2])
			cm.height = 1.0
			cm.radial_segments = 20
			cm.cap_top = false
			cm.cap_bottom = false
			var m: StandardMaterial3D = StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.albedo_color = e[1]
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = cm
			mi.material_override = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_parts.append(mi)
			_mats.append(m)
		_end = OmniLight3D.new()
		_end.light_color = Color(1.0, 0.72, 0.35)
		_end.light_energy = 7.0
		_end.omni_range = 9.0
		add_child(_end)
		_flare = MeshInstance3D.new()
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(1.5, 1.5)
		_flare.mesh = qm
		var fm: StandardMaterial3D = _mats[0].duplicate() as StandardMaterial3D
		fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		var g: GradientTexture2D = GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(0.5, 0.0)
		g.gradient = Gradient.new()
		g.gradient.set_color(0, Color(1.0, 0.9, 0.62, 1.0))
		g.gradient.set_color(1, Color(1.0, 0.4, 0.05, 0.0))
		fm.albedo_texture = g
		_flare.material_override = fm
		_flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_flare)

	func lay(a: Vector3, b: Vector3) -> void:
		global_position = a
		var d: Vector3 = b - a
		var long: float = maxf(0.1, d.length())
		var up: Vector3 = d / long
		var side: Vector3 = up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
		for i: int in _parts.size():
			var k: float = wide * (1.0 + 0.16 * sin(_t * (47.0 + 13.0 * i)))
			_parts[i].transform = Transform3D(Basis(side * k, up * long, side.cross(up) * k), d * 0.5)
		_end.position = d - up * 0.35
		_flare.position = d - up * 0.12

	func _process(delta: float) -> void:
		_t += delta
		left -= delta
		if left <= 0.0:
			fade()
		_flare.scale = Vector3.ONE * wide * (0.9 + 0.25 * sin(_t * 61.0))
		_spark -= delta
		if _gone < 0.0 and _spark <= 0.0:
			_spark = 0.09
			BossFx.burst("embers", _flare.global_position, get_tree(), 0.7, 0.7)
		if _gone >= 0.0:
			_gone += delta
			var k: float = 1.0 - _gone / 0.14
			if k <= 0.0:
				queue_free()
				return
			_end.light_energy = 7.0 * k
			for m: StandardMaterial3D in _mats:
				m.albedo_color.a *= k

	func fade() -> void:
		if _gone < 0.0:
			_gone = 0.0
