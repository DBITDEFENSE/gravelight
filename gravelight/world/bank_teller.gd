class_name BankTeller
extends CinemaPerson
## T-586 (the owner: "I want the bank teller to look more detailed ... He can have a pack-a-punch revolver in which
## he will shoot zombies behind you while you're depositing money. Make him a little bit more badass"): the teller
## of a bank branch. The clerk who cowered behind the counter (T-136) stands at his window now, facing it, a fist
## on his hip and his right hand on the counter, in a gun belt and a cross strap with cartridges in their loops and a green eyeshade, the house revolver
## in its Crucible form lying on the counter by his hand (bank.json "guard"). BankBranch tells him where the trouble
## is (`aim_at`), when he fires (`fire`) and when the cylinder is empty (`reloading`); he takes the revolver up,
## turns to it as far as the window lets him, and lays it down again once `stand_down` is called. Presentation
## only, like every PatronBody: no collider, no hitboxes, nothing a bot or the dead act on.

const HANDS: Array = [Vector3(-0.17, 0.08, -0.03), Vector3(0.22, -0.18, -0.03)]   # chest-local wrists: the left fist on his hip; the right arm down (it rests by the revolver once one is laid: REST_)
const REST_BACK: float = 0.2    # his right hand on the counter: the wrist this far his side of the revolver
const REST_UP: float = 0.07     # and this far over the top (the fingers come down onto it)
const AIM_HAND: Vector3 = Vector3(0.13, 0.42, -0.52)      # the right hand out along the barrel
const OFF_HAND: Vector3 = Vector3(-0.17, 0.08, -0.03)     # the left hand stays on his hip while the revolver is up
const LOAD_HANDS: Array = [Vector3(-0.03, 0.17, -0.3), Vector3(0.07, 0.19, -0.3)]
const DRAW_RATE: float = 5.0    # 1/s: out of the holster in a fifth of a second
const TURN_RATE: float = 7.0    # 1/s
const LEATHER: Color = Color(0.17, 0.1, 0.06)
const BRASS: Color = Color(0.74, 0.57, 0.24)
const SHADE: Color = Color(0.1, 0.36, 0.2)

var guard: Dictionary = {}
var front_yaw: float = 0.0        # rotation.y (in the branch's frame) that faces the customers
var drawn: bool = false
var reloading: bool = false
var shots: int = 0
var gun: Node3D = null            # the revolver in the hand
var gun_rest: Node3D = null       # the same one lying on the counter
var _aim: Vector3 = Vector3.ZERO
var _has_aim: bool = false
var _draw_k: float = 0.0
var _load_k: float = 0.0
var _recoil: float = 0.0
var _pick: Vector3 = Vector3.INF  # where the revolver lies (world): the hand goes there first


## Builds him from the people.json person `person_id`, facing `yaw`, armed as bank.json "guard" says.
func build(person_id: String, yaw: float, guard_cfg: Dictionary) -> void:
	guard = guard_cfg
	front_yaw = yaw
	rotation.y = yaw
	setup_look(person_id, {"person": person_id}, "stand")
	hand_l = HANDS[0]
	hand_r = HANDS[1]
	_gear()
	reset_motion()


## Lays the revolver on the counter: `at` in the frame of `on` (the branch), `yaw` the way its barrel points.
func lay_gun(on: Node3D, at: Vector3, yaw: float) -> void:
	gun_rest = WeaponModels.build(StringName(str(guard.get("weapon", "webley"))), bool(guard.get("upgraded", true)), &"", {}, true)
	if gun_rest == null:
		return
	gun_rest.name = "RevolverOnCounter"
	on.add_child(gun_rest)
	gun_rest.transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, PI * 0.5), at)
	_no_shadow(gun_rest)
	_pick = on.global_transform * at


func aim_at(point: Vector3) -> void:
	_aim = point
	_has_aim = true
	drawn = true


func stand_down() -> void:
	drawn = false
	reloading = false
	_has_aim = false


## Where the shot leaves the barrel.
func muzzle() -> Vector3:
	if gun != null and gun.visible:
		return gun.global_transform * Vector3(0.0, 0.035, -0.2)
	return global_transform * Vector3(0.15, 1.42, -0.55)


## One shot at `to`, shown and heard (every peer; the branch does the damage on the host).
func fire(to: Vector3) -> void:
	shots += 1
	_recoil = 1.0
	_jolt = 0.2
	var from: Vector3 = muzzle()
	var dir: Vector3 = to - from
	if dir.length() < 0.05 or not is_inside_tree():
		return
	var wid: StringName = StringName(str(guard.get("weapon", "webley")))
	var up: bool = bool(guard.get("upgraded", true))
	Effects.muzzle_flash(from, dir.normalized(), wid, up, 1.0, true)
	Effects.tracer(from, to, up, &"pistol")
	var key: String = "fire_" + String(wid)
	AudioDirector.play_3d(key if AudioDirector.has_sound(key) else "gun_pistol", from, -1.0, 0.06)


## The junior clerk's wide eyes are gone: his brows are down, the revolver up or not.
func _face_state() -> StringName:
	return &"determined"


static func _no_shadow(n: Node) -> void:
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _brass(bone: String, pos: Vector3, scl: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
	_piece(bone, Props.unit_cyl(), pos, scl, BRASS, rot, 0.3).material_override = CinemaSet.flat(BRASS, 0.3, 0.0, 0.85)


## The belt, its cartridges, the holster, the cross strap and the eyeshade on the rig's bones, and the revolver
## for his hand (lay_gun adds the one on the counter: one of the two shows).
func _gear() -> void:
	var wid: StringName = StringName(str(guard.get("weapon", "webley")))
	var up: bool = bool(guard.get("upgraded", true))
	gun = WeaponModels.build(wid, up, &"", {}, true)
	if gun != null:
		gun.name = "Revolver"
		add_child(gun)
		gun.visible = false
		_no_shadow(gun)
	if person == null:
		return
	var cy: CylinderMesh = Props.unit_cyl()
	var bx: BoxMesh = Props.unit_box()
	# the gun belt, its buckle, a row of rounds on its left front
	_piece("Hips", cy, Vector3(0, 0.05, 0.0), Vector3(0.385, 0.055, 0.255), LEATHER, Vector3.ZERO, 0.6)
	_piece("Hips", bx, Vector3(0, 0.05, -0.13), Vector3(0.052, 0.046, 0.012), BRASS, Vector3.ZERO, 0.35).material_override = CinemaSet.flat(BRASS, 0.35, 0.0, 0.8)
	for i: int in 7:
		var a: float = deg_to_rad(22.0 + 9.0 * float(i))
		_brass("Hips", Vector3(-0.1925 * sin(a), 0.05, -0.1275 * cos(a)), Vector3(0.012, 0.036, 0.012))
	# the holster on the right hip and its strap (empty: the revolver lies on the counter)
	_piece("Hips", bx, Vector3(0.205, -0.07, 0.015), Vector3(0.05, 0.19, 0.1), LEATHER, Vector3(0.14, 0, 0), 0.6)
	_piece("Hips", bx, Vector3(0.212, 0.02, 0.0), Vector3(0.052, 0.03, 0.11), LEATHER.lightened(0.08), Vector3(0.14, 0, 0), 0.6)
	# the cross strap from the left shoulder to the right hip, six rounds in its loops
	var lean: float = deg_to_rad(33.0)
	_piece("Chest", bx, Vector3(0.0, 0.07, -0.128), Vector3(0.042, 0.56, 0.012), LEATHER, Vector3(0, 0, lean), 0.6)
	for j: int in 6:
		var t: float = -0.1 + 0.042 * float(j)
		_brass("Chest", Vector3(-t * sin(lean), 0.07 + t * cos(lean), -0.138), Vector3(0.012, 0.038, 0.012), Vector3(0, 0, lean + PI * 0.5))
	# the eyeshade: a band round the head, the green peak over the eyes
	_piece("Head", cy, Vector3(0, 0.17, 0.004), Vector3(0.203, 0.013, 0.226), Color(0.09, 0.07, 0.05), Vector3.ZERO, 0.7)
	var peak: StandardMaterial3D = CinemaSet.flat(SHADE, 0.25)
	peak.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	peak.albedo_color.a = 0.85
	peak.cull_mode = BaseMaterial3D.CULL_DISABLED
	_piece("Head", cy, Vector3(0, 0.156, -0.11), Vector3(0.215, 0.006, 0.19), SHADE, Vector3(0.34, 0, 0), 0.25).material_override = peak


func _pose_body(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.2)
	_draw_k = move_toward(_draw_k, 1.0 if drawn else 0.0, dt * DRAW_RATE)
	_load_k = move_toward(_load_k, 1.0 if drawn and reloading else 0.0, dt * 4.0)
	_recoil = move_toward(_recoil, 0.0, dt * 7.0)
	if life != null:   # he neither throws his hands up nor backs off (NpcLife eases both in: a frame's worth at most)
		life.hands_up = 0.0
		life.startle = 0.0
		life.back = Vector3.ZERO
	# the body turns to what he aims at, as far as the window lets him
	var want: float = front_yaw
	var parent: Node3D = get_parent_node_3d()
	if drawn and _has_aim and parent != null:
		var loc: Vector3 = parent.to_local(_aim) - position
		if Vector2(loc.x, loc.z).length() > 0.3:
			var lim: float = deg_to_rad(float(guard.get("turn_deg", 75.0)))
			want = front_yaw + clampf(wrapf(atan2(-loc.x, -loc.z) - front_yaw, -PI, PI), -lim, lim)
	rotation.y = lerp_angle(rotation.y, want, clampf(dt * TURN_RATE, 0.0, 1.0))
	# the hands: the left on his hip; the right resting on the counter by the revolver's butt, onto it, then out
	# along the barrel
	var inv: Transform3D = _chest.global_transform.affine_inverse()
	var rest_l: Vector3 = HANDS[0]
	var rest_r: Vector3 = HANDS[1]
	if _pick != Vector3.INF:
		var back: Vector3 = global_position - _pick
		back.y = 0.0
		rest_r = inv * (_pick + back.normalized() * REST_BACK + Vector3.UP * REST_UP)
	if _pick != Vector3.INF and _draw_k > 0.0 and _draw_k < 0.4:
		rest_r = rest_r.lerp(inv * _pick, sin(PI * _draw_k / 0.4))
	var aim_h: Vector3 = AIM_HAND
	if _has_aim:
		var at: Vector3 = inv * _aim
		aim_h.y += clampf((at.y - AIM_HAND.y) / maxf(0.6, Vector2(at.x, at.z).length()), -0.6, 0.6) * 0.5
	aim_h += Vector3(0.0, 0.06, 0.05) * _recoil
	var k: float = _draw_k * _draw_k * (3.0 - 2.0 * _draw_k)
	hand_l = rest_l.lerp(OFF_HAND, k).lerp(LOAD_HANDS[0], _load_k)
	hand_r = rest_r.lerp(aim_h, k).lerp(LOAD_HANDS[1], _load_k)
	if drawn and _has_aim and not reloading:
		look_toward(_aim)
	else:
		look_ahead()
	super._pose_body(delta)
	_place_gun()


## The revolver in the hand: at the right hand, along the line to what he aims at (it swings up off the counter,
## and tips up and across while he loads it).
func _place_gun() -> void:
	if gun == null:
		return
	var out: bool = _draw_k > 0.35
	gun.visible = out
	if gun_rest != null:
		gun_rest.visible = not out
	if not out:
		return
	var hand: Vector3 = _pivot.global_transform * (_hr_s if person != null else (_hand_t[1] as Vector3))
	var fwd: Vector3 = -global_basis.z
	var dir: Vector3 = (_aim - hand) if _has_aim else fwd
	if dir.length() < 0.3:
		dir = fwd
	dir = (fwd * 0.35 + Vector3.DOWN).normalized().slerp(dir.normalized(), clampf((_draw_k - 0.35) / 0.65, 0.0, 1.0))
	if _load_k > 0.0:
		dir = dir.slerp((global_basis * Vector3(-0.35, 0.55, -0.75)).normalized(), _load_k)
	gun.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), hand + Vector3.UP * 0.035)
