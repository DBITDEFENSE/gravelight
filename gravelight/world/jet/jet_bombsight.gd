class_name JetBombsight
extends Node3D
## UPDATE 27 (T-365): the bomb sight. Numbers: jet_weapons.json `bombsight` (and jet.json `bombs`: drag, radius).
##
##   the point   where a bomb dropped now lands: the bomb's own step (JetFlight.JetBomb: gravity, then drag, then the
##               move, on the physics tick) from the drop point at the jet's velocity, swept over the real ground: the
##               open country's height each step and one ray per chunk_s against the jet's ground mask (the world, the
##               doors, any collider there: the airship's spine deck), so the prediction is the bomb's own path, not a
##               flat estimate (JetRules.bomb_impact remains the coarse one; predict() is its exact sibling).
##   the ring    on the ground at that point, the blast's size, facing the ground's normal, drawn over everything;
##               hot (red) when a hostile (a jet_target or one of the dead) is inside the blast, else gold. On the levels
##               in drop_cue the HUD also says DROP.
##   the stick   bombs let go no more than stick_gap_s apart are one stick; once every one has burst and settle_s
##               has passed the HUD shows the result for result_s: the kills and targets hit, or a miss.
##   the view    jet_bomb_view: a camera a few metres under the jet looking down at the point (its own Camera3D;
##               JetCamera is left as it is and made current again when the view closes).

const HOT: Color = Color(0.95, 0.27, 0.2, 0.9)
const COOL: Color = Color(0.95, 0.82, 0.45, 0.8)

var weapons: Node = null                 # the JetWeapons mod
var flight: JetFlight = null
var bc: Dictionary = {}                  # jet_weapons.json bombsight
var bombs_c: Dictionary = {}             # jet.json bombs
var impact: Vector3 = Vector3.INF
var impact_t: float = 0.0
var impact_n: Vector3 = Vector3.UP
var hot: bool = false
var hot_count: int = 0
var view_on: bool = false
var for_state: Array = []                # [position, velocity] of the jet the point was worked out for (stale when it moved)
# the stick
var stick_open: bool = false
var stick_bombs: int = 0
var stick_burst: int = 0
var stick_kills: int = 0
var stick_hits: int = 0
var result_text: String = ""
var result_good: bool = false
var result_left: float = 0.0
var sticks: Array = []                   # every closed stick: {"bombs", "kills", "hits"} (tests, smokes)
var _clock: float = 0.0
var _last_drop: float = -INF
var _last_burst: float = -INF
var _ring: MeshInstance3D = null
var _mat: StandardMaterial3D = null
var _cam: Camera3D = null
var _killed_cb: Callable = Callable()
var predictions: int = 0                 # T-373: full predictions made (tests, the tool)
var _since: int = 0                      # T-373: ticks since the last full prediction
var _flat_at: Vector3 = Vector3.INF      # T-373: the flat drop to the predicted point's height, for the jet then
var _flat_t: float = 0.0


func _init() -> void:
	name = "JetBombsight"
	top_level = true
	bc = GLData.table("jet_weapons").get("bombsight", {})
	bombs_c = GLData.table("jet").get("bombs", {})


func _ready() -> void:
	global_transform = Transform3D.IDENTITY
	_killed_cb = _on_killed
	GLBus.enemy_killed.connect(_killed_cb)
	if flight != null and flight.hud != null and DisplayServer.get_name() != "headless":
		_build_ring()


func _exit_tree() -> void:
	if _killed_cb.is_valid() and GLBus.enemy_killed.is_connected(_killed_cb):
		GLBus.enemy_killed.disconnect(_killed_cb)
	close_view()


# ================================================================== the prediction (pure but for the queries)

## The bomb's own path from `from` at `v` (gravity `g`, drag `drag`, steps of `dt`), swept over the ground: the open
## country (`terrain`: LandscapeTerrain heights each step) and one ray per `chunk_s` against `mask` (excluding
## `exclude`). [point, seconds, normal]; [INF, max_s, UP] when nothing is met within `max_s`.
## T-373 (UPDATE 27b, flight performance): the same answer at a fraction of the cost. The path is walked a chunk at a
## time from the step's closed form (the bomb's step, gravity then drag then the move, summed exactly: _bomb_at), and
## the open country is sampled step by step only in a chunk whose lower end is not clear of the highest the ground can
## stand under it (JetPerf.terrain_cap_box: a cached bound per 50 m cell); one ray per chunk as before. The step by step
## sweep (predict_stepwise) sampled the terrain every step of a fall: 370 to 1,200 samples a tick, 3 to 45 ms, the most
## in a fast climb (the bomb's arc goes up first, so its fall is long). JetPerf.disabled (the A/B) uses the old sweep.
static func predict(ctx: Node3D, from: Vector3, v: Vector3, g: float, drag: float, dt: float, chunk_s: float, max_s: float,
		mask: int, exclude: Array, terrain: bool) -> Array:
	if JetPerf.disabled:
		return predict_stepwise(ctx, from, v, g, drag, dt, chunk_s, max_s, mask, exclude, terrain)
	var space: PhysicsDirectSpaceState3D = ctx.get_world_3d().direct_space_state if ctx != null and ctx.is_inside_tree() else null
	var per: int = maxi(1, int(round(chunk_s / dt)))
	var kmax: int = int(ceil(max_s / dt - 0.0001))
	var a: float = 1.0 - drag * dt
	var gdt: float = g * dt
	# the fall speeds up all the way (slower than the drag's limit): each chunk's lowest point is one of its ends
	var concave: bool = a >= 1.0 or v.y >= -gdt * a / (1.0 - a)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
	q.collision_mask = mask
	q.exclude = exclude
	var k0: int = 0
	var p0: Vector3 = from
	while k0 < kmax:
		var k1: int = mini(k0 + per, kmax)
		var p1: Vector3 = _bomb_at(from, v, gdt, a, dt, k1)
		if terrain and (not concave or minf(p0.y, p1.y) <= JetPerf.terrain_cap_box(p0.x, p0.z, p1.x, p1.z)):
			# near the ground: the bomb's own steps through this chunk, the open country at each
			var vel: Vector3 = _bomb_vel(v, gdt, a, k0)
			var p: Vector3 = p0
			for k: int in range(k0 + 1, k1 + 1):
				vel += Vector3.DOWN * g * dt
				vel -= vel * drag * dt
				var np: Vector3 = p + vel * dt
				var th: float = LandscapeTerrain.ground_height(np.x, np.z)
				JetPerf.terrain += 1
				if np.y <= th:
					var hit_t: Array = _ray(space, q, p0, np)
					if not hit_t.is_empty():
						return [hit_t[0], float(k) * dt, hit_t[1]]
					return [Vector3(np.x, th, np.z), float(k) * dt, Vector3.UP]
				p = np
		if k1 % per == 0:
			var hit: Array = _ray(space, q, p0, p1)
			if not hit.is_empty():
				return [hit[0], float(k1) * dt, hit[1]]
		p0 = p1
		k0 = k1
	return [Vector3.INF, max_s, Vector3.UP]


## Where the bomb's step (vel += g dt down, vel -= vel drag dt, pos += vel dt) puts it after `k` steps from `from` at
## `v`: the sums of the step in closed form (doubles), `a` = 1 - drag dt, `gdt` = g dt.
static func _bomb_at(from: Vector3, v: Vector3, gdt: float, a: float, dt: float, k: int) -> Vector3:
	var s1: float = float(k)
	var s2: float = float(k) * float(k + 1) * 0.5
	if absf(1.0 - a) > 1e-12:
		s1 = a * (1.0 - pow(a, k)) / (1.0 - a)
		s2 = a / (1.0 - a) * (float(k) - s1)
	return Vector3(from.x + dt * v.x * s1, from.y + dt * (v.y * s1 - gdt * s2), from.z + dt * v.z * s1)


## The bomb's velocity after `k` steps (see _bomb_at).
static func _bomb_vel(v: Vector3, gdt: float, a: float, k: int) -> Vector3:
	var ak: float = pow(a, k)
	var s1: float = float(k) if absf(1.0 - a) <= 1e-12 else a * (1.0 - ak) / (1.0 - a)
	return Vector3(v.x * ak, v.y * ak - gdt * s1, v.z * ak)


## UPDATE 27's sweep, step by step (JetPerf.disabled; the tests compare the two).
static func predict_stepwise(ctx: Node3D, from: Vector3, v: Vector3, g: float, drag: float, dt: float, chunk_s: float, max_s: float,
		mask: int, exclude: Array, terrain: bool) -> Array:
	var space: PhysicsDirectSpaceState3D = ctx.get_world_3d().direct_space_state if ctx != null and ctx.is_inside_tree() else null
	var p: Vector3 = from
	var vel: Vector3 = v
	var t: float = 0.0
	var chunk_from: Vector3 = from
	var per: int = maxi(1, int(round(chunk_s / dt)))
	var k: int = 0
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
	q.collision_mask = mask
	q.exclude = exclude
	while t < max_s:
		vel += Vector3.DOWN * g * dt
		vel -= vel * drag * dt
		var np: Vector3 = p + vel * dt
		t += dt
		k += 1
		if terrain:
			var th: float = LandscapeTerrain.ground_height(np.x, np.z)
			JetPerf.terrain += 1
			if np.y <= th:
				# (the bomb's own rule: it bursts on the open country where the step ends)
				var hit_t: Array = _ray(space, q, chunk_from, np)
				if not hit_t.is_empty():
					return [hit_t[0], t, hit_t[1]]
				return [Vector3(np.x, th, np.z), t, Vector3.UP]
		if k % per == 0 or np.y < from.y - 4000.0:
			var hit: Array = _ray(space, q, chunk_from, np)
			if not hit.is_empty():
				return [hit[0], t, hit[1]]
			chunk_from = np
		p = np
	return [Vector3.INF, max_s, Vector3.UP]


static func _ray(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, a: Vector3, b: Vector3) -> Array:
	if space == null:
		return []
	q.from = a
	q.to = b
	var hit: Dictionary = space.intersect_ray(q)
	JetPerf.rays += 1
	if hit.is_empty():
		return []
	return [hit["position"], hit.get("normal", Vector3.UP)]


## Where a bomb let go from `flight` now leaves the airframe, and with what velocity (JetFlight.drop_bomb's).
static func drop_state(f: JetFlight) -> Array:
	return [f.xf_now() * JetFlight.BOMB_DROP_POINT, f.s.velocity()]


## The point for `f` this tick: [point, seconds, normal].
static func predict_for(f: JetFlight, c: Dictionary, bombs_cfg: Dictionary) -> Array:
	var ds: Array = drop_state(f)
	var excl: Array = []
	if f.pilot != null and is_instance_valid(f.pilot):
		excl = [f.pilot.get_rid()]
	var h: JetHub = JetHub.find(f.get_tree()) if f.is_inside_tree() else null
	return predict(f, ds[0], ds[1], JetFlight.JetBomb.G, float(bombs_cfg.get("drag", 0.02)),
		1.0 / maxf(1.0, float(Engine.physics_ticks_per_second)), float(c.get("chunk_s", 0.25)), float(c.get("max_s", 30.0)),
		JetFlight.MASK_GROUND, excl, h != null and h.terrain)


## The blast's radius for the pilot's bombs (Rocket Man widens it the way Explosion.detonate does).
func blast_radius() -> float:
	var pid: int = flight.pilot.player_id if flight != null and flight.pilot != null and is_instance_valid(flight.pilot) else 0
	return float(bombs_c.get("radius", 9.0)) * PerkManager.explosive_mults(pid).y


# ================================================================== the tick (JetWeapons.jet_step)

func step(dt: float) -> void:
	_clock += dt
	if result_left > 0.0:
		result_left = maxf(0.0, result_left - dt)
	_close_stick_if_done()
	_since += 1
	if _since < every_ticks() and carry():
		return
	refresh()


## T-373: ticks between full predictions: 1 with the bomb view open (or JetPerf.disabled), else jet_perf.json
## bombsight.predict_hz (at the physics rate).
func every_ticks() -> int:
	if view_on or JetPerf.disabled:
		return 1
	var hz: float = float((JetPerf.cfg().get("bombsight", {}) as Dictionary).get("predict_hz", 15.0))
	return maxi(1, int(round(float(Engine.physics_ticks_per_second) / maxf(1.0, hz))))


## T-373: between full predictions the point is carried by the jet's own change: the predicted point moved by how far
## the bomb's drop to that point's height (in closed form, no rays, no terrain) moves from the jet then to the jet now.
## Its position, velocity, climb and attitude all count; what it leaves out is the ground's change under the moved
## point over a few ticks. False when there is nothing to carry (no point, or the flat drop is not found): predict.
func carry() -> bool:
	if not impact.is_finite() or not _flat_at.is_finite() or flight == null or not is_instance_valid(flight) 			or flight.phase != JetFlight.Phase.AIR or flight.bombs <= 0:
		return false
	var ds: Array = drop_state(flight)
	var r: Array = flat_drop(ds[0], ds[1], impact.y)
	if r.is_empty():
		return false
	var at: Vector3 = r[0]
	impact += Vector3(at.x - _flat_at.x, 0.0, at.z - _flat_at.z)
	impact_t += float(r[1]) - _flat_t
	_flat_at = at
	_flat_t = float(r[1])
	for_state = [flight.s.pos, flight.s.velocity()]
	hot_count = hostiles_in_blast(impact, blast_radius())   # (the cue follows the carried point, every tick)
	hot = hot_count > 0
	JetPerf.warm_cap_line(Vector2(impact.x, impact.z), Vector2(ds[0].x, ds[0].z))   # (the next prediction's cells)
	return true


## T-373: where a bomb let go at `from` with `v` comes down to the height `y` over flat ground (the bomb's own step,
## JetFlight.JetBomb, in closed form): [point, seconds], or [] when it does not within bombsight.max_s.
func flat_drop(from: Vector3, v: Vector3, y: float) -> Array:
	var dt: float = 1.0 / maxf(1.0, float(Engine.physics_ticks_per_second))
	var drag: float = float(bombs_c.get("drag", 0.02))
	var a: float = 1.0 - drag * dt
	var gdt: float = JetFlight.JetBomb.G * dt
	var kmax: int = int(ceil(float(bc.get("max_s", 30.0)) / dt - 0.0001))
	# the top of the arc: the first step whose velocity points down (it only ever turns down)
	var lo: int = 0
	var hi: int = kmax
	if _bomb_vel(v, gdt, a, 0).y > 0.0:
		while lo < hi:
			var mid: int = (lo + hi) / 2
			if _bomb_vel(v, gdt, a, mid).y > 0.0:
				lo = mid + 1
			else:
				hi = mid
	# past the top it falls all the way: the first step at or under y
	var k0: int = lo
	if _bomb_at(from, v, gdt, a, dt, kmax).y > y:
		return []
	hi = kmax
	while lo < hi:
		var mid2: int = (lo + hi) / 2
		if _bomb_at(from, v, gdt, a, dt, mid2).y > y:
			lo = mid2 + 1
		else:
			hi = mid2
	if lo <= 0 or lo < k0:
		return [from, 0.0]
	var p1: Vector3 = _bomb_at(from, v, gdt, a, dt, lo)
	var p0: Vector3 = _bomb_at(from, v, gdt, a, dt, lo - 1)
	var f: float = clampf((p0.y - y) / maxf(1e-6, p0.y - p1.y), 0.0, 1.0)
	return [p0.lerp(p1, f), (float(lo - 1) + f) * dt]


## The point, the ring's colour and the cue for the jet as it is now.
func refresh() -> void:
	if flight == null or not is_instance_valid(flight) or flight.phase != JetFlight.Phase.AIR or flight.bombs <= 0:
		for_state = []
		impact = Vector3.INF
		_flat_at = Vector3.INF
		hot = false
		hot_count = 0
		return
	var r: Array = predict_for(flight, bc, bombs_c)
	predictions += 1
	_since = 0
	for_state = [flight.s.pos, flight.s.velocity()]
	impact = r[0]
	impact_t = float(r[1])
	impact_n = r[2]
	_flat_at = Vector3.INF
	if impact.is_finite():
		var ds: Array = drop_state(flight)
		var fd: Array = flat_drop(ds[0], ds[1], impact.y)
		if not fd.is_empty():
			_flat_at = fd[0]
			_flat_t = float(fd[1])
	hot_count = hostiles_in_blast(impact, blast_radius()) if impact.is_finite() else 0
	hot = hot_count > 0


## T-373: the point as the frame being drawn shows it: worked out on the tick, moved along with the drawn jet
## (JetFlight.drawn_shift, on the flat). Left where the tick put it, it jumped back a tick's travel every tick against a
## jet and a camera drawn between ticks: a judder that grew with the speed.
func impact_drawn() -> Vector3:
	if not impact.is_finite() or flight == null or not is_instance_valid(flight):
		return impact
	var d: Vector3 = flight.drawn_shift()
	return impact + Vector3(d.x, 0.0, d.z)


## Is the point worked out for the jet as it is now (not before it moved, was placed, or its velocity changed)?
func is_current() -> bool:
	return for_state.size() == 2 and flight != null and is_instance_valid(flight) and for_state[0] == flight.s.pos and for_state[1] == flight.s.velocity()


## Hostiles inside a blast of `radius` at `at`: the dead (the flight's view of them) and the hostile jet_targets.
func hostiles_in_blast(at: Vector3, radius: float) -> int:
	var n: int = 0
	if flight != null and is_instance_valid(flight) and flight.is_inside_tree():
		for v: Variant in flight._zombies():
			var z: Zombie = (v if is_instance_valid(v) else null) as Zombie
			if z != null and is_instance_valid(z) and z.is_active() and (z.global_position + Vector3.UP * 0.9).distance_to(at) <= radius:
				n += 1
		for t: Variant in JetTargets.all(flight.get_tree()):
			var d: Dictionary = JetTargets.info(t)
			if bool(d["hostile"]) and (d["pos"] as Vector3).distance_to(at) <= radius + float(d["radius"]):
				n += 1
	return n


## Show the DROP cue now? (A hostile in the blast, on a level that has it.)
func drop_cue() -> bool:
	return hot and bool(JetAssist.f(flight, bc, "drop_cue", false))


# ================================================================== the stick

func on_drop() -> void:
	if not stick_open or _clock - _last_drop > float(bc.get("stick_gap_s", 1.6)):
		if stick_open:
			_finish_stick()
		stick_open = true
		stick_bombs = 0
		stick_burst = 0
		stick_kills = 0
		stick_hits = 0
	stick_bombs += 1
	_last_drop = _clock


func on_burst(_at: Vector3, target_hits: Vector2i) -> void:
	if not stick_open:
		return
	stick_burst += 1
	stick_hits += target_hits.x
	stick_kills += target_hits.y
	_last_burst = _clock


func _on_killed(_enemy: StringName, _limb: StringName, weapon: StringName, by: int) -> void:
	if not stick_open or weapon != &"jet_bomb" or flight == null or flight.pilot == null or not is_instance_valid(flight.pilot):
		return
	if by == flight.pilot.player_id:
		stick_kills += 1
		stick_hits += 1


func _close_stick_if_done() -> void:
	if stick_open and stick_burst >= stick_bombs and _clock - _last_burst >= float(bc.get("settle_s", 1.2)):
		_finish_stick()


func _finish_stick() -> void:
	stick_open = false
	sticks.append({"bombs": stick_bombs, "kills": stick_kills, "hits": stick_hits})
	result_good = stick_hits > 0 or stick_kills > 0
	if stick_kills > 0:
		result_text = "HIT: %d KILL%s" % [stick_kills, "" if stick_kills == 1 else "S"]
	elif stick_hits > 0:
		result_text = "HIT"
	else:
		result_text = "MISS"
	result_left = float(bc.get("result_s", 3.5))


# ================================================================== the ring and the view (the local pilot only)

func _build_ring() -> void:
	var segs: int = int(bc.get("ring_segments", 48))
	var w: float = float(bc.get("ring_width", 0.12))
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring: Vector2 in [Vector2(1.0, 1.0 - w), Vector2(0.18, 0.08)]:
		for i: int in segs:
			var a0: float = TAU * float(i) / float(segs)
			var a1: float = TAU * float(i + 1) / float(segs)
			var o0: Vector3 = Vector3(cos(a0), 0.0, sin(a0))
			var o1: Vector3 = Vector3(cos(a1), 0.0, sin(a1))
			st.add_vertex(o0 * ring.x)
			st.add_vertex(o1 * ring.x)
			st.add_vertex(o0 * ring.y)
			st.add_vertex(o0 * ring.y)
			st.add_vertex(o1 * ring.x)
			st.add_vertex(o1 * ring.y)
	# the four ticks of a crosshair across the blast
	for k: int in 4:
		var d: Vector3 = Vector3(cos(PI * 0.5 * k), 0.0, sin(PI * 0.5 * k))
		var s: Vector3 = Vector3(-d.z, 0.0, d.x) * w * 0.35
		var a: Vector3 = d * 0.3
		var b: Vector3 = d * (1.0 - w)
		st.add_vertex(a - s)
		st.add_vertex(b - s)
		st.add_vertex(b + s)
		st.add_vertex(a - s)
		st.add_vertex(b + s)
		st.add_vertex(a + s)
	_ring = MeshInstance3D.new()
	_ring.mesh = st.commit()
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.no_depth_test = true
	_mat.disable_fog = true
	_mat.albedo_color = COOL
	_ring.material_override = _mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func toggle_view() -> void:
	if view_on:
		close_view()
		return
	if flight == null or flight.cam == null or not is_instance_valid(flight.cam):
		return
	if _cam == null:
		_cam = Camera3D.new()
		_cam.near = 0.1
		_cam.far = 6000.0
		_cam.fov = float(bc.get("view_fov", 42.0))
		_cam.cull_mask = flight.cam.cull_mask
		_cam.add_to_group(&"flight_camera")   # (FlightView: the map drawn for the air under this camera too)
		add_child(_cam)
	view_on = true
	_place_cam()
	_cam.make_current()


func close_view() -> void:
	if not view_on:
		return
	view_on = false
	if _cam != null and is_instance_valid(_cam):
		_cam.current = false
	if flight != null and is_instance_valid(flight) and flight.cam != null and is_instance_valid(flight.cam):
		flight.cam.make_current()


func _place_cam() -> void:
	if _cam == null or flight == null:
		return
	var xf: Transform3D = flight._xf_draw if flight._xf_draw_ok else flight.xf_now()
	var at: Vector3 = xf.origin + Vector3.DOWN * float(bc.get("view_below_m", 3.0))
	var flat: Vector3 = Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z)
	flat = flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD
	var look: Vector3 = impact if impact.is_finite() else at + Vector3.DOWN * 100.0 + flat * 40.0
	if (look - at).length() < 0.5:
		look = at + Vector3.DOWN
	var dir: Vector3 = (look - at).normalized()
	var up: Vector3 = flat if absf(dir.dot(flat)) < 0.98 else Vector3.UP
	_cam.global_transform = Transform3D(Basis.looking_at(dir, up), at)


func _process(_delta: float) -> void:
	if view_on:
		if flight == null or not is_instance_valid(flight) or flight.phase != JetFlight.Phase.AIR:
			close_view()
		else:
			_place_cam()
	if _ring == null:
		return
	_ring.visible = impact.is_finite()
	if not _ring.visible:
		return
	var n: Vector3 = impact_n.normalized() if impact_n.length() > 0.1 else Vector3.UP
	var x: Vector3 = n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	var z: Vector3 = x.cross(n).normalized()
	var r: float = blast_radius()
	_ring.global_transform = Transform3D(Basis(x * r, n, z * r), impact_drawn() + n * float(bc.get("ring_lift_m", 0.4)))
	_mat.albedo_color = HOT if hot else COOL
