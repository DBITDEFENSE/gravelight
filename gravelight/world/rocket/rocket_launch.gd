class_name RocketLaunch
extends Node3D
## T-276: the V2 at Map 0's launch site (the map json's "rocket_launch" block; MapRocketGen places this node on the
## firing table). The rocket stands on the table with the erector arm up beside it. On a launch round (first_round,
## then every `every` rounds) the host starts the sequence `delay` s into the round and mirrors it to every peer; each
## peer then plays the same timeline from its own clock (as ShermanEvent's dive bomber does):
##   0 s        the siren, the warning banner, fuelling vapour off the rocket and the oxidiser trailer
##   arm_down   the erector arm lowers onto its trailer
##   count_at   ten seconds counted (to players near the site), a tick a second from the dugout
##   ignite_at  the preliminary stage: a small flame under the table, the roar starts
##   main_at    the main stage: the full jet, a cloud of smoke and snow, the ground shakes. Host: the dead within
##              kill_radius die (explosive, so their bodies fly), those within throw_radius are thrown and hurt; a
##              player within player_radius takes up to player_damage (half with Blastproof or Rocket Man); the
##              ground round the table burns for fire.patch_seconds (FirePatch, as the fire zombie's)
##   liftoff_at the rocket rises off the table, slowly at first, pitches over toward the east and climbs out of
##              sight trailing smoke (climb_distance(t): 0.8 t^2 + 0.06 t^3 metres along its path)
## After the launch the table stays empty with the arm down. rearm_delay s into the next round a new rocket lies on
## the lowered arm and is raised over erect_seconds (every peer, mirrored), ready for the next launch.
## A late joiner gets the standing / gone state from GameState flag "v2_state" (0 ready, 1 gone).
##
## UPDATE 27 section 7 (T-367, data/gravelight/v2_intercept.json; docs/u27/t367_v2.md): the rocket is the Wiederkehr
## rocket and the launch is a scheduled, beatable event. V2Schedule decides the rounds (nothing before the airfield
## gate is open; 3 rounds after it, then every 4, 5, 6 ... at most 8) and the length of the slow climb (12 s the first
## time, a second less each launch, at least 6). The host WARNS at the start of a due round (banner, siren, a squad
## line); the sequence runs as before. V2Target (the child "V2Target") makes the rocket a jet_target: a ground target
## on the table (explosives through blast_at, a jet's bomb through JetTargets.burst), a lockable air target from
## lift-off. Shot down in the air: the pilot who landed the killing hit gets PerkManager.award_free, the others who hurt
## it an assist; destroyed on the table: Scrip split by damage share. Let away: the host picks a zone and the next
## round a STAUB dust cloud (V2Strike) lies over it. Everything is decided on the host and shown on every peer.

enum Phase { READY, SEQUENCE, GONE, ERECTING }

signal lift_flash
signal strike_warning(target: Vector2)

const FLAG: StringName = &"v2_state"
const FLAG_STRIKE: StringName = &"v2_strike"       # the zone the strike lies on, 1 + its place in strike_zone_ids() (0 none): a late joiner reads it
const FLAG_STRIKE_ON: StringName = &"v2_strike_on"   # 1 while its cloud lies over the zone

var cfg: Dictionary = {}
signal directed_arrival(at: Vector2, pid: int)
signal directed_cancelled
var destination := Vector2.INF
var operator_id := 0
var phase: int = Phase.READY
var t: float = 0.0
var puppet: bool = false
var launches: int = 0          # how many sequences this node has run (smokes read it)
var last_blast: Dictionary = {}   # host: {"killed": n, "thrown": n, "players": n} at the last main stage
var rocket: Node3D
var arm_pivot: Node3D
var _flame: Node3D
var _flame_light: OmniLight3D
var _trail: GPUParticles3D
var _vapour: Array[GPUParticles3D] = []
var target: V2Target
var strike: V2Strike
var armed: bool = false        # a launch is warned or running: the rocket on the table can be hurt, the flying one shot down
var window: float = -1.0       # this launch's slow climb (s); every peer gets it from the host's net_begin
var shot_down: bool = false    # the flying rocket was destroyed (every peer)
var intercepts: int = 0        # host: rockets shot down so far this match
var misses: int = 0            # host: rockets that got away
var pad_kills: int = 0         # host: rockets destroyed on the table
var last_result: Dictionary = {}   # host: the last interception's {"pid", "award", "assists", "text"}
var gate_round: int = -1       # host: the round the airfield gate opened (-1: shut)
var sched_n: int = 0           # host: launches consumed (the climb's window and the gap follow it)
var sched_last: int = -1       # host: the round of the last one
var due: bool = false          # host: a launch is due this round and has not begun
var strike_zone: StringName = &""   # host: the zone the next dust cloud lies over ("" none)
var strike_after: int = -1     # host: the round that must be over before it begins
var strike_active: bool = false
var _strike_wait: float = -1.0
var _marker_id: int = -1
var _roar: AudioStreamPlayer3D
var _lift_t: float = -1.0
var _pending_start: float = -1.0
var _pending_rearm: float = -1.0
var _erect_t: float = 0.0
var _siren_t: float = 0.0
var _count_shown: int = -1
var _danger_t: float = 0.0


static func block_for(map_id: StringName) -> Dictionary:
	var path: String = ClimbLink.json_path_for(map_id)
	var v: Variant = GLData.load_json(path).get("rocket_launch", {})
	return v if v is Dictionary else {}


## True when round `r` is a launch round.
static func is_launch_round(r: int, c: Dictionary) -> bool:
	var first: int = int(c.get("first_round", 6))
	var every: int = int(c.get("every", 5))
	if r < first:
		return false
	return every <= 0 and r == first or every > 0 and (r - first) % every == 0


## What the main stage does to a zombie `d` m (flat) from the table: "kill", "throw" or "".
static func blast_zombie(d: float, c: Dictionary) -> String:
	if d <= float(c.get("kill_radius", 6.0)):
		return "kill"
	if d <= float(c.get("throw_radius", 13.0)):
		return "throw"
	return ""


## Damage to a player `d` m (flat) from the table at the main stage (linear falloff to 25 % at the edge; halved for a
## player whose own explosives cannot hurt them).
static func player_damage(d: float, c: Dictionary, resistant: bool) -> float:
	var r: float = float(c.get("player_radius", 7.0))
	if d > r:
		return 0.0
	var dmg: float = float(c.get("player_damage", 45.0)) * lerpf(1.0, 0.25, clampf(d / maxf(r, 0.01), 0.0, 1.0))
	return dmg * (0.5 if resistant else 1.0)


## Metres flown along the climb path `secs` after the rocket leaves the table.
static func climb_distance(secs: float) -> float:
	var s: float = maxf(secs, 0.0)
	return 0.8 * s * s + 0.06 * s * s * s


## A point `s` m along the climb path from the base's start (local to the table, y up): straight up for the first
## 18 m, then pitching over toward +X (east) to 50 degrees from the vertical by 700 m. Integrated in 2 m steps.
static func path_point(s: float) -> Vector3:
	var p: Vector3 = Vector3.ZERO
	var done: float = 0.0
	while done < s:
		var step: float = minf(2.0, s - done)
		var pitch: float = deg_to_rad(clampf((done - 18.0) / 700.0, 0.0, 1.0) * 50.0)
		p += Vector3(sin(pitch), cos(pitch), 0.0) * step
		done += step
	return p


static func path_pitch(s: float) -> float:
	return deg_to_rad(clampf((s - 18.0) / 700.0, 0.0, 1.0) * 50.0)


static func attach(map: Node) -> RocketLaunch:
	return map.get_node_or_null("Gameplay/RocketLaunch") as RocketLaunch


func _ready() -> void:
	add_to_group(&"rocket_launch")
	var m: Node = _map()
	cfg = block_for(m.get("map_id") if m != null and m.get("map_id") != null else &"map00_crossroads")
	puppet = Net.is_client()
	_build_rocket_on_table()
	arm_pivot = Node3D.new()
	arm_pivot.name = "Erector"
	arm_pivot.position = RocketSite.HINGE_LOCAL
	add_child(arm_pivot)
	arm_pivot.add_child(V2Model.erector_arm())
	_ambience()
	target = V2Target.new()
	target.name = "V2Target"
	target.launch = self
	add_child(target)
	strike = V2Strike.new()
	strike.name = "Strike"
	add_child(strike)
	if cfg.is_empty():
		return
	if not puppet:
		GLBus.round_started.connect(_on_round_started)
		GLBus.round_ended.connect(_on_round_ended)
		GLBus.zone_opened.connect(_on_zone_opened)
		GameState.set_flag(FLAG, 0)
		GameState.set_flag(FLAG_STRIKE, 0)
		GameState.set_flag(FLAG_STRIKE_ON, 0)
		if GameState.is_zone_open(StringName(str(V2Schedule.sec("schedule").get("gate_zone", "SCHNEISE")))):
			gate_round = maxi(RoundManager.current_round, 0)
	else:
		GLBus.flag_changed.connect(_on_flag)
		if int(GameState.flags.get(FLAG, 0)) == 1:
			_show_gone()
		if int(GameState.flags.get(FLAG_STRIKE, 0)) > 0:
			_late_strike()
	GLConsole.register("v2", _cmd, "v2 launch|rearm|status: the V2 at the forest clearing (T-276)")


func _exit_tree() -> void:
	_clear_marker()
	if GLConsole.get("_commands") is Dictionary:
		var cmds: Dictionary = GLConsole.get("_commands")
		if cmds.has("v2") and (cmds["v2"]["fn"] as Callable).get_object() == self:
			cmds.erase("v2")


func _map() -> Node:
	var n: Node = get_parent()
	while n != null and not (n is MapRoot):
		n = n.get_parent()
	return n


## The site's own sound: the generator trailer's engine, the wind in the spruces over the clearing (every peer).
func _ambience() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for row: Array in [["ambient_map01_generator", RocketSite.GEN_LOCAL, -4.0], ["wind_howl", Vector3(-4.0, 6.0, 0.0), -8.0]]:
		var n: Node3D = Node3D.new()
		n.name = "Amb_" + str(row[0])
		n.position = row[1]
		add_child(n)
		var pl: AudioStreamPlayer3D = AudioDirector.make_loop_3d(str(row[0]), n, float(row[2]))
		if pl != null:
			pl.play()


func _build_rocket_on_table() -> void:
	if rocket != null and is_instance_valid(rocket):
		rocket.queue_free()
	rocket = V2Model.rocket()
	rocket.position = Vector3(0, RocketSite.TABLE_TOP, 0)
	add_child(rocket)


# ================================================================== host: when

func _on_round_started(r: int, _special: bool) -> void:
	if strike_zone != &"" and not strike_active and _strike_wait < 0.0 and r > strike_after:
		_strike_begin()
	if phase == Phase.READY and launch_due(r):
		_pending_start = float(cfg.get("delay", 20.0))
		due = true
		if _pilot_up():
			_pending_start = minf(_pending_start, float(V2Schedule.sec("schedule").get("pilot_up_delay_s", 2.0)))
		_warn()
		return
	_pending_start = -1.0   # a launch round that ended inside the delay must not launch in the next round
	due = false
	if phase == Phase.GONE:
		_pending_rearm = float(cfg.get("rearm_delay", 15.0))


## Host: is a launch due in round `r`? The schedule's when v2_intercept.json says so (nothing before the airfield gate
## is open), else map00.json's first_round / every.
func launch_due(r: int) -> bool:
	if V2Schedule.enabled():
		return V2Schedule.is_due(r, sched_n, sched_last, gate_round)
	return is_launch_round(r, cfg)


## Host: the airfield gate's zone opened: the first launch is a few rounds on.
func _on_zone_opened(zone_id: StringName) -> void:
	if gate_round < 0 and zone_id == StringName(str(V2Schedule.sec("schedule").get("gate_zone", "SCHNEISE"))):
		gate_round = maxi(RoundManager.current_round, 0)


## Host: the round is over: a strike's cloud lifts with it.
func _on_round_ended(_r: int) -> void:
	if strike_active:
		_strike_end()


func _pilot_up() -> bool:
	if not is_inside_tree():
		return false
	var hub: JetHub = JetHub.find(get_tree())
	return hub != null and hub.any_flight()


## Host: a launch was used up (it began, or the rocket was destroyed on the table before it could): the schedule moves
## on from this round.
func _consume() -> void:
	sched_last = RoundManager.current_round
	sched_n += 1
	due = false


## Host: warn everyone (mirrored): a rocket will launch about a minute from now.
func _warn() -> void:
	if puppet:
		return
	net_warn()
	if Net.replicating():
		Net.mirror(self, &"net_warn", [])


## Every peer: the siren, the banner and a squad line at the start of a launch round; from now the rocket on the table
## can be hurt.
func net_warn() -> void:
	armed = true
	var t: Dictionary = V2Schedule.sec("text")
	_banner(str(t.get("warn_banner", "")), str(t.get("warn_small", "")))
	AudioDirector.play_2d(str(V2Schedule.sec("sounds").get("siren", "a1_siren")), -4.0)
	GLVO.squad_say("V2_WARN", 1.0)


## A player request cannot interrupt a pending or active scheduled flight.
func direct(at: Vector2, pid: int) -> bool:
	if puppet or phase!=Phase.READY or due or armed or not at.is_finite():
		return false
	destination = at
	operator_id = pid
	begin_launch(false)
	return true


func begin_launch(consume: bool = true) -> void:
	if puppet or phase == Phase.SEQUENCE:
		return
	if phase != Phase.READY:   # (the console on an empty table: put a rocket up at once)
		net_ready()
	_pending_start = -1.0
	var w: float = V2Schedule.window_s(sched_n)
	if consume:
		_consume()
	net_begin(w)
	if Net.replicating():
		Net.mirror(self, &"net_begin", [w])


## Host: raise a new rocket now (mirrored).
func begin_rearm() -> void:
	if puppet or phase != Phase.GONE:
		return
	_pending_rearm = -1.0
	net_rearm()
	if Net.replicating():
		Net.mirror(self, &"net_rearm", [])


# ================================================================== every peer: the timeline

func net_begin(win: float = -1.0) -> void:
	phase = Phase.SEQUENCE
	t = 0.0
	_lift_t = -1.0
	_count_shown = -1
	_siren_t = 0.0
	launches += 1
	armed = true
	shot_down = false
	window = win if win > 0.0 else V2Schedule.window_s(launches - 1)
	if target != null:
		target.reset()
	arm_pivot.rotation.z = 0.0
	if rocket == null or not is_instance_valid(rocket):
		_build_rocket_on_table()
	var tx: Dictionary = V2Schedule.sec("text")
	_banner(str(tx.get("up_banner", cfg.get("banner", ""))), str(tx.get("up_small", cfg.get("banner_small", ""))))
	_set_vapour(true)


func net_rearm() -> void:
	phase = Phase.ERECTING
	armed = false
	shot_down = false
	if target != null:
		target.reset()
	_erect_t = 0.0
	arm_pivot.rotation.z = PI * 0.5
	if rocket != null and is_instance_valid(rocket):
		rocket.queue_free()
	rocket = V2Model.rocket()
	arm_pivot.add_child(rocket)
	rocket.position = Vector3(V2Model.AXIS_OFF, RocketSite.TABLE_TOP - RocketSite.HINGE_LOCAL.y, 0)


## Every peer: a rocket standing on the table, the arm up (the end of an erection; a console launch on an empty table).
func net_ready() -> void:
	phase = Phase.READY
	armed = false
	shot_down = false
	if target != null:
		target.reset()
	arm_pivot.rotation.z = 0.0
	if rocket == null or not is_instance_valid(rocket) or rocket.get_parent() != self or not rocket.visible:   # (a hidden one flew away or was shot down: a new one stands up)
		if rocket != null and is_instance_valid(rocket):
			rocket.queue_free()
		_build_rocket_on_table()
	if not puppet:
		GameState.set_flag(FLAG, 0)


func _process(delta: float) -> void:
	if not puppet:
		if _pending_start >= 0.0 and RoundManager.state == RoundManager.State.ROUND:
			_pending_start -= delta
			if _pending_start < 0.0:
				begin_launch()
		if _pending_rearm >= 0.0:
			_pending_rearm -= delta
			if _pending_rearm < 0.0:
				begin_rearm()
		_process_strike(delta)
	match phase:
		Phase.SEQUENCE:
			_tick_sequence(delta)
		Phase.ERECTING:
			_erect_t += delta
			var secs: float = float(cfg.get("erect_seconds", 24.0))
			var k: float = clampf(_erect_t / maxf(secs, 0.1), 0.0, 1.0)
			arm_pivot.rotation.z = PI * 0.5 * (1.0 - smoothstep(0.0, 1.0, k))
			if k >= 1.0:
				net_ready()


func _crossed(at: float, prev: float) -> bool:
	return prev < at and t >= at


func _tick_sequence(delta: float) -> void:
	var prev: float = t
	t += delta
	var ignite: float = float(cfg.get("ignite_at", 32.0))
	var main: float = float(cfg.get("main_at", 34.0))
	var lift: float = float(cfg.get("liftoff_at", 35.0))
	var site: Vector3 = global_position
	# the siren every 9 s until the main stage
	if t < main:
		_siren_t -= delta
		if _siren_t <= 0.0:
			_siren_t = 9.0
			AudioDirector.play_3d(str(cfg.get("siren_sound", "a1_siren")), site + RocketSite.BUNKER_LOCAL + Vector3(0, 2.0, 0), 4.0)
	# the arm lowers
	var arm_at: float = float(cfg.get("arm_down_at", 6.0))
	var arm_s: float = float(cfg.get("arm_down_seconds", 9.0))
	if t >= arm_at and t <= arm_at + arm_s + delta:
		arm_pivot.rotation.z = PI * 0.5 * smoothstep(0.0, 1.0, clampf((t - arm_at) / arm_s, 0.0, 1.0))
	# the count
	var count_at: float = float(cfg.get("count_at", 22.0))
	if t >= count_at and t < count_at + 10.0:
		var n: int = 10 - int(floor(t - count_at))
		if n != _count_shown:
			_count_shown = n
			AudioDirector.play_3d("ui_tick", site + RocketSite.BUNKER_LOCAL, 6.0)
			_count_banner(n)
	if _crossed(ignite, prev):
		_set_vapour(false)
		_flame_on(0.35)
		_roar = AudioDirector.make_loop_3d(str(cfg.get("roar_sound", "m4d_vent_roar")), rocket, 6.0)
		if _roar != null:
			_roar.play()
		BossFx.burst("smoke", site + Vector3(0, 0.5, 0), get_tree(), 1.5, 2.0)
	if _crossed(main, prev):
		_flame_on(1.0)
		AudioDirector.play_3d(str(cfg.get("ignite_sound", "m4d_pad_launch")), site + Vector3(0, 1.0, 0), 8.0)
		AudioDirector.play_3d("explosion_large", site + Vector3(0, 0.5, 0), 3.0)
		for k: int in 4:
			var a: float = TAU * float(k) / 4.0 + 0.4
			BossFx.burst("smoke", site + Vector3(cos(a) * 3.5, 0.6, sin(a) * 3.5), get_tree(), 2.5, 3.0)
			Effects.dirt_burst(site + Vector3(cos(a) * 2.5, 0.2, sin(a) * 2.5), &"snow", 2.0, Vector3(cos(a), 0.6, sin(a)), 24)
		ShermanEvent.shake_players(get_tree(), site, float(cfg.get("shake", 1.2)), float(cfg.get("shake_radius", 70.0)))
		FirePatch.spawn(get_tree(), site, cfg.get("fire", {}), not puppet)
		if not puppet:
			_blast(site)
	if _crossed(lift, prev):
		lift_flash.emit()
		_lift_t = 0.0
		rocket.top_level = true
		rocket.global_transform = Transform3D(Basis.IDENTITY, site + Vector3(0, RocketSite.TABLE_TOP, 0))
		_trail = _make_trail(rocket)
	if _lift_t >= 0.0:
		_lift_t += delta
		var s: float = V2Schedule.climb_distance(_lift_t, window if window > 0.0 else V2Schedule.window_s(maxi(launches - 1, 0)))
		var p: Vector3 = path_point(s)
		var pitch: float = path_pitch(s)
		if rocket != null and is_instance_valid(rocket) and rocket.visible:
			rocket.global_transform = Transform3D(Basis(Vector3(0, 0, 1), -pitch), site + Vector3(0, RocketSite.TABLE_TOP, 0) + p)
			if _lift_t < 6.0 and Engine.get_process_frames() % 6 == 0:
				ShermanEvent.shake_players(get_tree(), site, 0.25 * (1.0 - _lift_t / 6.0), 50.0)
			if _flame != null and is_instance_valid(_flame):
				_flame.scale.y = 9.0 * randf_range(0.9, 1.08)
			if s > float(cfg.get("vanish_m", 380.0)):
				if not puppet and target_mode() == &"air":
					_host_missed()
				_vanish()
	if not puppet:
		_danger_t -= delta
		if _danger_t <= 0.0 and t > count_at - 6.0 and t < lift + 8.0:
			_danger_t = 0.5
			_post_danger(site)
	if t >= lift + float(cfg.get("gone_after", 34.0)):
		if not puppet and destination.is_finite() and not shot_down:
			_host_missed()
		_vanish()
		phase = Phase.GONE
		if not puppet:
			GameState.set_flag(FLAG, 1)


## Host: the main stage's blast.
func _blast(site: Vector3) -> void:
	var killed: int = 0
	var thrown: int = 0
	var hurt: int = 0
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir != null:
		for z: Zombie in dir.active_zombies():
			if z == null or not is_instance_valid(z) or not z.is_active():
				continue
			var off: Vector3 = z.global_position - site
			off.y = 0.0
			match blast_zombie(off.length(), cfg):
				"kill":
					if z.take_damage(maxf(RoundManager.current_health() * 4.0, 5000.0), &"torso", &"v2_launch", 0, &"explosive"):
						killed += 1
				"throw":
					var away: Vector3 = off.normalized() if off.length() > 0.1 else Vector3.RIGHT
					z.external_push(away * float(cfg.get("throw_speed", 9.0)) + Vector3.UP * 3.0, 0.6, 0, &"v2_launch", float(cfg.get("throw_land_damage", 60.0)))
					thrown += 1
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var pl: Player = n as Player
		if pl == null or not pl.is_alive():
			continue
		var po: Vector3 = pl.global_position - site
		po.y = 0.0
		var dmg: float = 0.0 if PerkManager.v2_immune(pl.player_id) else player_damage(po.length(), cfg, pl.has_explosive_immunity())
		if dmg > 0.0:
			pl.take_hit(dmg, self)
			pl.apply_knockback(po.normalized() * 6.0 if po.length() > 0.1 else Vector3.RIGHT * 6.0)
			hurt += 1
	last_blast = {"killed": killed, "thrown": thrown, "players": hurt}


func _post_danger(site: Vector3) -> void:
	var m: Node = _map()
	var squad: Object = m.get("squad") if m != null else null
	if squad == null or not squad.has_method("time"):
		return
	var bb: Object = squad.get("blackboard")
	if bb == null or not bb.has_method("add_danger"):
		return
	bb.call("add_danger", site, float(cfg.get("player_radius", 7.0)) + 1.0, 8.0, float(squad.call("time")) + 0.6, "v2_launch")


# ================================================================== looks

func _set_vapour(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if on and _vapour.is_empty():
		for spot: Vector3 in [Vector3(0.9, RocketSite.TABLE_TOP + 6.5, 0.0), Vector3(-0.8, RocketSite.TABLE_TOP + 3.0, 0.4)]:
			var e: GPUParticles3D = BossFx.emitter("steam", self, spot, 1.6)
			if e != null:
				e.emitting = true
				_vapour.append(e)
		var lox: Vector3 = RocketSite.LOX_LOCAL + Vector3(2.6, 3.4, 0.45)
		var e2: GPUParticles3D = BossFx.emitter("steam", self, lox, 1.2)
		if e2 != null:
			e2.emitting = true
			_vapour.append(e2)
	elif not on:
		for e3: GPUParticles3D in _vapour:
			if is_instance_valid(e3):
				e3.emitting = false
				var tw: SceneTreeTimer = get_tree().create_timer(6.0)
				tw.timeout.connect(e3.queue_free)
		_vapour.clear()


## The jet under the rocket: an emissive cone (scale k of the full main-stage jet), flames, a strong orange light.
func _flame_on(k: float) -> void:
	if rocket == null or not is_instance_valid(rocket):
		return
	if _flame == null or not is_instance_valid(_flame):
		_flame = Node3D.new()
		_flame.name = "Jet"
		rocket.add_child(_flame)
		var core: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.42
		cm.bottom_radius = 0.05
		cm.height = 1.0
		core.mesh = cm
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(1.0, 0.72, 0.35, 0.9)
		mat.disable_receive_shadows = true
		core.material_override = mat
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core.name = "Core"
		core.position = Vector3(0, -0.5, 0)
		_flame.add_child(core)
		var outer: MeshInstance3D = core.duplicate() as MeshInstance3D
		outer.name = "Outer"
		var m2: StandardMaterial3D = mat.duplicate() as StandardMaterial3D
		m2.albedo_color = Color(1.0, 0.4, 0.12, 0.45)
		outer.material_override = m2
		outer.scale = Vector3(1.5, 1.0, 1.5)
		_flame.add_child(outer)
		_flame_light = OmniLight3D.new()
		_flame_light.name = "JetLight"
		_flame_light.light_color = Color(1.0, 0.6, 0.25)
		_flame_light.omni_range = 40.0
		_flame_light.shadow_enabled = false
		_flame_light.position = Vector3(0, -2.0, 0)
		rocket.add_child(_flame_light)
	var length: float = lerpf(1.5, 9.0, k)
	_flame.scale = Vector3(lerpf(0.6, 1.0, k), length, lerpf(0.6, 1.0, k))
	_flame_light.light_energy = lerpf(2.0, 9.0, k)


func _make_trail(parent: Node3D) -> GPUParticles3D:
	if DisplayServer.get_name() == "headless":
		return null
	var p: GPUParticles3D = GPUParticles3D.new()
	p.name = "Trail"
	p.amount = 220
	p.lifetime = 14.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-450, -50, -450), Vector3(900, 600, 900))
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 18.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 6.0
	pm.gravity = Vector3(0.4, 0.15, 0.0)
	pm.damping_min = 1.0
	pm.damping_max = 2.0
	pm.scale_min = 0.8
	pm.scale_max = 1.5
	pm.scale_curve = Props._curve_tex([[0.0, 0.3], [1.0, 1.0]])
	pm.color_ramp = Props._ramp_tex([[0.0, Color(1.0, 0.7, 0.35, 0.9)], [0.05, Color(0.85, 0.83, 0.8, 0.75)], [1.0, Color(0.7, 0.7, 0.72, 0.0)]])
	p.process_material = pm
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(5, 5)
	var m: StandardMaterial3D = Props._particle_mat(Color(0, 0, 0), Color(0, 0, 0), 0.0, false)
	q.material = m
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = Vector3(0, -0.5, 0)
	parent.add_child(p)
	p.emitting = true
	return p


## The rocket out of sight: its jet off, it hidden, its trail left hanging where it was until the smoke has gone.
func _vanish() -> void:
	if rocket == null or not is_instance_valid(rocket) or not rocket.visible:
		return
	if _roar != null and is_instance_valid(_roar):
		_roar.stop()
	if _trail != null and is_instance_valid(_trail):
		var xf: Transform3D = _trail.global_transform
		_trail.get_parent().remove_child(_trail)
		add_child(_trail)
		_trail.top_level = true
		_trail.global_transform = xf
		_trail.emitting = false
		get_tree().create_timer(15.0).timeout.connect(_trail.queue_free)
		_trail = null
	rocket.visible = false
	_lift_t = -1.0


## A client joining after a launch: the table empty, the arm down.
func _show_gone() -> void:
	phase = Phase.GONE
	arm_pivot.rotation.z = PI * 0.5
	if rocket != null and is_instance_valid(rocket):
		rocket.visible = false


func _on_flag(flag: StringName, value: Variant) -> void:
	if flag != FLAG or phase == Phase.SEQUENCE or phase == Phase.ERECTING:
		return
	if int(value) == 1:
		_show_gone()
	elif phase == Phase.GONE:
		net_ready()


func _banner(text: String, small: String) -> void:
	var m: Node = _map()
	var hud: Object = m.get("hud") if m != null else null
	if hud != null and hud.has_method("show_banner"):
		hud.call("show_banner", "%s\n%s" % [text, small] if small != "" else text, 4.0)


## The count to the local player near the site (within count_radius of the table).
func _count_banner(n: int) -> void:
	var m: Node = _map()
	var me: Node3D = m.get("player") if m != null else null
	if me == null or me.global_position.distance_to(global_position) > float(cfg.get("count_radius", 60.0)):
		return
	var hud: Object = m.get("hud")
	if hud != null and hud.has_method("show_banner"):
		var tx: Dictionary = V2Schedule.sec("text")
		hud.call("show_banner", (str(tx.get("count", "%d")) % n) if n > 0 else str(tx.get("ignition", "")), 0.95)


# ================================================================== the rocket as a jet target (T-367)

## &"pad" (armed, on the table before lift-off), &"air" (flying, not shot down) or &"off": V2Target's answer, the same
## on every peer because every peer plays the same timeline.
func target_mode() -> StringName:
	if rocket == null or not is_instance_valid(rocket) or not rocket.visible or shot_down:
		return &"off"
	if phase == Phase.SEQUENCE and _lift_t >= 0.0:
		return &"air"
	if armed and (phase == Phase.READY or phase == Phase.SEQUENCE):
		return &"pad"
	return &"off"


## The middle of the rocket's body in the world (the table's, or the flying one's).
func rocket_center() -> Vector3:
	if rocket == null or not is_instance_valid(rocket) or not rocket.is_inside_tree():
		return global_position + Vector3(0.0, RocketSite.TABLE_TOP, 0.0)
	return rocket.global_position + rocket.global_transform.basis.y * (V2Model.LENGTH * 0.5)


## Its velocity (the lead marker, a missile's intercept): along its nose, at the climb's speed.
func rocket_velocity() -> Vector3:
	if _lift_t < 0.0 or rocket == null or not is_instance_valid(rocket) or not rocket.is_inside_tree():
		return Vector3.ZERO
	var w: float = window if window > 0.0 else V2Schedule.window_s(maxi(launches - 1, 0))
	var ds: float = V2Schedule.climb_speed(_lift_t, w)
	var tilt: float = path_pitch(V2Schedule.climb_distance(_lift_t, w))
	return Vector3(sin(tilt), cos(tilt), 0.0) * ds


## The rocket's axis on the table: its base and its tip.
func pad_axis() -> Array:
	var base: Vector3 = global_position + Vector3(0.0, RocketSite.TABLE_TOP, 0.0)
	return [base, base + Vector3.UP * V2Model.LENGTH]


## A blast near the table (Explosion.detonate, for a player's grenade, rocket or any explosive that is not one of the
## jet's own): hurts the rocket on the table by the blast's damage with the falloff a zombie would get. Any machine
## may call it: a client's reaches the host as a request.
static func blast_at(tree: SceneTree, pos: Vector3, radius: float, damage: float, edge_mult: float, by_player: int, weapon_id: StringName) -> void:
	if tree == null or by_player <= 0:
		return
	var rl: RocketLaunch = tree.get_first_node_in_group(&"rocket_launch") as RocketLaunch
	if rl == null or rl.target_mode() != &"pad":
		return
	var pc: Dictionary = V2Schedule.sec("pad")
	if (pc.get("ignored_weapons", []) as Array).has(String(weapon_id)):
		return
	for pre: Variant in pc.get("ignored_prefixes", []):
		if String(weapon_id).begins_with(String(pre)):
			return
	var axis: Array = rl.pad_axis()
	var d: float = V2Schedule.dist_to_segment(pos, axis[0], axis[1])
	var dmg: float = V2Schedule.blast_damage(d, radius, damage, edge_mult, float(V2Schedule.sec("flight").get("pad_reach_m", 1.0)))
	if dmg <= 0.0:
		return
	if rl.puppet:
		if Net.session != null:
			Net.session.request_call(rl, &"net_by_pad_blast", [dmg])
	else:
		rl.target.take_hit(dmg, by_player, &"explosive")


## Client -> host (JetHub's pattern): player `pid` says a blast of `dmg` hurt the rocket on the table. Believed only
## while the rocket is on the table, for a player near it, and never past the largest single blast the pad takes.
func net_by_pad_blast(pid: int, dmg: float) -> void:
	if puppet or target == null or target_mode() != &"pad":
		return
	var p: Player = JetHub.player_by_id(get_tree(), pid)
	if p == null or p.global_position.distance_to(global_position) > float(V2Schedule.sec("pad").get("client_max_m", 80.0)):
		return
	target.take_hit(clampf(dmg, 0.0, float(V2Schedule.sec("flight").get("pad_health", 4500.0))), pid, &"explosive")


## Client -> host (T-611): player `pid` says a rocket out of his launcher met the flying one. Believed while it flies,
## for a living player who has a launcher in his hands or on his back and stands within the launcher's reach of it.
func net_by_launcher(pid: int) -> void:
	if puppet or target == null or target_mode() != &"air":
		return
	var p: Player = JetHub.player_by_id(get_tree(), pid)
	if p == null or not p.is_alive() or p.global_position.distance_to(rocket_center()) > float(RocketHunt.cfg().get("reach_m", 420.0)) * 1.3:
		return
	target.launcher_struck(pid, rocket_center())


func net_callable() -> Array:
	return ["net_by_pad_blast", "net_by_launcher"]


## Host: V2Target's health ran out (`m` the mode it was in). `damagers`: player id -> damage dealt.
func host_rocket_destroyed(m: StringName, killer: int, damagers: Dictionary) -> void:
	if destination.is_finite():
		destination = Vector2.INF
		directed_cancelled.emit()
	if m == &"pad":
		_host_pad_destroyed(damagers)
	else:
		_host_intercepted(killer, damagers)


func _player_name(pid: int) -> String:
	var n: String = Net.player_name(pid) if pid > 0 else ""
	return n if n != "" else "Pilot"


## Host: the flying rocket was shot down. The killing hit's player gets the free tonic (PerkManager.award_free), the
## others who hurt it enough an assist; a medal; everyone sees it.
func _host_intercepted(killer: int, damagers: Dictionary) -> void:
	var rc: Dictionary = V2Schedule.sec("reward")
	var pid: int = killer
	if pid <= 0:
		var best: float = 0.0
		for k: Variant in damagers.keys():
			if float(damagers[k]) > best:
				best = float(damagers[k])
				pid = int(k)
	var award: Dictionary = {}
	if pid > 0:
		award = PerkManager.award_free(pid, StringName(str(rc.get("source", "v2_intercept"))), int(rc.get("scrip_fallback", 2500)))
	var assists: Array = []
	var floor_dmg: float = float(rc.get("assist_min_frac", 0.05)) * maxf(target.max_hp, 1.0)
	for k2: Variant in damagers.keys():
		if int(k2) != pid and float(damagers[k2]) >= floor_dmg:
			Economy.grant(int(k2), int(rc.get("assist_scrip", 400)))
			assists.append(int(k2))
	intercepts += 1
	GameState.set_flag(FLAG, 1)   # a client that joins now sees an empty table, not a rocket waiting to go
	var text: String = PerkManager.award_text(award)
	last_result = {"pid": pid, "award": award, "assists": assists, "text": text}
	var at: Vector3 = rocket_center()
	if Net.replicating():
		Net.mirror(self, &"net_intercepted", [pid, _player_name(pid), text, at, assists])
	net_intercepted(pid, _player_name(pid), text, at, assists)
	var medal: String = str(rc.get("medal", ""))
	if medal != "" and pid > 0 and not GameState.is_bot(pid):
		Net.send_medal(pid, medal)


## Every peer: the rocket is shot down. A big blast where it was, the trail left hanging, the banner and a squad line;
## the one who did it gets the Archive entry (their own machine).
func net_intercepted(pid: int, pname: String, text: String, at: Vector3, _assists: Array = []) -> void:
	shot_down = true
	armed = false
	_lift_t = -1.0
	if _roar != null and is_instance_valid(_roar):
		_roar.stop()
	_leave_trail()
	if rocket != null and is_instance_valid(rocket):
		rocket.visible = false
	Effects.explosion(at, 24.0, "bomb")
	preload("res://gravelight/world/rocket/impact_plume.gd").spawn(self,at,.92,false)
	BossFx.burst("smoke", at, get_tree(), 4.0, 5.0)
	var snd: Dictionary = V2Schedule.sec("sounds")
	AudioDirector.play_3d(str(snd.get("explosion", "explosion_large")), at, 10.0)
	ShermanEvent.shake_players(get_tree(), at, float(cfg.get("shake", 1.2)) * 0.5, float(cfg.get("shake_radius", 70.0)) * 3.0)
	var tx: Dictionary = V2Schedule.sec("text")
	_banner(str(tx.get("down_banner", "")), (str(tx.get("down_small", "%s: %s")) % [pname, text]) if text != "" else pname)
	GLVO.squad_say("V2_DOWN", 1.0)
	var arc: Dictionary = V2Schedule.sec("archive")
	if pid > 0 and pid == Net.local_player_id() and not GameState.is_bot(pid) and str(arc.get("id", "")) != "":
		GLBus.intel_found.emit(StringName(str(arc["id"])))


## The trail left hanging where it was until the smoke has gone (as _vanish does it).
func _leave_trail() -> void:
	if _trail != null and is_instance_valid(_trail):
		var xf: Transform3D = _trail.global_transform
		_trail.get_parent().remove_child(_trail)
		add_child(_trail)
		_trail.top_level = true
		_trail.global_transform = xf
		_trail.emitting = false
		get_tree().create_timer(15.0).timeout.connect(_trail.queue_free)
		_trail = null


## Host: the rocket on the table was destroyed. Scrip split by damage share; the launch is used up and does not happen.
func _host_pad_destroyed(damagers: Dictionary) -> void:
	var rc: Dictionary = V2Schedule.sec("reward")
	var total: float = 0.0
	var share: Dictionary = {}
	var floor_dmg: float = float(rc.get("pad_min_frac", 0.05)) * maxf(target.max_hp, 1.0)
	for k: Variant in damagers.keys():
		if float(damagers[k]) >= floor_dmg:
			share[int(k)] = float(damagers[k])
			total += float(damagers[k])
	var paid: Dictionary = {}
	for k2: Variant in share.keys():
		var amount: int = roundi(float(rc.get("pad_scrip", 1200)) * float(share[k2]) / maxf(total, 0.001))
		if amount > 0:
			paid[int(k2)] = Economy.grant(int(k2), amount)
	pad_kills += 1
	last_result = {"pid": 0, "award": {}, "assists": [], "text": "", "pad_paid": paid}
	if due:
		_consume()   # (a sequence that had begun used its launch up already)
	_pending_start = -1.0
	var at: Vector3 = rocket_center()
	if Net.replicating():
		Net.mirror(self, &"net_pad_destroyed", [at])
	net_pad_destroyed(at)
	GameState.set_flag(FLAG, 1)
	# the dead round the table go with it (no player is hurt)
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir != null:
		for z: Zombie in dir.active_zombies():
			if z != null and is_instance_valid(z) and z.is_active():
				var off: Vector3 = z.global_position - global_position
				off.y = 0.0
				if off.length() <= float(V2Schedule.sec("pad").get("kill_radius_m", 8.0)):
					z.take_damage(maxf(RoundManager.current_health() * 4.0, 5000.0), &"torso", &"v2_launch", 0, &"explosive")


## Every peer: the rocket on the table went up in its cradle: the table is empty, the arm lowered, no launch.
func net_pad_destroyed(at: Vector3) -> void:
	shot_down = true
	armed = false
	_set_vapour(false)
	if _roar != null and is_instance_valid(_roar):
		_roar.stop()
	if rocket != null and is_instance_valid(rocket):
		rocket.visible = false
	phase = Phase.GONE
	arm_pivot.rotation.z = PI * 0.5
	Effects.explosion(at, 24.0, "bomb")
	preload("res://gravelight/world/rocket/impact_plume.gd").spawn(self,global_position,.97)
	BossFx.burst("smoke", at, get_tree(), 4.0, 5.0)
	AudioDirector.play_3d(str(V2Schedule.sec("sounds").get("explosion", "explosion_large")), at, 10.0)
	ShermanEvent.shake_players(get_tree(), global_position, float(cfg.get("shake", 1.2)), float(cfg.get("shake_radius", 70.0)))
	var tx: Dictionary = V2Schedule.sec("text")
	_banner(str(tx.get("pad_banner", "")), str(tx.get("pad_small", "")))


# ================================================================== the miss: a STAUB strike (T-367)

## Host: the rocket got away. A few seconds on it comes down at the map's edge: a zone is picked and announced.
func _host_missed() -> void:
	if destination.is_finite():
		var at := destination
		destination = Vector2.INF
		directed_arrival.emit(at,operator_id)
		return
	misses += 1
	if V2Schedule.sec("strike").is_empty():
		return
	_strike_wait = float(V2Schedule.sec("strike").get("landing_delay_s", 6.0))


func _process_strike(delta: float) -> void:
	if _strike_wait < 0.0:
		return
	_strike_wait -= delta
	if _strike_wait < 0.0:
		_strike_announce()


## The zones the data names, in a fixed order (a flag holds a zone as 1 + its place here).
func strike_zone_ids() -> Array:
	var ids: Array = (V2Schedule.sec("strike").get("zones", {}) as Dictionary).keys()
	ids.sort()
	return ids


## The zones a strike may land on: named in the data, present on this map and open.
func strike_candidates() -> Array:
	var out: Array = []
	var zones: Dictionary = V2Schedule.sec("strike").get("zones", {})
	for id: Variant in zones.keys():
		if V2Strike.zone_rect(get_tree(), StringName(str(id))).size != Vector2.ZERO and GameState.is_zone_open(StringName(str(id))):
			out.append(str(id))
	return out


## Host: pick the zone (weights, seeded by the round) and tell everyone.
func _strike_announce() -> void:
	var zones: Dictionary = V2Schedule.sec("strike").get("zones", {})
	var ids: Array = strike_candidates()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash("v2_strike_%d_%d" % [RoundManager.current_round, misses])
	var pick: String = V2Schedule.pick_zone(zones, ids, rng.randf())
	if pick == "":
		return
	strike_zone = StringName(pick)
	strike_after = RoundManager.current_round
	GameState.set_flag(FLAG_STRIKE, 1 + strike_zone_ids().find(pick))
	var label: String = str((zones.get(pick, {}) as Dictionary).get("label", pick))
	if Net.replicating():
		Net.mirror(self, &"net_strike_warn", [pick, label])
	net_strike_warn(pick, label)
	var area := V2Strike.zone_rect(get_tree(),strike_zone)
	if area.has_area():
		strike_warning.emit(area.get_center())


## Every peer: STAUB comes down on a zone next round: the far boom, the banner, a squad line, a mark on the minimap.
func net_strike_warn(zone: String, label: String) -> void:
	var tx: Dictionary = V2Schedule.sec("text")
	var sc: Dictionary = V2Schedule.sec("strike")
	_banner(str(tx.get("away_banner", "")), str(tx.get("away_small", "%s")) % label)
	GLVO.squad_say("V2_MISS", 1.0)
	_clear_marker()
	var rect: Rect2 = V2Strike.zone_rect(get_tree(), StringName(zone))
	if rect.size != Vector2.ZERO:
		var a: Array = sc.get("mark_color", [0.7, 0.45, 0.85, 1.0])
		_marker_id = Minimap.add_marker({"pos": Vector3(rect.get_center().x, V2Strike.zone_floor(get_tree(), StringName(zone)), rect.get_center().y),
			"kind": "danger", "label": "STAUB: " + label, "color": Color(float(a[0]), float(a[1]), float(a[2]), float(a[3])), "owner": 0, "target": "any"})


func _clear_marker() -> void:
	if _marker_id >= 0:
		var ms: MapState = MapState.current()
		if ms != null:
			ms.remove_marker(_marker_id)
		_marker_id = -1


## Host: the next round has begun: the cloud lies over the zone (mirrored).
func _strike_begin() -> void:
	strike_active = true
	GameState.set_flag(FLAG_STRIKE_ON, 1)
	if Net.replicating():
		Net.mirror(self, &"net_strike_begin", [String(strike_zone)])
	net_strike_begin(String(strike_zone))


func net_strike_begin(zone: String) -> void:
	var tx: Dictionary = V2Schedule.sec("text")
	var label: String = str(((V2Schedule.sec("strike").get("zones", {}) as Dictionary).get(zone, {}) as Dictionary).get("label", zone))
	if strike != null and strike.begin(StringName(zone)):
		_banner(str(tx.get("strike_banner", "%s")) % label, str(tx.get("strike_small", "")))


## Host: the round is over: the cloud lifts (mirrored) and the strike is spent.
func _strike_end() -> void:
	strike_active = false
	strike_zone = &""
	GameState.set_flag(FLAG_STRIKE_ON, 0)
	GameState.set_flag(FLAG_STRIKE, 0)
	if Net.replicating():
		Net.mirror(self, &"net_strike_end", [])
	net_strike_end()


func net_strike_end() -> void:
	if strike != null:
		strike.finish()
	_clear_marker()


## A client that joined while a strike was warned or lying: the mark and, if it lies, the cloud (no banners).
func _late_strike() -> void:
	var ids: Array = strike_zone_ids()
	var code: int = int(GameState.flags.get(FLAG_STRIKE, 0))
	var zone: String = str(ids[code - 1]) if code >= 1 and code <= ids.size() else ""
	var rect: Rect2 = V2Strike.zone_rect(get_tree(), StringName(zone))
	if rect.size == Vector2.ZERO:
		return
	if int(GameState.flags.get(FLAG_STRIKE_ON, 0)) == 1 and strike != null:
		strike.begin(StringName(zone))


# ================================================================== the dev console

func _cmd(a: PackedStringArray) -> String:
	var what: String = a[0] if not a.is_empty() else "status"
	match what:
		"launch":
			if puppet:
				return "Only the host can launch."
			begin_launch(false)
			return "Wiederkehr: the sequence has begun (%d s to lift-off; the schedule is not used up)." % int(float(cfg.get("liftoff_at", 35.0)))
		"rearm":
			if phase != Phase.GONE:
				return "Wiederkehr: a rocket is already up (or on its way)."
			begin_rearm()
			return "Wiederkehr: a new rocket is being raised."
		_:
			return "Wiederkehr: phase %s, t %.1f, launches %d (schedule: gate round %d, used %d, last round %d, next due round %d; shot down %d, got away %d, destroyed on the table %d; strike %s)." % [
				Phase.keys()[phase], t, launches, gate_round, sched_n, sched_last, V2Schedule.due_round(sched_n, sched_last, gate_round), intercepts, misses, pad_kills, str(strike_zone)]
