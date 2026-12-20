extends Node3D
## T-420 (Claude Zombies UPDATE 36 §7, "the snatch"): the Nachtmahr on foot. It circles high over one player on
## Map 0's surface (a screech, its shadow on the ground, the squad's callout), dives (the window to shoot it), takes
## them by the shoulders and climbs. Kill it low: it crashes with you. Kill it high: it lets go and you fall (DEPLOY:
## SnatchFall). Leave it alive: it drops you on purpose, over the horde. Numbers: data/gravelight/snatch.json.
## Model: the jet's Nachtmahr (assets/ours/world/nachtmahr; WingL / WingR flap, Eyes is its face).
##
## Online: the host simulates it (spawned with Net.session.spawn_dynamic, so every peer has a copy with the same
## path) and mirrors its pose; shots on its two hit areas (Body, Face) reach the host through WeaponHolder's
## shootable path. The victim's own machine moves the victim's body (Player.begin_carry(self) on that machine's
## copy) and owns everything they see and hear; the rest see them dangling under it.

enum St { CIRCLE, DIVE, CARRY, FALLING, LEAVE }

const HitArea := preload("res://gravelight/enemies/snatch_hit.gd")
const Fall := preload("res://gravelight/world/snatch_fall.gd")

var victim_pid: int = 0
var caller_pid: int = 0           # the squadmate who calls it (the host picks; rides the circle cue)
var state: int = St.CIRCLE
var hp: float = 520.0
var lift_ground: float = 0.0     # the ground under the victim when it took them (heights are over this)
var outcome: String = ""          # crash | fall | drop | gone (tests)
var manual: bool = false          # tests: step() by hand
var host_override: bool = false   # tests: act as the host without a session
var _t: float = 0.0
var _orbit: float = 0.0
var _flap: float = 0.0
var _flinch: float = 0.0
var _model: Node3D
var _wing_l: Node3D
var _wing_r: Node3D
var _eyes: Node3D
var _jaw: Node3D                  # the T-420 model's parts: the jaw unhinges while it carries you, the eyes roll
var _eye_l: Node3D
var _eye_r: Node3D
var _eye_t: float = 0.0
var _eye_aim: Vector2 = Vector2.ZERO
var _shadow: MeshInstance3D
var _face_area: Area3D
var _body_area: Area3D
var _net_at: Vector3 = Vector3.INF
var _net_t: float = 0.0
var _bot_t: float = 0.0
var _called: bool = false
var _carrying: Player = null      # the body this machine moves (its owner's machine only)
var _wind: AudioStreamPlayer
var _beat_prev: float = 0.0
var _drop_dir: Vector3 = Vector3.FORWARD
var _drift: Vector3 = Vector3.ZERO
var vel: Vector3 = Vector3.ZERO


static func cfg() -> Dictionary:
	return GLData.table("snatch")


func _ready() -> void:
	add_to_group(&"snatchers")
	add_to_group(&"play_space")
	set_meta(&"no_ads", true)   # carried, you fire from the hip (Player reads it off its carry)
	hp = float(cfg().health.hp)
	_model = WorldArt.instance("nachtmahr") if WorldArt.has("nachtmahr") else Nachtmahr._fallback_model()
	add_child(_model)
	_wing_l = WorldArt.part(_model, "WingL")
	_wing_r = WorldArt.part(_model, "WingR")
	_eyes = WorldArt.part(_model, "Eyes")
	_jaw = WorldArt.part(_model, "Jaw")
	_eye_l = WorldArt.part(_model, "EyeBallL")
	_eye_r = WorldArt.part(_model, "EyeBallR")
	_body_area = _hit_area("Body", BoxShape3D.new(), false)
	(_body_area.get_child(0).shape as BoxShape3D).size = Vector3(1.0, 0.9, 1.7)
	var sph := SphereShape3D.new()
	sph.radius = 0.3
	_face_area = _hit_area("Face", sph, true)
	_shadow = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 1.7
	disc.bottom_radius = 1.7
	disc.height = 0.02
	_shadow.mesh = disc
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0, 0, 0, 0.0)
	_shadow.material_override = m
	_shadow.top_level = true
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)
	_orbit = randf() * TAU


## BoundsGuard's question (group play_space): a body in its hands is up there on purpose.
func play_space_has(p: Player) -> bool:
	return p != null and p.carry == self


func _hit_area(nm: String, shape: Shape3D, face: bool) -> Area3D:
	var a: Area3D = HitArea.new()
	a.name = nm
	a.set("face", face)
	a.collision_layer = Hitbox.LAYER_HITBOX
	a.collision_mask = 0
	a.monitoring = false
	var cs := CollisionShape3D.new()
	cs.shape = shape
	a.add_child(cs)
	add_child(a)
	return a


func is_host() -> bool:
	return host_override or Net.is_authority()


func victim() -> Player:
	var map: Node = get_parent()
	while map != null and not (map is MapRoot):
		map = map.get_parent()
	if map == null:
		for p: Node in get_tree().get_nodes_in_group(&"players"):
			if p is Player and (p as Player).player_id == victim_pid:
				return p as Player
		return null
	return (map as MapRoot).players.get(victim_pid) as Player


## The machine that moves this body: its owner (a human's own machine; the host for a bot).
static func owns(p: Player) -> bool:
	return p != null and is_instance_valid(p) and (p.is_local or (p.is_bot and Net.is_authority()))


## Pure: what killing it at `agl` metres over the ground does to the one it carries.
static func kill_outcome(agl: float, c: Dictionary) -> String:
	return "crash" if agl < float(c.outcomes.kill_low_m) else "fall"


## Pure: the damage a weapon's hit does to it (data damage x pellets, x face_mult on the face, x1.5 upgraded).
static func hit_damage(weapon_id: StringName, upgraded: bool, face: bool, c: Dictionary) -> float:
	var w: Dictionary = (GLData.table("weapons").get("weapons", {}) as Dictionary).get(String(weapon_id), {})
	var d: float = float(w.get("damage", 60.0)) * float(maxi(1, int(w.get("pellets", 1))))
	if upgraded:
		d *= 1.5
	if face:
		d *= float(c.health.face_mult)
	return d * float(c.health.weapon_damage_mult)


# ---------------------------------------------------------------- the tick

func _physics_process(delta: float) -> void:
	if not manual:
		step(delta)


func step(delta: float) -> void:
	_t += delta
	_flinch = maxf(0.0, _flinch - delta)
	if is_host():
		_host_step(delta)
		_net_t -= delta
		if _net_t <= 0.0 and not host_override:
			_net_t = 1.0 / 15.0
			Net.mirror(self, &"_net_pose", [global_position, rotation.y, state])
	elif _net_at.is_finite():
		global_position = global_position.lerp(_net_at, 1.0 - exp(-12.0 * delta))
	_pose(delta)
	_carry_tick(delta)


func _host_step(delta: float) -> void:
	var c: Dictionary = cfg()
	var p: Player = victim()
	match state:
		St.CIRCLE:
			if p == null or not p.is_alive():
				_enter(St.LEAVE)
				return
			var A: Dictionary = c.approach
			_orbit += delta * 1.2
			var centre: Vector3 = p.global_position + Vector3.UP * float(A.circle_alt_m)
			var want: Vector3 = centre + Vector3(cos(_orbit), 0, sin(_orbit)) * float(A.circle_r_m)
			vel = (want - global_position) / maxf(delta, 0.001) * 0.08
			global_position = global_position.lerp(want, 1.0 - exp(-2.5 * delta))
			_face_dir(Vector3(-sin(_orbit), 0, cos(_orbit)))
			if _t >= float(A.circle_s):
				_enter(St.DIVE)
		St.DIVE:
			var A2: Dictionary = c.approach
			if p == null or not p.is_alive() or p.downed or not SnatchRules.open_sky(p, c):
				_enter(St.LEAVE)
				return
			var head: Vector3 = p.global_position + Vector3.UP * 1.7
			var left: float = maxf(0.15, float(A2.dive_s) - _t)
			var to: Vector3 = head + Vector3.UP * 1.2 - global_position
			if to.length() > float(A2.abort_m) * 3.0:
				_enter(St.LEAVE)
				return
			vel = to / left
			global_position += vel * delta
			_face_dir(to)
			if global_position.distance_to(head + Vector3.UP * 1.2) < float(A2.reach_m) or _t >= float(A2.dive_s) + 0.6:
				if global_position.distance_to(head) < float(A2.reach_m) + 1.4 and p.can_be_caught() and not p.downed:
					_take(p)
				else:
					_enter(St.LEAVE)
		St.CARRY:
			var K: Dictionary = c.carry
			var up: float = lift_ground + float(K.carry_alt_m) + float(K.hang_m) - global_position.y
			vel = _drift + Vector3.UP * clampf(up, -2.0, float(K.climb_mps))
			global_position += vel * delta
			_face_dir(_drop_dir)
			if p == null or not is_instance_valid(p) or p.downed:
				_release("gone")
				return
			_bot_volley(delta, p)
			if _t >= float(K.carry_s):
				_release("drop")
		St.FALLING:
			vel.y -= 9.8 * delta
			global_position += vel * delta
			var gy: float = _ground_y(global_position)
			if global_position.y <= gy + 0.3:
				global_position.y = gy + 0.3
				vel = Vector3.ZERO
				if _t > float(c.outcomes.thrash_s) + 1.0:
					_gone()
		St.LEAVE:
			vel = Vector3(_drop_dir.x * 14.0, 12.0, _drop_dir.z * 14.0)
			global_position += vel * delta
			if _t > 4.0:
				_gone()


func _enter(s: int) -> void:
	state = s
	_t = 0.0
	match s:
		St.CIRCLE:
			caller_pid = GLVO.pick_squad_pid("SQ_ABOVE", victim_pid)
			Net.mirror(self, &"_net_caller", [caller_pid])
			Net.mirror(self, &"_net_cue", ["circle"])
			_net_cue("circle")
		St.DIVE:
			Net.mirror(self, &"_net_cue", ["dive"])
			_net_cue("dive")
		St.FALLING:
			Net.mirror(self, &"_net_cue", ["shot_down"])
			_net_cue("shot_down")


## Freed while it still holds someone (the map going away, a peer's copy dropped, a tool): let go, so the body is
## never left holding a freed carrier.
func _exit_tree() -> void:
	var p: Player = _carrying
	_carrying = null
	if p != null and is_instance_valid(p) and p.carry == self:
		p.end_carry(self)


func begin() -> void:
	_enter(St.CIRCLE)


## Host: it has them.
func _take(p: Player) -> void:
	lift_ground = p.global_position.y
	var h: Vector3 = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	_drop_dir = h.normalized() if h.length() > 0.1 else Vector3.FORWARD
	# drift toward the horde if it is near (time-out drops you into it)
	var map: MapRoot = _map()
	if map != null and map.director != null:
		var best: float = float(cfg().carry.drop_over_horde_m)
		for z: Zombie in map.director.active_zombies():
			var d: float = z.global_position.distance_to(p.global_position)
			if d < best and d > 4.0:
				best = d
				var to: Vector3 = z.global_position - p.global_position
				to.y = 0.0
				_drop_dir = to.normalized()
	_plan_drop(p)
	state = St.CARRY
	_t = 0.0
	Net.mirror(self, &"_net_carry", [p.player_id, lift_ground])
	_net_carry(p.player_id, lift_ground)
	SnatchRules.note_snatched(p.player_id)


## Once per grab, prefer the horde, then a shorter flight or an open flank.
## Test the victim's landing under the hands, not the creature's centre.
func _plan_drop(p: Player) -> void:
	var k: Dictionary = cfg().carry
	var reach := float(k.drift_mps) * float(k.carry_s)
	var hang := float(k.get("hang_forward_m", 0.35))
	var origin := Vector3(global_position.x, lift_ground, global_position.z)
	var nav := get_world_3d().navigation_map
	var check_path := NavigationServer3D.map_get_iteration_id(nav) > 0 and not NavigationServer3D.map_get_regions(nav).is_empty()
	for fraction: float in [1.0, 0.7, 0.4, 0.2]:
		for angle: float in [0.0, 0.65, -0.65, PI]:
			var direction := _drop_dir.rotated(Vector3.UP, angle)
			var target := origin + direction * (reach * fraction + hang)
			var ray := PhysicsRayQueryParameters3D.create(target + Vector3.UP * float(k.carry_alt_m), target + Vector3.DOWN * 1.5, 1, [p.get_rid()])
			var hit := get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < 0.8 or absf(hit.position.y - lift_ground) > 1.2:
				continue
			if check_path:
				var path := NavigationServer3D.map_get_path(nav, p.global_position, hit.position, true, ClimbLink.walk_mask())
				if path.is_empty() or path[-1].distance_to(hit.position) > 0.7:
					continue
			_drop_dir = direction
			_drift = direction * float(k.drift_mps) * fraction
			return
	# The grab required open sky. If every direction is obstructed, hover
	# with the victim over their original patch of ground.
	var behind := p.global_position - _drop_dir * hang - origin
	behind.y = 0.0
	_drift = behind / float(k.carry_s)


func _map() -> MapRoot:
	var n: Node = get_parent()
	while n != null and not (n is MapRoot):
		n = n.get_parent()
	return n as MapRoot


## Host: a hit on Body or Face (SnatchHit.on_shot; a client's shot comes here through the shootable path).
func shot(weapon_id: StringName, upgraded: bool, by_player: int, face: bool) -> void:
	if not is_host() or state == St.FALLING or state == St.LEAVE:
		return
	take(hit_damage(weapon_id, upgraded, face, cfg()), by_player)


func take(amount: float, by_player: int) -> void:
	if state == St.FALLING or state == St.LEAVE:
		return
	hp -= amount
	_flinch = 0.25
	Net.mirror(self, &"_net_cue", ["hit"])
	_net_cue("hit")
	if hp > 0.0:
		return
	if by_player > 0:
		Economy.award(by_player, int(cfg().outcomes.kill_points))
	if state == St.CARRY:
		var agl: float = global_position.y - float(cfg().carry.hang_m) - lift_ground
		_release(kill_outcome(agl, cfg()))
	vel = Vector3(vel.x * 0.4, minf(vel.y, 0.0), vel.z * 0.4)
	_enter(St.FALLING)


func _release(kind: String) -> void:
	outcome = kind
	# A deliberate drop falls straight onto the checked spot. A mid-flight
	# rescue still inherits the creature's momentum.
	var release_velocity := Vector3.UP * vel.y if kind == "drop" else vel
	Net.mirror(self, &"_net_release", [victim_pid, kind, release_velocity])
	_net_release(victim_pid, kind, release_velocity)
	if state == St.CARRY:
		_enter(St.LEAVE if kind == "drop" or kind == "gone" else St.FALLING)


func _gone() -> void:
	if outcome == "":
		outcome = "gone"
	queue_free()


## Host: bots on the ground shoot it off their squadmate (BotAim aims at zombies only, so the volley is abstracted
## here: each bot in range with a clear line deals bot_dps, with its tracer and the call).
func _bot_volley(delta: float, p: Player) -> void:
	_bot_t -= delta
	if _bot_t > 0.0:
		return
	var H: Dictionary = cfg().health
	_bot_t = float(H.bot_every_s)
	var map: MapRoot = _map()
	if map == null:
		return
	for b: Player in map.players.values():
		if b == null or not b.is_bot or b == p or not b.is_alive() or b.downed:
			continue
		var from: Vector3 = b.global_position + Vector3.UP * 1.5
		if from.distance_to(global_position) > float(H.bot_range_m):
			continue
		var q := PhysicsRayQueryParameters3D.create(from, global_position, 1, [b.get_rid()])
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue
		if not _called:
			_called = true
			Net.mirror(self, &"_net_cue", ["bot_call"])
			_net_cue("bot_call")
		Effects.tracer(from, global_position + Vector3(randf_range(-0.4, 0.4), randf_range(-0.3, 0.3), 0), false, "rifle", false)
		take(float(H.bot_dps) * float(H.bot_every_s), b.player_id)
		if state != St.CARRY:
			return


# ---------------------------------------------------------------- every peer

func _net_pose(at: Vector3, yaw: float, st: int) -> void:
	_net_at = at
	rotation.y = yaw
	state = st


func _net_caller(pid: int) -> void:
	caller_pid = pid


func _net_cue(kind: String) -> void:
	var me: Player = _local_player()
	match kind:
		"circle":
			AudioDirector.play_3d("snatch_screech", global_position, 2.0)
			if me != null and me.player_id != victim_pid and me.global_position.distance_to(global_position) < 70.0:
				_toast(str(cfg().lines.callout))
			if caller_pid > 0:
				GLVO.say_as(caller_pid, "SQ_ABOVE", 1.0)   # T-421: a squadmate's callout
		"dive":
			AudioDirector.play_3d("jet_demon_warn", global_position, 0.0)
			AudioDirector.play_3d("jet_fall_screech", global_position, 0.0)
		"hit":
			AudioDirector.play_3d("impact_flesh", global_position, -2.0)
		"shot_down":
			AudioDirector.play_3d("jet_fall_screech", global_position, -2.0)
		"bot_call":
			if me != null and me.player_id != victim_pid:
				_toast(str(cfg().lines.shoot).format({"name": Net.label_name(victim_pid)}))


func _net_carry(pid: int, ground: float) -> void:
	state = St.CARRY
	lift_ground = ground
	GLVO.say_as(pid, "SNATCHED", 1.0)   # T-421: heard by everyone, at the body
	var p: Player = victim() if pid == victim_pid else null
	if p != null and owns(p):
		_carrying = p
		p.begin_carry(self)
		if p.is_local and not p.is_bot:
			AudioDirector.play_2d("grab_cloth", 0.0)
			AudioDirector.play_2d("snatch_screech", -1.0)
			AudioDirector.play_2d("player_gasp", -2.0)
			_wind = AudioDirector.make_loop_2d("jet_fall_wind", self, -8.0)
			if _wind != null:
				_wind.play()
			_toast(str(cfg().lines.carried))


func _net_release(pid: int, kind: String, v: Vector3) -> void:
	if _wind != null:
		_wind.stop()
	var p: Player = _carrying
	_carrying = null
	if p == null or not is_instance_valid(p) or p.player_id != pid:
		return
	p.end_carry(self)
	var O: Dictionary = cfg().outcomes
	match kind:
		"crash":
			p.global_position.y = _ground_y(p.global_position, p) + 0.05
			p.take_hit(minf(float(O.crash_damage), maxf(0.0, p.hp - 1.0)), null)
			p.apply_status(&"knockdown", float(O.crash_stagger_s))
			AudioDirector.play_2d("sprinter_slam", 0.0)
			GLVO.say_as(pid, "LANDED", 1.0)
			if p.is_local and not p.is_bot:
				p.kick_camera(-10.0 * p.camera_motion_scale(), 0.0, 0.0, 8.0, 0.6 * p.camera_motion_scale(), 0.0)
				_toast(str(cfg().lines.freed_low))
		"fall", "drop":
			Fall.start(p, v)
			GLVO.say_as(pid, "FALLING", 1.0)
		_:
			pass


func _local_player() -> Player:
	var map: MapRoot = _map()
	return map.player if map != null else null


func _toast(text: String) -> void:
	var deep: Node = get_tree().get_first_node_in_group(&"inn_deep")
	if deep != null and deep.has_method("say"):
		deep.say(text)


# ---------------------------------------------------------------- the look

func _face_dir(d: Vector3) -> void:
	d.y = 0.0
	if d.length() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), 0.15)


func face_point() -> Vector3:
	return _eyes.global_position if _eyes != null else global_transform * Vector3(0, 0.1, -1.0)


func _pose(delta: float) -> void:
	_flap += delta * (10.0 if state == St.CARRY else (5.0 if state == St.DIVE else 7.0))
	var a: float = sin(_flap) * (0.7 if state == St.CARRY else 0.5)
	if state == St.DIVE:
		a = lerpf(a, 0.95, 0.7)   # wings swept back into the dive
	if state == St.FALLING:
		a = sin(_flap * 2.3) * 0.9 * clampf(1.0 - _t / 3.0, 0.0, 1.0)   # thrashing, then still
	if _flinch > 0.0:
		a += 0.5 * _flinch
	if _wing_l != null:
		_wing_l.rotation.z = -a
	if _wing_r != null:
		_wing_r.rotation.z = a
	# carrying, it rears up (nose high) so the one it holds hangs under its hands, facing its face
	var pitch: float = deg_to_rad(float(cfg().carry.get("carry_pitch_deg", 25.0))) if state == St.CARRY else (deg_to_rad(-30.0) if state == St.DIVE else 0.0)
	_model.rotation.x = lerp_angle(_model.rotation.x, pitch, 1.0 - exp(-6.0 * delta))
	# the jaw: shut on the circle, wide on the dive, unhinged and working while it holds you
	if _jaw != null:
		var open: float = -0.45 + 0.08 * sin(_t * 23.0) if state == St.CARRY else (-0.3 if state == St.DIVE else 0.25)
		if state == St.FALLING:
			open = -0.6 * clampf(1.0 - _t / 3.0, 0.0, 1.0)
		_jaw.rotation.x = lerpf(_jaw.rotation.x, open, 1.0 - exp(-10.0 * delta))
	# the eyes behind the cracked glass: quick darts, locked on the one it holds
	_eye_t -= delta
	if _eye_t <= 0.0:
		_eye_t = randf_range(0.15, 0.6)
		_eye_aim = Vector2(randf_range(-0.35, 0.35), randf_range(-0.3, 0.3)) if state != St.CARRY else Vector2(randf_range(-0.06, 0.06), 0.25)
	for e: Node3D in [_eye_l, _eye_r]:
		if e != null:
			e.rotation.x = lerpf(e.rotation.x, _eye_aim.y, 1.0 - exp(-25.0 * delta))
			e.rotation.y = lerpf(e.rotation.y, _eye_aim.x, 1.0 - exp(-25.0 * delta))
	_face_area.global_position = face_point()
	_body_area.position = Vector3(0, -0.1, 0)
	# the shadow: dark on the ground under it while it circles and dives
	var sm: StandardMaterial3D = _shadow.material_override as StandardMaterial3D
	var show: bool = state == St.CIRCLE or state == St.DIVE
	var gy: float = _ground_y(global_position)
	_shadow.global_position = Vector3(global_position.x, gy + 0.04, global_position.z)
	var k: float = clampf(1.0 - (global_position.y - gy) / 45.0, 0.25, 0.7) if show else 0.0
	sm.albedo_color.a = lerpf(sm.albedo_color.a, k, 1.0 - exp(-4.0 * delta))
	# the wingbeat: a beat on each downstroke, loud for the one it carries
	var s: float = sin(_flap)
	if _beat_prev > 0.0 and s <= 0.0:
		var me: Player = _local_player()
		var near: bool = me != null and me.global_position.distance_to(global_position) < 60.0
		if near:
			AudioDirector.play_3d("jet_fall_wingbeat", global_position, 2.0 if _carrying != null else -4.0)
	_beat_prev = s


func _ground_y(at: Vector3, body: Player = null) -> float:
	if not is_inside_tree():
		return lift_ground
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 200.0, 1)
	var ex: Player = body if body != null else _carrying
	if ex != null and is_instance_valid(ex):
		q.exclude = [ex.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else lift_ground


## The owner's machine: the body hangs under its hands, and the one held faces it (camera motion scales the pull).
func _carry_tick(delta: float) -> void:
	var p: Player = _carrying
	if p == null or not is_instance_valid(p) or p.carry != self:
		return
	var C: Dictionary = cfg().carry
	var hang: Vector3 = global_transform * Vector3(0, -float(C.hang_m), -float(C.get("hang_forward_m", 0.35)))
	p.global_position = hang
	p.velocity = vel
	if p.is_local and not p.is_bot:
		var k: float = p.camera_motion_scale()
		var to: Vector3 = face_point() - (p.global_position + Vector3.UP * 1.6)
		if k > 0.0 and to.length() > 0.1:
			var w: float = 1.0 - exp(-5.0 * k * delta)
			p.rotation.y = lerp_angle(p.rotation.y, atan2(-to.x, -to.z), w)
			p._pitch = lerpf(p._pitch, clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.2, 1.3), w)
