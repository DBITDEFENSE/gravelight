class_name JetFlight
extends Node3D
## T-295: flying the repaired Ho 229 (the owner: "EVENTUALLY THEY CAN USE ALL THE PARTS TO REPAIR THE JET AND FLY IT, ONCE
## FLYING THEY CAN ATTACK ZOMBIES ON THE GROUND WITH GUNS AND BOMBS BUT FUEL IS LIMITED, THEY WILL ALSO BE ATTACKED BY
## FLYING DEMONS AND THEY WILL GET INTO DOG FIGHTS ETC.").
##
## Entry: JetFlight.begin(player, airframe) (the airfield's Ho229Airframe calls it when the repaired jet is used; the
## airframe contract is in JetStandIn). With a JetHub on the map the start is mirrored to every peer; the pilot's own
## machine runs this node, the others draw a JetHub.JetFollower.
##
## One flight, on the pilot's machine:
##   ROLL      on the strip where the airframe stood: throttle up, the nose comes up past rotate_speed when the stick
##             is pulled. Before it moves, Use (or bail) climbs out again.
##   AIR       JetRules.step_air every tick; the ground under the path is swept each tick: a touchdown on the strip
##             slow, level and gently enough rolls out (ROLLOUT), anything else is a crash. Past the map's bounds the
##             HUD warns and then the jet is turned home. Fuel burns by throttle; dry, the engines stop and it glides.
##   ROLLOUT   brakes down the strip; stopped, the flight ends, the airframe stands there again (jet_returned) and
##             the ground crew's turnaround starts (JetHub).
##   PILOTLESS the pilot bailed (Parachute) or was thrown out by a shot-up airframe: it glides down and crashes.
## Weapons: the nose cannon (fire) and bombs (jet_bomb) with a bomb sight. Demons: Nachtmahr waves while airborne.
## Flying (UPDATE 23, T-331 / T-332): the flight itself is FlightModel through JetRules.step_air / step_ground (angle
## of attack, lift and induced drag, two engines with spool lag, gear, flaps, airbrake). Controls
## (input_defaults.json, Settings > Controls): **mouse-aim** by default on mouse and keys: the mouse moves an aim point,
## the camera looks along it, and JetInstructor works the stick to put the nose there (inside the G limit, under the
## critical angle of attack, never into the ground below its floor with the gear up); W/S add pitch and A/D take the
## roll over while held; jet_free_look (held) looks round without moving the aim. Direct keeps the manual axes until
## the mouse steers again. Raw mouse stick is optional. A pad steers on the left and looks on the right. jet_yaw_left / right (the drag
## rudders, the nosewheel on the ground); jet_throttle_up / down and the wheel (down at idle on the ground: the wheel
## brakes); jet_gear, jet_flaps (up / take-off / landing), jet_airbrake (held), jet_engine; fire; jet_bomb; jet_camera
## (chase / cockpit); jet_bail (hold). Numbers: data/gravelight/jet.json.

signal ended(landed: bool)

enum Phase { ROLL, AIR, ROLLOUT, PILOTLESS, DONE }

const MASK_GROUND: int = 1 | (1 << 8)      # the world and the doors: what a jet runs into
const BAIL_HOLD_S: float = 0.6
const BOMB_DROP_POINT: Vector3 = Vector3(0.0, 0.6, 0.2)   # where a bomb leaves the airframe (its frame; the bomb sight's too)

var pilot: Player = null
var airframe: Node3D = null
var hub: JetHub = null
var phase: int = Phase.ROLL
var s: JetRules.State = JetRules.State.new()
var damage: JetDamage = null             # T-333: the airframe by parts (jet_damage.gd); health is the sum they have left
## The airframe's points left (the sum of JetDamage's parts; at 0 it goes down). Setting it (old code, the smokes)
## brings the parts to that total: full = a repair.
var health: float:
	get:
		return _dmg().total()
	set(v):
		_dmg().set_total(v)
		_dmg().apply(s)
var ammo: int = 360
var bombs: int = 6
var strip: Dictionary = {}
var input_override: Variant = null       # tests / smokes: a Dictionary {pitch, roll, yaw, throttle, fire, bomb, bail}
var test_zombies: Array = []             # tests: the dead the cannon / bombs look at when there is no director
var demons: Array = []
var kills: int = 0                       # the dead the cannon killed (tests, smokes)
var demon_kills: int = 0
var bombs_dropped: int = 0
var crashed: bool = false
var landed: bool = false
var bailed: bool = false
var warn: String = ""
var airborne_t: float = 0.0
var touchdowns: int = 0
var chocked: bool = true                  # on the brakes at the threshold until the engines are up (the assist)
var last_touchdown_sink: float = 0.0
var bounces: int = 0                    # T-364: touchdowns past a soft limit that bounced (JetLanding)
var last_bounce: Dictionary = {}        # the last bounce's verdict {kind, damage, why, excess}
var _mouse_tail := Vector2.ZERO
var _scrape_t := 0.0
var waves: int = 0
var demons_enabled: bool = true
var manual: bool = false                 # tests: step() is called by hand, not by the physics loop
var cam: JetCamera = null
var hud: JetHud = null

var fm: FlightModel.Cfg = null             # the flight model's constants (jet.json)
var mods: Array = []                     # UPDATE 27 (T-360): the sections' modules (JetMods: jet_start / jet_input / jet_step / jet_end)
var assist_level: StringName = &""       # UPDATE 27 (T-363): easy / assisted / direct for this flight ("" = the setting; JetAssist.of)
var easy: JetAssist.Easy = null          # T-363: the Easy pilot's state (JetAssist.apply makes it on Easy; null on the other levels)
var assist: bool = true                  # Settings: the stability assist (the stick stops under the critical angle, small banks level)
var control_mode: String = "mouse_aim"   # Settings: mouse_aim / direct
var direct_manual := false              # Direct: keep the bank left by the keys until the mouse points again.
var auto_gear: bool = true               # Settings: the gear comes up by itself after take-off
var aim_dir: Vector3 = Vector3.FORWARD   # mouse-aim: where the pilot wants the nose (world)
var look: Vector2 = Vector2.ZERO         # free look: (yaw, pitch) off the aim, radians (the camera's)
var stick: Vector3 = Vector3.ZERO        # the stick this tick: (pitch, roll, yaw), what the model was given
var agl: float = 0.0                     # metres over the ground this tick
var instructor_on: bool = false          # the instructor flew this tick (mouse-aim, the turn home)
var instructor_floor: bool = false       # ... and lifted the aim off the ground
var max_g_seen: float = 0.0
var max_aoa_seen: float = 0.0

var _f: Dictionary = {}
var _ic: Dictionary = {}
var _gc: Dictionary = {}
var _hc: Dictionary = {}
var _gear_manual: bool = false
var _turn_rate: float = 0.0
var _head_prev: float = 0.0
var _fc: Dictionary = {}
var _cc: Dictionary = {}
var _bc: Dictionary = {}
var _lc: Dictionary = {}
var _bounds: Dictionary = {}
var _dc: Dictionary = {}
var _model: Node3D = null
var _gear: Array[Node3D] = []
var _gear_t: float = 0.0
var _shot_acc: float = 0.0
var _muzzle_i: int = 0
var _bomb_cd: float = 0.0
var _bail_t: float = 0.0
var _wave_t: float = 0.0
var _wave_live: bool = false              # T-368: a wave is up (the note when the last one falls)
var _demon_seq: int = 0
var _snap_t: float = 0.0
var _warn_ctl: DemonWarning = null
var _xf_prev: Transform3D = Transform3D()
var _xf_cur: Transform3D = Transform3D()
var _engine: AudioStreamPlayer3D = null
var _wind: AudioStreamPlayer3D = null
var _snd_t: float = 0.0
var _wheel_thr: float = 0.0
var _use_released: bool = false
var _look_prev: Vector2 = Vector2.INF
var _hit_flash: float = 0.0
var _pid: int = -1
var _guns: JetGunnery = null             # T-333 (guns())
var _snd: JetSound = null                # T-333 (made on the first tick)
var _was_ground: bool = true
var _xf_draw: Transform3D = Transform3D()  # the transform the frame being drawn shows (interpolated)
var _xf_draw_ok: bool = false
var frac_override: float = -1.0          # T-373 tests: the interpolation fraction _process uses (< 0: the engine's)


# ================================================================== entry

## The repaired airframe was used by `player`: fly it (mirrored through the map's JetHub when there is one).
static func begin(player: Player, airframe: Node3D) -> void:
	if not can_fly(player, airframe):
		return
	var h: JetHub = JetHub.find(player.get_tree())
	if h != null:
		h.start(player, airframe)
	else:
		spawn_local(player, airframe, null)


## May `player` take `airframe` up now? (Humans only, standing, not in a carry, the ground crew done.)
static func can_fly(player: Player, airframe: Node3D) -> bool:
	if player == null or airframe == null or not is_instance_valid(player) or not is_instance_valid(airframe):
		return false
	if player.is_bot or player.bot_driven or player.downed or player.spectating or airframe.is_in_group(&"front_escort"):
		return false
	if player.carry != null and not (player.carry is JetFlight):
		return false
	var h: JetHub = JetHub.find(player.get_tree())
	if h != null and (h.is_flying(player.player_id) or h.ready_in(airframe) > 0.0):
		return false
	return not airframe_busy(player.get_tree(), airframe)


## Is a flight (this machine's, or another pilot's drawn here) out with `airframe`? One jet, one flight.
static func airframe_busy(tree: SceneTree, airframe: Node3D) -> bool:
	for n: Node in tree.get_nodes_in_group(&"jet_flights"):
		if is_instance_valid(n) and n.get("airframe") == airframe and not n.is_queued_for_deletion():
			if n is JetFlight and (n as JetFlight).phase == Phase.DONE:
				continue
			return true
	return false


## The ground crew's time left on `airframe` (0 = ready), for the airframe's prompt.
static func ready_in(tree: SceneTree, airframe: Node3D) -> float:
	var h: JetHub = JetHub.find(tree)
	return h.ready_in(airframe) if h != null else 0.0


## The pilot's machine: the flight itself.
static func spawn_local(player: Player, airframe: Node3D, h: JetHub) -> JetFlight:
	var f: JetFlight = JetFlight.new()
	f.pilot = player
	f.airframe = airframe
	f.hub = h
	var parent: Node = airframe.get_parent() if airframe.get_parent() != null else player.get_parent()
	parent.add_child(f)
	f._start()
	return f


## A fresh visual copy of the airframe for the flight (its own build_flight_model, else the stand-in's).
static func make_model(af: Node3D) -> Node3D:
	if af != null and is_instance_valid(af) and af.has_method(&"build_flight_model"):
		var m: Variant = af.call(&"build_flight_model")
		if m is Node3D:
			return m
	return JetStandIn.make_model()


func _start() -> void:
	add_to_group(&"jet_flights")
	add_to_group(&"play_space")   # (BoundsGuard: the pilot is where they are on purpose; JetHub.play_space_has says why)
	_pid = pilot.player_id if pilot != null else -1
	var t: Dictionary = GLData.table("jet")
	_f = t.get("flight", {})
	_fc = t.get("fuel", {})
	_cc = t.get("cannon", {})
	_bc = t.get("bombs", {})
	_lc = t.get("landing", {})
	_bounds = t.get("bounds", {})
	_dc = t.get("demons", {})
	_ic = t.get("instructor", {})
	_gc = t.get("gear", {})
	_hc = t.get("hud", {})
	fm = JetRules.cfg(t)
	assist = bool(GLSettings.values.get("jet_assist", true))
	control_mode = str(GLSettings.values.get("jet_controls", "mouse_aim"))
	auto_gear = bool(GLSettings.values.get("jet_auto_gear", true))
	JetAssist.apply(self, JetAssist.of(self))   # T-363: the level drives the switches above, the model's Cfg (fm) and the instructor's table
	health = float((t.get("health", {}) as Dictionary).get("max", 100.0))
	ammo = int(_cc.get("ammo", 360))
	bombs = int(_bc.get("count", 6))
	s.fuel = float(_fc.get("max", 100.0))
	s.throttle = float(_f.get("start_throttle", 0.0))
	s.on_ground = true
	s.assist = assist
	s.eng_on = true
	var n0: float = fm.idle_n if bool((t.get("engine", {}) as Dictionary).get("start_running", false)) else 0.0
	s.eng_n = [n0, n0]            # (else: the engines start as the pilot sits down, start_s to idle)
	s.gear_down = true
	s.gear_pos = 1.0
	s.flap_detent = 1 if assist else 0   # (with the assist the crew has set take-off flap)
	s.flap_pos = 0.5 if assist else 0.0
	strip = _strip_of(airframe, t)
	if hub != null and hub.front != null and airframe == hub.front.jet:
		strip = hub.front.strip(hub.front.dock)
	var xf: Transform3D = airframe.global_transform.orthonormalized()
	if airframe.has_method(&"flight_start_transform"):
		xf = airframe.call(&"flight_start_transform")   # T-295: the airfield's runway threshold, not the hangar
	var flat: Vector3 = Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z).normalized()
	if flat.length() < 0.5:
		flat = Vector3.FORWARD
	s.basis = Basis.looking_at(flat, Vector3.UP)
	aim_dir = flat
	s.pos = xf.origin
	s.pos.y = _ground_y(s.pos, s.pos.y)
	global_transform = Transform3D(s.basis, s.pos)
	_xf_prev = global_transform
	_xf_cur = global_transform
	_model = make_model(airframe)
	_model.position.y = float(_f.get("body_clearance", 1.1))
	add_child(_model)
	for nm: String in ["nose_gear", "main_gear"]:
		var g: Node3D = _find(_model, nm)
		if g != null:
			_gear.append(g)
	airframe.visible = false
	if airframe.has_method(&"set_solid"):
		airframe.call(&"set_solid", false)   # (its Use area and collider are off while it is out)
	if pilot != null:
		pilot.begin_carry(self)
		pilot.carry_no_weapons = true
		pilot.carry_sight = true
		pilot.velocity = Vector3.ZERO
		if pilot.weapons != null:
			pilot.weapons.visible = false
		if pilot.is_local and pilot.is_inside_tree():
			print("[jet] start: the local pilot's camera and HUD")   # T-380: breadcrumbs (JetMods.attach)
			cam = JetCamera.new()
			var e: Array = _f.get("eye", [0.0, 1.85, -1.25])
			cam.eye = Vector3(float(e[0]), float(e[1]), float(e[2]))
			add_child(cam)
			cam.begin(pilot.camera)
			hud = JetHud.new()
			hud.flight = self
			add_child(hud)
			_howto()
	_place_pilot()
	JetMods.attach(self)


static func _strip_of(af: Node3D, t: Dictionary) -> Dictionary:
	if af != null and af.has_method(&"runway"):
		var r: Variant = af.call(&"runway")
		if r is Dictionary and not (r as Dictionary).is_empty():
			return r
	var rc: Dictionary = t.get("runway", {})
	var c: Array = rc.get("center", [-105.0, 0.0, 30.0])
	var d: Array = rc.get("dir", [0.0, 0.0, -1.0])
	return {"center": Vector3(float(c[0]), float(c[1]), float(c[2])), "dir": Vector3(float(d[0]), float(d[1]), float(d[2])),
		"length": float(rc.get("length", 240.0)), "width": float(rc.get("width", 26.0))}


static func _find(n: Node, nm: String) -> Node3D:
	if n.name == nm and n is Node3D:
		return n as Node3D
	for c: Node in n.get_children():
		var r: Node3D = _find(c, nm)
		if r != null:
			return r
	return null


## BoundsGuard's question (group play_space): the pilot in the seat is not a body that fell off the map.
func play_space_has(p: Player) -> bool:
	return p != null and p == pilot and p.carry == self and phase != Phase.DONE


# ================================================================== the tick

func _physics_process(delta: float) -> void:
	if not manual:
		step(delta)


func step(delta: float) -> void:
	if phase == Phase.DONE:
		return
	_scrape_t = maxf(0.0, _scrape_t - delta)
	_xf_prev = _xf_cur
	if phase != Phase.PILOTLESS and (pilot == null or not is_instance_valid(pilot) or pilot.downed or pilot.carry != self):
		if phase == Phase.AIR:
			# downed (or taken out of the seat) in the air: off the jet, the view back, the body on legal ground
			var p: Player = pilot if pilot != null and is_instance_valid(pilot) else null
			var was_carried: bool = p != null and p.carry == self
			_release_pilot()
			if p != null and was_carried:
				p.global_position = landing_spot(self, s.pos, home_spot())
				p.velocity = Vector3.ZERO
			_go_pilotless()
		else:
			_finish(false)
			return
	var inp: Dictionary = _read_input(delta)
	if hub != null and hub.front != null:
		hub.front.guide(self)
	JetMods.input(self, inp, delta)
	_bomb_cd -= delta
	_hit_flash = maxf(0.0, _hit_flash - delta)
	match phase:
		Phase.ROLL:
			_step_roll(inp, delta)
		Phase.AIR:
			_step_air(inp, delta)
		Phase.ROLLOUT:
			_step_rollout(inp, delta)
		Phase.PILOTLESS:
			_step_air({"pitch": 0.0, "roll": 0.0, "yaw": 0.0, "throttle_set": 0.0}, delta, true)
	if phase == Phase.DONE:
		return
	stick = Vector3(float(inp.get("pitch", 0.0)), float(inp.get("roll", 0.0)), float(inp.get("yaw", 0.0)))
	if phase == Phase.AIR:
		max_g_seen = maxf(max_g_seen, absf(s.g_load))
		max_aoa_seen = maxf(max_aoa_seen, s.aoa)
	var head: float = atan2(-s.fwd().x, -s.fwd().z)
	_turn_rate = lerpf(_turn_rate, wrapf(head - _head_prev, -PI, PI) / maxf(delta, 0.0001), 0.2)
	_head_prev = head
	# what the model asked of the airframe (over-G, overspeed, the gear in the wind)
	if s.damage_pending > 0.0:
		var dmg: float = s.damage_pending
		s.damage_pending = 0.0
		hurt(dmg)
		if phase == Phase.DONE:
			return
	if phase == Phase.AIR or phase == Phase.ROLL:
		_weapons(inp, delta)
	global_transform = Transform3D(s.basis, s.pos)
	_xf_cur = global_transform
	_place_pilot()
	_gear_anim(delta)
	_sound(delta)
	if phase == Phase.AIR:
		airborne_t += delta
		_demon_waves(delta)
	_warnings()
	JetMods.step(self, inp, delta)


func _process(_delta: float) -> void:
	if phase == Phase.DONE:
		return
	var frac: float = Engine.get_physics_interpolation_fraction() if frac_override < 0.0 else frac_override
	var xf: Transform3D = _xf_prev.interpolate_with(_xf_cur, frac)
	_xf_draw = xf
	_xf_draw_ok = true
	if _model != null:
		_model.global_transform = Transform3D(xf.basis, xf * Vector3(0.0, float(_f.get("body_clearance", 1.1)), 0.0))
	if _model != null and _model.has_method(&"set_pose"):
		_model.call(&"set_pose", pose())
		if _model.has_method(&"set_instruments"):
			_model.call(&"set_instruments", instruments())
	if cam != null and is_instance_valid(cam):
		cam.aim = aim_dir if showing_aim() else Vector3.ZERO
		cam.look = look
		# T-333: what the camera's feel reads (the G squeeze, the shake, the ground rush, the gunsight's line, a cloud)
		cam.gunsight = gunsight_held()
		cam.feel = {"g": s.g_load, "buffet": s.buffet, "stall": s.stall, "agl": agl if phase == Phase.AIR else 0.0, "vel": s.vel,
			"gun": gun_point_drawn(), "in_cloud": JetCamera.cloud_at(get_tree(), xf.origin)}
		if not cam.ground_fn.is_valid():
			cam.ground_fn = func(p: Vector3) -> float: return _ground_y(p, -1000.0)
		cam.follow(xf, s.speed, _delta)


## T-333: the gunsight view is held (jet_gunsight; the tests' and the captures' input_override "gunsight").
func gunsight_held() -> bool:
	if input_override is Dictionary:
		return bool((input_override as Dictionary).get("gunsight", false))
	if pilot == null or not is_instance_valid(pilot) or not pilot.is_local or GameState.input_blocked:
		return false
	return phase != Phase.PILOTLESS and InputMap.has_action(&"jet_gunsight") and Input.is_action_pressed(&"jet_gunsight")


func _step_roll(inp: Dictionary, delta: float) -> void:
	# climb out again before it rolls: Use (once the Use that boarded is let go) or the bail key
	if airborne_t <= 0.0 and s.speed < 3.0 and (bool(inp.get("use", false)) or bool(inp.get("bail", false))):
		_climb_out()
		return
	var gy: float = _ground_y(s.pos, s.pos.y)
	agl = 0.0
	# the chocks: with the assist the crew holds it on its brakes until the engines have come up to what the lever asks
	# (jet.json ground.chocks_n at most), so the roll starts with the thrust there
	if chocked:
		var n: float = minf(s.spool(0) if bool(s.eng_ok[0]) else 1.0, s.spool(1) if bool(s.eng_ok[1]) else 1.0)
		var want: float = minf(float((GLData.table("jet").get("ground", {}) as Dictionary).get("chocks_n", 0.9)), fm.idle_n + (1.0 - fm.idle_n) * s.throttle - 0.02)
		if not assist or airborne_t > 0.0 or s.speed > 1.0 or (s.throttle > 0.05 and n >= want):
			chocked = false
		else:
			inp["brake"] = 1.0
	var lifted: bool = JetRules.step_ground(s, inp, delta, fm, gy)
	if lifted:
		phase = Phase.AIR
		_gear_manual = false
		if pilot != null and pilot.is_local:
			AudioDirector.play_2d("kranich_wind_gust", -6.0)
		return
	if not JetRules.on_strip(s.pos, strip):
		# off the strip on the ground: the grass drags at the wheels (a take-off can still lift off it)
		s.vel = s.vel.move_toward(Vector3.ZERO, float(_lc.get("grass_drag", 4.0)) * delta)
	_ground_obstacle()
	if phase == Phase.DONE:
		return
	# after a flight (a go-around that was called off): the throttle back means the rollout again
	if airborne_t > 0.0 and s.throttle < float(_lc.get("go_around_throttle", 0.6)) * 0.5:
		phase = Phase.ROLLOUT


## On the ground: something solid in front of the nose (a hangar wall, a fence) stops it; fast, it is a crash.
func _ground_obstacle() -> void:
	if s.speed < 0.5 or phase == Phase.DONE:
		return
	var flat: Vector3 = Vector3(s.fwd().x, 0.0, s.fwd().z).normalized()
	var from: Vector3 = s.pos + Vector3.UP * 1.3
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + flat * (3.2 + s.speed * 0.05), MASK_GROUND)
	if pilot != null and is_instance_valid(pilot):
		q.exclude = [pilot.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	JetPerf.rays += 1
	if hit.is_empty():
		return
	var bump := float(_lc.get("bump_speed", 12.0))
	var limit := float(JetAssist.f(self, JetAssist.table().get("recovery", {}), "ground_stop_mps", bump))
	if s.speed > limit:
		_crash(hit["position"])
	else:
		var excess := maxf(0, s.speed - bump)
		s.speed = 0.0
		s.throttle = 0.0
		if excess > 0.0:
			hurt(excess * 0.5, "gear")


func _step_air(inp: Dictionary, delta: float, pilotless: bool = false) -> void:
	var from: Vector3 = s.pos
	agl = s.pos.y - _ground_y(s.pos, s.pos.y - 2000.0)
	inp["agl"] = agl
	if not pilotless:
		# past the bounds the instructor turns it home; over the ceiling it brings the nose down
		var b: int = int(inp.get("bounds_b", JetRules.bounds_state(s.pos, _bounds)))   # (T-375: JetFlakMod moves the forced turn out to hard_m on Assisted and Direct)
		var over: bool = s.pos.y > float(_bounds.get("ceiling", 700.0))
		if b == 2 or over:
			var want: Vector3 = JetRules.home_aim(s, _bounds) if b == 2 else Vector3(s.fwd().x, 0.0, s.fwd().z).normalized()
			if over:
				want = (want + Vector3.DOWN * 0.3).normalized()
			aim_dir = want
			_instruct(inp)
		# the levers the assist works: the gear up once it climbs away, the flaps up before the air takes them
		if auto_gear and s.gear_down and not _gear_manual and agl > float(_gc.get("auto_retract_alt", 12.0)) and s.vel.y > 1.0:
			s.gear_down = false
		if assist and s.flap_detent > 0 and s.speed > fm.flap_limit * 0.95:
			s.flap_detent = 0
	JetRules.step_air(s, inp, delta, fm)
	# the ground under the path
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.6, s.pos, MASK_GROUND)
	if pilot != null and is_instance_valid(pilot):
		q.exclude = [pilot.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	JetPerf.rays += 1
	if hit.is_empty():
		JetPerf.terrain += 1
		var th: float = JetHub.terrain_height(get_tree(), s.pos.x, s.pos.z)
		if s.pos.y > th:
			return
		hit = {"position": Vector3(s.pos.x, th, s.pos.z), "normal": Vector3.UP if LandscapeTerrain.on_flat(s.pos.x, s.pos.z) else Vector3(0.0, 0.5, 0.5).normalized()}
	var at: Vector3 = hit["position"]
	var nrm: Vector3 = hit["normal"]
	if not pilotless and nrm.y > 0.85:
		var tv: Dictionary = _touchdown_verdict(at)
		if str(tv["kind"]) == "bounce":
			_bounce(at, tv)
			return
		if str(tv["kind"]) == "land":
			var lim: Dictionary = tv["lim"]
			var sink: float = -s.vel.y
			var flat: Vector3 = Vector3(s.fwd().x, 0.0, s.fwd().z).normalized()
			s.ground_pitch = clampf(rad_to_deg(JetRules.pitch_angle(s.basis)), 0.0, fm.tail_strike)
			s.vel = flat * Vector2(s.vel.x, s.vel.z).length()
			s.pos = at
			s.on_ground = true
			s.p = 0.0
			s.q = 0.0
			s.r = 0.0
			s.basis = Basis.looking_at(flat, Vector3.UP)
			s.basis = s.basis.rotated(s.basis.x, deg_to_rad(s.ground_pitch))
			phase = Phase.ROLLOUT
			touchdowns += 1
			last_touchdown_sink = sink
			var hard: float = float(lim.get("hard_sink", 2.8))
			if sink > hard:
				hurt(float(lim.get("hard_damage", 12.0)) * (sink - hard) / maxf(0.1, float(lim.get("max_sink", 5.0)) - hard))
			return
	if not pilotless and _recover_graze(at, nrm):
		return
	_crash(at)


## A glancing strike sheds speed and deflects the flight off the hit
## surface. A dive, gear-down landing or a head-on strike keeps its verdict.
func _recover_graze(at: Vector3, normal: Vector3) -> bool:
	if assist_level == &"direct" or s.speed < 30.0 or s.gear_pos > 0.5 or normal.y < -0.1:
		return false
	var cfg: Dictionary = JetAssist.table().get("recovery", {})
	var speed_in := -s.vel.dot(normal)
	var limit := float(JetAssist.f(self, cfg, "max_normal_mps", 0.0))
	var angle := float(JetAssist.f(self, cfg, "max_angle_deg", 0.0))
	if speed_in <= 0.0 or speed_in > minf(limit, s.speed * sin(deg_to_rad(angle))):
		return false
	var away := s.vel.slide(normal) * 0.93 + normal * clampf(speed_in * 0.6, 4.0, 9.0)
	if Vector2(away.x, away.z).length() < 20.0:
		return false
	s.pos = at + normal * 0.55
	s.vel = away
	s.basis = Basis.looking_at(away.normalized(), Vector3.UP)
	s.p = 0.0
	s.q = 0.0
	s.r = 0.0
	aim_dir = (away + Vector3.UP * 6.0).normalized()
	if easy != null:
		easy.holding = false
		easy.still_t = 0.0
	if _scrape_t <= 0.0:
		hurt(3.0 + 8.0 * speed_in / limit, "wings")
	_scrape_t = 0.75
	return true


## T-364: what a touchdown at `at` is. Direct keeps UPDATE 23's rule (a touchdown past a limit is a crash); Easy and
## Assisted have limits of their own (jet_landing.json `limits`) and a touchdown past a soft one is a bounce that costs
## health (JetLanding.verdict). {kind: "land" / "bounce" / "crash", damage, why, excess, lim (the limits applied)}.
func _touchdown_verdict(at: Vector3) -> Dictionary:
	var lim: Dictionary = JetLanding.limits(JetAssist.of(self), _lc)
	if lim.is_empty():
		var ok: bool = JetRules.touchdown_ok(s, JetRules.on_strip(at, strip, float(_lc.get("strip_margin_m", 0.0)), float(_lc.get("length_margin_m", 0.0))), _lc)
		return {"kind": "land" if ok else "crash", "damage": 0.0, "why": "", "excess": 0.0, "lim": _lc}
	var v: Dictionary = JetLanding.verdict(s, JetRules.on_strip(at, strip, float(lim.get("strip_margin_m", 0.0)), float(lim.get("length_margin_m", 0.0))), lim)
	v["lim"] = lim
	return v


## A touchdown past a soft limit: the airframe hops back up (a fraction of the sink, a little speed lost), the damage the
## verdict asks (never more than its cap), and it flies on; the next touchdown is judged the same way.
func _bounce(at: Vector3, tv: Dictionary) -> void:
	var bc: Dictionary = GLData.table("jet_landing").get("bounce", {})
	var sink: float = -s.vel.y
	bounces += 1
	last_bounce = tv
	s.pos = at + Vector3.UP * 0.4
	s.vel = Vector3(s.vel.x * (1.0 - float(bc.get("speed_loss", 0.1))), JetLanding.hop(sink, bc), s.vel.z * (1.0 - float(bc.get("speed_loss", 0.1))))
	var spin: float = float(bc.get("spin_damp", 0.5))
	s.p *= spin
	s.q *= spin
	s.r *= spin
	hurt(float(tv["damage"]))


## On its wheels after a touchdown: the pilot still has the nosewheel and the throttle. With the throttle back the
## wheel brakes are on (the crew's rule); pushed past go_around_throttle it is a touch-and-go: a take-off roll again.
func _step_rollout(inp: Dictionary, delta: float) -> void:
	agl = 0.0
	var go: bool = s.throttle >= float(_lc.get("go_around_throttle", 0.6))
	if not go:
		inp["brake"] = 1.0
	var gy: float = _ground_y(s.pos, s.pos.y)
	if JetRules.step_ground(s, inp, delta, fm, gy):
		phase = Phase.AIR
		return
	if go:
		phase = Phase.ROLL
		return
	if not JetRules.on_strip(s.pos, strip):
		s.vel = s.vel.move_toward(Vector3.ZERO, float(_lc.get("grass_drag", 4.0)) * delta)
	_ground_obstacle()
	if phase == Phase.DONE:
		return
	if s.speed <= float(_lc.get("end_speed", 2.5)):
		landed = true
		_land_end()


# ================================================================== input

func showing_aim() -> bool:
	return instructor_on or (control_mode == "mouse_aim" and not direct_manual)


## Ease mouse deltas over a few ticks without losing the total turn.
func _smooth_point(point: Vector2, delta: float) -> Vector2:
	var tau := float(JetAssist.f(self, JetAssist.table().get("recovery", {}), "mouse_tau_s", 0.0))
	if tau <= 0.0:
		_mouse_tail = Vector2.ZERO
		return point
	_mouse_tail += point
	var step_point := _mouse_tail * (1.0 - exp(-delta / tau))
	_mouse_tail -= step_point
	if _mouse_tail.length_squared() < 0.00000001:
		step_point += _mouse_tail
		_mouse_tail = Vector2.ZERO
	return step_point


func _read_input(delta: float) -> Dictionary:
	var inp: Dictionary = {"pitch": 0.0, "roll": 0.0, "yaw": 0.0, "throttle": 0.0, "brake": 0.0, "fire": false, "bomb": false, "bail": false, "use": false, "camera": false}
	instructor_on = false
	instructor_floor = false
	if phase != Phase.ROLL and phase != Phase.AIR and phase != Phase.ROLLOUT:
		return inp   # (gliding on empty: nobody's hands on it)
	if pilot == null or not is_instance_valid(pilot) or pilot.carry != self:
		return inp
	if input_override is Dictionary:
		# tests, smokes, the test pilot: the same dictionary the keys make, plus `aim` (a world direction: mouse-aim,
		# flown by the instructor) and the levers gear_set / flaps_set / airbrake_set / engines_set
		var ov: Dictionary = input_override
		inp.merge(ov, true)   # (T-373: as the loop over ov.keys() was, without its array every tick)
		if ov.has("gear_set"):
			set_gear(bool(ov["gear_set"]))
		if ov.has("flaps_set"):
			set_flaps(int(ov["flaps_set"]))
		if ov.has("airbrake_set"):
			s.airbrake = bool(ov["airbrake_set"])
		if ov.has("engines_set"):
			s.eng_on = bool(ov["engines_set"])
		if easy != null:
			# T-363 Easy: `aim` points (the test pilot); else `point` (Vector2: a mouse's yaw / pitch change, radians) and
			# `stick` (Vector2: the pad's left stick, back = +y) go through the Easy pilot's own pointing, as the devices do;
			# with none of them it is hands off
			var given: Variant = ov.get("aim", null)
			_easy_input(inp, ov.get("point", Vector2.ZERO), ov.get("stick", Vector2.ZERO), (given as Vector3).normalized() if given is Vector3 else Vector3.ZERO, delta)
			return inp
		if ov.has("aim") and ov["aim"] is Vector3:
			aim_dir = (ov["aim"] as Vector3).normalized()
			JetAssist.aim_pull(self, delta)
			_instruct(inp)
		return inp
	if not pilot.is_local or GameState.input_blocked or GameState.phase != GameState.Phase.PLAYING:
		return inp
	var pad: bool = GLSettings.using_pad
	var mv: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back", 0.15)
	var manual_axis := mv != Vector2.ZERO or absf(_axis(&"jet_yaw_left", &"jet_yaw_right")) > 0.001
	if not pad:
		mv = JetControlsMod.keys(self, mv, delta)   # T-374: the keys: W/S swapped by the setting, ramped in and out
	var mv_raw: Vector2 = mv
	if pad:
		var curve: float = float(GLSettings.values.get("jet_pad_curve", _ic.get("pad_curve", 1.6)))
		mv = Vector2(signf(mv.x) * pow(absf(mv.x), curve), signf(mv.y) * pow(absf(mv.y), curve))
	# the mouse / right stick: the change in the player's own look this tick; then the look is put back level so it
	# never meets its limits
	var la: Vector2 = pilot.look_angles()
	var dp: float = 0.0
	var dy: float = 0.0
	if _look_prev.is_finite():
		dp = la.x - _look_prev.x
		dy = wrapf(la.y - _look_prev.y, -PI, PI)
	pilot.set_look_pitch(0.0)
	pilot.rotation.y = atan2(-s.fwd().x, -s.fwd().z)
	_look_prev = pilot.look_angles()
	var mouse_aim: bool = control_mode == "mouse_aim" and not pad
	var free: bool = pad or (InputMap.has_action(&"jet_free_look") and Input.is_action_pressed(&"jet_free_look"))
	if free:
		# looking round: the aim (and so the airframe's course) stays where it was
		look = Vector2(clampf(look.x + dy, -2.7, 2.7), clampf(look.y + dp, -1.2, 1.2))
		if pad and absf(dy) + absf(dp) < 0.0005:
			look = look.lerp(Vector2.ZERO, 1.0 - exp(-2.5 * delta))
	else:
		look = look.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * delta))
	# Direct keeps the original manual key ramps, including bank hold on release. The
	# next actual mouse delta takes over from the current nose, never a stale aim.
	if assist_level == &"direct" and control_mode == "mouse_aim":
		if pad or manual_axis:
			direct_manual = true
		elif direct_manual and not free and absf(dy) + absf(dp) > 0.000001:
			aim_dir = s.fwd()
			direct_manual = false
		mouse_aim = not direct_manual
	if free or not mouse_aim or assist_level == &"direct" or phase != Phase.AIR:
		_mouse_tail = Vector2.ZERO
	else:
		var point := _smooth_point(Vector2(dy, dp), delta)
		dy = point.x
		dp = point.y
		var controls := JetControlsMod.of(self)
		if controls != null and point.length_squared() > 0.00000001:
			controls.level_pitch = false
			controls.settle_t = 0.0
	if easy != null:
		# T-363 Easy: the mouse moves the aim, the keys / the pad's left stick point (back climbs, sideways turns), still =
		# hands off; the rudders, the gear and the flaps are the assist's (their keys do nothing here)
		_easy_input(inp, Vector2(dy, dp) if not free else Vector2.ZERO, JetAssist.pad_curve(mv_raw, easy.cfg) if pad else mv_raw, Vector3.ZERO, delta)
	elif mouse_aim:
		if not free:
			var a: Vector2 = JetInstructor.angles_of(aim_dir)
			var lim: float = deg_to_rad(float(_ic.get("aim_pitch_limit_deg", 80.0)))
			aim_dir = JetInstructor.dir_of(a.x + dy, clampf(a.y + dp, -lim, lim))
		var keyed: bool = assist_level == &"direct" or JetControlsMod.aim_keys(self, mv, delta)
		JetAssist.aim_pull(self, delta)   # T-363: the soft pull toward a hostile's lead point (Assisted; Direct pulls nothing)
		_instruct(inp)
		# (without T-374's module: the keys on top, W/S add to the pitch, A/D take the roll over while held)
		if not keyed and absf(mv.y) > 0.05:
			inp["pitch"] = clampf(float(inp["pitch"]) + mv.y, -1.0, 1.0)
		if not keyed and absf(mv.x) > 0.05:
			inp["roll"] = mv.x
	else:
		inp["pitch"] = mv.y           # back (S, the stick pulled) = nose up
		inp["roll"] = mv.x
		if control_mode == "direct" and not pad and not free:
			# direct: the mouse is the stick (its speed is the deflection)
			inp["pitch"] = clampf(float(inp["pitch"]) + dp / maxf(delta, 0.001) / 3.0 * float(_ic.get("mouse_stick", 1.6)), -1.0, 1.0)
			inp["roll"] = clampf(float(inp["roll"]) - dy / maxf(delta, 0.001) / 3.0 * float(_ic.get("mouse_stick_roll", 2.4)), -1.0, 1.0)
		if assist:
			inp["roll"] = clampf(float(inp["roll"]) + JetInstructor.level_assist(s, float(inp["roll"]), _ic), -1.0, 1.0)
		aim_dir = s.fwd()
	if easy == null:
		inp["yaw"] = JetControlsMod.yaw_keys(self, float(inp["yaw"]), _axis(&"jet_yaw_left", &"jet_yaw_right"), pad, delta)   # T-374: ramped keys
	var thr: float = _axis(&"jet_throttle_down", &"jet_throttle_up")
	if pad and bool(GLSettings.values.get("jet_pad_throttle_stick", false)):
		thr = clampf(thr + _axis(&"look_down", &"look_up"), -1.0, 1.0)   # (option: the right stick's Y is the throttle)
	inp["throttle"] = clampf(thr + _wheel_thr, -1.0, 1.0)
	_wheel_thr = 0.0
	# the levers
	# (T-363: on Easy the gear and the flaps are the assist's; their buttons are the auto-land's and the next target's)
	if _pressed(&"jet_gear") and easy == null:
		set_gear(not s.gear_down)
		_gear_manual = true
	if _pressed(&"jet_flaps") and easy == null:
		set_flaps((s.flap_detent + 1) % 3)
	if _pressed(&"jet_engine"):
		s.eng_on = not s.eng_on
	s.airbrake = InputMap.has_action(&"jet_airbrake") and Input.is_action_pressed(&"jet_airbrake")
	if pad and s.airbrake and (easy != null or s.throttle > 0.01):
		s.airbrake = false   # (T-363: a pad's airbrake is the throttle-down button held with the lever closed; Easy's is the assist's)
	# on its wheels: the airbrake key, or the throttle held back at idle, is the wheel brakes
	if s.on_ground and (s.airbrake or (thr < -0.5 and s.throttle <= 0.01)):
		inp["brake"] = 1.0
	inp["fire"] = Input.is_action_pressed(&"fire")
	inp["bomb"] = InputMap.has_action(&"jet_bomb") and Input.is_action_just_pressed(&"jet_bomb")
	inp["camera"] = InputMap.has_action(&"jet_camera") and Input.is_action_just_pressed(&"jet_camera")
	inp["bail"] = InputMap.has_action(&"jet_bail") and Input.is_action_pressed(&"jet_bail")
	var use_held: bool = Input.is_action_pressed(&"interact")
	if not use_held:
		_use_released = true
	inp["use"] = _use_released and use_held and not pad   # (a pad's Use button is the flaps here: it climbs out with bail)
	return inp


## T-363 Easy: the aim from the pilot's pointing (JetAssist.easy_aim: the take-off, hands off, the pad's stick, the
## turn home), the soft pull toward a hostile, then the instructor flies it.
func _easy_input(inp: Dictionary, point: Vector2, stick_in: Vector2, given: Vector3, delta: float) -> void:
	aim_dir = JetAssist.easy_aim(self, point, stick_in, given, delta)
	JetAssist.aim_pull(self, delta)
	_instruct(inp)


static func _pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)


## The instructor flies toward aim_dir: its stick goes into `inp`. On its wheels the aim steers the nosewheel and an
## aim above the horizon is the stick coming back.
func _instruct(inp: Dictionary) -> void:
	instructor_on = true
	if s.on_ground:
		var a: Vector2 = JetInstructor.angles_of(aim_dir)
		var head: float = atan2(-s.fwd().x, -s.fwd().z)
		inp["pitch"] = clampf(a.y / deg_to_rad(10.0), 0.0, 1.0)
		inp["yaw"] = clampf(-wrapf(a.x - head, -PI, PI) * 2.0, -1.0, 1.0)
		inp["roll"] = 0.0
		return
	# the ground ahead counts too (rising country): the least of here and one, two and three seconds on (T-363: as many
	# seconds as the level's instructor.floor_look_s; Easy looks 4 s ahead)
	var low: float = agl
	for k: int in maxi(1, int(_ic.get("floor_look_s", 3))):
		var ahead: Vector3 = s.pos + Vector3(s.vel.x, 0.0, s.vel.z) * float(k + 1)
		low = minf(low, s.pos.y - _ground_y(Vector3(ahead.x, s.pos.y, ahead.z), s.pos.y - 2000.0))
	# With Warn or Off, omit the floor calculation entirely. Passing the disabled
	# sentinel as a height wraps its angle to PI and clamps a downward mouse aim flat.
	var use_floor := s.gear_pos < 0.5 and phase == Phase.AIR and float(_ic.get("floor_m", 25.0)) != JetControlsMod.FLOOR_OFF
	var o: Dictionary = {"agl": low, "floor": use_floor}
	var ic: Dictionary = _ic
	if easy != null:
		ic = JetAssist.easy_floor(self, o)   # (Easy: the glide floor on the approach, none while the auto-land flies)
	var r: Dictionary = JetInstructor.fly_to(s, aim_dir, fm, ic, o)
	inp["pitch"] = r["pitch"]
	inp["roll"] = r["roll"]
	inp["yaw"] = r["yaw"]
	instructor_floor = bool(r["floor"])


## The gear lever (not on its wheels, not once it is torn off). True when it moved.
func set_gear(down: bool) -> bool:
	if s.gear_broken or (s.on_ground and not down) or s.gear_down == down:
		return false
	s.gear_down = down
	return true


## The flap lever: 0 up, 1 take-off, 2 landing.
func set_flaps(detent: int) -> void:
	s.flap_detent = clampi(detent, 0, 2)


static func _axis(neg: StringName, pos: StringName) -> float:
	if not InputMap.has_action(neg) or not InputMap.has_action(pos):
		return 0.0
	return Input.get_action_strength(pos) - Input.get_action_strength(neg)


## The mouse wheel while seated (Player._unhandled_input): a throttle notch.
func carry_wheel(notch: int) -> void:
	s.throttle = clampf(s.throttle + 0.1 * notch, 0.0, 1.0)


# ================================================================== weapons

func _weapons(inp: Dictionary, delta: float) -> void:
	if bool(inp.get("camera", false)) and cam != null:
		cam.toggle()
	if phase == Phase.AIR:
		if bool(inp.get("bail", false)):
			_bail_t += delta
			if _bail_t >= BAIL_HOLD_S:
				bail()
				return
		else:
			_bail_t = 0.0
	if bool(inp.get("fire", false)) and ammo > 0:
		_shot_acc += delta * float(_cc.get("rpm", 900)) / 60.0
		while _shot_acc >= 1.0 and ammo > 0:
			_shot_acc -= 1.0
			fire_cannon_once()
	else:
		_shot_acc = minf(_shot_acc, 0.99)
	if bool(inp.get("bomb", false)) and phase == Phase.AIR:
		drop_bomb()


## Where the cannon's four streams meet ahead of the nose (T-333: converge_m out along the nose from the guns' centre,
## carried by the jet's velocity over the rounds' time of flight and dropped by gravity: JetGunnery.converge_point).
func gun_point() -> Vector3:
	return JetGunnery.converge_point(xf_now(), s.vel, _cc, fm.g if fm != null else 9.8)


## The same for the frame being drawn (the jet's interpolated transform: the HUD's gun marker and the gunsight view
## sit still on it at any frame rate).
func gun_point_drawn() -> Vector3:
	var xf: Transform3D = _xf_draw if _xf_draw_ok else xf_now()
	return JetGunnery.converge_point(xf, s.vel, _cc, fm.g if fm != null else 9.8)


## The guns (T-333, jet_gunnery.gd): the rounds in the air, their tracers and hits; made on the first shot.
func guns() -> JetGunnery:
	if _guns == null or not is_instance_valid(_guns):
		_guns = JetGunnery.new(self)
		add_child(_guns)
	return _guns


## The airframe's parts (T-333, jet_damage.gd).
func _dmg() -> JetDamage:
	if damage == null:
		damage = JetDamage.new()
	return damage


## Everything as new (captures, tests; a real repair is the ground crew's turnaround, which starts a fresh flight).
func repair_all() -> void:
	_dmg().repair()
	_dmg().apply(s)
	s.gear_broken = false
	s.gear_stress = 0.0


## The jet where it is this tick (the node's own transform follows at the end of the tick).
func xf_now() -> Transform3D:
	return Transform3D(s.basis, s.pos)


## T-373: the jet as the frame being drawn shows it (between the last two ticks; the tick's own before the first frame).
## What the HUD marks a world point from (the gun marker, the leads), so it sits still on the drawn jet at any frame rate.
func xf_drawn() -> Transform3D:
	return _xf_draw if _xf_draw_ok else xf_now()


## T-373: how far the drawn jet is from this tick's (world metres; at most one tick of travel, back along the path). A
## point worked out on the tick that rides along with the jet (the bomb sight's point, the rocket pip) is drawn moved by
## this much: left where the tick put it, it jumped back a tick's travel every tick (2 m at 125 m/s: a judder at speed).
func drawn_shift() -> Vector3:
	return _xf_draw.origin - s.pos if _xf_draw_ok else Vector3.ZERO


## One round from the next muzzle (T-333: a projectile with a time of flight, JetGunnery; the four guns are one
## stream). Its hits: the dead through Zombie.take_damage (a co-op client's hit is the host's to apply), the demons
## here (they live on this machine), every kill the pilot's. The round kicks the nose up a touch (cannon.kick_q).
func fire_cannon_once() -> void:
	ammo -= 1
	var xf: Transform3D = xf_now()
	var v0: Vector3 = guns().fire_next(xf, s.vel)
	if not s.on_ground:
		s.q += float(_cc.get("kick_q", 0.006)) * randf_range(0.6, 1.0)
	if _snd != null:
		_snd.cannon(xf * JetGunnery.gun_centre(_cc), v0.normalized())


## [metres along the line, metres from the line] of point `p` from `from` along unit `dir`.
static func _along(from: Vector3, dir: Vector3, p: Vector3) -> Array:
	var off: Vector3 = p - from
	var a: float = off.dot(dir)
	return [a, (off - dir * a).length()]


## The first of `zs` (alive) whose body is within `wide` m of the line, no farther than `reach`: [zombie or null, m].
static func first_on_line(zs: Array, from: Vector3, dir: Vector3, reach: float, wide: float) -> Array:
	var best: Zombie = null
	var best_a: float = reach
	for v: Variant in zs:
		var z: Zombie = (v if is_instance_valid(v) else null) as Zombie
		if z == null or not is_instance_valid(z) or not z.is_active():
			continue
		var r: Array = _along(from, dir, z.global_position + Vector3.UP * 0.9)
		if float(r[0]) > 0.0 and float(r[0]) < best_a and float(r[1]) <= wide:
			best_a = float(r[0])
			best = z
	return [best, best_a]


func _zombies() -> Array:
	if not test_zombies.is_empty():
		return test_zombies
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	return dir.active_zombies() if dir != null else []


## Where a bomb let go now would land (the bomb sight); INF when none is left or it is on the ground.
func bomb_point() -> Vector3:
	if bombs <= 0 or phase != Phase.AIR:
		return Vector3.INF
	# (UPDATE 27, T-365: with the weapons module the sight's own prediction this tick: the bomb's exact path over the
	# real ground and any collider, JetBombsight)
	var w: Object = JetMods.find(self, &"JetWeapons")
	if w != null:
		return w.call(&"bomb_point")
	# (T-338: the ground where the bomb will land, not under the jet: over rising country the sight read short)
	var from: Vector3 = xf_now() * BOMB_DROP_POINT
	var gy: float = _ground_y(s.pos, s.pos.y - 2000.0)
	var p: Vector3 = Vector3.INF
	for i: int in 3:
		p = JetRules.bomb_impact(from, s.velocity(), gy, 9.8, float(_bc.get("drag", 0.02)))[0]
		gy = _ground_y(Vector3(p.x, s.pos.y, p.z), gy)
	return p


func drop_bomb() -> void:
	if bombs <= 0 or _bomb_cd > 0.0:
		return
	bombs -= 1
	bombs_dropped += 1
	_bomb_cd = float(_bc.get("gap_s", 0.35))
	var b: JetBomb = JetBomb.new()
	b.vel = s.velocity()
	b.by_player = pilot.player_id if pilot != null and is_instance_valid(pilot) else 0
	b.cfg = JetRules.bomb_cfg(float(RoundManager.current_health()), _bc)
	b.drag = float(_bc.get("drag", 0.02))
	b.flight = self
	b.weapons = JetMods.find(self, &"JetWeapons")   # (UPDATE 27: the bomb sight's stick and its result)
	get_parent().add_child(b)
	b.global_position = xf_now() * BOMB_DROP_POINT
	AudioDirector.play_3d("a1_bomb_whistle", b.global_position, 0.0, 0.05)
	if b.weapons != null:
		b.weapons.call(&"on_bomb_dropped")


# ================================================================== the demons

func _demon_waves(delta: float) -> void:
	demons = demons.filter(func(d: Variant) -> bool: return is_instance_valid(d))
	if not demons_enabled or _dc.is_empty():
		return
	_demon_net(delta)
	if airborne_t < float(_dc.get("first_after_s", 8.0)):
		return
	var alive: int = 0
	for d: Variant in demons:
		if (d as Nachtmahr).is_alive():
			alive += 1
	if alive > 0:
		_wave_t = 0.0
		_wave_live = true
		return
	if _wave_live:
		# T-368: the wave is down: the note, then the breather (gap_s) before the next
		_wave_live = false
		_wave_note("WAVE CLEAR", float(_dc.get("clear_note_s", 4.0)))
	_wave_t += delta
	if waves > 0 and _wave_t < float(JetAssist.pick(self, _dc.get("gap_s"), 18.0)):   # (T-368b: per level)
		return
	spawn_wave()


## The most demons alive at once, and the biggest wave, on this flight's assist level (jet.json demons.alive_cap,
## wave_max: {"easy": .., "assisted": .., "direct": ..}).
func demon_alive_cap() -> int:
	return int(JetAssist.pick(self, _dc.get("alive_cap", 8), 8))


func demon_wave_size() -> int:
	return mini(JetRules.wave_size(RoundManager.current_round, _dc), int(JetAssist.pick(self, _dc.get("wave_max", 99), 99)))


## A wave of Nachtmahre from out of the sky round the jet (from the sides and behind; T-368b: they overtake wide and
## form up ahead, Nachtmahr FORM).
func spawn_wave() -> void:
	_wave_t = 0.0
	waves += 1
	var n: int = mini(demon_wave_size(), demon_alive_cap() - demons.size())
	if n > 0 and Net.is_client() and Net.session != null and hub != null:
		Net.session.request_call(hub, &"net_by_wave", [n])   # (the host pays for no more demons than rose)
	var rr: float = float(_dc.get("spawn_r", 230.0))
	for i: int in n:
		var ang: float = PI * 0.5 + (PI * float(i) / maxf(1.0, float(n - 1)) if n > 1 else PI * 0.5)
		var flat_fwd: Vector3 = Vector3(s.fwd().x, 0.0, s.fwd().z).normalized()
		if flat_fwd.length() < 0.5:
			flat_fwd = Vector3.FORWARD
		var dir: Vector3 = flat_fwd.rotated(Vector3.UP, ang)
		var at: Vector3 = s.pos + dir * rr * 0.6 + Vector3.UP * randf_range(10.0, 40.0)
		spawn_demon(at)
	if n > 0:
		_wave_live = true
	if pilot != null and is_instance_valid(pilot) and pilot.is_local:
		AudioDirector.play_2d("screamer", -4.0)
		demon_warning()   # (T-368: the BEHIND YOU arrow and the wave notes)


func spawn_demon(at: Vector3) -> Nachtmahr:
	var d: Nachtmahr = Nachtmahr.new()
	d.setup(self, _dc, RoundManager.current_round)
	_demon_seq += 1
	d.name = "Demon_%d_%d" % [pilot.player_id if pilot != null and is_instance_valid(pilot) else 0, _demon_seq]   # (the same name on every peer's mirror)
	(hub.get_parent() if hub != null and is_instance_valid(hub) else get_parent()).add_child(d)   # (the map: the same path on every peer, DemonMirror)
	d.global_position = at
	var to: Vector3 = (s.pos - at)
	if to.length() > 0.1 and absf(to.normalized().y) < 0.98:
		d.look_at(s.pos, Vector3.UP)
	d.vel = -d.global_basis.z * float(_dc.get("speed", 62.0))
	var lat: float = (at - s.pos).dot(Vector3(s.fwd().x, 0.0, s.fwd().z).normalized().cross(Vector3.UP))
	if absf(lat) > 1.0:
		d.slot_side = signf(lat)   # (T-368b: it forms up ahead on the side it came from, so it overtakes wide)
	demons.append(d)
	return d


func demon_list() -> Array:
	return demons


## A Nachtmahr went down: Scrip for the pilot (the host pays a client's); the mirrors are told.
func on_demon_killed(d: Node) -> void:
	demon_kills += 1
	if hub != null and d != null and Net.session != null and (Net.is_client() or Net.is_host()):
		hub.send_demon_gone(String(d.name), true)
	if pilot == null or not is_instance_valid(pilot):
		return
	if Net.is_client() and Net.session != null and hub != null:
		Net.session.request_call(hub, &"net_by_demon_kill", [])
	else:
		Economy.award(pilot.player_id, int(_dc.get("scrip", 120)))


## T-368 (co-op): the demons this machine simulates, to every other machine a few times a second (DemonMirror).
func _demon_net(delta: float) -> void:
	if hub == null or Net.session == null or not (Net.is_client() or Net.is_host()):
		return
	_snap_t += delta
	if _snap_t < 1.0 / maxf(0.5, float(_dc.get("snap_hz", 6.0))):
		return
	_snap_t = 0.0
	var snap: Array = DemonMirror.pack(demons)
	if not snap.is_empty():
		hub.send_demon_snap(snap)


## The note on the pilot's screen ("WAVE CLEAR"), in the pilot's own Control (DemonWarning), made on first use.
func _wave_note(text: String, secs: float) -> void:
	var w: DemonWarning = demon_warning()
	if w != null:
		w.note(text, secs)


func demon_warning() -> DemonWarning:
	if hud == null or not is_instance_valid(hud):
		return null
	if _warn_ctl == null or not is_instance_valid(_warn_ctl):
		_warn_ctl = DemonWarning.new()
		_warn_ctl.flight = self
		hud.add_child(_warn_ctl)
	return _warn_ctl


## The demons' view of the jet.
func is_hunted() -> bool:
	return phase == Phase.AIR


func target_pos() -> Vector3:
	return s.pos + s.basis * Vector3(0.0, 1.2, 0.0)


func target_fwd() -> Vector3:
	return s.fwd()


func target_vel() -> Vector3:
	return s.velocity()


## T-368b: the flat heading the demons lay their slots on, `out` m ahead: the jet's own, turned toward the map's centre
## as far as it takes to keep that point `margin` m inside the bounds' warning ring (the assist turns the jet home before the
## ring: the demons wait where the nose will come round to, not out past the edge).
func target_slot_heading(out: float = 0.0, margin: float = 0.0) -> Vector3:
	var h: Vector3 = Vector3(s.fwd().x, 0.0, s.fwd().z)
	h = h.normalized() if h.length() > 0.001 else Vector3.FORWARD
	var c: Array = _bounds.get("center", [12.0, 20.0])
	var cen: Vector3 = Vector3(float(c[0]), 0.0, float(c[1]))
	var me: Vector3 = Vector3(s.pos.x, 0.0, s.pos.z)
	var warn: float = maxf(0.0, float(_bounds.get("warn_m", 800.0)) - margin)
	if out <= 0.0 or (me + h * out).distance_to(cen) <= warn or me.distance_to(cen) < 1.0:
		return h
	var home: Vector3 = (cen - me).normalized()
	var side: float = signf(h.cross(home).y) if absf(h.cross(home).y) > 0.001 else 1.0
	for k: int in range(1, 19):
		var t: Vector3 = h.rotated(Vector3.UP, side * deg_to_rad(10.0 * k))
		if (me + t * out).distance_to(cen) <= warn:
			return t
	return home


## T-368b: is the pilot flying the jet (not the bounds' turn home, Easy's or UPDATE 23's)? A demon starts its run only
## then: a pass the pilot can meet with the nose.
func target_free() -> bool:
	if easy != null and easy.home:
		return false
	return JetRules.bounds_state(s.pos, _bounds) < 2


## T-368b: the load factor the pilot is pulling (a hard break turn shakes a demon off the tail).
func target_g() -> float:
	return s.g_load


## A claw or a bolt on the airframe (T-333: on a part, JetDamage.part_for: a claw from behind favours the engine on its
## side, a bolt takes where it struck). At 0 it goes down: the pilot is thrown clear if there is height, else rides
## it in.
func take_damage(amount: float, by: Node = null) -> void:
	if phase != Phase.AIR or amount <= 0.0:
		return
	var part: String = "all"
	var at: Vector3 = s.pos
	if by != null and is_instance_valid(by) and by is Node3D:
		at = (by as Node3D).global_position
		part = _dmg().part_for(xf_now().affine_inverse() * at, &"claw" if by is Nachtmahr else &"bolt", randf())
	hurt(amount, part)
	if _snd != null:
		_snd.hit(at)
	elif pilot != null and is_instance_valid(pilot) and pilot.is_local:
		AudioDirector.play_2d("impact_flesh", -6.0)


## Airframe points off, from anything (the demons, a pull past the airframe's limit, overspeed, the gear in the wind, a
## hard landing). T-333: on `part` (JetDamage.PARTS; "all" spreads it; "" = judged from the state: over-G the wings,
## overspeed the controls, the gear in the wind or a landing the gear).
func hurt(amount: float, part: String = "") -> void:
	if amount <= 0.0 or phase == Phase.DONE:
		return
	var d: JetDamage = _dmg()
	d.hit_model(amount, d.part_for_model(s, fm) if part == "" else part)
	d.apply(s)
	_hit_flash = 0.3
	_airframe_end()


## At 0 points the airframe goes down: the pilot is thrown clear if there is height, else rides it in.
func _airframe_end() -> void:
	if health <= 0.0 and phase != Phase.DONE:
		var alt: float = s.pos.y - _ground_y(s.pos, s.pos.y - 300.0)
		if phase == Phase.AIR and alt >= float((GLData.table("jet").get("crash", {}) as Dictionary).get("bail_min_alt", 20.0)):
			bail()
		elif phase != Phase.PILOTLESS:
			_crash(s.pos)


# ================================================================== the end of a flight

## Out of the cockpit by parachute; the jet glides on without them and crashes.
func bail() -> void:
	if phase != Phase.AIR:
		return
	bailed = true
	var p: Player = pilot
	_release_pilot()
	if p != null and is_instance_valid(p):
		var chute: Parachute = Parachute.drop(p, xf_now() * Vector3(0.0, 3.0, 0.0), s.velocity())
		chute.home = home_spot()
		JetBailoutMod.on_bail(self, chute)   # UPDATE 27b (T-376): the fall, the jet's demons with it
	_go_pilotless()


func _go_pilotless() -> void:
	phase = Phase.PILOTLESS
	_clear_demons()
	_notify_end(false)


func _crash(at: Vector3) -> void:
	crashed = true
	var p: Player = pilot if phase != Phase.PILOTLESS else null
	var pid: int = p.player_id if p != null and is_instance_valid(p) else 0
	Explosion.detonate(self, at + Vector3.UP * 0.5, JetRules.bomb_cfg(float(RoundManager.current_health()), _bc), pid, &"jet_crash")
	AudioDirector.play_3d("war_plane_down", at, 4.0)
	if p != null and is_instance_valid(p):
		_release_pilot()
		p.global_position = _safe_spot(at)
		p.take_hit(float((GLData.table("jet").get("crash", {}) as Dictionary).get("pilot_damage", 70.0)), self)
	if airframe != null and is_instance_valid(airframe) and airframe.has_method(&"jet_lost"):
		airframe.call(&"jet_lost", at)
	elif airframe != null and is_instance_valid(airframe):
		airframe.visible = true   # (the stand-in: back where it stood)
	if phase != Phase.PILOTLESS:
		_clear_demons()
		_notify_end(false)
	_done()


func _land_end() -> void:
	var xf: Transform3D = Transform3D(s.basis, s.pos)
	var p: Player = pilot
	_release_pilot()
	if p != null and is_instance_valid(p):
		if hub != null and hub.front != null:
			p.global_position = hub.front.unload(p, hub.front.closest(s.pos))
			p.reset_physics_interpolation()
		else:
			p.global_position = _safe_spot(s.pos + s.basis.x * -5.0)
		p.velocity = Vector3.ZERO
	if airframe != null and is_instance_valid(airframe):
		airframe.visible = true
		if airframe.has_method(&"jet_returned"):
			airframe.call(&"jet_returned", xf)
		else:
			airframe.global_transform = xf
	_clear_demons()
	_notify_end(true, xf)
	_done()


func _climb_out() -> void:
	var p: Player = pilot
	_release_pilot()
	if p != null and is_instance_valid(p):
		p.global_position = _safe_spot(s.pos + s.basis.x * -5.0)
	if airframe != null and is_instance_valid(airframe):
		airframe.visible = true
	_notify_end(false, Transform3D(), false)
	_done()


func _finish(was_landed: bool) -> void:
	_release_pilot()
	if airframe != null and is_instance_valid(airframe):
		airframe.visible = true
	_clear_demons()
	_notify_end(was_landed)
	_done()


var _notified: bool = false
var _leaving: bool = false               # T-392: _exit_tree is ending the flight (retire moves nothing then)


func _notify_end(was_landed: bool, xf: Transform3D = Transform3D(), turnaround: bool = true) -> void:
	if _notified:
		return
	_notified = true
	JetMods.end(self, was_landed)
	if airframe != null and is_instance_valid(airframe) and airframe.has_method(&"set_solid"):
		airframe.call(&"set_solid", true)
	if hub != null and is_instance_valid(hub):
		hub.local_ended(_pid, airframe, was_landed, xf, turnaround)
	ended.emit(was_landed)


func _release_pilot() -> void:
	var p: Player = pilot
	if cam != null and is_instance_valid(cam):
		cam.current = false
		if _leaving:
			cam.queue_free()
		else:
			retire(cam, get_parent())   # (T-392: its speed streaks are particles; see retire)
		cam = null
	if hud != null and is_instance_valid(hud):
		hud.queue_free()
		hud = null
	if p == null or not is_instance_valid(p):
		return
	p.carry_no_weapons = false
	if p.weapons != null:
		p.weapons.visible = true
	if p.carry == self:
		p.end_carry(self)
	if p.is_local and p.camera != null and p.is_inside_tree():
		p.camera.make_current()


func _clear_demons() -> void:
	for d: Variant in demons:
		if is_instance_valid(d):
			(d as Nachtmahr).flight = null
			if hub != null and Net.session != null and (Net.is_client() or Net.is_host()) and (d as Nachtmahr).is_alive():
				hub.send_demon_gone(String((d as Nachtmahr).name), false)
	demons.clear()


func _done() -> void:
	phase = Phase.DONE
	pilot = null
	if _model != null and is_instance_valid(_model):
		retire(_model, get_parent())   # (T-392: the airframe's smoke, fire and vapour are particles; see retire)
		_model = null
	queue_free()


## T-392: a node that draws particles leaves the scene hidden first and is freed `frames` drawn frames later; given
## `keep_under`, it is moved there first so it outlives a parent freed this frame. Freed while it is still drawn, the
## renderer's own thread can be handed its particles after the free: the frame being drawn asks for the particles'
## view axis while this one frees them, and the engine prints `Parameter "particles" is null`
## (particles_set_view_axis; 21 times in the owner's game of 2026-12-08, with the separate render thread). A hidden
## node is left out of the frame's cull, so nothing is asked of it. Off the tree it is freed at once.
static func retire(n: Node, keep_under: Node = null, frames: int = 2) -> void:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return
	if not n.is_inside_tree():
		n.queue_free()
		return
	var tree: SceneTree = n.get_tree()
	if n is Node3D:
		(n as Node3D).visible = false
	n.process_mode = Node.PROCESS_MODE_DISABLED
	if keep_under != null and is_instance_valid(keep_under) and keep_under.is_inside_tree() and n.get_parent() != keep_under:
		var xf: Transform3D = (n as Node3D).global_transform if n is Node3D else Transform3D()
		n.get_parent().remove_child(n)
		keep_under.add_child(n)
		if n is Node3D:
			(n as Node3D).global_transform = xf
	for i: int in maxi(1, frames):
		await tree.process_frame
	if is_instance_valid(n):
		n.queue_free()


# ================================================================== helpers

func _place_pilot() -> void:
	if pilot == null or not is_instance_valid(pilot) or pilot.carry != self:
		return
	var c: Array = _f.get("cockpit", [0.0, 1.25, -1.3])
	pilot.global_position = global_transform * Vector3(float(c[0]), float(c[1]), float(c[2]))
	pilot.velocity = s.velocity()


func _ground_y(at: Vector3, fallback: float) -> float:
	if not is_inside_tree():
		return fallback
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4.0, at + Vector3.DOWN * 400.0, MASK_GROUND)
	if pilot != null and is_instance_valid(pilot):
		q.exclude = [pilot.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	JetPerf.rays += 1
	JetPerf.terrain += 1
	var y: float = (hit["position"] as Vector3).y if not hit.is_empty() else -INF
	y = maxf(y, JetHub.terrain_height(get_tree(), at.x, at.z))
	return y if y > -INF else fallback


## The ground under `p` for the demons (the world, and the open country on a terrain map).
func ground_at(p: Vector3) -> float:
	return _ground_y(p, -1000.0)


## A place to stand near `p`: walkable ground in an open zone (JetFlight.landing_spot), else beside the airframe.
func _safe_spot(p: Vector3) -> Vector3:
	return landing_spot(self, p, home_spot())


## Beside where the airframe stood (the airfield is open: the pilot got there).
## Beside the strip, on the airframe's side of it (the field is open: the pilot took off from it).
func home_spot() -> Vector3:
	if hub != null and hub.front != null:
		# Guide selection can change mid-air. A crash or an unsuccessful
		# bailout cannot move the pilot to the other field by itself.
		return hub.front.exit_point(hub.front.closest(airframe.global_position) if pilot != null and pilot.is_bot else hub.front.dock)
	var c: Vector3 = strip.get("center", s.pos)
	var d: Vector3 = strip.get("dir", Vector3.FORWARD)
	var right: Vector3 = Vector3(d.x, 0.0, d.z).normalized().cross(Vector3.UP)
	var toward: Vector3 = (airframe.global_position - c) if airframe != null and is_instance_valid(airframe) else right
	var side: float = 1.0 if toward.dot(right) >= 0.0 else -1.0
	var at: Vector3 = c + right * side * (float(strip.get("width", 14.0)) * 0.5 + 8.0)
	return Vector3(at.x, _ground_y(at + Vector3.UP * 20.0, c.y) + 0.1, at.z)


## Where a body set down at `p` may stand, by the parkour guard's rules (Player.pk_illegal_landing): solid ground
## under it (the open country is no floor), inside an open zone (outside every zone is a roof or beyond the map, on a
## map with zones), and on the navmesh's level (no more than nav_guard_dy over it, within 1.5 m of it on the flat):
## neither a bail out nor a crash skips a paid door or leaves a body on a hangar's roof; else `home`.
static func landing_spot(n: Node3D, p: Vector3, home: Vector3) -> Vector3:
	if n == null or not n.is_inside_tree():
		return p
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 60.0, 1)
	var hit: Dictionary = n.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return home
	var at: Vector3 = (hit["position"] as Vector3) + Vector3.UP * 0.1
	return at if spot_legal(n, at) else home


static func spot_legal(n: Node3D, at: Vector3) -> bool:
	var tree: SceneTree = n.get_tree()
	if tree.get_first_node_in_group(&"zone_volumes") != null:
		var z: StringName = ZoneVolume.zone_at(tree, at + Vector3.UP * 0.2)
		if z == &"" or not GameState.is_zone_open(z):
			return false
	var map_rid: RID = n.get_world_3d().navigation_map
	if map_rid.is_valid() and not NavigationServer3D.map_get_regions(map_rid).is_empty():
		var c: Vector3 = NavigationServer3D.map_get_closest_point(map_rid, at)
		var dy: float = float(((GLData.table("movement") as Dictionary).get("parkour", {}) as Dictionary).get("nav_guard_dy", 1.8))
		if at.y - c.y > dy or Vector2(at.x - c.x, at.z - c.z).length() > 1.5:
			return false
	return true


## The stand-in model (no Ho229Model.set_pose): its gear nodes shrink away as the gear comes up.
func _gear_anim(_delta: float) -> void:
	if _model != null and _model.has_method(&"set_pose"):
		return
	for g: Node3D in _gear:
		g.visible = s.gear_pos > 0.05
		g.scale = Vector3.ONE * (0.3 + 0.7 * s.gear_pos)


## The airframe's pose for the model (Ho229Model.set_pose; the contract is in docs/u23/WORKER_RULES.md).
func pose() -> Dictionary:
	return {
		"pitch": stick.x, "roll": stick.y, "yaw": stick.z, "flaps": s.flap_pos, "airbrake": s.brake_pos, "gear": s.gear_pos,
		"canopy": 0.0, "spool_l": s.spool(0), "spool_r": s.spool(1), "nosewheel": stick.z if s.on_ground else 0.0,
		"speed": s.speed, "on_ground": s.on_ground, "g": s.g_load, "throttle": s.throttle,
		"vapour": vapour_of(s.g_load, s.speed, GLData.table("jet").get("camera", {})),
		"dmg": damage_state(),
	}


## T-333: the wingtip vapour the model draws (0..1): a hard pull at speed (camera.vapour_from_g .. vapour_full_g, faded
## in by vapour_speed_mps), and a thin trail at high speed alone (vapour_fast_mps .. vapour_fast_full_mps, at most
## vapour_fast_max).
static func vapour_of(g: float, speed: float, cc: Dictionary) -> float:
	var pull: float = clampf((absf(g) - float(cc.get("vapour_from_g", 3.6))) / maxf(0.1, float(cc.get("vapour_full_g", 6.0)) - float(cc.get("vapour_from_g", 3.6))), 0.0, 1.0)
	pull *= clampf(speed / maxf(1.0, float(cc.get("vapour_speed_mps", 60.0))), 0.0, 1.0)
	var fast: float = clampf((speed - float(cc.get("vapour_fast_mps", 135.0))) / maxf(1.0, float(cc.get("vapour_fast_full_mps", 165.0)) - float(cc.get("vapour_fast_mps", 135.0))), 0.0, 1.0)
	return maxf(pull, fast * float(cc.get("vapour_fast_max", 0.5)))


## The damage the model shows (T-333: JetDamage's parts): engine_l / engine_r 0 fine, 1 smoke, 2 fire, 3 out;
## wing_l / wing_r 0..1 (the share of that wing's points gone); fuel_leak.
func damage_state() -> Dictionary:
	return _dmg().model_state()


## The cockpit's dials (Ho229Model.set_instruments).
func instruments() -> Dictionary:
	return {"ias_kmh": shown_kmh(), "alt_m": maxf(0.0, agl), "slip": clampf(s.slip / 10.0, -1.0, 1.0),
		"turn": clampf(_turn_rate / 0.6, -1.0, 1.0), "fuel": s.fuel / maxf(1.0, float(_fc.get("max", 100.0))),
		"rpm_l": s.spool(0), "rpm_r": s.spool(1)}


## The speed the HUD and the airspeed dial show: km/h x hud.speed_scale (the world is small; see jet.json `hud`).
func shown_kmh() -> float:
	return s.speed * 3.6 * float(_hc.get("speed_scale", 2.0))


## Where the pilot is aiming, far out along the aim (the HUD's aim circle).
func aim_point() -> Vector3:
	return s.pos + aim_dir * 2000.0


## T-333: the feel's tick, every phase (step() calls it after the airframe moved): an engine fire burns on
## (JetDamage.tick), the rounds in the air fly on (JetGunnery.tick), and the jet is heard (JetSound: the whine follows
## each engine's spool, not the lever).
func _sound(delta: float) -> void:
	var d: JetDamage = _dmg()
	if phase == Phase.AIR or phase == Phase.ROLL or phase == Phase.ROLLOUT:
		if d.tick(delta, s.eng_on and s.fuel > 0.0) > 0.0:
			_airframe_end()
			if phase == Phase.DONE:
				return
	if d.dirty:
		d.apply(s)
	if _guns != null and is_instance_valid(_guns):
		_guns.tick(delta)
	if _engine != null:   # (T-295's two loops make way for JetSound)
		_engine.queue_free()
		_engine = null
	if _wind != null:
		_wind.queue_free()
		_wind = null
	if _snd == null:
		_snd = JetSound.new(false)
		if _model != null and _model.has_method(&"anchor_positions"):
			var an: Dictionary = _model.call(&"anchor_positions")
			if an.has("Exhaust_L"):
				_snd.exhaust_l = an["Exhaust_L"]
		add_child(_snd)
	_snd.update_flight(s, fm, [d.engine_level(0) == 2, d.engine_level(1) == 2], delta)
	if s.on_ground and not _was_ground and phase == Phase.ROLLOUT:
		_snd.touchdown(last_touchdown_sink)
	_was_ground = s.on_ground


func _warnings() -> void:
	var w: String = ""
	var gc: JetGcas = JetControlsMod.gcas_of(self)   # T-374: ground avoidance owns PULL UP (null: UPDATE 23's look-ahead)
	if phase == Phase.AIR:
		if gc != null and gc.acting:
			w = "AUTO PULL-UP"
		elif gc.warning if gc != null else (ground_ahead_clearance(2.5) < 12.0 and not JetRules.on_strip(s.pos, strip, 40.0, 120.0)):
			w = "PULL UP"
		elif not s.engine:
			w = "ENGINES OUT: GLIDE TO THE STRIP OR BAIL"
		elif JetRules.stalled(s):
			w = "STALL: EASE THE STICK, NOSE DOWN"
		elif s.gear_pos > 0.05 and s.speed > fm.gear_limit:
			w = "GEAR: TOO FAST, RAISE IT"
		elif s.speed > fm.vne:
			w = "OVERSPEED: THROTTLE BACK, AIRBRAKE"
		elif JetRules.bounds_state(s.pos, _bounds) >= 1:
			w = str(get_meta(&"flak_warn")) if has_meta(&"flak_warn") else ("BOUNDARY: TURNING HOME" if easy != null else "BOUNDARY: TURN BACK")   # (T-363: Easy turns home by itself; T-375: JetFlakMod's FLAK line)
		elif s.fuel <= float(_fc.get("critical", 10.0)):
			w = "FUEL CRITICAL: LAND NOW"
		elif s.fuel <= float(_fc.get("low", 25.0)):
			w = "FUEL LOW"
		elif health <= 30.0:
			w = "AIRFRAME DAMAGED"
	elif phase == Phase.ROLL and s.speed < 1.0 and s.throttle <= 0.01:
		w = ""
	if w == "" and _scrape_t > 0.0:
		w = "SCRAPE   •   AIRFRAME DAMAGED"
	if easy != null and phase == Phase.AIR and w == "PULL UP" and instructor_floor:
		w = ""   # (T-363: on Easy the floor is already pulling up; the warning would only alarm)
	warn = w


## Metres between the jet and the ground where it will be in `seconds` at this velocity (the PULL UP warning).
func ground_ahead_clearance(seconds: float) -> float:
	var ahead: Vector3 = s.pos + s.velocity() * seconds
	return ahead.y - _ground_y(Vector3(ahead.x, maxf(ahead.y, s.pos.y), ahead.z), -1000.0)


## The pilot's readout (JetHud).
func hud_readout() -> Dictionary:
	var gy: float = _ground_y(s.pos, s.pos.y)
	return {
		"speed": s.speed, "speed_kmh": shown_kmh(), "alt": maxf(0.0, s.pos.y - gy), "throttle": s.throttle,
		"spool_l": s.spool(0), "spool_r": s.spool(1), "g": s.g_load, "aoa": s.aoa, "buffet": s.buffet, "stall": s.stall,
		"gear": s.gear_pos, "gear_down": s.gear_down, "gear_broken": s.gear_broken, "flaps": s.flap_detent, "airbrake": s.brake_pos,
		"mouse_aim": showing_aim(), "floor": instructor_floor, "chocked": chocked and phase == Phase.ROLL,
		"fuel_pct": 100.0 * s.fuel / maxf(1.0, float(_fc.get("max", 100.0))),
		"fuel_low": float(_fc.get("low", 25.0)), "fuel_crit": float(_fc.get("critical", 10.0)),
		"ammo": ammo, "bombs": bombs, "hp_pct": 100.0 * health / maxf(1.0, float((GLData.table("jet").get("health", {}) as Dictionary).get("max", 100.0))),
		"demons": demons.size(), "warn": warn,
	}.merged(_feel_readout())


## T-333: the HUD's part of the readout: the airframe by parts, the engines' states, the leak, the lead on a demon.
func _feel_readout() -> Dictionary:
	var d: JetDamage = _dmg()
	var r: Dictionary = {"dmg": d.readout(), "eng_level_l": d.engine_level(0), "eng_level_r": d.engine_level(1),
		"leaking": s.fuel_leak > 0.0, "gunsight": cam != null and is_instance_valid(cam) and cam.gunsight,
		"lead": Vector3.INF, "lead_of": Vector3.INF}
	# (UPDATE 27, T-365: any hostile air target in the group jet_target, not only this flight's demons)
	if bool(GLSettings.values.get("jet_lead_indicator", true)) and phase == Phase.AIR:
		var lt: Dictionary = guns().lead_target(xf_drawn(), s.vel)   # (T-373: from the drawn jet, as the gun marker)
		if not lt.is_empty():
			r["lead"] = lt["meet"]
			r["lead_of"] = lt["pos"]
	return r


## The how-to on a player's first flights (jet.json howto_flights), with the keys bound now on the device in use.
func _howto() -> void:
	var seen: int = 0
	if ProfileSave.profile.get("hints_seen", null) is Dictionary:
		seen = int((ProfileSave.profile["hints_seen"] as Dictionary).get("jet_flights", 0))
	if seen >= int(GLData.table("jet").get("howto_flights", 2)) or hud == null:
		return
	if not (ProfileSave.profile.get("hints_seen", null) is Dictionary):
		ProfileSave.profile["hints_seen"] = {}
	ProfileSave.profile["hints_seen"]["jet_flights"] = seen + 1
	ProfileSave.save_profile()
	hud.show_howto(howto_text(GLSettings.using_pad), 14.0)


static func key(action: StringName, pad: bool) -> String:
	var raw: String = GLSettings.binding_label(action, pad)
	return MenuSettings.pad_name(raw) if pad else raw


static func howto_text(pad: bool) -> String:
	# (T-332: the keys of the new controls. T-374: brought up to date: the levels, the missiles, the bomb sight, the
	# auto-land, the view and the eject; the key strip on the right of the screen says the same while flying.)
	var level: StringName = JetAssist.setting()
	if pad:
		var fly: String = "Left stick: point where you want to go (let go: it levels off)" if level == &"easy" else "Left stick: back to climb, sideways to roll"
		return "Ho 229: %s; right stick looks round. [%s] throttle up, [%s] down. [%s] cannon, [%s] bomb, [%s] missile. [%s] change view. [%s] auto-land. Hold [%s] to eject. The keys are on the right of the screen." % [
			fly, key(&"jet_throttle_up", true), key(&"jet_throttle_down", true), key(&"fire", true), key(&"jet_bomb", true),
			key(&"jet_missile", true), key(&"jet_camera", true), key(&"jet_autoland", true), key(&"jet_bail", true)]
	var up: String = key(&"move_forward", false) if bool(GLSettings.values.get("jet_keys_w_climbs", false)) else key(&"move_back", false)
	var fly_k: String
	match level:
		&"easy":
			fly_k = "Point with the mouse (or the move keys) and the jet flies there; let go and it levels off and holds its height."
		&"assisted":
			fly_k = "Move the mouse to where you want to go: the jet follows the circle. The move keys steer too, and the turn they make is kept."
		_:
			fly_k = "The mouse is the stick; [%s] climbs, [%s] [%s] roll." % [up, key(&"move_left", false), key(&"move_right", false)]
	return "Ho 229: %s [%s] throttle up, [%s] down (or the wheel). [%s] cannon, [%s] bomb, [%s] bomb sight, [%s] missile ([%s] switches to the rockets). [%s] change view. [%s] auto-land, [%s] assist level. Hold [%s] to eject. The keys are on the right of the screen." % [
		fly_k, key(&"jet_throttle_up", false), key(&"jet_throttle_down", false), key(&"fire", false), key(&"jet_bomb", false),
		key(&"jet_bomb_view", false), key(&"jet_missile", false), key(&"jet_weapon_mode", false), key(&"jet_camera", false),
		key(&"jet_autoland", false), key(&"jet_assist_cycle", false), key(&"jet_bail", false)]


func _exit_tree() -> void:
	if phase != Phase.DONE:
		_leaving = true   # (the tree is letting go of it: nothing is moved to its parent now)
		_release_pilot()
		_clear_demons()


## A bomb on its way down: the jet's velocity, gravity and a little drag; it bursts where it meets the world.
class JetBomb extends Node3D:
	const G: float = 9.8                     # (the bomb sight steps the same: JetBombsight.predict)
	var vel: Vector3 = Vector3.ZERO
	var by_player: int = 0
	var cfg: Dictionary = {}
	var drag: float = 0.02
	var flight: Node = null
	var life: float = 30.0
	var burst_at: Vector3 = Vector3.INF
	var target_hits: Vector2i = Vector2i.ZERO   # UPDATE 27: jet_targets hit / destroyed by the burst
	var weapons: Object = null                  # UPDATE 27: the flight's JetWeapons (the stick's result), or null
	var _mesh: MeshInstance3D = null
	var _was: Vector3 = Vector3.INF             # T-373: where the last two ticks left it (the mesh is drawn between them)
	var _now: Vector3 = Vector3.INF
	var frac_override: float = -1.0             # tests: the interpolation fraction (< 0: the engine's)

	func _ready() -> void:
		var m: MeshInstance3D = MeshInstance3D.new()
		_mesh = m
		var cm: CapsuleMesh = CapsuleMesh.new()
		cm.radius = 0.18
		cm.height = 1.1
		m.mesh = cm
		m.rotation_degrees = Vector3(90, 0, 0)
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.2, 0.22, 0.2)
		m.material_override = mat
		add_child(m)

	func _physics_process(delta: float) -> void:
		step(delta)

	func step(delta: float) -> void:
		life -= delta
		vel += Vector3.DOWN * G * delta
		vel -= vel * drag * delta
		var from: Vector3 = global_position
		var to: Vector3 = from + vel * delta
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, JetFlight.MASK_GROUND)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() and to.y <= JetHub.terrain_height(get_tree(), to.x, to.z):
			hit = {"position": Vector3(to.x, JetHub.terrain_height(get_tree(), to.x, to.z), to.z)}
		if not hit.is_empty() or life <= 0.0:
			var at: Vector3 = hit["position"] if not hit.is_empty() else from
			burst_at = at
			_burst(at)
			return
		global_position = to
		_was = from
		_now = to
		if vel.length() > 0.5 and absf(vel.normalized().y) < 0.99:
			look_at(to + vel, Vector3.UP)

	## T-373: the bomb drawn between its last two ticks (it falls beside a jet drawn the same way; on its tick
	## position it jumped a tick's travel every tick, 2 m at 125 m/s, under the camera).
	func _process(_delta: float) -> void:
		if _mesh != null and _now.is_finite():
			_mesh.global_position = _was.lerp(_now, Engine.get_physics_interpolation_fraction() if frac_override < 0.0 else frac_override)

	func _burst(at: Vector3) -> void:
		var zs: Array = []
		if flight != null and is_instance_valid(flight):
			zs = flight.call(&"_zombies")
		Explosion.detonate(self, at + Vector3.UP * 0.3, cfg, by_player, &"jet_bomb")
		# (UPDATE 27, T-365: every jet_target inside the blast too: the airship's gas cells, a ground target)
		target_hits = JetTargets.burst(get_tree(), at, float(cfg["radius"]), float(cfg["damage"]), by_player, &"bomb")
		if weapons != null and is_instance_valid(weapons):
			weapons.call(&"on_bomb_burst", at, target_hits)
		if flight != null and is_instance_valid(flight) and not (flight.get("test_zombies") as Array).is_empty():
			# (tests: no director, so Explosion found nobody; the same blast on the test's dead)
			var radius: float = float(cfg["radius"]) * PerkManager.explosive_mults(by_player).y
			for v: Variant in zs:
				var z: Zombie = (v if is_instance_valid(v) else null) as Zombie
				if z != null and is_instance_valid(z) and z.is_active() and z.global_position.distance_to(at) <= radius:
					z.take_damage(float(cfg["damage"]), &"torso", &"jet_bomb", by_player, &"explosive")
		queue_free()
