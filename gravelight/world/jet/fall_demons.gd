class_name FallDemons
extends Node3D
## UPDATE 27b (T-376, the fall; the owner: "allow the player to eject from plane to and use parachutes, but the demons
## attack and he has to fend off while falling to the ground, straight horror"). The director of one fall: made by
## JetBailoutMod.on_bail when a pilot leaves the Ho 229 in the air (never for the airship's hatch drops, which use the
## plain Parachute), it runs on the pilot's machine and is the clock of the whole fall: every 60 Hz step it steps the
## canopy (Parachute.sim_step), itself, the flares and each demon (Nachtmahr.tick with `driver` set), so a whole fall is
## the same at 30, 60 and 144 Hz. Every number is data/gravelight/jet_bailout.json, per level through JetAssist.pick
## on the level the flight had (`assist_level`, which the Nachtmahr's own per-level reads see too: this node is their
## `flight`).
##
## The stages: FREE (the free fall, until the canopy opens), QUIET (only the wind, the lines, the breath; one wingbeat;
## the jet's hunters gather out of sight), HUNT (they circle; one or two at a time commit: TELL, then DIVE; between
## dives they pass close, heard not seen), BREAKOFF (the last metres: they scream and go), then the landing.
## A demon here: ARRIVE (to its place on the circle), CIRCLE, PASS (close by, unseen), SILENCE (the wind dies first:
## a latch is coming), TELL, DIVE, AWAY (beaten off or through), LATCH (on the pilot, face to face), LEAVE.
## A dive that gets through is claws, the canopy or the latch (outcome_w). Shots: this machine's pilot's hand gun
## (GLBus.weapon_fired, the one rule shot_hits), the flare pistol when there is no gun, and anything else that takes
## health off a demon (a partner's hit through T-365's path) all count toward breaking a dive (break_dmg) or killing it.
## Co-op: the pilot's machine decides (the pilot's health is theirs, D-065, and the jet's demons are simulated there
## since T-295); the others draw the demons through DemonMirror's channel (JetHub.send_demon_snap).

signal finished(stats: Dictionary)

enum Stage { FREE, QUIET, HUNT, BREAKOFF, DONE }
enum Dv { ARRIVE, CIRCLE, PASS, SILENCE, TELL, DIVE, AWAY, LATCH, LEAVE }
enum Out { CLAWS, CANOPY, LATCH }

const STEP: float = 1.0 / 60.0
const MAX_STEPS: int = 8
const TABLE: String = "jet_bailout"

static var seed_next: int = -1               # tests, the probe: the next fall's seed (-1: from the clock)

var chute: Parachute = null
var player: Player = null
var assist_level: StringName = &"assisted"   # (JetAssist.pick reads it: this node is the demons' `flight`)
var demons_on: bool = true
var manual: bool = false                     # tests: advance() is called by hand
var hub: JetHub = null
var cfg: Dictionary = {}
var dc: Dictionary = {}
var stage: int = Stage.FREE
var stage_t: float = 0.0
var t: float = 0.0                           # seconds since the eject
var h0: float = 0.0                          # metres over the ground at the eject
var quiet_len: float = 6.0
var breakoff_m: float = 40.0
var threat: float = 0.0                      # 0..1, presentation (the heartbeat, the breath, the cues)
var cue_dir: Vector3 = Vector3.ZERO          # the world direction a committed dive comes from (ZERO: none)
var cue_k: float = 0.0
var cloud: float = 0.0
var latched: Nachtmahr = null
var latch_presses: int = 0
var latch_need: int = 4
var latch_left: float = 0.0
var flares_left: int = 0
var no_gun: bool = false
var down_pending: bool = false
var low_open: bool = false
var hud: FallHud = null
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var stats: Dictionary = {"dives": 0, "beaten": 0, "kills": 0, "through": 0, "claws": 0, "tears": 0, "latches": 0,
	"knifed": 0, "bites": 0, "dmg": 0.0, "shots": 0, "hits": 0, "flares": 0, "missed": 0, "length": 0.0,
	"hp_land": 0.0, "canopy_land": 1.0, "downed": false, "land_dmg": 0.0, "land_sink": 0.0}
var demons: Array = []

var _dm: Dictionary = {}                     # Nachtmahr -> Dm
var _acc: float = 0.0
var _gap_t: float = 0.0
var _flash: OmniLight3D = null       # the muzzle flash's light (muzzle_flash)
var _flash_left: float = 0.0
var _seq: int = 0
var _wingbeat_done: bool = false
var _hp_hold: float = INF
var _hurting: bool = false
var _wind: AudioStreamPlayer = null
var _heart: AudioStreamPlayer = null
var _creak_t: float = 0.0
var _silence_t: float = 0.0
var _cloud_t: float = 0.0
var _snap_t: float = 0.0
var _flare_cd: float = 0.0
var _flares: Array = []
var _fire_prev: bool = false
var _melee_prev: bool = false
var _fire_edge: bool = false
var _melee_edge: bool = false
var _horror: Node = null
var _ended: bool = false
var _icept: Callable = Callable()


## One demon's part in the fall.
class Dm extends RefCounted:
	var mode: int = 0
	var t: float = 0.0
	var ang: float = 0.0
	var spin: float = 1.0
	var r: float = 60.0
	var dy: float = 0.0
	var hp_prev: float = 0.0
	var dive_dmg: float = 0.0
	var outcome: int = 0
	var pass_t: float = 6.0
	var pass_to: Vector3 = Vector3.ZERO
	var away: Vector3 = Vector3.RIGHT
	var heard: bool = false
	var glow: float = 0.0          # the glow this mode wants (the distance fade and the latch apply on top)


# ================================================================== start

## The fall of `p` under `c` after a bail from `flight` (its live demons carried over). Returns the director.
static func begin(c: Parachute, p: Player, flight: Node) -> FallDemons:
	var fd: FallDemons = FallDemons.new()
	fd.name = "FallDemons_%d" % (p.player_id if p != null else 0)
	fd.chute = c
	fd.player = p
	fd.cfg = GLData.table(TABLE)
	fd.dc = fd.cfg.get("demons", {})
	if flight != null and is_instance_valid(flight):
		fd.assist_level = JetAssist.of(flight)
		var de: Variant = flight.get(&"demons_enabled")
		fd.demons_on = de == null or bool(de)
		var hb: Variant = flight.get(&"hub")
		fd.hub = hb as JetHub if hb is JetHub else null
	else:
		fd.assist_level = JetAssist.setting()
	c.add_child(fd)
	fd._start(flight)
	return fd


func _start(flight: Node) -> void:
	rng.seed = seed_next if seed_next >= 0 else hash([player.player_id if player != null else 0, Time.get_ticks_usec()])
	seed_next = -1
	chute.fall = self
	chute.manual_by_fall = true
	h0 = chute.agl()
	var sc: Dictionary = cfg.get("stages", {})
	var bo: float = float(sc.get("breakoff_agl_m", 40.0))
	breakoff_m = minf(bo, h0 * float(sc.get("breakoff_frac_h", 0.25)))
	chute.setup_fall(h0, cfg)
	low_open = chute.low_open
	if player != null:
		player.carry_fire = true   # (the weapon in hand fires from the harness)
		_hp_hold = player.hp
		_icept = _intercept
		player.hit_interceptors.append(_icept)
	no_gun = not has_gun(player)
	flares_left = int((cfg.get("flare", {}) as Dictionary).get("rounds", 4)) if no_gun else 0
	# the jet's hunters, carried over: they gather out of sight round the canopy
	if demons_on and flight != null and is_instance_valid(flight) and flight.has_method(&"demon_list"):
		var cap: int = int(_lv("cap", 3))
		var list: Array = (flight.call(&"demon_list") as Array).duplicate()
		for v: Variant in list:
			if is_instance_valid(v) and v is Nachtmahr and (v as Nachtmahr).is_alive() and not (v as Nachtmahr).remote and demons.size() < cap:
				adopt(v as Nachtmahr)
		(flight.get(&"demons") as Array).clear()   # (theirs now: the jet's end leaves them alone)
	if player != null and player.is_local and player.is_inside_tree() and not player.bot_driven:
		hud = FallHud.new()
		hud.fall = self
		add_child(hud)
		if low_open:
			hud.note(str((cfg.get("eject", {}) as Dictionary).get("low_note", "TOO LOW")), 4.0)
	_horror = get_tree().get_first_node_in_group(&"horror_layer") if is_inside_tree() else null
	_sound_start()


## The level's value of demons[key].
func _lv(key: String, default: Variant) -> Variant:
	return JetAssist.pick(self, dc.get(key, null), default)


static func _t(key: String) -> Dictionary:
	return GLData.table(TABLE).get(key, {})


## Has `p` a gun that can fire (a round in the magazine or the reserve, any slot)? Without one the seat pack's flare
## pistol is theirs.
static func has_gun(p: Player) -> bool:
	if p == null or p.weapons == null:
		return false
	for w: Variant in p.weapons.slots:
		if w is WeaponInstance and ((w as WeaponInstance).mag > 0 or (w as WeaponInstance).reserve > 0) and float((w as WeaponInstance).f("damage", 0.0)) > 0.0:
			return true
	return false


## Take `d` into the fall (the jet's demon, or a new one): this node flies it.
func adopt(d: Nachtmahr) -> void:
	d.flight = self
	d.driver = self
	d.manual = true
	d.glow_mult = float(dc.get("glow_circling", 0.0))
	var hp: float = float(_lv("hp", 200.0))
	d.max_hp = hp
	d.hp = hp
	d.state = Nachtmahr.St.FORM
	var m: Dm = Dm.new()
	m.mode = Dv.ARRIVE
	m.hp_prev = hp
	m.spin = 1.0 if rng.randf() < 0.5 else -1.0
	var rr: Array = dc.get("circle_r_m", [55.0, 80.0])
	m.r = rng.randf_range(float(rr[0]), float(rr[1]))
	m.dy = rng.randf_range(-1.0, 1.0) * float(dc.get("circle_dy_m", 35.0))
	var rel: Vector3 = d.global_position - pilot_pos()
	m.ang = atan2(rel.z, rel.x)
	var pe: Array = dc.get("pass_every_s", [5.0, 9.0])
	m.pass_t = rng.randf_range(float(pe[0]), float(pe[1]))
	_dm[d] = m
	if not demons.has(d):
		demons.append(d)


## A new demon out of the dark, `far` m off in a random direction.
func spawn(far: float = 150.0) -> Nachtmahr:
	var d: Nachtmahr = Nachtmahr.new()
	d.setup(self, (GLData.table("jet") as Dictionary).get("demons", {}), RoundManager.current_round)
	_seq += 1
	d.name = "Demon_%d_F%d" % [player.player_id if player != null else 0, _seq]
	var host: Node = hub.get_parent() if hub != null and is_instance_valid(hub) else chute.get_parent()
	host.add_child(d)
	var a: float = rng.randf() * TAU
	d.global_position = pilot_pos() + Vector3(cos(a), rng.randf_range(-0.4, 0.5), sin(a)).normalized() * far
	d.vel = (pilot_pos() - d.global_position).normalized() * float(dc.get("circle_mps", 14.0)) * 2.0
	adopt(d)
	return d


# ================================================================== the demons' view of the pilot (Nachtmahr's `flight`)

func pilot_pos() -> Vector3:
	if player != null and is_instance_valid(player):
		return player.global_position + Vector3.UP * 1.2
	return chute.global_position if chute != null and is_instance_valid(chute) else global_position


func eye_pos() -> Vector3:
	if player != null and is_instance_valid(player) and player.camera != null and player.camera.is_inside_tree():
		return player.camera.global_position
	return pilot_pos() + Vector3.UP * 0.4


func eye_fwd() -> Vector3:
	if player != null and is_instance_valid(player) and player.camera != null and player.camera.is_inside_tree():
		return -player.camera.global_basis.z
	return Vector3.FORWARD


func is_hunted() -> bool:
	return stage != Stage.DONE


func target_pos() -> Vector3:
	return pilot_pos()


func target_vel() -> Vector3:
	return chute.vel if chute != null and is_instance_valid(chute) else Vector3.ZERO


func target_fwd() -> Vector3:
	return eye_fwd()


func demon_list() -> Array:
	return demons


func ground_at(_p: Vector3) -> float:
	return chute.ground_y() if chute != null and is_instance_valid(chute) else -1000.0


func take_damage(_amount: float, _by: Node = null) -> void:
	pass   # (a stray jet bolt: the fall's harm is the dives')


## A demon of the fall was shot down (Nachtmahr._shot_down): it falls past the pilot, burning.
func on_demon_killed(d: Node) -> void:
	stats["kills"] = int(stats["kills"]) + 1
	var m: Dm = _dm.get(d, null)
	if m != null and m.mode in [Dv.TELL, Dv.DIVE, Dv.LATCH, Dv.SILENCE]:
		stats["beaten"] = int(stats["beaten"]) + 1
	if d == latched:
		latched = null
	if hub != null and is_instance_valid(hub) and Net.session != null and (Net.is_client() or Net.is_host()):
		hub.send_demon_gone(String(d.name), true)
	if player != null and is_instance_valid(player) and not Net.is_client():
		Economy.award(player.player_id, int(((GLData.table("jet") as Dictionary).get("demons", {}) as Dictionary).get("scrip", 120)))
	_dm.erase(d)


# ================================================================== the clock

func _physics_process(delta: float) -> void:
	if not manual:
		advance(delta)


## `delta` seconds of the fall, stepped on the 60 Hz grid (the canopy, the director, the flares and the demons in
## lock step). The keys are read once per frame.
func advance(delta: float) -> void:
	if _ended:
		return
	_read_input()
	_acc += delta
	var n: int = mini(int(floor((_acc + 0.000001) / STEP)), MAX_STEPS)
	for i: int in n:
		_acc -= STEP
		sim_step(STEP)
		_fire_edge = false
		_melee_edge = false
		if _ended:
			return
	_acc = clampf(_acc, 0.0, STEP)


func _read_input() -> void:
	var fo: bool = false
	var mo: bool = false
	var local_melee: bool = false
	if chute != null and is_instance_valid(chute):
		fo = chute.fire_override
		mo = chute.melee_override
	var fire: bool = fo
	if player != null and is_instance_valid(player) and player.is_local and not player.bot_driven and not GameState.input_blocked:
		fire = fire or Input.is_action_pressed(&"fire")
		local_melee = Input.is_action_just_pressed(&"melee")
	_fire_edge = _fire_edge or (fire and not _fire_prev)
	_melee_edge = _melee_edge or (mo and not _melee_prev) or local_melee
	_fire_prev = fire
	_melee_prev = mo


## One 60 Hz step of the whole fall.
func sim_step(dt: float) -> void:
	if player == null or not is_instance_valid(player) or chute == null or not is_instance_valid(chute):
		_end(false)
		return
	t += dt
	stage_t += dt
	chute.sim_step(dt)
	if _ended or not is_instance_valid(chute) or chute.landed:
		return
	var agl: float = chute.agl()
	match stage:
		Stage.FREE:
			if chute.is_open():
				_set_stage(Stage.QUIET)
				var sc: Dictionary = cfg.get("stages", {})
				quiet_len = clampf(float(sc.get("quiet_s", 6.0)) * (agl - breakoff_m) / maxf(1.0, float(sc.get("quiet_h_ref_m", 300.0))),
					float(sc.get("quiet_min_s", 1.5)), float(sc.get("quiet_s", 6.0)))
				_on_open()
		Stage.QUIET:
			if not _wingbeat_done and stage_t >= quiet_len * float((cfg.get("stages", {}) as Dictionary).get("wingbeat_at", 0.6)):
				_wingbeat_done = true
				_wingbeat()
			if stage_t >= quiet_len:
				_set_stage(Stage.HUNT)
				_gap_t = float(dc.get("first_dive_s", 1.0))
				if demons_on:
					var want: int = int(_lv("cap", 3))
					var add: int = maxi(int(dc.get("new_min", 2)), want - demons.size())
					add = mini(add, want - _alive())
					for i: int in maxi(0, add):
						spawn(150.0 + 20.0 * i)
		Stage.HUNT:
			_schedule(dt)
	if stage in [Stage.QUIET, Stage.HUNT] and agl <= breakoff_m:
		_breakoff()
	_regen_hold()
	if _flash_left > 0.0:
		_flash_left -= dt
		if _flash_left <= 0.0 and _flash != null:
			_flash.visible = false
	_flares_step(dt)
	_flare_input()
	_latch_step(dt)
	# the demons, in lock step (each one 60 Hz step: Nachtmahr.tick -> drive_demon)
	demons = demons.filter(func(v: Variant) -> bool: return is_instance_valid(v) and not (v as Node).is_queued_for_deletion())
	for v: Variant in demons:
		(v as Nachtmahr).tick(dt)
	_presentation(dt)
	_net(dt)


func _set_stage(s: int) -> void:
	stage = s
	stage_t = 0.0


func _alive() -> int:
	var n: int = 0
	for v: Variant in demons:
		if is_instance_valid(v) and (v as Nachtmahr).is_alive():
			n += 1
	return n


## HUNT: when fewer than `attackers` are committed and the gap has run, the next demon commits.
func _schedule(dt: float) -> void:
	var busy: int = 0
	for v: Variant in demons:
		var m: Dm = _dm.get(v, null)
		if m != null and m.mode in [Dv.SILENCE, Dv.TELL, Dv.DIVE, Dv.LATCH]:
			busy += 1
	_gap_t -= dt
	if busy >= int(_lv("attackers", 1)) or _gap_t > 0.0:
		return
	var pick: Nachtmahr = null
	var best: float = -1.0
	var fwd: Vector3 = eye_fwd()
	for v: Variant in demons:
		var m2: Dm = _dm.get(v, null)
		if m2 == null or m2.mode != Dv.CIRCLE or not (v as Nachtmahr).is_alive():
			continue
		# from any side: a demon out of the view (behind, below) weighs double
		var to: Vector3 = ((v as Nachtmahr).global_position - eye_pos()).normalized()
		var w: float = rng.randf() * (2.0 if to.dot(fwd) < 0.5 else 1.0)
		if w > best:
			best = w
			pick = v
	if pick == null:
		return
	_commit(pick)
	var g: Array = _lv("dive_gap_s", [5.0, 8.0])
	_gap_t = rng.randf_range(float(g[0]), float(g[1])) * (float(dc.get("cloud_gap_mult", 0.7)) if cloud >= float(dc.get("in_cloud_at", 0.35)) else 1.0)


## A demon commits: its outcome is rolled now (a latch is announced by the silence before it), then the TELL.
func _commit(d: Nachtmahr) -> void:
	var m: Dm = _dm[d]
	m.outcome = roll_outcome(_lv("outcome_w", [0.6, 0.3, 0.1]), rng.randf())
	m.dive_dmg = 0.0
	m.heard = false
	stats["dives"] = int(stats["dives"]) + 1
	if m.outcome == Out.LATCH:
		_go(d, m, Dv.SILENCE)
		_silence_t = float((cfg.get("horror", {}) as Dictionary).get("silence_s", 1.6))
	else:
		_tell(d, m)


## The outcome of a dive that gets through, from the weights [claws, canopy, latch] and a roll in 0..1.
static func roll_outcome(w: Variant, roll: float) -> int:
	var a: Array = w if w is Array else [1.0, 0.0, 0.0]
	var tot: float = 0.0
	for x: Variant in a:
		tot += maxf(0.0, float(x))
	if tot <= 0.0:
		return Out.CLAWS
	var acc: float = 0.0
	for i: int in a.size():
		acc += maxf(0.0, float(a[i])) / tot
		if roll < acc:
			return i
	return a.size() - 1


func _go(d: Nachtmahr, m: Dm, mode: int) -> void:
	m.mode = mode
	m.t = 0.0
	match mode:
		Dv.TELL:
			d.state = Nachtmahr.St.TELL
		Dv.DIVE, Dv.LATCH:
			d.state = Nachtmahr.St.RUN
		_:
			d.state = Nachtmahr.St.FORM


func _tell(d: Nachtmahr, m: Dm) -> void:
	_go(d, m, Dv.TELL)
	m.glow = float(dc.get("glow_tell", 1.0))
	AudioDirector.play_3d("jet_fall_screech", d.global_position, float((cfg.get("horror", {}) as Dictionary).get("screech_db", 2.0)), 0.12)


# ================================================================== a demon's 60 Hz step (Nachtmahr._step calls it)

func drive_demon(d: Nachtmahr, dt: float) -> void:
	var m: Dm = _dm.get(d, null)
	if m == null:
		return
	m.t += dt
	var lost: float = m.hp_prev - d.hp
	m.hp_prev = d.hp
	if lost > 0.0 and m.mode in [Dv.TELL, Dv.DIVE, Dv.SILENCE]:
		m.dive_dmg += lost
		if m.dive_dmg >= float(_lv("break_dmg", 100.0)) and d.is_alive():
			stats["beaten"] = int(stats["beaten"]) + 1
			_away(d, m, true)
	var pp: Vector3 = pilot_pos()
	var pv: Vector3 = target_vel()
	var pos: Vector3 = d.sim_pos()
	var rel: Vector3 = pos - pp
	var dist: float = rel.length()
	var cm: float = float(dc.get("circle_mps", 14.0))
	var acc: float = float(dc.get("circle_accel", 30.0))
	match m.mode:
		Dv.ARRIVE, Dv.CIRCLE, Dv.SILENCE:
			var r: float = m.r
			if cloud >= float(dc.get("in_cloud_at", 0.35)) and m.mode == Dv.SILENCE:
				r = minf(r, float(dc.get("in_cloud_m", 22.0)))
			m.ang = wrapf(m.ang + m.spin * cm / maxf(10.0, r) * dt, -PI, PI)
			var slot: Vector3 = pp + Vector3(cos(m.ang) * r, m.dy, sin(m.ang) * r)
			var sv: Vector3 = pv + Vector3(-sin(m.ang), 0.0, cos(m.ang)) * m.spin * cm
			var top: float = cm * (3.0 if m.mode == Dv.ARRIVE else 1.8)
			var vdes: Vector3 = (sv + (slot - pos) * 0.8).limit_length(top + pv.length())
			d.fly(vdes, acc * (2.0 if m.mode == Dv.ARRIVE else 1.0), dt)
			if m.mode == Dv.ARRIVE and pos.distance_to(slot) < 15.0:
				_go(d, m, Dv.CIRCLE)
			elif m.mode == Dv.CIRCLE and stage == Stage.HUNT:
				m.pass_t -= dt
				if m.pass_t <= 0.0:
					var pe: Array = dc.get("pass_every_s", [5.0, 9.0])
					m.pass_t = rng.randf_range(float(pe[0]), float(pe[1]))
					var side: Vector3 = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)).normalized()
					m.pass_to = side * float(dc.get("pass_r_m", 14.0))
					_go(d, m, Dv.PASS)
			elif m.mode == Dv.SILENCE and m.t >= float((cfg.get("horror", {}) as Dictionary).get("silence_s", 1.6)):
				_tell(d, m)
		Dv.PASS:
			# it swings in close and out again: heard (the wings, a whisper), not seen
			var goal: Vector3 = pp + m.pass_to
			var vdes2: Vector3 = pv + (goal - pos).normalized() * cm * 2.2
			d.fly(vdes2, acc * 2.0, dt)
			if not m.heard and pos.distance_to(goal) < 8.0:
				m.heard = true
				AudioDirector.play_3d("jet_fall_wingbeat", pos, float((cfg.get("horror", {}) as Dictionary).get("wingbeat_db", -4.0)), 0.1)
				AudioDirector.play_3d("horror_whisper", pos, float((cfg.get("horror", {}) as Dictionary).get("whisper_db", -6.0)), 0.06)
			if m.t >= float(dc.get("pass_s", 2.2)) or (m.heard and pos.distance_to(goal) > 20.0):
				_go(d, m, Dv.CIRCLE)
		Dv.TELL:
			# it holds, wings flared, facing the pilot
			var hold: Vector3 = pv + (-rel.normalized()) * float(dc.get("tell_hold_mps", 4.0))
			d.fly(hold, acc * 2.0, dt, -rel)
			if m.t >= float(_lv("tell_s", 1.0)):
				_go(d, m, Dv.DIVE)
		Dv.DIVE:
			var want: Vector3 = pv + (-rel.normalized()) * float(_lv("dive_mps", 28.0))
			d.fly(want, float(dc.get("dive_accel", 60.0)), dt, -rel)
			if dist <= float(dc.get("strike_m", 2.8)):
				_strike(d, m)
			elif m.t >= float(dc.get("dive_cap_s", 6.0)):
				stats["missed"] = int(stats["missed"]) + 1
				_away(d, m, false)
		Dv.AWAY:
			d.fly(pv + m.away * float(dc.get("away_mps", 30.0)), acc * 3.0, dt)
			m.glow = move_toward(m.glow, float(dc.get("glow_circling", 0.0)), dt)
			if m.t >= float(dc.get("away_s", 2.0)):
				_go(d, m, Dv.CIRCLE)
		Dv.LATCH:
			var e: Vector3 = eye_pos()
			var f: Vector3 = eye_fwd()
			d.set_sim(e + f * float(dc.get("latch_eye_m", 0.75)), pv, -f)
		Dv.LEAVE:
			var up: Vector3 = (Vector3(rel.x, 0.0, rel.z).normalized() + Vector3.UP * 0.8).normalized()
			d.fly(pv + up * float(dc.get("away_mps", 30.0)) * 1.5, acc * 3.0, dt)
			m.glow = move_toward(m.glow, 0.0, dt)
			if m.t >= float(dc.get("leave_s", 6.0)):
				_dm.erase(d)
				demons.erase(d)
				if hub != null and is_instance_valid(hub) and Net.session != null and (Net.is_client() or Net.is_host()):
					hub.send_demon_gone(String(d.name), false)
				d.queue_free()
				return
	d.glow_mult = glow_at(m.glow, dist, m.mode == Dv.LATCH, dc)
	if _flash_left > 0.0 and dist < float((cfg.get("flash", {}) as Dictionary).get("range_m", 22.0)):
		d.glow_mult = 0.0   # (in the flash's instant the thing itself shows, not its glow)


## The glow a demon shows at `dist` m from the pilot: its mode's `glow`, faded to glow_close inside glow_near_m (from
## full at glow_far_m: close, the glow would hide the body it belongs to) and out entirely while it is latched on.
static func glow_at(glow: float, dist: float, latched_on: bool, c: Dictionary) -> float:
	if latched_on:
		return 0.0
	var near: float = float(c.get("glow_near_m", 6.0))
	var far: float = float(c.get("glow_far_m", 40.0))
	return glow * clampf((dist - near) / maxf(0.1, far - near), float(c.get("glow_close", 0.2)), 1.0)


## It breaks off (beaten: it screams) or flies on through (after a strike): out to one side, then the circle again.
func _away(d: Nachtmahr, m: Dm, beaten: bool) -> void:
	var rel: Vector3 = (d.sim_pos() - pilot_pos())
	var side: Vector3 = rel.cross(Vector3.UP)
	if side.length() < 0.1:
		side = Vector3.RIGHT
	m.away = (side.normalized() * (1.0 if rng.randf() < 0.5 else -1.0) + rel.normalized() * 0.6 + Vector3.DOWN * 0.3).normalized()
	_go(d, m, Dv.AWAY)
	if beaten:
		AudioDirector.play_3d("screamer_scream", d.global_position, float((cfg.get("horror", {}) as Dictionary).get("scream_db", 4.0)), 0.1)


## A dive got through: claws, the canopy or the latch.
func _strike(d: Nachtmahr, m: Dm) -> void:
	stats["through"] = int(stats["through"]) + 1
	match m.outcome:
		Out.CLAWS:
			stats["claws"] = int(stats["claws"]) + 1
			hurt_pilot(float(_lv("claw_frac", 0.15)) * player.max_hp, d.global_position)
			chute.swing_kick((pilot_pos() - d.global_position).normalized(), 1.0)
			AudioDirector.play_3d("knife_swing", pilot_pos(), 2.0, 0.1)
			_away(d, m, false)
		Out.CANOPY:
			stats["tears"] = int(stats["tears"]) + 1
			chute.tear(float(dc.get("tear", 0.25)), rng.randi())
			chute.swing_kick((pilot_pos() - d.global_position).normalized(), 0.6)
			AudioDirector.play_3d("jet_fall_tear", chute.global_position + Vector3.UP * chute.canopy_h(), 2.0, 0.08)
			m.away = Vector3.UP
			_away(d, m, false)
		Out.LATCH:
			if latched != null and is_instance_valid(latched):
				# one at a time on the pilot: this one claws instead
				m.outcome = Out.CLAWS
				_strike(d, m)
				stats["through"] = int(stats["through"]) - 1
				return
			stats["latches"] = int(stats["latches"]) + 1
			latched = d
			latch_presses = 0
			latch_need = int(_lv("latch_presses", 5))
			latch_left = float(_lv("latch_s", 2.6))
			_go(d, m, Dv.LATCH)
			AudioDirector.play_2d("screamer_scream", 0.0, 0.05)


## The latch: each second costs health; latch_presses of the melee key knife it off before latch_s, else it bites.
func _latch_step(dt: float) -> void:
	if latched == null:
		return
	if not is_instance_valid(latched) or not latched.is_alive():
		latched = null
		return
	latch_left -= dt
	hurt_pilot(float(dc.get("latch_dps_frac", 0.06)) * player.max_hp * dt, latched.global_position, false)
	if _melee_edge:
		latch_presses += 1
		AudioDirector.play_2d("knife_swing", -4.0, 0.08)
	var m: Dm = _dm.get(latched, null)
	if latch_presses >= latch_need:
		stats["knifed"] = int(stats["knifed"]) + 1
		var d: Nachtmahr = latched
		latched = null
		d.take_hit(float(dc.get("knife_dmg", 120.0)), player.player_id, &"knife")
		AudioDirector.play_3d("impact_flesh", d.global_position, 0.0, 0.1)
		if d.is_alive() and m != null:
			m.away = (d.global_position - eye_pos()).normalized() + Vector3.DOWN
			_away(d, m, true)
	elif latch_left <= 0.0:
		stats["bites"] = int(stats["bites"]) + 1
		var d2: Nachtmahr = latched
		latched = null
		hurt_pilot(float(_lv("bite_frac", 0.4)) * player.max_hp, d2.global_position)
		chute.swing_kick(eye_fwd(), 1.2)
		AudioDirector.play_2d("impact_flesh", 2.0, 0.08)
		if m != null:
			m.away = Vector3.DOWN
			_away(d2, m, false)


## Health off the pilot from the fall. The pilot is never downed in the air: at 0 they come down under the canopy and
## are downed at the landing spot (down_pending), under the normal rules. `throw`: the view is thrown.
func hurt_pilot(amount: float, from: Vector3 = Vector3.INF, throw: bool = true) -> void:
	if player == null or not is_instance_valid(player) or amount <= 0.0:
		return
	var before: float = player.hp
	_hurting = true
	if amount >= player.hp - 1.0:
		down_pending = true
		player.take_hit(maxf(0.0, player.hp - 1.0), self)
	else:
		player.take_hit(amount, self)
	_hurting = false
	stats["dmg"] = float(stats["dmg"]) + maxf(0.0, before - player.hp)
	_hp_hold = minf(_hp_hold, player.hp)
	if throw and from.is_finite() and chute != null:
		chute.throw_view(from - eye_pos())


## Any other lethal hit while under the canopy waits for the landing too (Player.hit_interceptors).
func _intercept(p: Player, amount: float, _src: Node) -> bool:
	if _hurting or p != player or _ended:
		return false
	if amount >= p.hp - 1.0:
		hurt_pilot(amount)
		return true
	return false


## No health comes back under the canopy (jet_bailout.json stages.regen_in_air): what the dives take is kept to the
## ground.
func _regen_hold() -> void:
	if bool((cfg.get("stages", {}) as Dictionary).get("regen_in_air", false)):
		return
	if player.hp > _hp_hold:
		player.hp = _hp_hold
	_hp_hold = player.hp


## The last metres: they scream and go; a latched one lets go.
func _breakoff() -> void:
	_set_stage(Stage.BREAKOFF)
	latched = null
	var screamed: bool = false
	for v: Variant in demons:
		var m: Dm = _dm.get(v, null)
		if m == null or not (v as Nachtmahr).is_alive():
			continue
		_go(v, m, Dv.LEAVE)
		if not screamed:
			screamed = true
			AudioDirector.play_3d("screamer_scream", (v as Nachtmahr).global_position, float((cfg.get("horror", {}) as Dictionary).get("scream_db", 4.0)), 0.1)


# ================================================================== shots

## The one rule for a shot against a demon: does the ray from `origin` along `dir` pass within `r` of `c`, ahead and
## inside `reach`?
static func ray_hits(origin: Vector3, dir: Vector3, c: Vector3, r: float, reach: float) -> bool:
	var d: Vector3 = dir.normalized()
	var to: Vector3 = c - origin
	var along: float = to.dot(d)
	if along < 0.0 or along > reach:
		return false
	return (to - d * along).length() <= r


static func gun_range() -> float:
	return float((_t("demons")).get("gun_range_m", 160.0))


## The hand gun's hit volume on a demon for `fd`'s level (null: the setting's level).
static func hit_radius_for(fd: Object) -> float:
	return float(JetAssist.pick(fd, (_t("demons")).get("hit_radius", 2.2), 2.2))


## A hand-gun shot's damage on a demon: the weapon in hand (its damage x pellets), capped at shot_cap.
static func shot_damage(tree: SceneTree, pid: int, wid: StringName) -> float:
	var cap: float = float((_t("demons")).get("shot_cap", 250.0))
	var p: Player = JetHub.player_by_id(tree, pid) if tree != null else null
	if p != null and p.weapons != null:
		var w: WeaponInstance = p.weapons.current()
		if w != null and w.id == wid:
			return minf(w.f("damage", 40.0) * maxf(1.0, float(w.data.get("pellets", 1))), cap)
	var wd: Dictionary = ((GLData.table("weapons") as Dictionary).get("weapons", {}) as Dictionary).get(String(wid), {})
	return minf(float(wd.get("damage", 40.0)) * maxf(1.0, float(wd.get("pellets", 1))), cap)


func _on_shot(pid: int, wid: StringName, _up: bool, origin: Vector3, dir: Vector3) -> void:
	if player == null or not is_instance_valid(player) or pid != player.player_id or _ended:
		return
	stats["shots"] = int(stats["shots"]) + 1
	muzzle_flash(origin, dir)
	shoot(origin, dir, shot_damage(get_tree(), pid, wid), &"bullet")


## The shot's flash lights what is close for an instant (flash: energy, range_m, attn, s, fwd_m): one OmniLight, made
## once and reused, no shadow; the dark's one look at a diving demon.
func muzzle_flash(origin: Vector3, dir: Vector3) -> void:
	var fc: Dictionary = cfg.get("flash", {})
	if _flash == null:
		_flash = OmniLight3D.new()
		_flash.name = "MuzzleFlash"
		_flash.top_level = true
		_flash.shadow_enabled = false
		_flash.light_color = Color(1.0, 0.78, 0.5)
		add_child(_flash)
	_flash.light_energy = float(fc.get("energy", 10.0))
	_flash.omni_range = float(fc.get("range_m", 22.0))
	_flash.omni_attenuation = float(fc.get("attn", 0.8))
	_flash.global_position = origin + dir * float(fc.get("fwd_m", 0.6))
	_flash.visible = true
	_flash_left = float(fc.get("s", 0.034))


## A shot from the harness: the nearest demon on the line takes it.
func shoot(origin: Vector3, dir: Vector3, dmg: float, kind: StringName = &"bullet") -> Nachtmahr:
	var r: float = hit_radius_for(self)
	var best: Nachtmahr = null
	var bd: float = INF
	for v: Variant in demons:
		var d: Nachtmahr = (v if is_instance_valid(v) else null) as Nachtmahr
		if not is_instance_valid(d) or not d.is_alive() or d.remote:
			continue
		if ray_hits(origin, dir, d.global_position, r, gun_range()):
			var dd: float = origin.distance_to(d.global_position)
			if dd < bd:
				bd = dd
				best = d
	if best != null:
		stats["hits"] = int(stats["hits"]) + 1
		best.take_hit(dmg, player.player_id if player != null else 0, kind)
		if best == latched and best.is_alive():
			latch_presses = latch_need   # (shot point-blank in the face: it lets go)
	return best


# ================================================================== the flare pistol (no gun)

func _flare_input() -> void:
	_flare_cd -= STEP
	if not no_gun or flares_left <= 0 or not _fire_edge or _flare_cd > 0.0 or not chute.is_open():
		return
	fire_flare(eye_pos(), eye_fwd())


func fire_flare(from: Vector3, dir: Vector3) -> Node3D:
	var fc: Dictionary = cfg.get("flare", {})
	flares_left -= 1
	_flare_cd = float(fc.get("cd_s", 0.8))
	stats["flares"] = int(stats["flares"]) + 1
	var fl: Flare = Flare.new()
	fl.vel = dir.normalized() * float(fc.get("speed", 70.0)) + target_vel()
	fl.cfg = fc
	chute.get_parent().add_child(fl)
	fl.global_position = from + dir.normalized() * 0.8
	_flares.append(fl)
	AudioDirector.play_3d("jet_fall_flare", from, 0.0, 0.06)
	return fl


func _flares_step(dt: float) -> void:
	if _flares.is_empty():
		return
	var hm: float = float((cfg.get("flare", {}) as Dictionary).get("hit_m", 3.5))
	for i: int in range(_flares.size() - 1, -1, -1):
		var fl: Flare = (_flares[i] if is_instance_valid(_flares[i]) else null) as Flare
		if not is_instance_valid(fl):
			_flares.remove_at(i)
			continue
		fl.step(dt)
		if fl.spent:
			continue
		for v: Variant in demons:
			var d: Nachtmahr = (v if is_instance_valid(v) else null) as Nachtmahr
			if is_instance_valid(d) and d.is_alive() and not d.remote and d.global_position.distance_to(fl.global_position) <= hm:
				stats["hits"] = int(stats["hits"]) + 1
				fl.spent = true
				var m: Dm = _dm.get(d, null)
				d.take_hit(float(fl.cfg.get("dmg", 400.0)), player.player_id, &"flare")
				if d.is_alive() and m != null:
					if d == latched:
						latched = null
					stats["beaten"] = int(stats["beaten"]) + (1 if m.mode in [Dv.TELL, Dv.DIVE, Dv.LATCH, Dv.SILENCE] else 0)
					_away(d, m, true)
				break


## A flare: a burning mote with its own light (the only light at night, with the muzzle flashes).
class Flare extends Node3D:
	var vel: Vector3 = Vector3.ZERO
	var cfg: Dictionary = {}
	var life: float = 0.0
	var spent: bool = false
	var _light: OmniLight3D = null

	func _ready() -> void:
		life = float(cfg.get("life_s", 5.0))
		var m: MeshInstance3D = MeshInstance3D.new()
		var sm: SphereMesh = SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.24
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.25, 0.15)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.3, 0.2)
		mat.emission_energy_multiplier = 8.0
		sm.material = mat
		m.mesh = sm
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.45, 0.3)
		_light.light_energy = float(cfg.get("light_energy", 6.0))
		_light.omni_range = float(cfg.get("light_range", 45.0))
		_light.omni_attenuation = float(cfg.get("light_attn", 1.0))
		_light.shadow_enabled = false
		add_child(_light)

	func step(dt: float) -> void:
		life -= dt
		vel += Vector3.DOWN * float(cfg.get("g", 9.8)) * dt
		global_position += vel * dt
		if _light != null:
			_light.light_energy = float(cfg.get("light_energy", 6.0)) * clampf(life, 0.0, 1.0)
		if life <= 0.0:
			queue_free()


# ================================================================== presentation

func _sound_start() -> void:
	if not GLBus.weapon_fired.is_connected(_on_shot):
		GLBus.weapon_fired.connect(_on_shot)
	if player == null or not player.is_local or player.bot_driven:
		return
	var hc: Dictionary = cfg.get("horror", {})
	_wind = AudioDirector.make_loop_2d("jet_fall_wind", self, float(hc.get("wind_db", -9.0)))
	if _wind != null:
		_wind.play()
	_heart = AudioDirector.make_loop_2d("heartbeat", self, -80.0)
	if _heart != null:
		_heart.play()


func _on_open() -> void:
	AudioDirector.play_2d("jet_fall_open", 0.0, 0.04)
	_creak_t = 1.0


func _wingbeat() -> void:
	var a: float = rng.randf() * TAU
	AudioDirector.play_3d("jet_fall_wingbeat", pilot_pos() + Vector3(cos(a), rng.randf_range(-0.5, 0.3), sin(a)).normalized() * 35.0,
		float((cfg.get("horror", {}) as Dictionary).get("wingbeat_db", -4.0)), 0.1)


## The threat (the heartbeat, the breath, the cue at the screen's edge), the wind and its silence, the creaking lines,
## the cloud the pilot hangs in.
func _presentation(dt: float) -> void:
	var hc: Dictionary = cfg.get("horror", {})
	var want: float = 0.0
	var cd: Vector3 = Vector3.ZERO
	var ck: float = 0.0
	if stage == Stage.QUIET:
		want = 0.1 + 0.2 * clampf(stage_t / maxf(0.1, quiet_len), 0.0, 1.0)
	elif stage == Stage.HUNT:
		want = 0.3
	for v: Variant in demons:
		var m: Dm = _dm.get(v, null)
		if m == null or not is_instance_valid(v):
			continue
		if m.mode in [Dv.TELL, Dv.DIVE, Dv.SILENCE]:
			var rel: Vector3 = (v as Nachtmahr).global_position - eye_pos()
			var close: float = clampf(1.0 - rel.length() / 90.0, 0.0, 1.0)
			want = maxf(want, 0.55 + 0.4 * close)
			if m.mode != Dv.SILENCE and close >= ck:
				ck = maxf(0.25, close)
				cd = rel.normalized()
	if latched != null:
		want = 1.0
	threat = want + (threat - want) * exp(-3.0 * dt)
	cue_dir = cd
	cue_k = ck
	if _horror != null and is_instance_valid(_horror):
		_horror.set(&"fall_threat", threat)
	_silence_t = maxf(0.0, _silence_t - dt)
	if _wind != null:
		_wind.volume_db = float(hc.get("silence_db", -40.0)) if _silence_t > 0.0 else float(hc.get("wind_db", -9.0))
	if _heart != null:
		var hb: Array = hc.get("heartbeat_db", [-34.0, -6.0])
		_heart.volume_db = lerpf(float(hb[0]), float(hb[1]), threat) if stage != Stage.FREE else -80.0
	if stage != Stage.FREE and _silence_t <= 0.0 and player.is_local and not player.bot_driven:
		_creak_t -= dt
		if _creak_t <= 0.0:
			var ce: Array = hc.get("creak_every_s", [3.0, 7.0])
			_creak_t = rng.randf_range(float(ce[0]), float(ce[1]))
			AudioDirector.play_2d("jet_fall_creak", float(hc.get("creak_db", -10.0)), 0.1)
	_cloud_t -= dt
	if _cloud_t <= 0.0:
		_cloud_t = 0.25
		cloud = JetCamera.cloud_at(get_tree(), pilot_pos()) if is_inside_tree() else 0.0
		if not no_gun and not has_gun(player):
			# the gun ran dry on the way down: the seat pack's flare pistol
			no_gun = true
			flares_left = int((cfg.get("flare", {}) as Dictionary).get("rounds", 4))


## Are the edge cues on? The setting fall_cues, or (not set) the level's default.
func cues_on() -> bool:
	var v: Variant = GLSettings.values.get("fall_cues", null)
	if v is bool:
		return v
	return bool(JetAssist.pick(self, (cfg.get("cues", {}) as Dictionary).get("default", false), false))


## Co-op: the demons round this pilot, to every other machine (DemonMirror's channel).
func _net(dt: float) -> void:
	if hub == null or not is_instance_valid(hub) or Net.session == null or not (Net.is_client() or Net.is_host()):
		return
	_snap_t += dt
	if _snap_t < 1.0 / maxf(0.5, float(dc.get("snap_hz", 6.0))):
		return
	_snap_t = 0.0
	var snap: Array = DemonMirror.pack(demons)
	if not snap.is_empty():
		hub.send_demon_snap(snap)


# ================================================================== the landing

## The canopy touched down at `sink` m/s (Parachute): the landing's harm, a down that was waiting, the end.
func on_landed(sink: float) -> void:
	if _ended:
		return
	var cc: Dictionary = cfg.get("canopy", {})
	var frac: float = landing_frac(sink, chute.canopy if chute != null else 1.0, cc)
	stats["land_sink"] = sink
	stats["canopy_land"] = chute.canopy if chute != null else 1.0
	if player != null and is_instance_valid(player):
		if frac > 0.0:
			var before: float = player.hp
			hurt_pilot(frac * player.max_hp, Vector3.INF, false)
			stats["land_dmg"] = maxf(0.0, before - player.hp)
		stats["hp_land"] = player.hp
		_remove_intercept()
		if down_pending and not player.downed:
			stats["downed"] = true
			player.take_hit(player.hp + 1.0, self)
	_end(true)


## The share of max health a landing at `sink` m/s takes under a canopy at `canopy` (1 whole): land_frac_per_mps for
## each m/s over safe_sink, capped at land_cap_whole while the canopy is at least half there (a half canopy never
## kills from full health), else land_cap_torn.
static func landing_frac(sink: float, canopy: float, cc: Dictionary) -> float:
	var over: float = maxf(0.0, sink - float(cc.get("safe_sink", 5.0)))
	var cap: float = float(cc.get("land_cap_whole", 0.45)) if canopy >= 0.5 else float(cc.get("land_cap_torn", 0.8))
	return minf(over * float(cc.get("land_frac_per_mps", 0.06)), cap)


func _remove_intercept() -> void:
	if player != null and is_instance_valid(player) and _icept.is_valid():
		player.hit_interceptors.erase(_icept)


func _end(landed_ok: bool) -> void:
	if _ended:
		return
	_ended = true
	stage = Stage.DONE
	stats["length"] = t
	if player != null and is_instance_valid(player) and not landed_ok:
		stats["hp_land"] = player.hp
	_remove_intercept()
	if GLBus.weapon_fired.is_connected(_on_shot):
		GLBus.weapon_fired.disconnect(_on_shot)
	if _horror != null and is_instance_valid(_horror):
		_horror.set(&"fall_threat", 0.0)
	_release_demons()
	for fl: Variant in _flares:
		if is_instance_valid(fl):
			(fl as Node).queue_free()
	finished.emit(stats)
	# out of the canopy's tree before it goes: the HUD and the sounds with it
	queue_free()


## The demons left go back to their own brains (nothing to hunt: they climb away and go).
func _release_demons() -> void:
	for v: Variant in demons:
		if is_instance_valid(v):
			var d: Nachtmahr = v as Nachtmahr
			d.driver = null
			d.flight = null
			d.manual = false
			d.glow_mult = 1.0
			if d.is_alive() and hub != null and is_instance_valid(hub) and Net.session != null and (Net.is_client() or Net.is_host()):
				hub.send_demon_gone(String(d.name), false)
	demons.clear()


func _exit_tree() -> void:
	if not _ended:
		_release_demons()
		_remove_intercept()
		if GLBus.weapon_fired.is_connected(_on_shot):
			GLBus.weapon_fired.disconnect(_on_shot)
