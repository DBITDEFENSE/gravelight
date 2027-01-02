class_name DogRig
extends Node3D
## A dog in motion: DogMesh's skin on a flat skeleton posed every frame, after the horse's (HorseRig): the legs are
## solved from where each paw is in its stride (HorseGait's rules at a dog's size), so a paw on the ground stays where
## it landed; no clips. The owner sets `speed` (m/s along -Z), `turn` (-1..1) and the poses, and calls tick(delta).
##   poses (0..1): sit, crouch (stalking low), leap (stretched out in the air), bite (the jaws open; the head thrown
##   forward), collapse (over on its side), wag (the tail), howl (the head up), look_yaw (radians); and for the tricks
##   (T-644, DogTricks): down (lying like a sphinx), beg (up on the haunches), give (a forepaw held out), bow (the
##   chest to the ground), curl (the legs drawn up) with roll (radians over his side).

signal paw(leg: int, at: Vector3)

const SIZE: float = 0.42                 # a dog's stride against the horse's
const CARRY: Dictionary = {"shepherd": 0.16, "dead": 0.22, "hound": 0.22}   # how high the head is held over the model's own pose
const FUR_M: float = 13.0                # the coat's shells are drawn this near

var look: String = "shepherd"
var speed: float = 0.0
var turn: float = 0.0
var sit: float = 0.0
var crouch: float = 0.0
var leap: float = 0.0
var bite: float = 0.0
var collapse: float = 0.0
var wag: float = 0.0
var howl: float = 0.0
var look_yaw: float = 0.0
var look_pitch: float = 0.0
var pant: float = 0.0
var down: float = 0.0
var beg: float = 0.0
var give: float = 0.0
var bow: float = 0.0
var curl: float = 0.0
var roll: float = 0.0
var gait: int = HorseGait.Gait.STAND
var phase: float = 0.0
var t: float = 0.0
var skel: Skeleton3D
var body: MeshInstance3D
var gear: MeshInstance3D
var _prev: int = HorseGait.Gait.STAND
var _blend: float = 1.0
var _bend: float = 0.0
var _ix: Dictionary = {}
var _rest: Array[Vector3] = []
var _joints: Array = []
var _a: Dictionary = {}
var _j: Dictionary = {}


func _init(p_look: String = "shepherd") -> void:
	look = p_look
	_j = DogMesh.joints(look)


func _ready() -> void:
	skel = Skeleton3D.new()
	skel.name = "Skel"
	add_child(skel)
	var bl: Array = DogMesh.bones(look)
	for i: int in bl.size():
		skel.add_bone(str(bl[i][0]))
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, bl[i][1] as Vector3))
		_ix[str(bl[i][0])] = i
		_rest.append(bl[i][1] as Vector3)
	skel.reset_bone_poses()
	body = _skin("Body")
	var fur: MeshInstance3D = _skin("Fur")
	fur.visibility_range_end = FUR_M
	fur.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for leg: int in 4:
		_joints.append(DogMesh.leg_joints(look, leg))
	phase = randf()
	t = randf() * 10.0
	pose()


## A piece of the model on this skeleton: its bind slots are found by their bones' names.
func _skin(n: String) -> MeshInstance3D:
	var part: Array = DogMesh.parts(look)[n]
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = n
	mi.mesh = part[0]
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	var sk: Skin = Skin.new()
	for bone: String in part[1]:
		sk.add_named_bind(bone, Transform3D(Basis.IDENTITY, -_rest[int(_ix[bone])]))
	mi.skin = sk
	mi.extra_cull_margin = 0.6
	return mi


## What it wears at an upgrade level (0 nothing); the plain dog only.
func set_gear(level: int) -> void:
	if gear != null:
		gear.queue_free()
		gear = null
	if level > 0 and look == "shepherd":
		gear = _skin("Gear%d" % mini(level, 4))


func tick(delta: float) -> void:
	t += delta
	var v: float = speed / SIZE
	if absf(speed) < 0.08 and absf(turn) > 0.25:
		v = 0.8
	var g: int = HorseGait.gait_for(v, gait)
	if leap > 0.2 or sit > 0.2 or collapse > 0.0 or down > 0.2 or bow > 0.2 or curl > 0.0:
		g = HorseGait.Gait.STAND
	if g != gait:
		_prev = gait
		gait = g
		_blend = 0.0
	_blend = minf(1.0, _blend + delta / 0.18)
	var before: float = phase
	phase = fposmod(phase + HorseGait.stride_hz(gait, v) * 1.35 * delta, 1.0)
	_bend = lerpf(_bend, clampf(turn, -1.0, 1.0), 1.0 - exp(-delta * 7.0))
	pose()
	if gait != HorseGait.Gait.STAND:
		for leg: int in HorseGait.landings(gait, before, phase):
			paw.emit(leg, to_global(_joints[leg][5]))


static func _about(pivot: Vector3, b: Basis) -> Transform3D:
	return Transform3D(b, pivot - b * pivot)


static func _rx(a: float) -> Basis:
	return Basis(Vector3.RIGHT, a)


func _put(n: String, a: Transform3D) -> void:
	_a[n] = a
	var i: int = _ix[n]
	skel.set_bone_pose_position(i, a * _rest[i])
	skel.set_bone_pose_rotation(i, a.basis.get_rotation_quaternion())


func _seg(n: String, at: Vector3, b: Basis) -> void:
	var i: int = _ix[n]
	skel.set_bone_pose_position(i, at)
	skel.set_bone_pose_rotation(i, b.get_rotation_quaternion())


func pose() -> void:
	var k: float = _blend * _blend * (3.0 - 2.0 * _blend)
	var v: float = speed / SIZE
	var sm: Vector3 = HorseGait.saddle_motion(_prev, phase).lerp(HorseGait.saddle_motion(gait, phase), k)
	var gal: float = (k if gait == HorseGait.Gait.GALLOP else 0.0) + ((1.0 - k) if _prev == HorseGait.Gait.GALLOP else 0.0)
	var still: float = (k if gait == HorseGait.Gait.STAND else 0.0) + ((1.0 - k) if _prev == HorseGait.Gait.STAND else 0.0)
	var dead: bool = look != "shepherd"
	var c1: float = maxf(smoothstep(0.0, 0.6, collapse), curl)
	var c2: float = smoothstep(0.3, 1.0, collapse)
	var br: float = sin(t * (7.5 if pant > 0.5 else 2.1))
	var rise: float = sm.x * 0.6 + 0.003 * br * still - 0.13 * crouch - (0.31 - 0.07 * curl * maxf(0.0, cos(roll))) * c1 - 0.262 * down * (1.0 - c1)
	var pitch: float = sm.y * 1.7 + 0.1 * leap + 0.52 * sit + 0.62 * beg - 0.5 * bow
	var ab: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0, rise, 0)) * _about(_j["body"], Basis(Vector3.BACK, sm.z - _bend * 0.12 * clampf(absf(speed) / 4.0, 0.0, 1.0) + 1.5 * c2 + roll))
	if sit > 0.0 or bow > 0.0:
		ab = Transform3D(Basis.IDENTITY, Vector3(0, -0.255 * sit, -0.03 * sit)) * _about(_j["hips"], _rx(pitch)) * ab
	else:
		ab = ab * _about(_j["body"], _rx(pitch))
	_put("Body", ab)
	# the spine folds and stretches with the gallop: the loins carry it
	var fold: float = 0.3 * gal * sin(TAU * (phase + 0.18)) - 0.22 * leap + 0.12 * crouch
	var ah: Transform3D = ab * _about(_j["hips"], Basis(Vector3.UP, 0.07 * sin(TAU * phase) * (1.0 - still)) * _rx(fold))
	_put("Hips", ah)
	var nod: float = lerpf(HorseGait.head_nod(_prev, phase), HorseGait.head_nod(gait, phase), k)
	var n_heads: int = DogMesh.heads(look)
	for h: int in n_heads:
		var hx: Transform3D = DogMesh.head_xf(look, h)
		var off: float = float(h) * 2.1
		var yaw: float = clampf(look_yaw - _bend * 0.5, -1.3, 1.3) + (0.14 * sin(t * 1.7 + off) if n_heads > 1 else 0.0)
		var np: float = float(CARRY[look]) * (1.0 - c1) + 0.25 * down * (1.0 - c1) - nod * 1.3 - pitch * 0.85 * (1.0 - 0.3 * leap) - 0.42 * gal - 0.62 * crouch + 0.55 * howl + look_pitch * 0.6 - 0.3 * bite - 0.5 * c1 + (0.09 * sin(t * 2.3 + off) if n_heads > 1 else 0.0) + 0.02 * br * still
		var hb: Basis = hx.basis
		var a1: Transform3D = ab * _about(hx * (_j["neck"][0] as Vector3), Basis(Vector3.UP, yaw * 0.45) * (hb * _rx(np * 0.55) * hb.inverse()))
		_put("Neck1_%d" % h, a1)
		var a2: Transform3D = a1 * _about(hx * (_j["neck"][1] as Vector3), Basis(Vector3.UP, yaw * 0.35) * (hb * _rx(np * 0.45) * hb.inverse()))
		_put("Neck2_%d" % h, a2)
		var a3: Transform3D = a2 * _about(hx * (_j["neck"][2] as Vector3), Basis(Vector3.UP, yaw * 0.25) * (hb * _rx(-np * 0.6 + 0.35 * howl + look_pitch * 0.4 + 0.2 * bite) * hb.inverse()) * Basis(Vector3.BACK, 0.1 * sin(t * 0.8 + off) * still))
		_put("Head_%d" % h, a3)
		var open: float = 0.78 * bite + 0.4 * howl + (0.14 + 0.05 * sin(t * 13.0)) * pant + (0.2 + 0.09 * sin(t * 3.1 + off) if dead else 0.0)
		_put("Jaw_%d" % h, a3 * _about(hx * (_j["jaw"] as Vector3), hb * _rx(-open) * hb.inverse()))
		for e: int in 2:
			var back: float = clampf(0.75 * gal + 0.9 * crouch + 0.6 * bite, 0.0, 1.0)
			_put(("EarL_%d" if e == 0 else "EarR_%d") % h, a3 * _about(hx * (_j["ear_l" if e == 0 else "ear_r"] as Vector3), hb * _rx(0.95 * back + 0.05 * sin(t * 1.3 + float(e) * 2.0)) * hb.inverse()))
	var at: Transform3D = ah
	for i: int in 4:
		var sw: float = 0.5 * wag * sin(t * 15.0 - float(i) * 0.6) + 0.1 * sin(TAU * phase - float(i)) * (1.0 - still) + _bend * 0.15
		var up: float = -(0.42 * wag + 0.62 * gal + 0.3 * (1.0 - still) + 0.7 * leap + 0.75 * sit) * (0.75 if i == 0 else 0.2) + 0.25 * crouch * (1.0 if i == 0 else 0.0)
		at = at * _about(_j["tail"][i], Basis(Vector3.UP, sw * (0.7 if i == 0 else 0.45)) * _rx(up))
		_put("Tail%d" % (i + 1), at)
	for leg: int in 4:
		_leg(leg, v, k, ab, ah, c1)


func _leg(leg: int, v: float, k: float, ab: Transform3D, ah: Transform3D, c1: float) -> void:
	var hind: bool = leg == HorseGait.LH or leg == HorseGait.RH
	var j: Array = _joints[leg]
	var nm: String = HorseGait.LEG_NAMES[leg]
	var ar: Transform3D = ah if hind else ab
	var bb: Basis = ar.basis
	var p0: Vector3 = ar * (j[0] as Vector3)
	var o0: Vector3 = HorseGait.hoof_offset(_prev, leg, phase, v)
	var o1: Vector3 = HorseGait.hoof_offset(gait, leg, phase, v)
	var off: Vector3 = o0.lerp(o1, k) * Vector3(1, 0.55, 1) * SIZE / 1.35
	var held: float = maxf(beg, give if leg == HorseGait.RF else 0.0) if not hind else 0.0   # a forepaw off the ground
	var air: float = maxf(maxf(leap, c1), held)
	var swing: float = clampf(off.y * 12.0, 0.0, 1.0)
	var beta: float = -0.95 * swing - 0.8 * leap
	var foot: Vector3 = _rx(beta) * ((j[5] as Vector3) - (j[3] as Vector3))
	var extra: Vector3 = Vector3.ZERO
	var fold: float = maxf(sit, down)
	if fold > 0.0 and hind:
		extra = Vector3(0, 0, -0.17) * fold
	if sit > 0.0 and not hind:
		extra = Vector3(0, 0, 0.045) * sit
	var fg: Vector3 = Vector3((j[3] as Vector3).x, -foot.y + off.y, (j[3] as Vector3).z + off.z) + extra
	# in the air: the forelegs reach out ahead, the hind legs trail; lying down: drawn half up
	var stretch: Vector3 = (Vector3(0, 0.23, -0.21) if not hind else Vector3(0, 0.15, 0.24)) * leap + (Vector3(0, 0.12, -0.08) if not hind else Vector3(0, 0.1, -0.05)) * c1
	if held > 0.0:
		stretch = Vector3(0, 0.2, -0.1).lerp(Vector3(0, 0.235 + 0.02 * sin(t * 9.0), -0.2), give) * held
	var fa: Vector3 = ar * ((j[3] as Vector3) + stretch)
	var f: Vector3 = fg.lerp(fa, air)
	var bd: Basis = Basis.IDENTITY.slerp(bb.orthonormalized(), air) * _rx(beta)
	var p1: Vector3
	var p2: Vector3
	if hind:
		var gam: float = -0.8 * swing + 0.62 * leap - 1.25 * fold
		var cb: Basis = Basis.IDENTITY.slerp(bb.orthonormalized(), air) * _rx(gam)
		var shank: Vector3 = cb * ((j[2] as Vector3) - (j[3] as Vector3))
		p2 = f + shank
		var la: float = ((j[1] as Vector3) - (j[0] as Vector3)).length()
		var lb: float = ((j[2] as Vector3) - (j[1] as Vector3)).length()
		if (p2 - p0).length() > la + lb - 0.003:
			p2 = p0 + (p2 - p0).normalized() * (la + lb - 0.003)
			f = p2 - shank
		p1 = HorseRig._two_bone(p0, p2, la, lb, bb * Vector3.FORWARD)
	else:
		var al: float = clampf(((j[3] as Vector3).z - f.z) * 1.1, -0.6, 0.9) + off.y * 2.0
		p1 = p0 + bb * _rx(al) * ((j[1] as Vector3) - (j[0] as Vector3))
		var la2: float = ((j[2] as Vector3) - (j[1] as Vector3)).length()
		var lb2: float = ((j[3] as Vector3) - (j[2] as Vector3)).length()
		var lie: float = maxf(down, bow) * (1.0 - c1)
		if lie > 0.0:   # the forearm along the ground, the paw ahead of the elbow
			p1.y = lerpf(p1.y, maxf(p1.y, 0.05), lie)
			f = f.lerp(Vector3(p1.x, (j[3] as Vector3).y, p1.z - (la2 + lb2) * 0.985), lie)
		if (f - p1).length() > la2 + lb2 - 0.003:
			f = p1 + (f - p1).normalized() * (la2 + lb2 - 0.003)
		p2 = HorseRig._two_bone(p1, f, la2, lb2, bb * Vector3.FORWARD)
	_seg(nm + "_A", p0, HorseRig._arc(bb * ((j[1] as Vector3) - (j[0] as Vector3)), p1 - p0) * bb)
	_seg(nm + "_B", p1, HorseRig._arc(bb * ((j[2] as Vector3) - (j[1] as Vector3)), p2 - p1) * bb)
	_seg(nm + "_C", p2, HorseRig._arc(bb * ((j[3] as Vector3) - (j[2] as Vector3)), f - p2) * bb)
	_seg(nm + "_D", f, bd)


## A rest point carried by a bone this frame, in the world.
func point_global(bone: String, rest_point: Vector3) -> Vector3:
	return to_global((_a.get(bone, Transform3D.IDENTITY) as Transform3D) * rest_point)


func muzzle(h: int = 0) -> Vector3:
	return point_global("Head_%d" % h, DogMesh.head_xf(look, h) * (_j["nose"] as Vector3))
