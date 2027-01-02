class_name JetBailoutMod
extends Node
## UPDATE 27b (T-376): the eject's part of a flight (JetMods: data/gravelight/jet_bailout.json "jet_mod").
##   jet_start  the key strip's EJECT NOW row (JetKeyHints.add_row, T-374's, only when that class is in the build)
##   jet_step   HOLD [key] EJECT on the pilot's HUD while the jet is finished: the airframe under eject.warn_health
##              points, an engine out or burning, or the engines stopped; under eject.min_open_alt over the ground it
##              adds that the canopy will open late (the bail is never refused)
## and the hand-off when the pilot goes: JetFlight.bail calls on_bail, which makes the fall (FallDemons) under the
## canopy and gives it the jet's hunters.

var flight: Node = null
var hint_on: bool = false                 # the hint shows (tests)
var _label: Label = null
var _t: float = 0.0
var _ej: Dictionary = {}


func jet_start(f: Node) -> void:
	flight = f
	_ej = (GLData.table("jet_bailout") as Dictionary).get("eject", {})
	var kh: Script = _class_script(&"JetKeyHints")
	if kh != null:
		var me: JetBailoutMod = self
		kh.call(&"add_row", f, &"eject_now", &"jet_bail", "EJECT NOW", func() -> bool: return is_instance_valid(me) and me.should_eject())
	var hud: Variant = f.get(&"hud")
	if hud is CanvasLayer and is_instance_valid(hud):
		_label = Label.new()
		_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_label.position += Vector2(-450, 168)
		_label.size = Vector2(900, 50)
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.add_theme_font_override("font", MenuKit.type_font())
		_label.add_theme_font_size_override("font_size", maxi(28, MenuKit.text_floor))
		_label.add_theme_color_override("font_color", JetHud.RED)
		_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_label.add_theme_constant_override("outline_size", 6)
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(hud as CanvasLayer).add_child(_label)


static func _class_script(cls: StringName) -> Script:
	for c: Dictionary in ProjectSettings.get_global_class_list():
		if StringName(str(c.get("class", ""))) == cls:
			return load(str(c.get("path", ""))) as Script
	return null


## Is the jet finished (the time to go)?
func should_eject() -> bool:
	var f: JetFlight = (flight if is_instance_valid(flight) else null) as JetFlight
	if f == null or not is_instance_valid(f) or f.phase != JetFlight.Phase.AIR:
		return false
	return finished(f, _ej)


static func finished(f: JetFlight, ej: Dictionary) -> bool:
	if f.health <= float(ej.get("warn_health", 30.0)) or not f.s.engine:
		return true
	var d: JetDamage = f.damage
	if d != null:
		for i: int in 2:
			if d.engine_level(i) >= 2:
				return true
	return false


func jet_step(f: Node, _inp: Dictionary, delta: float) -> void:
	_t += delta
	var jf0: JetFlight = f as JetFlight
	if jf0 != null and jf0.phase == JetFlight.Phase.PILOTLESS and jf0.bailed:
		_dead_stick(jf0, delta)
		return
	hint_on = should_eject()
	if _label == null or not is_instance_valid(_label):
		return
	if not hint_on:
		_label.text = ""
		return
	var jf: JetFlight = f as JetFlight
	var s: String = str(_ej.get("hint", "HOLD [%s] EJECT")) % JetFlight.key(&"jet_bail", GLSettings.using_pad)
	if jf.agl < float(_ej.get("min_open_alt", 60.0)):
		s += "  (LOW: HARD LANDING)"
	_label.text = s
	_label.modulate.a = 0.55 + 0.45 * absf(sin(_t * 4.0))


## The empty jet after the bail goes down where the pilot can watch it: the engines cut and burning, the nose falling
## to eject.wreck_pitch_deg and the wing rolling to wreck_bank_deg at wreck_turn_dps (it hits the ground in the quiet
## from any height the fall starts at, and lights the cloud from below).
func _dead_stick(f: JetFlight, delta: float) -> void:
	f.s.eng_on = false
	f.s.throttle = 0.0
	f.s.assist = false
	if f.damage != null:
		f.damage.burning = [true, true]
	var fwd: Vector3 = f.s.fwd()
	var flat: Vector3 = Vector3(fwd.x, 0.0, fwd.z)
	flat = flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD
	var pitch: float = -deg_to_rad(float(_ej.get("wreck_pitch_deg", 50.0)))
	var want_fwd: Vector3 = (flat * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
	var right: Vector3 = want_fwd.cross(Vector3.UP).normalized()
	var want_up: Vector3 = right.cross(want_fwd).normalized().rotated(want_fwd, deg_to_rad(float(_ej.get("wreck_bank_deg", 40.0))))
	var want: Basis = Basis.looking_at(want_fwd, want_up)
	var q0: Quaternion = f.s.basis.get_rotation_quaternion()
	var q1: Quaternion = want.get_rotation_quaternion()
	var ang: float = q0.angle_to(q1)
	if ang > 0.0001:
		var k: float = minf(1.0, deg_to_rad(float(_ej.get("wreck_turn_dps", 25.0))) * delta / ang)
		f.s.basis = Basis(q0.slerp(q1, k))
	# (a dead airframe: no rates of its own, the path along the nose, gaining speed in the dive)
	f.s.p = 0.0
	f.s.q = 0.0
	f.s.r = 0.0
	f.s.vel = f.s.fwd() * maxf(f.s.vel.length(), float(_ej.get("wreck_min_mps", 60.0)))


func jet_end(_f: Node, _landed: bool) -> void:
	if _label != null and is_instance_valid(_label):
		_label.queue_free()
	_label = null


## JetFlight.bail: the pilot is under `chute`; the fall begins (the jet's live demons go with it).
static func on_bail(f: Node, chute: Parachute) -> FallDemons:
	if chute == null or not is_instance_valid(chute) or chute.player == null:
		return null
	return FallDemons.begin(chute, chute.player, f)
