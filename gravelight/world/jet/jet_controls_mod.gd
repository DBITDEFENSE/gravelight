class_name JetControlsMod
extends Node
## UPDATE 27b (T-374): the Ho 229's controls, the flight module of jet_controls.json (JetMods). The owner: "its not
## clear how to drop bombs or change view. key board controls feel slightly off and have a setting for ground
## avoidence system." Three parts (numbers: data/gravelight/jet_controls.json; the note: docs/u27b/t374_controls.md):
##
##   the keys on the screen  JetKeyHints, the strip of `[key] what` rows on the HUD (setting jet_key_hints: always /
##                           first / off); the toast when the view changes ("VIEW: COCKPIT") or a bomb is asked for
##                           with none left; the bomb row's pulse the first time the dead are under the nose
##   the keyboard            JetFlight._read_input hands the move keys here (keys(): the W/S swap of the setting
##                           jet_keys_w_climbs, then a straight ramp in and out, exact at any frame rate); on Easy
##                           (JetAssist.easy_aim's key path: easy_keys / easy_key_aim) and Assisted (aim_keys) a key
##                           steers by putting the aim off the nose, so the instructor turns at a steady rate and a
##                           turn the keys made is kept: let go, the aim follows the nose until the wings are level,
##                           then the course is held. Q / E on Assisted slip the nose without the instructor banking
##                           against it (yaw_keys). Direct: the ramps only (the keys are the stick; let go, the bank
##                           is held).
##   ground avoidance        JetGcas (setting jet_ground_avoid: level / auto / warn / off), ticked at the end of this
##                           mod's jet_input (it runs after the assist and the landing help: it has the last word);
##                           with warn or off the instructor's old floor (instructor_floor) is off too; the PULL UP
##                           tone.
## Others ask JetControlsMod.gcas_of(flight) (null when this section is not in) and never fight it.

const FLOOR_OFF: float = -1.0e6         # the instructor's floor_m with ground avoidance on warn / off: never reached

var flight: JetFlight = null
var tc: Dictionary = {}                  # jet_controls.json
var kc: Dictionary = {}                  # ... keys
var gcas: JetGcas = null
var hints: JetKeyHints = null
var kv: Vector2 = Vector2.ZERO           # the move keys after the swap and the ramps (x right, y the climb way)
var kyaw: float = 0.0                    # the rudder keys after the ramps
var keyed: bool = false                  # the keyboard's path ran this tick (reset in jet_step)
var steering: bool = false               # a move key is held, or still ramping out
var settle_t: float = 0.0                # after a key turn: the wings are brought level, the aim's heading held
var level_pitch := false
var settle_yaw: float = 0.0              # ... this heading (the nose's at the release, led by the turn it still has)
var turn_yaw: float = 0.0                # while A / D steer: the aim's heading, moving at the key's turn rate
var turning: bool = false
var bank_hold: float = INF               # Direct with the stability assist: the bank the keys left it at (INF: none)
var bombs_in: int = 0                    # bombs aboard when the tick's input was read
var pulsed: bool = false                 # the bomb row has pulsed this flight
var _look_t: float = 0.0
var _tone: AudioStreamPlayer = null
var _floor_off: bool = false


## The flight's controls module (null: T-374 is not in, or the flight has no mods).
static func of(f: Node) -> JetControlsMod:
	# (asked every tick by JetFlight._warnings: a walk over the flight's own list, no copy, unlike JetMods.find)
	if f == null or not is_instance_valid(f):
		return null
	var v: Variant = f.get(&"mods")
	if v is Array:
		for m: Variant in (v as Array):
			if m is JetControlsMod and is_instance_valid(m):
				return m as JetControlsMod
	return null


## The contract's question: the flight's ground avoidance (null when T-374 is not in).
static func gcas_of(f: Node) -> JetGcas:
	var m: JetControlsMod = of(f)
	return m.gcas if m != null else null


static func table() -> Dictionary:
	return GLData.table("jet_controls")


## A setting of this section: GLSettings.values, else the table's default.
static func setting(key: String) -> Variant:
	return GLSettings.values.get(key, (table().get("settings", {}) as Dictionary).get(key, null))


static func w_climbs() -> bool:
	return bool(setting("jet_keys_w_climbs"))


# ================================================================== the hooks

func jet_start(f: JetFlight) -> void:
	flight = f
	tc = table()
	kc = tc.get("keys", {})
	gcas = JetGcas.new(tc.get("gcas", {}))
	gcas.mode = JetGcas.mode_for(f)
	bombs_in = f.bombs
	if f.hud != null:
		hints = JetKeyHints.new()
		hints.flight = f
		hints.hc = tc.get("hints", {})
		hints.shown = strip_shown(f)
		f.hud.add_child(hints)
		_plain_rows(f)
		var gc: Dictionary = tc.get("gcas", {})
		var snd: String = str(gc.get("tone_sound", "jet_lock_tone"))
		if AudioDirector.has_sound(snd):
			_tone = AudioDirector.make_loop_2d(snd, self, float(gc.get("tone_db", -6.0)))
			if _tone != null:
				_tone.pitch_scale = float(gc.get("tone_pitch", 0.55))


func jet_input(f: JetFlight, inp: Dictionary, delta: float) -> void:
	flight = f
	bombs_in = f.bombs
	if keyed and f.phase == JetFlight.Phase.AIR and not (f.input_override is Dictionary) and not bool(inp.get("autoland", false)):
		_key_roll(f, inp)   # (not while the auto-land flies: the stick is its own)
	if gcas == null:
		return
	gcas.tick(f, inp, delta)
	_floor(f)


func jet_step(f: JetFlight, inp: Dictionary, delta: float) -> void:
	keyed = false
	if hints != null and is_instance_valid(hints):
		if bool(inp.get("camera", false)) and f.cam != null and is_instance_valid(f.cam):
			hints.toast("VIEW: COCKPIT" if f.cam.cockpit else "VIEW: CHASE")
		if bool(inp.get("bomb", false)) and f.phase == JetFlight.Phase.AIR and bombs_in <= 0:
			hints.toast("NO BOMBS LEFT")
		_look_t -= delta
		if not pulsed and _look_t <= 0.0:
			_look_t = float(hints.hc.get("refresh_s", 0.25))
			if under_nose(f):
				pulsed = true
				hints.pulse()
	if _tone != null:
		var on: bool = gcas != null and (gcas.warning or gcas.acting)
		if on and not _tone.playing:
			_tone.play()
		elif not on and _tone.playing:
			_tone.stop()


func jet_end(_f: JetFlight, _landed: bool) -> void:
	if _tone != null:
		_tone.stop()


# ================================================================== the keys on the screen

## The setting jet_key_hints for this flight: always; first (the first first_flights flights on this profile: counted
## here); off.
static func strip_shown(f: JetFlight) -> bool:
	var v: String = str(setting("jet_key_hints"))
	if v == "off":
		return false
	if v != "first":
		return true
	if not (ProfileSave.profile.get("hints_seen", null) is Dictionary):
		ProfileSave.profile["hints_seen"] = {}
	var seen: Dictionary = ProfileSave.profile["hints_seen"]
	var n: int = int(seen.get("jet_key_strip", 0))
	var lim: int = int((table().get("hints", {}) as Dictionary).get("first_flights", 3))
	if n < lim:
		seen["jet_key_strip"] = n + 1
		ProfileSave.save_profile()
	return n < lim


## T-374's plain rows (the brief's order); other sections add theirs with JetKeyHints.add_row.
func _plain_rows(f: JetFlight) -> void:
	var air: Callable = func() -> bool: return f.phase == JetFlight.Phase.AIR
	var w: Object = JetMods.find(f, &"JetWeapons")
	hints.set_row(&"bomb", &"jet_bomb", "drop bomb", func() -> bool: return f.phase == JetFlight.Phase.AIR and f.bombs > 0,
		func() -> String: return "drop bomb (%d)" % f.bombs)
	if w != null:
		hints.set_row(&"bomb_view", &"jet_bomb_view", "bomb sight", func() -> bool: return f.phase == JetFlight.Phase.AIR and f.bombs > 0)
	hints.set_row(&"view", &"jet_camera", "change view", Callable())
	if w != null:
		hints.set_row(&"missile", &"jet_missile", "fire missile", func() -> bool: return f.phase == JetFlight.Phase.AIR and _shots(w) > 0,
			func() -> String: return ("fire Hagel salvo (%d)" if int(w.get(&"mode")) == JetWeapons.Mode.ROCKET else "fire Irrlicht (%d)") % _shots(w))
		hints.set_row(&"weapon_mode", &"jet_weapon_mode", "missile / rockets", air)
		var foes: Callable = func() -> bool: return f.phase == JetFlight.Phase.AIR and _hostiles(w)
		hints.set_row(&"target_next", &"jet_target_next", "next target", foes)
		hints.set_row(&"target_nearest", &"jet_target_nearest", "target nearest the reticle", foes)
	var lm: Object = JetMods.find(f, &"JetLandingMod")
	if lm != null:
		hints.set_row(&"autoland", &"jet_autoland", "auto-land", func() -> bool:
			return f.phase == JetFlight.Phase.AIR and (lm.get(&"_levels") as Array).has(String(JetAssist.of(f))))
	hints.set_row(&"assist", &"jet_assist_cycle", "assist level", Callable(),
		func() -> String: return "assist: %s" % str(JetAssist.LABELS.get(JetAssist.of(f), "")).to_lower())
	hints.set_row(&"airbrake", &"jet_airbrake", "airbrake (hold)", Callable())
	hints.set_row(&"eject", &"jet_bail", "hold: eject", func() -> bool:
		return f.phase == JetFlight.Phase.AIR or (f.phase == JetFlight.Phase.ROLL and f.s.speed < 3.0),
		func() -> String: return "hold: eject" if f.phase == JetFlight.Phase.AIR else "climb out")
	hints.set_row(&"bot", &"bot_mode", "bot mode", Callable())


## Any hostile among the weapons module's targets (the target rows dim without one; asked at the strip's refresh_s).
static func _hostiles(w: Object) -> bool:
	for n: Variant in (w.call(&"targets") as Array):
		if is_instance_valid(n) and bool(JetTargets.info(n).get("hostile", false)):
			return true
	return false


static func _shots(w: Object) -> int:
	return int(w.get(&"rockets")) if int(w.get(&"mode")) == JetWeapons.Mode.ROCKET else int(w.get(&"missiles"))


## Bombs aboard and the dead within under_nose_m of where a bomb would land now (checked every refresh_s).
static func under_nose(f: JetFlight) -> bool:
	if f.phase != JetFlight.Phase.AIR or f.bombs <= 0:
		return false
	# (T-373: the sight's own point, carried every tick, at most a tick old: bomb_point() after the jet's move asked
	# for a full prediction every refresh_s, on top of the sight's own)
	var w: JetWeapons = JetMods.find(f, &"JetWeapons") as JetWeapons
	var bp: Vector3 = w.sight.impact if w != null and w.sight != null else f.bomb_point()
	if not bp.is_finite():
		return false
	var r: float = float((table().get("hints", {}) as Dictionary).get("under_nose_m", 70.0))
	for zv: Variant in f._zombies():
		var z: Node3D = (zv if is_instance_valid(zv) else null) as Node3D
		if z != null and is_instance_valid(z) and Vector2(z.global_position.x - bp.x, z.global_position.z - bp.z).length() <= r:
			return true
	return false


# ================================================================== the keyboard

## One axis of the keys ramped toward `target` for `dt`: away from nothing at 1 / in_s a second, back toward it (or
## through it to the other side) at 1 / out_s; straight lines, so the value at a time is the same at any frame rate.
static func ramp(v: float, target: float, in_s: float, out_s: float, dt: float) -> float:
	var rin: float = 1.0 / maxf(0.001, in_s)
	var rout: float = 1.0 / maxf(0.001, out_s)
	if v == 0.0 or signf(target) == signf(v):
		if absf(target) > absf(v):
			return move_toward(v, target, rin * dt)
		return move_toward(v, target, rout * dt)
	var t0: float = absf(v) / rout          # (the other way: to nothing first, the rest of the tick away from it)
	if dt <= t0:
		return move_toward(v, 0.0, rout * dt)
	return move_toward(0.0, target, rin * (dt - t0))


## JetFlight._read_input, keys only: the move vector (x right, y back) after the W/S swap and the ramps.
static func keys(f: JetFlight, raw: Vector2, delta: float) -> Vector2:
	var r: Vector2 = raw
	if w_climbs():
		r.y = -r.y
	var m: JetControlsMod = of(f)
	return m._keys(f, r, delta) if m != null else r


func _keys(f: JetFlight, r: Vector2, delta: float) -> Vector2:
	keyed = true
	var ti: float = float(JetAssist.f(f, kc, "ramp_in_s", 0.2))
	var to: float = float(JetAssist.f(f, kc, "ramp_out_s", 0.12))
	kv = Vector2(ramp(kv.x, r.x, ti, to, delta), ramp(kv.y, r.y, ti, to, delta))
	var was: bool = steering
	steering = absf(kv.x) > 0.0001 or absf(kv.y) > 0.0001
	if was and not steering:
		# let go: the wings come level (_key_roll) and the course is the nose's now, led by the turn it still has
		# (settle_lead_s of it: the nose runs on a little while the wings come level)
		settle_t = float(kc.get("settle_max_s", 2.5))
		var v: float = maxf(20.0, f.s.vel.length())
		var w: float = -f.fm.g * tan(clampf(JetRules.bank_angle(f.s.basis), -1.3, 1.3)) / v
		settle_yaw = JetInstructor.angles_of(JetAssist.flat(f.s.fwd())).x + w * float(kc.get("settle_lead_s", 0.2))
	elif steering:
		settle_t = 0.0
	else:
		_settle_tick(f, delta)
	if absf(kv.x) < 0.0001:
		turning = false
	return kv


## The aim's heading while A / D steer (`x` the ramped key): it moves at the turn rate of a co-ordinated turn at
## key_bank_deg for this speed, never more than turn_lead_deg round from the nose (so the instructor flies a steady
## turn at about that bank, and never more than a set pull).
func _turn_yaw(f: JetFlight, x: float, delta: float) -> float:
	var nose: float = JetInstructor.angles_of(JetAssist.flat(f.s.fwd())).x
	if not turning:
		turn_yaw = nose
		turning = true
	var v: float = maxf(20.0, f.s.vel.length())
	var rate: float = f.fm.g * tan(deg_to_rad(float(JetAssist.f(f, kc, "key_bank_deg", 55.0)))) / v
	var lead: float = deg_to_rad(float(JetAssist.f(f, kc, "turn_lead_deg", 15.0)))
	var off: float = clampf(wrapf(turn_yaw - x * rate * delta - nose, -PI, PI), -lead, lead)
	# (never less than lead_start_deg x the key's share round from the nose: the bank starts at once)
	var start: float = -x * deg_to_rad(float(JetAssist.f(f, kc, "lead_start_deg", 8.0)))
	off = minf(off, start) if x > 0.0 else maxf(off, start)
	turn_yaw = nose + off
	return turn_yaw


## After the release: the settle ends once the wings are within settle_bank_deg of level (or settle_max_s is up).
func _settle_tick(f: JetFlight, delta: float) -> void:
	if settle_t <= 0.0:
		return
	settle_t -= delta
	if absf(JetRules.bank_angle(f.s.basis)) < deg_to_rad(float(kc.get("settle_bank_deg", 4.0))) 			and absf(f.s.p) < deg_to_rad(float(kc.get("settle_rate_dps", 8.0))):
		settle_t = 0.0


## JetAssist.easy_aim's key path: does the keyboard steer Easy this tick (a key held or ramping out, or the settle)?
static func easy_keys(f: JetFlight) -> bool:
	var m: JetControlsMod = of(f)
	return m != null and m.keyed and (m.steering or m.settle_t > 0.0)


## Easy's aim from the keys (`stick` = the ramped keys): A / D put it turn_lead_deg round from the nose (the ramped
## share), W / S point it pitch_deg up / down; with neither, the aim's heading is the nose's (the settle) and its pitch
## is left to the height hold.
static func easy_key_aim(f: JetFlight, aim: Vector3, stick: Vector2, lim: float, delta: float) -> Vector3:
	var m: JetControlsMod = of(f)
	var a: Vector2 = JetInstructor.angles_of(aim)
	var yaw: float = JetInstructor.angles_of(JetAssist.flat(f.s.fwd())).x
	if absf(stick.x) > 0.0001:
		yaw = m._turn_yaw(f, stick.x, delta)
	elif not m.steering:
		yaw = m.settle_yaw
	var pitch: float = a.y
	if absf(stick.y) > 0.0001:
		pitch = clampf(stick.y * deg_to_rad(float(JetAssist.f(f, m.kc, "pitch_deg", 15.0))), -lim, lim)
	return JetInstructor.dir_of(yaw, pitch)


## Easy, the release of W / S: the height to hold, where the climb or the dive it has now can be levelled out at
## level_off_g (no wobble back), never nearer than hold_lead_s of it.
static func key_hold_h(f: JetFlight) -> float:
	var m: JetControlsMod = of(f)
	var vy: float = f.s.vel.y
	var k: float = float(m.kc.get("level_off_g", 0.8)) if m != null else 0.8
	var lead: float = f.easy.n("hold_lead_s", 1.0) if f.easy != null else 1.0
	var d: float = vy * absf(vy) / (2.0 * f.fm.g * maxf(0.1, k))
	return f.s.pos.y + (d if absf(d) > absf(vy * lead) else vy * lead)


## JetFlight._read_input, mouse-aim (Assisted) with the keyboard: while a move key steers, the aim is put off the nose
## (A / D turn_lead_deg round, W / S pitch_lead_deg up / down, the ramped share), so the instructor flies a steady
## turn and the turn is kept; after the release the aim's heading follows the nose until the wings are level; a rudder
## key held keeps the aim's heading on the nose (the instructor does not bank against the slip). False when this
## section is not in (the flight adds the keys to the stick as UPDATE 23 did).
static func aim_keys(f: JetFlight, mv: Vector2, delta: float) -> bool:
	var m: JetControlsMod = of(f)
	if m == null:
		return false
	var nose: Vector2 = JetInstructor.angles_of(f.s.fwd())
	var a: Vector2 = JetInstructor.angles_of(f.aim_dir)
	var lim: float = deg_to_rad(float(f._ic.get("aim_pitch_limit_deg", 80.0)))
	var nose_flat: float = JetInstructor.angles_of(JetAssist.flat(f.s.fwd())).x
	if m.steering:
		var pitch: float = a.y
		if absf(mv.y) > 0.0001:
			m.level_pitch = true
			pitch = clampf(nose.y + mv.y * deg_to_rad(float(JetAssist.f(f, m.kc, "pitch_lead_deg", 12.0))), -lim, lim)
		var yaw: float = m._turn_yaw(f, mv.x, delta) if absf(mv.x) > 0.0001 else nose_flat
		f.aim_dir = JetInstructor.dir_of(yaw, pitch)
	elif m.settle_t > 0.0:
		f.aim_dir = JetInstructor.dir_of(m.settle_yaw, a.y)
	elif absf(m.kyaw) > 0.0001 and bool(m.kc.get("yaw_aim", true)):
		f.aim_dir = JetInstructor.dir_of(nose_flat, a.y)
	# A released pitch key should not leave a dive or climb latched.
	if m.level_pitch and absf(mv.y) < 0.0001 and f.phase == JetFlight.Phase.AIR:
		var aim := JetInstructor.angles_of(f.aim_dir)
		aim.y = move_toward(aim.y, 0.0, deg_to_rad(32.0) * delta)
		f.aim_dir = JetInstructor.dir_of(aim.x, aim.y)
		m.level_pitch = not is_zero_approx(aim.y)
	return true


## JetFlight._read_input, the rudder keys (every level but Easy): ramped on the keyboard; with mouse-aim the key
## alone while it is held (the instructor's slip damper would cancel it).
static func yaw_keys(f: JetFlight, inp_yaw: float, raw: float, pad: bool, delta: float) -> float:
	var m: JetControlsMod = of(f)
	if pad or m == null:
		return clampf(inp_yaw + raw, -1.0, 1.0)
	m.kyaw = ramp(m.kyaw, raw, float(JetAssist.f(f, m.kc, "ramp_in_s", 0.2)), float(JetAssist.f(f, m.kc, "ramp_out_s", 0.12)), delta)
	if absf(m.kyaw) > 0.0001 and f.instructor_on:
		return clampf(m.kyaw, -1.0, 1.0)
	return clampf(inp_yaw + m.kyaw, -1.0, 1.0)


## After the instructor wrote the stick (jet_input, the keyboard's ticks in the air): on Easy and Assisted, in the
## settle after a key turn and while a rudder key slips the nose, the wings are brought level by the instructor's own
## roll law (its turn law would bank against the turn still running, or against the slip: the overshoot past level);
## on Direct with the stability assist, the keys let go leave the bank where it was (bank_hold), against the spiral.
func _key_roll(f: JetFlight, inp: Dictionary) -> void:
	var s: JetRules.State = f.s
	var bank: float = JetRules.bank_angle(s.basis)
	var p_max: float = maxf(0.05, FlightModel.roll_rate_max(maxf(1.0, s.vel.length()), f.fm))
	var rg: float = float(f._ic.get("roll_gain", 4.0))
	var rd: float = float(f._ic.get("roll_damp", 0.25))
	if f.control_mode == "mouse_aim" and not f.direct_manual:
		if f.assist_level == &"direct":
			# A fresh mouse input takes priority over the keyboard's settle timer.
			bank_hold = INF
			return
		if not steering and (settle_t > 0.0 or absf(kyaw) > 0.0001):
			# (damped harder than the instructor's turn law: the wings come level without rolling past)
			inp["roll"] = clampf((rg * -bank - float(kc.get("settle_roll_damp", 0.8)) * s.p) / p_max, -1.0, 1.0)
			if settle_t > 0.0 and absf(kyaw) < 0.0001:
				# the rudders only against the slip (the instructor's would push the nose on toward the old aim)
				var v: float = maxf(1.0, s.vel.length())
				var slip: float = asin(clampf((s.basis.orthonormalized().inverse() * s.vel).x / v, -1.0, 1.0))
				inp["yaw"] = clampf(float(f._ic.get("slip_gain", 1.2)) * slip / deg_to_rad(maxf(1.0, f.fm.rudder_slip)), -1.0, 1.0)
		bank_hold = INF
		return
	if not s.assist or absf(kv.x) > 0.0001 or absf(float(inp.get("roll", 0.0))) > 0.02:
		bank_hold = INF
		return
	if absf(bank) < deg_to_rad(float(f._ic.get("level_deg", 20.0))):
		bank_hold = INF   # (small banks: UPDATE 23's level assist brings them level)
		return
	if bank_hold == INF:
		if absf(s.p) > deg_to_rad(float(kc.get("bank_hold_rate_dps", 3.0))):
			return   # (the roll is still dying away: the bank it stops at is the one held)
		bank_hold = bank
	inp["roll"] = clampf((rg * wrapf(bank_hold - bank, -PI, PI) - rd * s.p) / p_max * float(kc.get("bank_hold_k", 0.5)), -1.0, 1.0)


# ================================================================== ground avoidance

## With ground avoidance on warn or off, the instructor's floor (UPDATE 23's lift of the aim off the ground) is off
## too; back on auto, the level's own floor again. (The cockpit key's level change brings a fresh instructor table:
## checked every tick.)
func _floor(f: JetFlight) -> void:
	var off: bool = gcas.mode != JetGcas.AUTO
	var cur: float = float(f._ic.get("floor_m", 25.0))
	if off and cur != FLOOR_OFF:
		f._ic["floor_m"] = FLOOR_OFF
	elif not off and cur == FLOOR_OFF:
		f._ic["floor_m"] = float(JetAssist.instructor_for(JetAssist.of(f)).get("floor_m", 25.0))
	_floor_off = off
