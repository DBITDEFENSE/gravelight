class_name TotenvogelStation
extends Interactable
## UPDATE 27 section 9 (T-369): the ground players' part of the airship fight (bosses/totenvogel.json "stations"):
## the airfield's flak gun by the control hut (kind &"flak") and two searchlights along the strip (kind &"light").
## Spawned by the TotenvogelEncounter when the ship comes (every peer, the same path), gone when it is down.
##
##   Use (hold) to man it: the body is held at the seat (Player.begin_carry), the guns put away, the view aims it;
##   the jump key (or Use again, or going down) leaves it.
##   flak     the fire key fires led shells (rpm, shell_mps) at the ship's parts: a shell bursts within burst_m of a
##            part's volume and does `damage` (kind flak). Clients send only their aim on firing.
##   light    a part held inside the beam (half_angle_deg, range_m) takes beam.damage_mult more from every hit, and a
##            turret in it scatters its shells (attacks.flak.lit_spread_mult)
## A squad bot takes a free station after bot_after_s (host): on the gun it leads the part the pilot is after within
## bot_error_m; on a light it holds the beam on that part (bot_track_deg_s).
## Online: the host owns who is on it; the operator's own machine aims it (a human's view; the host's bots) and
## sends the aim to the host at searchlight.net_hz. The host flies every shell and confirms actual damage.

const R = preload("res://gravelight/enemies/totenvogel/totenvogel_rules.gd")

var kind: StringName = &"flak"
var row: Dictionary = {}                 # the station's row (pos, yaw_deg)
var encounter: Node = null               # TotenvogelEncounter
var embedded := false                   # a purchased emplacement supplies its own model and interaction
var custom_seat := Vector3.INF
var operator_id: int = 0
var yaw: float = 0.0                     # world yaw of the aim (radians, 0 = -Z)
var pitch: float = 0.35
var shots: int = 0                       # shells fired from this machine (tests)
var shell_hits: int = 0                  # shells that burst on a part (this machine)
var lit_t: float = 0.0                   # seconds a part has been lit (host; tests)
var _sc: Dictionary = {}                 # flak_gun or searchlight block
var _c: Dictionary = {}
var _pivot: Node3D = null
var _light: SpotLight3D = null
var _shaft: MeshInstance3D = null
var _shells: Array = []                  # {pos, vel, life}
var _return_pos := Vector3.INF
var _camera_far := 0.0
var _marker: Label3D
var _ring: AimRing
var _feedback_s := 0.0
var _feedback := ""
var _cool: float = 0.0
var _free_t: float = 0.0                 # host: seconds nobody has been on it
var _air_cover_t := 0.0
var _net_t: float = 0.0
var _swept: bool = false


func _ready() -> void:
	_c = R.cfg()
	var st: Dictionary = R.sec("stations", _c)
	_sc = (st.get("flak_gun", {}) if kind == &"flak" else st.get("searchlight", {})) as Dictionary
	GLBus.player_downed.connect(func(pid: int) -> void:
		if pid == operator_id and Net.is_authority():
			leave())
	if embedded:
		set_physics_process(false)
		return
	interact_size = Vector3(4.2, 2.2, 4.2) if kind == &"flak" else Vector3(2.2, 2.2, 2.2)
	interact_offset = Vector3(0, 1.1, 0)
	var p2: Vector2 = R.v2(row.get("pos", [0.0, 0.0]))
	var at: Vector3 = Vector3(p2.x, 0.0, p2.y)
	at.y = _ground(at)
	position = at
	rotation.y = deg_to_rad(float(row.get("yaw_deg", 0.0)))
	yaw = rotation.y
	super._ready()
	add_to_group(&"totenvogel_stations")
	if kind == &"flak":
		_marker = add_label(self, "[%s]  FLAK" % prompt_key(&"interact"), Vector3.UP * 2.7, 42, Hud.SCRIP_COL, SurfaceText.FLOAT)
		_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_marker.visibility_range_end = 36.0


func _ground(at: Vector3) -> float:
	if not is_inside_tree():
		return 0.0
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(at.x, 200.0, at.z), Vector3(at.x, -50.0, at.z), 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else 0.0


func build_greybox() -> void:
	var iron: StandardMaterial3D = greybox_mat(Color(0.18, 0.19, 0.2))
	var sand: StandardMaterial3D = greybox_mat(Color(0.42, 0.38, 0.3))
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	if kind == &"flak":
		# a sandbagged ring round a pedestal gun, its seat behind the breech
		for i: int in 10:
			var a: float = TAU * float(i) / 10.0
			var bag: MeshInstance3D = add_box(self, Vector3(1.4, 0.7, 0.6), Vector3(cos(a) * 2.6, 0.35, sin(a) * 2.6), sand)
			bag.rotation.y = -a
		add_box(self, Vector3(0.7, 1.2, 0.7), Vector3(0, 0.6, 0), iron)
		_pivot.position = Vector3(0, 1.35, 0)
		add_child(_pivot)
		add_box(_pivot, Vector3(1.1, 0.5, 1.2), Vector3(0, 0, 0), iron)
		for sx: float in [-0.18, 0.18]:
			var barrel: MeshInstance3D = MeshInstance3D.new()
			var cm: CylinderMesh = CylinderMesh.new()
			cm.top_radius = 0.06
			cm.bottom_radius = 0.09
			cm.height = 2.6
			barrel.mesh = cm
			barrel.material_override = iron
			barrel.rotation.x = -PI * 0.5
			barrel.position = Vector3(sx, 0.1, -1.6)
			_pivot.add_child(barrel)
		add_box(self, Vector3(0.5, 0.1, 0.5), Vector3(0, 0.95, 0.6), iron)
		var l: Label3D = add_label(self, "FLAK", Vector3(0, 0.9, 2.95), 22, Color(0.9, 0.85, 0.7))
		l.rotation.y = 0.0
	else:
		add_box(self, Vector3(1.0, 0.9, 1.0), Vector3(0, 0.45, 0), iron)
		_pivot.position = Vector3(0, 1.5, 0)
		add_child(_pivot)
		var drum: MeshInstance3D = MeshInstance3D.new()
		var cm2: CylinderMesh = CylinderMesh.new()
		cm2.top_radius = 0.75
		cm2.bottom_radius = 0.65
		cm2.height = 1.0
		drum.mesh = cm2
		drum.material_override = greybox_mat(Color(0.5, 0.42, 0.25))
		drum.rotation.x = PI * 0.5
		_pivot.add_child(drum)
		var lens: MeshInstance3D = MeshInstance3D.new()
		var lm: CylinderMesh = CylinderMesh.new()
		lm.top_radius = 0.72
		lm.bottom_radius = 0.72
		lm.height = 0.05
		lens.mesh = lm
		lens.material_override = greybox_mat(Color(1.0, 0.95, 0.8), 3.0)
		lens.rotation.x = PI * 0.5
		lens.position = Vector3(0, 0, -0.52)
		_pivot.add_child(lens)
		_light = SpotLight3D.new()
		_light.spot_range = float(_sc.get("light_range_m", 1500.0))
		_light.spot_angle = float(_sc.get("half_angle_deg", 4.0)) * 1.2
		_light.spot_attenuation = 0.4
		_light.light_energy = float(_sc.get("light_energy", 14.0))
		_light.light_color = Color(1.0, 0.96, 0.85)
		_light.shadow_enabled = false
		_light.position = Vector3(0, 0, -0.6)
		_light.visible = false
		_pivot.add_child(_light)
		_shaft = MeshInstance3D.new()
		var cone: CylinderMesh = CylinderMesh.new()
		var len: float = 600.0
		cone.bottom_radius = 0.7
		cone.top_radius = tan(deg_to_rad(float(_sc.get("half_angle_deg", 4.0)))) * len
		cone.height = len
		cone.radial_segments = 16
		cone.rings = 1
		cone.cap_top = false
		cone.cap_bottom = false
		_shaft.mesh = cone
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = load("res://gravelight/world/landscape/shaders/light_beam.gdshader") as Shader
		sm.set_shader_parameter("color", Vector3(1.0, 0.95, 0.8))
		sm.set_shader_parameter("intensity", 0.22)
		sm.set_shader_parameter("length_falloff", 1.2)
		sm.set_shader_parameter("near_fade", 4.0)
		_shaft.material_override = sm
		_shaft.set_instance_shader_parameter("beam_len", len)
		_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shaft.rotation.x = -PI * 0.5
		_shaft.position = Vector3(0, 0, -0.6 - len * 0.5)
		_shaft.visible = false
		_pivot.add_child(_shaft)
		var l2: Label3D = add_label(self, "SCHEINWERFER", Vector3(0, 0.6, 0.52), 16, Color(0.9, 0.85, 0.7))
		l2.rotation.y = 0.0


# ================================================================== manning

func get_prompt(player: Player) -> String:
	if not can_interact(player):
		return ""
	return "Hold [%s] to %s" % [prompt_key(&"interact"), "man the flak gun" if kind == &"flak" else "take the searchlight"]


func can_interact(player: Player) -> bool:
	return player != null and player.is_alive() and player.carry == null and _ship() != null \
		and (operator_id == 0 or (not player.is_bot and GameState.bot_ids.has(operator_id)))


func hold_time(_player: Player) -> float:
	return 0.5


func interact(player: Player) -> void:
	if not Net.is_authority() or player == null:
		return
	if operator_id == player.player_id:
		leave()
	elif can_interact(player):
		if operator_id != 0:
			leave()   # a human may relieve a bot
			_cool = 0.0
		man(player.player_id)


## The host seats `pid` (a player or a bot); every peer mirrors it.
func man(pid: int) -> void:
	if Net.is_authority():
		_apply_man(pid)
		if Net.replicating():
			Net.mirror(self, &"net_man", [pid])


func net_man(pid: int) -> void:
	if not Net.is_authority():
		_apply_man(pid)


func _apply_man(pid: int) -> void:
	if _air_cover_t > 0.0:
		# Taking the controls should not inherit the field crew's long pause.
		_cool = 0.0
		_air_cover_t = 0.0
	operator_id = pid
	set_physics_process(true)
	_free_t = 0.0
	var p: Player = _player(pid)
	if _marker != null:
		_marker.visible = GameState.bot_ids.has(pid)
	if kind == &"flak" and Net.is_authority():
		var hub: JetHub = JetHub.find(get_tree())
		if hub != null:
			hub.set_gunner(pid, self)
		if not embedded and encounter != null and is_instance_valid(encounter) and not (encounter.get(&"lines_said") as Array).has("OPR_TV_FLAKGUN"):
			encounter.call(&"say", "OPR_TV_FLAKGUN")
	if p != null and _drives(p):
		_return_pos = p.global_position
		p.begin_carry(self)
		p.carry_no_weapons = true
		if p.weapons != null:
			p.weapons.set_holstered(true)
		if p.camera != null and not p.is_bot:
			_camera_far = p.camera.far
			p.camera.far = maxf(_camera_far, float(_sc["range_m"]) + 100.0)
			p.carry_pitch_lim = Vector2(deg_to_rad(-5), deg_to_rad(88))
			var part := _aim_part()
			if part != null:
				var a := aim_of(aim_origin(), _lead(part))
				p.rotation.y = a.x
				p.set_look_pitch(a.y)
			if kind == &"flak":
				_ring = AimRing.new()
				_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var hud := get_tree().get_first_node_in_group(&"hud")
				(hud if hud != null else self).add_child(_ring)
	_set_beam(true)


func leave() -> void:
	if Net.is_authority():
		_apply_leave()
		if Net.replicating():
			Net.mirror(self, &"net_leave", [])


func net_leave() -> void:
	if not Net.is_authority():
		_apply_leave()


## A client operator asks the host to let them off.
func net_by_leave(pid: int) -> void:
	if Net.is_authority() and pid == operator_id:
		leave()


## A client operator's aim (yaw, pitch) at net_hz: the host keeps it (the beam's test) and mirrors it.
func net_by_aim(pid: int, y: float, p: float) -> void:
	if not Net.is_authority() or pid != operator_id or not is_finite(y) or not is_finite(p):
		return
	yaw = y
	pitch = p
	if Net.replicating():
		Net.mirror(self, &"net_aim", [y, p])


func net_aim(y: float, p: float) -> void:
	var op: Player = _player(operator_id)
	if op != null and _drives(op):
		return   # (the operator's own machine aims it)
	yaw = y
	pitch = p


func net_callable() -> Array:
	return ["net_by_leave", "net_by_aim", "net_by_fire"]


func _apply_leave() -> void:
	var was: int = operator_id
	operator_id = 0
	_free_t = 0.0
	var p: Player = _player(was)
	if kind == &"flak" and Net.is_authority():
		var hub: JetHub = JetHub.find(get_tree())
		if hub != null:
			hub.set_gunner(was, null)
	if is_instance_valid(_ring):
		_ring.queue_free()
		_ring = null
	if _marker != null:
		_marker.show()
	if p != null and _drives(p):
		if _camera_far > 0.0 and p.camera != null:
			p.camera.far = _camera_far
		if p.carry == self:
			if _return_pos.is_finite():
				p.global_position = _return_pos
				p.reset_physics_interpolation()
			p.end_carry(self)
		p.prompt_text = ""
		if p.weapons != null:
			p.weapons.set_holstered(false)
	_camera_far = 0.0
	_feedback_s = 0.0
	_set_beam(false)


func release_all() -> void:
	if operator_id != 0:
		_apply_leave()
	_shells.clear()


## Does this machine simulate `p` (its own human, or the host's bots)?
func _drives(p: Player) -> bool:
	return p.is_local or (p.is_bot and Net.is_authority())


func _player(pid: int) -> Player:
	if pid == 0 or not is_inside_tree():
		return null
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.player_id == pid:
			return p
	return null


func sweep_up() -> void:
	_swept = true


func _set_beam(on: bool) -> void:
	if _light != null:
		_light.visible = on or _swept
	if _shaft != null:
		_shaft.visible = on or _swept


# ================================================================== the aim

func aim_origin() -> Vector3:
	if embedded:
		return global_position + Vector3.UP * 2.2
	return _pivot.global_position if _pivot != null else global_position + Vector3.UP * 1.4


func aim_forward() -> Vector3:
	return (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Vector3(0, 0, -1)).normalized()


## The yaw and pitch that point from `from` at `to`.
static func aim_of(from: Vector3, to: Vector3) -> Vector2:
	var d: Vector3 = to - from
	return Vector2(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))


## Host: is `part` held in this searchlight's beam?
func lights(part: Node3D) -> bool:
	if kind != &"light" or (operator_id == 0 and not _swept) or part == null:
		return false
	if operator_id == 0:
		return false
	var r: float = float(R.part_cfg(StringName(str(part.get(&"kind")))).get("radius", 4.0))
	return R.in_beam(aim_origin(), aim_forward(), part.global_position, float(_sc.get("half_angle_deg", 4.0)), float(_sc.get("range_m", 1500.0)), r)


func _ship() -> TotenvogelShip:
	var value: Variant = encounter.get(&"ship") if is_instance_valid(encounter) else null
	if not is_instance_valid(value):
		return null
	var ship := value as TotenvogelShip
	if ship == null or ship.departing or ship.phase >= R.DOWN:
		return null
	return ship


func _lead(part: TotenvogelPart) -> Vector3:
	if kind == &"light":
		return part.global_position
	var speed := float(_sc["shell_mps"])
	var point := R.lead_point(aim_origin(), part.global_position, (part.ship as TotenvogelShip).vel, speed)
	var flight_s := aim_origin().distance_to(point) / speed
	return point + Vector3.UP * (4.9 * flight_s * flight_s)


## Lead the active phase's part nearest the sights, including gravity. A
## dormant engine or the armored gondola must not steal the aiming cue.
func _aim_part() -> TotenvogelPart:
	var ship := _ship()
	if ship == null:
		return null
	var goal := StringName(str(R.phase_cfg(ship.phase, _c)["end_kind"]))
	var best: TotenvogelPart
	var score := -INF
	var fwd := aim_forward()
	for part: TotenvogelPart in ship.parts:
		if part.kind == goal and part.is_alive():
			var alignment := fwd.dot(aim_origin().direction_to(_lead(part)))
			if alignment > score:
				best = part
				score = alignment
	return best


## Keep pilot-designated targets for squad bots.
func _bot_part() -> TotenvogelPart:
	var ship := _ship()
	if ship == null:
		return null
	var goal := StringName(str(R.phase_cfg(ship.phase, _c)["end_kind"]))
	for n: Node in get_tree().get_nodes_in_group(&"jet_flights"):
		var w: Object = JetMods.find(n, &"JetWeapons")
		if w != null:
			var s: Node = w.call(&"selected")
			if s is TotenvogelPart and s.ship == ship and s.kind == goal and s.is_alive():
				return s as TotenvogelPart
	return _aim_part()


## A solo pilot cannot also sit at the hut. If a squad bot hasn't taken
## over, the field crew offers occasional support, never a second stream.
func _air_cover(delta: float) -> void:
	var airborne := false
	if operator_id == 0 and _ship() != null:
		var hub := JetHub.find(get_tree())
		if hub != null:
			for flight: Variant in hub.flights.values():
				if not is_instance_valid(flight):
					continue
				if (flight is JetFlight and flight.phase == JetFlight.Phase.AIR) or (flight is JetHub.JetFollower and flight.global_position.y > global_position.y + 6.0):
					airborne = true
					break
	if not airborne:
		_air_cover_t = 0.0
		return
	_air_cover_t += delta
	if _air_cover_t < float(_sc.get("bot_after_s", 4.0)):
		return
	var part := _bot_part()
	if part == null:
		return
	var lead := _lead(part)
	var want := aim_of(aim_origin(), lead)
	var rate := deg_to_rad(75.0) * delta
	yaw += clampf(wrapf(want.x - yaw, -PI, PI), -rate, rate)
	pitch = move_toward(pitch, want.y, rate)
	_send_aim(delta)
	if _cool > 0.0 or aim_origin().distance_to(lead) > float(_sc["range_m"]) or aim_forward().angle_to(lead - aim_origin()) > deg_to_rad(0.25):
		return
	_cool = 60.0 / maxf(1.0, float(_sc.get("cover_rpm", 30.0)))
	_fire(0, true)
	if Net.replicating():
		Net.mirror(self, &"net_cover_shot", [yaw, pitch])


func net_cover_shot(y: float, p: float) -> void:
	if Net.is_client() and operator_id == 0:
		net_aim(y, p)
		_report_shot()


func _physics_process(delta: float) -> void:
	_cool = maxf(0.0, _cool - delta)
	_step_shells(delta)
	if _pivot != null:
		_pivot.global_rotation = Vector3(pitch, yaw, 0.0)
	var op: Player = _player(operator_id)
	if Net.is_authority():
		if operator_id != 0 and (op == null or not op.is_alive() or _ship() == null or (_drives(op) and op.carry != self)):
			leave()
			return
		if not embedded:
			_seat_bot(delta, op)
			if kind == &"flak":
				_air_cover(delta)
		elif operator_id == 0 and _shells.is_empty():
			set_physics_process(false)
	if op == null or not _drives(op):
		return
	if not op.is_alive() or op.downed:
		if Net.is_authority():
			leave()
		return
	# hold the body at the seat
	op.global_position = to_global(custom_seat if custom_seat.is_finite() else R.v3(_sc["seat"]))
	op.velocity = Vector3.ZERO
	var firing: bool = false
	if op.is_bot:
		var tgt := _bot_part()
		if tgt != null:
			var want: Vector2
			if kind == &"flak":
				var err: float = float(_sc.get("bot_error_m", 9.0))
				var lead := _lead(tgt)
				lead += Vector3(sin(Time.get_ticks_msec() * 0.0011), cos(Time.get_ticks_msec() * 0.0013), sin(Time.get_ticks_msec() * 0.0007)) * err
				want = aim_of(aim_origin(), lead)
				firing = aim_origin().distance_to(tgt.global_position) < float(_sc.get("range_m", 1300.0))
			else:
				want = aim_of(aim_origin(), tgt.global_position)
			var rate: float = deg_to_rad(float(R.sec("stations", _c).get("searchlight", {}).get("bot_track_deg_s", 25.0)) * (3.0 if kind == &"flak" else 1.0)) * delta
			yaw = yaw + clampf(wrapf(want.x - yaw, -PI, PI), -rate, rate)
			pitch = move_toward(pitch, want.y, rate)
	else:
		if op.camera != null:
			var f: Vector3 = -op.camera.global_basis.z
			var a: Vector2 = aim_of(Vector3.ZERO, f)
			yaw = a.x
			pitch = a.y
			_update_hint(op, delta)
		if not GameState.input_blocked and GameState.phase == GameState.Phase.PLAYING:
			firing = Input.is_action_pressed(&"fire")
			if Input.is_action_just_pressed(&"jump") or Input.is_action_just_pressed(&"interact"):
				if Net.is_authority():
					leave()
				elif Net.session != null:
					Net.session.request_call(self, &"net_by_leave", [])
				return
	pitch = clampf(pitch, deg_to_rad(-5.0), deg_to_rad(88.0))
	_send_aim(delta)
	if kind == &"flak" and firing and _cool <= 0.0:
		var rpm: float = float(_sc.get("rpm", 100.0)) * (float(_sc.get("bot_rpm_mult", 0.8)) if op.is_bot else 1.0)
		_cool = 60.0 / maxf(1.0, rpm)
		if Net.is_authority():
			_fire(op.player_id, op.is_bot)
		elif Net.session != null:
			Net.session.request_call(self, &"net_by_fire", [yaw, pitch])
			_report_shot()
	if kind == &"light" and Net.is_authority() and encounter != null:
		var ship: Node3D = (encounter.get(&"ship") if is_instance_valid(encounter.get(&"ship")) else null) as Node3D
		if ship != null and is_instance_valid(ship):
			for p: Variant in ship.get(&"parts"):
				if p is TotenvogelPart and (p as TotenvogelPart).is_alive() and lights(p):
					lit_t += delta
					break


func _send_aim(delta: float) -> void:
	_net_t -= delta
	if _net_t > 0.0 or not Net.replicating():
		return
	_net_t = 1.0 / maxf(1.0, float(R.sec("stations", _c).get("searchlight", {}).get("net_hz", 5.0)))
	if Net.is_authority():
		Net.mirror(self, &"net_aim", [yaw, pitch])
	elif Net.session != null:
		Net.session.request_call(self, &"net_by_aim", [yaw, pitch])


## Host: a free station takes a squad bot after bot_after_s (not one that is crewing a flak emplacement, or could
## set out to crew one now: BotFlak.keeps_from_seat, T-394).
func _seat_bot(delta: float, op: Player) -> void:
	if op != null:
		_free_t = 0.0
		return
	_free_t += delta
	if _free_t < float(_sc.get("bot_after_s", 5.0)):
		return
	_free_t = 0.0
	var best: Player = null
	var best_d: float = INF
	var taken: Dictionary = {}
	for s: Node in get_tree().get_nodes_in_group(&"totenvogel_stations"):
		taken[int(s.get(&"operator_id"))] = true
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p == null or not p.is_bot or p.is_companion or not p.is_alive() or p.downed or p.carry != null or taken.has(p.player_id):
			continue
		if BotFlak.keeps_from_seat(p):   # T-394 round 2: a bot crews a flak emplacement before a station takes it
			continue
		var dd: float = p.global_position.distance_to(global_position)
		if dd < best_d:
			best_d = dd
			best = p
	if best != null:
		man(best.player_id)


# ================================================================== sights and host-simulated shells

class AimRing extends Control:
	func _draw() -> void:
		draw_arc(Vector2.ZERO, 12, 0, TAU, 32, Color(0, 0, 0, 0.75), 4, true)
		draw_arc(Vector2.ZERO, 12, 0, TAU, 32, Hud.SCRIP_COL, 2, true)


func _update_hint(op: Player, delta: float) -> void:
	var hint := "[%s] Leave" % prompt_key(&"interact")
	if kind == &"flak":
		var part := _aim_part()
		_ring.visible = part != null and not GameState.input_blocked
		if _ring.visible:
			var aim := aim_origin().direction_to(_lead(part))
			var cam := op.camera
			var extent := cam.get_viewport().get_visible_rect().size
			var px: Vector2
			if cam.is_position_behind(cam.global_position + aim):
				px = extent * 0.5 + Vector2(extent.x if aim.dot(cam.global_basis.x) >= 0.0 else -extent.x, 0)
			else:
				px = cam.unproject_position(cam.global_position + aim * 100.0)
			_ring.position = px.clamp(Vector2(20, 20), extent - Vector2(20, 20))
		_feedback_s = maxf(0, _feedback_s - delta)
		hint = "[%s] Fire at the ring    %s" % [prompt_key(&"fire"), hint]
		if _feedback_s > 0.0:
			hint = _feedback + "    " + hint
	op.prompt_text = hint


## Only the seated human can request a shot. The host supplies the
## origin, rate, trajectory and damage and simulates it after dismount.
func net_by_fire(pid: int, y: float, p: float) -> void:
	if not Net.is_authority() or pid != operator_id or kind != &"flak" or _ship() == null:
		return
	var op := _player(pid)
	if op == null or op.is_bot or not op.is_alive() or not is_finite(y) or not is_finite(p):
		return
	if _cool > 0.08:   # tolerate jitter, carry the remaining time forward
		return
	_cool += 60.0 / maxf(1.0, float(_sc["rpm"]))
	yaw = y
	pitch = clampf(p, deg_to_rad(-5), deg_to_rad(88))
	_fire(pid)


func _report_shot() -> void:
	shots += 1
	if AudioDirector.has_sound("totenvogel_flak"):
		AudioDirector.play_3d("totenvogel_flak", aim_origin(), -2.0)
	Effects.tracer(aim_origin() + aim_forward() * 2.8, aim_origin() + aim_forward() * 110.0)


func _fire(pid: int, bot: bool = false) -> void:
	_report_shot()
	var fwd: Vector3 = aim_forward()
	# Aimed through overlapping volumes: fuse on the phase target, not
	# an armored part in front of it. The shell still has to intersect.
	var part := _aim_part()
	if part != null:
		var lead := _lead(part) - aim_origin()
		var r := float(R.part_cfg(part.kind)["radius"]) + float(_sc["burst_m"])
		if lead.dot(fwd) <= 0 or fwd.cross(lead).length() > r:
			part = null
	var speed := float(_sc["shell_mps"])
	_shells.append({"pos": aim_origin() + fwd * 2.8, "vel": fwd * speed, "life": float(_sc["range_m"]) / speed,
		"pid": pid, "bot": bot, "part": part})


func net_flak_hit(pid: int, damage: int, killed: bool) -> void:
	var p := _player(pid)
	if p == null or not p.is_local:
		return
	GLBus.enemy_hit_feedback.emit(pid, killed, false)
	_feedback = "DESTROYED" if killed else "HIT  %d" % damage
	_feedback_s = 0.48


func _step_shells(delta: float) -> void:
	if _shells.is_empty():
		return
	var ship := _ship()
	if ship == null:
		_shells.clear()
		return
	var burst_m: float = float(_sc.get("burst_m", 7.0))
	for s: Dictionary in _shells.duplicate():
		var p0: Vector3 = s["pos"]
		var p1: Vector3 = p0 + (s["vel"] as Vector3) * delta
		s["vel"] = (s["vel"] as Vector3) + Vector3.DOWN * 9.8 * delta
		s["pos"] = p1
		s["life"] = float(s["life"]) - delta
		var burst: bool = float(s["life"]) <= 0.0
		var hit_part: TotenvogelPart = null
		var preferred: TotenvogelPart = s["part"]
		for tp: TotenvogelPart in ship.parts:
			if not tp.is_alive() or (preferred != null and preferred.is_alive() and preferred != tp):
				continue
			var r: float = float(R.part_cfg(tp.kind).get("radius", 4.0)) + burst_m
			if Geometry3D.get_closest_point_to_segment(tp.global_position, p0, p1).distance_to(tp.global_position) <= r:
				hit_part = tp
				break
		if hit_part != null:
			var before := hit_part.hp
			var amount := float(_sc["damage"]) * (float(_sc["bot_damage_mult"]) if s["bot"] else 1.0)
			var killed := ship.host_hit(hit_part, amount, int(s["pid"]), &"flak")
			if hit_part.hp < before:
				shell_hits += 1
				var loss := roundi(before - hit_part.hp)
				net_flak_hit(s["pid"], loss, killed)
				if Net.replicating() and not s["bot"]:
					Net.mirror(self, &"net_flak_hit", [s["pid"], loss, killed])
			burst = true
		if burst:
			_shells.erase(s)
			var fx: Variant = ship.get(&"attacks") if ship != null and is_instance_valid(ship) else null
			if fx is Node and (fx as Node).get(&"_fx") != null:
				((fx as Node).get(&"_fx") as Node).call(&"puff", p1, 4.5, 0.05)
