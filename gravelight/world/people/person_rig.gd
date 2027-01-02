class_name PersonRig
extends Node3D
## A named person's modelled body on the shared ZombieRig skeleton, driven by a procedural puppet (T-092, UPDATE_05
## section 4). RemoteBody (the squad, Jakub) and PatronBody (the patrons, the survivors) keep their own pose
## solvers (hips, chest and head nodes, leg angles, hand targets with IK poles: every action, fidget and timing stays
## theirs); each frame they hand that pose to `drive()`, which turns it into bone rotations:
##   - Hips at the puppet's hip node (then lowered / raised so the lower foot meets the floor when `plant`);
##   - the puppet's chest rotation split over Spine and Chest, the head's over Neck and Head;
##   - legs from the puppet's thigh / knee angles (the same sagittal angles its cylinders used), feet flat;
##   - arms by two-bone IK from the rig's own shoulders to the puppet's hand targets, the elbow toward the pole.
## The node sits at the puppet's pivot origin (local -Z forward, feet at y = 0) and is scaled by the person's
## height (people.json, visual only: the capsule, hitboxes and every gameplay shape stay where they were).
## `person_id` "" = nothing built (no GLB: the owner keeps its primitives).

const TERRAIN_FEET := preload("res://gravelight/world/people/terrain_feet.gd")
var _terrain_feet: SkeletonModifier3D
var person_id: String = ""
var skeleton: Skeleton3D = null
var body: MeshInstance3D = null
var face: FaceDriver = null
var scale_k: float = 1.0
var _idx: Dictionary = {}
var _rest: Dictionary = {}          # bone -> rest offset (Vector3)
var _attach: Dictionary = {}        # bone -> BoneAttachment3D
## T-099: the most a hand may bend at the wrist to meet a grip (radians).
const WRIST_MAX: float = 1.25
## The render layer the people's bodies draw on (render layer 18; 19 is Kranich's fill, 20 the viewmodel): every
## camera sees it, and the floor decals (the in-world map marks, blood, the maps' grime) leave it out, so a chalk X
## or a stain under a person's feet is not painted down their clothes (2026-11-12, the owner's screenshots).
const CHAR_LAYER: int = 1 << 17


## T-302: the outfit the body wears (an outfits.json id of this person, "default" = their own kit).
var outfit: String = "default"
var _risen: bool = false


## Builds the body for person `id`; false when the person has no built GLB (the owner keeps its old body).
## `outfit_id` (T-302): one of the person's outfit colourways.
func setup(id: String, risen: bool = false, outfit_id: String = "") -> bool:
	if not PeopleBodies.available(id):
		return false
	var m: ArrayMesh = PeopleBodies.mesh(id, risen, outfit_id)
	if m == null:
		return false
	_risen = risen
	outfit = str(m.get_meta("outfit", "default"))
	return setup_mesh(m, PeopleBodies.height_of(id), id)


## T-302: puts the person in another outfit (a teammate changed it in the lobby, Customize's preview): the outfit's
## mesh has the same vertices, bones and blend shapes, so only the mesh swaps (the skeleton, the pose, the face
## driver and the attachments stay). False when nothing changed or the body can't.
func set_outfit(outfit_id: String) -> bool:
	if body == null or person_id == "" or not PeopleBodies.available(person_id):
		return false
	var m: ArrayMesh = PeopleBodies.mesh(person_id, _risen, outfit_id)
	if m == null or m == body.mesh:
		return false
	body.mesh = m
	PeopleBodies.apply_cast(body)
	outfit = str(m.get_meta("outfit", "default"))
	return true


## T-142: the same rig on any merged two-surface body mesh (a relief squad soldier's dressed body: ZombieBody's
## build_dressed); `tag` names it (person_id); the face driver runs without blend shapes (blinks nothing).
func setup_mesh(m: ArrayMesh, height: float, tag: String) -> bool:
	if m == null:
		return false
	person_id = tag
	name = "Person"
	scale_k = height
	skeleton = ZombieRig.build_skeleton()
	skeleton.scale = Vector3.ONE * scale_k
	add_child(skeleton)
	body = MeshInstance3D.new()
	body.name = "Body"
	body.mesh = m
	PeopleBodies.apply_cast(body)
	body.layers = CHAR_LAYER
	skeleton.add_child(body)
	body.skeleton = NodePath("..")
	body.skin = skeleton.create_skin_from_rest_transforms()
	for b: String in ZombieRig.bone_names():
		_idx[b] = skeleton.find_bone(b)
		_rest[b] = ZombieRig.rest_offset(b)
	face = FaceDriver.attach(body, tag)
	return true


## A node that follows a bone (props, the bandage).
func attachment(bone: String) -> BoneAttachment3D:
	if _attach.has(bone):
		return _attach[bone]
	var at: BoneAttachment3D = BoneAttachment3D.new()
	at.name = bone + "Attach"
	at.bone_name = bone
	skeleton.add_child(at)
	_attach[bone] = at
	return at


## Only world actors request ground probes. The lobby, previews and cutscene
## stand-ins retain their authored foot placement.
func terrain_contact(grounded: bool) -> void:
	if skeleton == null or not is_inside_tree():
		return
	if _terrain_feet == null:
		if not grounded:
			return
		_terrain_feet = TERRAIN_FEET.new()
		_terrain_feet.name = "TerrainFeet"
		skeleton.add_child(_terrain_feet)
	_terrain_feet.call("request", grounded)


## T-647: the pelvis's share of the legs' turn toward the way of travel (the thighs take the rest).
const HIP_SHARE: float = 0.55


## One frame of pose, everything in this node's parent space (the puppet pivot):
##   hips: Vector3, the hip node's position; chest: Basis, the chest relative to the hips; head: Basis, the head
##   relative to the chest; legs: [[thigh_a, knee_a, foot_x], [...]] left, right (radians, the puppet's angles about
##   X: + swings the knee forward); hands: [Vector3, Vector3] targets or null (hang); poles: [Vector3, Vector3]
##   elbow directions; plant: keep the lower foot on the floor (standing, walking, sitting, kneeling);
##   hand_basis: [Basis or null, ...] the Hand bones' wanted frames (on a gun grip, T-099) and hand_w their weights.
func drive(d: Dictionary) -> void:
	if skeleton == null:
		return
	var s: float = scale_k
	var hips_p: Vector3 = (d.get("hips", Vector3(0, 0.95, 0)) as Vector3) / s
	var chest: Basis = d.get("chest", Basis.IDENTITY)
	var head: Basis = d.get("head", Basis.IDENTITY)
	var q_chest: Quaternion = chest.get_rotation_quaternion()
	var q_spine: Quaternion = Quaternion.IDENTITY.slerp(q_chest, 0.45)
	var q_chest_l: Quaternion = q_spine.inverse() * q_chest
	var q_head: Quaternion = head.get_rotation_quaternion()
	var q_neck: Quaternion = Quaternion.IDENTITY.slerp(q_head, 0.35)
	var q_head_l: Quaternion = q_neck.inverse() * q_head
	# T-647: the legs step along the way the body moves; the pelvis takes part of that turn and the spine gives it back
	var leg_yaw: float = float(d.get("leg_yaw", 0.0))
	var q_hips: Quaternion = Quaternion(Vector3.UP, leg_yaw * HIP_SHARE)
	var q_leg: Quaternion = Quaternion(Vector3.UP, leg_yaw * (1.0 - HIP_SHARE))
	q_spine = q_hips.inverse() * q_spine
	_rot("Spine", q_spine)
	_rot("Chest", q_chest_l)
	_rot("Neck", q_neck)
	_rot("Head", q_head_l)
	# legs from the puppet's angles; feet flat unless the puppet tilts them
	var legs: Array = d.get("legs", [])
	var soles: Array[float] = []
	for side: int in 2:
		var pre: String = "Left" if side == 0 else "Right"
		var la: Array = legs[side] if side < legs.size() else [0.0, 0.0, 0.0]
		var ta: float = float(la[0])
		var ka: float = float(la[1])
		var fx: float = float(la[2]) if la.size() > 2 else 0.0
		_rot(pre + "UpperLeg", q_leg * Quaternion(Vector3.RIGHT, ta))
		_rot(pre + "LowerLeg", Quaternion(Vector3.RIGHT, ka))
		_rot(pre + "Foot", Quaternion(Vector3.RIGHT, fx - ta - ka))
		# the ankle and toe height relative to the hips (sagittal plane, rest offsets)
		var hip_o: Vector3 = _rest[pre + "UpperLeg"]
		var knee: Vector3 = hip_o + Basis(Vector3.RIGHT, ta) * (_rest[pre + "LowerLeg"] as Vector3)
		var ankle: Vector3 = knee + Basis(Vector3.RIGHT, ta + ka) * (_rest[pre + "Foot"] as Vector3)
		var foot_b: Basis = Basis(Vector3.RIGHT, fx)
		var heel: Vector3 = ankle + foot_b * Vector3(0, -0.07, 0.03)
		var toe: Vector3 = ankle + foot_b * Vector3(0, -0.06, -0.15)
		soles.append(minf(heel.y, toe.y))
	if bool(d.get("plant", false)) and not soles.is_empty():
		var low: float = minf(soles[0], soles[1])
		hips_p.y = -low   # the lower sole on the floor
	skeleton.set_bone_pose_position(int(_idx["Hips"]), hips_p)
	skeleton.set_bone_pose_rotation(int(_idx["Hips"]), q_hips)
	# arms: two-bone IK from the rig's shoulder (forward kinematics of the trunk) to the hand targets
	var hands: Array = d.get("hands", [])
	var poles: Array = d.get("poles", [])
	var g_hips: Transform3D = Transform3D(Basis(q_hips), hips_p)
	var g_spine: Transform3D = g_hips * Transform3D(Basis(q_spine), _rest["Spine"])
	var g_chest: Transform3D = g_spine * Transform3D(Basis(q_chest_l), _rest["Chest"])
	for side2: int in 2:
		var pre2: String = "Left" if side2 == 0 else "Right"
		var target: Variant = hands[side2] if side2 < hands.size() else null
		if target == null:
			_rot(pre2 + "UpperArm", Quaternion.IDENTITY)
			_rot(pre2 + "LowerArm", Quaternion(Vector3.RIGHT, 0.15))
			_rot(pre2 + "Hand", Quaternion.IDENTITY)
			continue
		var hand: Vector3 = (target as Vector3) / s
		var pole: Vector3 = poles[side2] if side2 < poles.size() else Vector3(-0.6 if side2 == 0 else 0.6, -1.0, 0.3)
		var sh: Vector3 = g_chest * (_rest[pre2 + "UpperArm"] as Vector3)
		var l1: float = (_rest[pre2 + "LowerArm"] as Vector3).length()
		var l2: float = (_rest[pre2 + "Hand"] as Vector3).length()
		var el: Vector3 = WeaponHolder._solve_elbow(sh, hand, l1, l2, pole)
		var reach: Vector3 = hand - el
		if reach.length() > l2:
			hand = el + reach.normalized() * l2
		var hinge: Vector3 = (el - sh).cross(hand - el)
		if hinge.length_squared() < 1e-8:
			hinge = g_chest.basis.x
		hinge = hinge.normalized()
		var b_up: Basis = _limb_basis(sh - el, hinge)
		var b_fo: Basis = _limb_basis(el - hand, hinge)
		var up_l: Basis = g_chest.basis.inverse() * b_up
		var fo_l: Basis = b_up.inverse() * b_fo
		_rot(pre2 + "UpperArm", up_l.get_rotation_quaternion())
		_rot(pre2 + "LowerArm", fo_l.get_rotation_quaternion())
		var q_hand: Quaternion = Quaternion(Vector3.RIGHT, -0.15)
		# T-099: a hand on a gun turns to the grip (RemoteBody.hand_on_gun), the wrist's bend capped
		var hbs: Array = d.get("hand_basis", [])
		var hws: Array = d.get("hand_w", [])
		var hw: float = float(hws[side2]) if side2 < hws.size() else 0.0
		if side2 < hbs.size() and hbs[side2] != null and hw > 0.0:
			var want: Quaternion = (b_fo.inverse() * (hbs[side2] as Basis)).get_rotation_quaternion()
			var bend: float = want.get_angle()
			if bend > WRIST_MAX:
				want = Quaternion.IDENTITY.slerp(want, WRIST_MAX / bend)
			q_hand = q_hand.slerp(want, clampf(hw, 0.0, 1.0))
		_rot(pre2 + "Hand", q_hand)


## A bone basis whose +Y points along `up` (toward the parent: the bone hangs along -Y at rest) and +X along the hinge.
static func _limb_basis(up: Vector3, hinge: Vector3) -> Basis:
	var y: Vector3 = up.normalized()
	var x: Vector3 = (hinge - y * hinge.dot(y))
	if x.length_squared() < 1e-8:
		x = Vector3.RIGHT
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	return Basis(x, y, z)


func _rot(bone: String, q: Quaternion) -> void:
	skeleton.set_bone_pose_rotation(int(_idx[bone]), q.normalized())


## Global (world) position of a bone, for tools and tests.
func bone_world(bone: String) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(int(_idx[bone])).origin
