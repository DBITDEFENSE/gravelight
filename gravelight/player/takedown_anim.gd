class_name TakedownAnim
extends RefCounted
## UPDATE 27 (T-360 contract; T-362 owns and fills this file): how a takedown looks, sounds and feels. The rules
## (T-361, Takedowns) call the four hooks on every machine that shows the move; nothing here decides anything.
##
##   begin(mover, body, move_id, move)            the move starts (the mover has been snapped to reach.snap_m)
##   step(mover, body, move_id, k, delta)         every physics tick while it runs; k runs 0..1 through the move
##   impact(mover, body, move_id)                 the impact frame (timing.impact_frac): the kill lands this tick
##   finish(mover, body, move_id, cancelled)      the move is over or was cancelled: the arms and the body given back
##
## Every number is data/gravelight/takedown_fx.json (made by tools_src/gen_takedown_fx.py), read live.
##
## First person (the local human): the right hand holds the knife, an empty hand (the gun put away) or the gun itself
## (its viewmodel moved), posed from the move's rig-space keys; the left hand goes through WeaponHolder.set_offhand
## (&"takedown"). Both are evaluated per rendered frame (vm_pose, called from WeaponHolder._animate) at the move's own
## clock k, interpolated between the two physics ticks around the frame, so the pose is the same at 30, 60 and 144 Hz.
##
## Where hand and body meet (any FOV, the viewmodel pass): the viewmodel is drawn as if at feel.viewmodel_fov, so the
## same rig-space hand covers a different world direction at every camera FOV. A key with `anchor` is pulled onto the
## body: the item's tip (knife point, knuckles, muzzle) is moved along the eye's ray onto the screen spot of the body's
## contact point (contact bone + contact_off), at the key's own depth; first the body closes part of the gap itself
## (body.drive, the Pivot moved by at most align.drive_max_m toward the hand's own ray: it leans into the blow), the
## hand the rest. At the impact frame the tip and the contact are on one screen spot (test_u27_takedown_look checks
## the screen distance at FOV 65, 90 and 110).
##
## The body: it turns toward or away from the mover, plays its reaction take (a recorded mco_ take where loaded),
## leans by its keys, and at the kill starts its ragdoll at once with the move's launch and spin (Zombie.takedown_launch).
## Sound per kind (generated: gen_audio_u27_takedowns.py), blood and gore through GoreFx / ZombieGore by the Gore
## setting (nothing more than the game already shows), rumble and a camera kick for the local human, the slow beat on a
## chain's last link (never online). Another player sees the mover's RemoteBody reach the body (third_person).

const META: StringName = &"takedown_anim"
const OFFHAND: StringName = &"takedown"
const BODY_META: StringName = &"takedown_body"
## (captures) keep the local human's outside body shown between moves
const BODY_KEEP: StringName = &"takedown_body_keep"
const EPS: float = 0.0001
const DEG: float = PI / 180.0
## The pixel height the alignment tolerance is given at (takedown_fx.json align.tolerance_px_at_720).
const REF_H: float = 720.0


## One move's look, kept as a meta on the mover (every machine that shows it).
class Look extends RefCounted:
	var move_id: StringName = &""
	var row: Dictionary = {}          # takedown_fx.json moves.<id>
	var move: Dictionary = {}         # takedowns.json moves.<id> (kind, seconds, ...)
	var kind: String = ""
	var body: Zombie = null
	var k: float = 0.0                # the move's clock, this tick
	var k_prev: float = 0.0           # ... and the tick before (the rendered frame lies between them)
	var yaw0: float = 0.0             # the body's yaw as the move began
	var yaw_to: float = 0.0           # where it turns to
	var turns: bool = false
	var fp: bool = false              # the local human's first-person arms play it
	var impacted: bool = false
	var hits_done: int = 0
	var shift: Vector3 = Vector3.ZERO # the body's Pivot offset (world metres) the alignment asks for
	var lean: Vector2 = Vector2.ZERO
	var spot: Variant = null          # the world spot of a world move (toward it at the impact)
	var tip_screen: Vector2 = Vector2.INF       # (tests) where the item's tip and the contact were drawn at the last pose
	var contact_screen: Vector2 = Vector2.INF
	var contact_world: Vector3 = Vector3.ZERO
	var tip_world: Vector3 = Vector3.ZERO
	var contact_set: bool = false     # contact_world holds a point (kept after the body is gone)
	var lh_world: Vector3 = Vector3.ZERO
	var lh_set: bool = false
	var kill_y: float = NAN           # the contact's height at the first pose after the kill (the hand follows the fall only so far)
	var impact_err_px: float = INF    # (tests, captures) the hand-to-body screen distance at the impact frame


static func cfg() -> Dictionary:
	return GLData.table("takedown_fx")


static func row_of(move_id: StringName) -> Dictionary:
	return (cfg().get("moves", {}) as Dictionary).get(String(move_id), {}) as Dictionary


## True when this file plays the move's look (the stand-in in takedowns.gd steps aside).
static func plays(move_id: StringName) -> bool:
	return bool(cfg().get("enabled", true)) and not row_of(move_id).is_empty()


static func look_of(mover: Object) -> Look:
	if mover == null or not is_instance_valid(mover) or not mover.has_meta(META):
		return null
	return mover.get_meta(META) as Look


static func _player(n: Node) -> Player:
	return n as Player


static func _is_fp(p: Player) -> bool:
	return p != null and p.is_local and not p.is_bot and p.weapons != null and p.weapons.get(&"_rig") != null


# ================================================================== the four hooks

static func begin(mover: Node, body: Node, move_id: StringName, move: Dictionary) -> void:
	var p: Player = _player(mover)
	if p == null or not plays(move_id):
		return
	var old: Look = look_of(p)
	if old != null:
		_release(p, old, true)
	var lk: Look = Look.new()
	lk.move_id = move_id
	lk.row = row_of(move_id)
	lk.move = move
	lk.kind = str(move.get("kind", ""))
	lk.body = body as Zombie
	lk.fp = _is_fp(p)
	p.set_meta(META, lk)
	var B: Dictionary = lk.row.get("body", {}) as Dictionary
	var z: Zombie = lk.body
	if z != null and is_instance_valid(z) and not CloseQuarters.is_boss(z):
		lk.yaw0 = z.rotation.y
		var face: String = str(B.get("face", "keep"))
		var to: Vector3 = p.global_position - z.global_position
		if face == "away":
			to = -to
		lk.turns = face != "keep" and Vector2(to.x, to.z).length_squared() > EPS
		lk.yaw_to = atan2(-to.x, -to.z) if lk.turns else lk.yaw0
		if str(B.get("take", "")) != "" or face != "keep":
			z.takedown_take(str(B.get("take", "")), float(B.get("take_scale", 1.0)))
		lk.spot = _world_spot(z, move)
	if lk.fp:
		var item: String = str(lk.row.get("item", "knife"))
		if item == "gun" and (p.weapons.current() == null or p.weapons.get(&"_model") == null):
			item = "fist"   # nothing in the hands to move: the fist plays the move
		p.weapons.td_item = StringName(item)
		p.weapons.td_xf = _rh_xf(lk.row, 0.0)[0] as Transform3D if item != "gun" else Transform3D.IDENTITY
	if lk.fp and Takedowns.state_of(p).cinematic:
		var own: RemoteBody = local_body(p, true)   # the cinematic camera sees the mover: the local human gets an outside body
		if own != null:
			own.visible = true
	var rb: Node = body_of(p)
	if rb != null and rb.has_method(&"set_takedown"):
		if rb == local_body(p, false) and p.weapons.current() != null:
			rb.call(&"set_weapon", p.weapons.current().id)   # the local human's outside body holds the gun in hand
		rb.call(&"set_takedown", StringName(lk.kind), (cfg().get("third_person", {}) as Dictionary).get("sling_kinds", []).has(lk.kind), lk.move_id)
	var fx: Dictionary = lk.row.get("fx", {}) as Dictionary
	var S: Dictionary = cfg().get("sounds", {}) as Dictionary
	if str(fx.get("whoosh", "")) != "":
		_play(p, str(fx["whoosh"]), float(S.get("whoosh_db", -6.0)), lk.fp)


static func step(mover: Node, body: Node, move_id: StringName, k: float, _delta: float) -> void:
	var p: Player = _player(mover)
	var lk: Look = look_of(p)
	if lk == null or lk.move_id != move_id:
		return
	lk.k_prev = lk.k if k >= lk.k else k
	lk.k = k
	var z: Zombie = (body if is_instance_valid(body) else null) as Zombie
	if z == null or not is_instance_valid(z) or not z.is_active() or z.state == Zombie.State.DEAD:
		_tp_pose(p, lk, _delta)
		return
	if lk.turns:
		var fk: float = maxf(EPS, float((cfg().get("align", {}) as Dictionary).get("face_k", 0.3)))
		z.rotation.y = lerp_angle(lk.yaw0, lk.yaw_to, smoothstep(0.0, 1.0, clampf(k / fk, 0.0, 1.0)))
	lk.lean = _lean_at(lk.row, k)
	if not lk.fp:
		lk.shift = Vector3.ZERO
	z.takedown_offset(lk.shift, lk.lean)
	var hits: Array = (lk.row.get("fx", {}) as Dictionary).get("hits", []) as Array
	while lk.hits_done < hits.size() and k >= float(hits[lk.hits_done]) - EPS:
		lk.hits_done += 1
		_beat(p, lk, z, false)
	_tp_pose(p, lk, _delta)


static func impact(mover: Node, body: Node, move_id: StringName) -> void:
	var p: Player = _player(mover)
	var lk: Look = look_of(p)
	if lk == null or lk.move_id != move_id or lk.impacted:
		return
	lk.impacted = true
	var z: Zombie = body as Zombie
	if lk.fp and p.weapons != null and p.weapons.td_item != &"":
		pose_at(p.weapons, lk, lk.k)   # the pose exactly at the impact's k (the body still alive): the measure
		lk.impact_err_px = align_error_px(p)
	_beat(p, lk, z, true)
	if z == null or not is_instance_valid(z):
		return
	var B: Dictionary = lk.row.get("body", {}) as Dictionary
	if not bool(B.get("boss", false)) and not CloseQuarters.is_boss(z):
		var fwd: Vector3 = _mover_fwd(p, z)
		var right: Vector3 = fwd.cross(Vector3.UP).normalized()
		var L: Array = B.get("launch", [0, 0, 0]) as Array
		var launch: Vector3 = fwd * float(L[0]) + Vector3.UP * float(L[1]) + right * float(L[2])
		if lk.spot != null and float(B.get("spot_launch", 0.0)) > 0.0:
			var to: Vector3 = (lk.spot as Vector3) - z.global_position
			to.y = 0.0
			if to.length_squared() > EPS:
				launch += to.normalized() * float(B["spot_launch"])
		var SP: Array = B.get("spin", [0, 0, 0]) as Array
		var spin: Vector3 = right * float(SP[0]) + Vector3.UP * float(SP[1]) + fwd * float(SP[2])
		z.takedown_launch(launch, spin)
		if bool(B.get("ignite", false)) and not z.puppet and Takedowns.spots_near(z, float(Takedowns.sec("pick").get("world_reach_m", 1.6))).has("hazard"):
			z.ignite(0.0, float(B.get("ignite_s", 3.0)), 0)   # the flames of the fire it went into (no damage: it dies here)
	if lk.fp and p.is_local:
		_slowmo(p)


static func finish(mover: Node, body: Node, move_id: StringName, cancelled: bool) -> void:
	var p: Player = _player(mover)
	var lk: Look = look_of(p)
	if lk == null or lk.move_id != move_id:
		return
	_release(p, lk, cancelled)
	if body is Zombie and is_instance_valid(body):
		(body as Zombie).takedown_look_clear()


static func _release(p: Player, lk: Look, _cancelled: bool) -> void:
	if lk.fp and p.weapons != null:
		p.weapons.td_item = &""
		p.weapons.td_xf = Transform3D.IDENTITY
		var req: Dictionary = (p.weapons.get(&"_offhand") as Dictionary).get(OFFHAND, {}) as Dictionary
		if not req.is_empty():
			p.weapons.set(&"_oh_out", maxf(EPS, float(cfg().get("offhand_blend_out_s", 0.16))))
		p.weapons.clear_offhand(OFFHAND)
	var rb: Node = body_of(p)
	if rb != null and rb.has_method(&"clear_takedown"):
		rb.call(&"clear_takedown")
	var own: RemoteBody = local_body(p, false)
	if own != null and not bool(p.get_meta(BODY_KEEP, false)):
		own.visible = false
	if lk.body != null and is_instance_valid(lk.body) and lk.body.is_active() and lk.body.state != Zombie.State.DEAD:
		lk.body.takedown_look_clear()
	if p.has_meta(META) and p.get_meta(META) == lk:
		p.remove_meta(META)


# ================================================================== first person (WeaponHolder._animate, per rendered frame)

## The move's k for this rendered frame: between the last two ticks by the physics interpolation fraction.
static func k_vis(lk: Look) -> float:
	var f: float = clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	return lerpf(lk.k_prev, lk.k, f)


## Sets the holder's td_xf (the right hand) and the off-hand request for this frame.
static func vm_pose(holder: Node) -> void:
	var p: Player = holder.get(&"player") as Player
	var lk: Look = look_of(p)
	if lk == null or not lk.fp:
		holder.set(&"td_item", &"")
		return
	pose_at(holder, lk, k_vis(lk))


## The pose at clock `k` (tests call this at a chosen k). Right hand, body drive, anchors, the off-hand.
static func pose_at(holder: Node, lk: Look, k: float) -> void:
	var p: Player = holder.get(&"player") as Player
	var rig: Node3D = holder.get(&"_rig") as Node3D
	if rig == null or p == null:
		return
	var A: Dictionary = cfg().get("align", {}) as Dictionary
	var item: StringName = holder.get(&"td_item") as StringName
	var res: Array = _rh_xf(lk.row, k)
	var xf: Transform3D = res[0]
	var a: float = maxf(float(res[1]), impact_hold(k))
	var z: Zombie = lk.body
	var alive: bool = z != null and is_instance_valid(z) and z.is_active() and z.state != Zombie.State.DEAD and z.has_rig()
	# after the kill the hand stays on the body (its ragdoll's bones) until the keys let go
	var tracked: bool = z != null and is_instance_valid(z) and z.is_active() and z.has_rig()
	var gun: bool = item == &"gun"
	var vm: Node3D = holder.get(&"_vm") as Node3D
	if gun and vm != null:
		# a gun's keys are an offset turned about the gun itself (its pivot in rig space), laid over its pose
		var c: Vector3 = vm.position
		xf = Transform3D(xf.basis, c + xf.origin - xf.basis * c)
	# the item's tip in rig space, before the anchor
	var tip_rig: Vector3 = _tip_rig(holder, lk, xf, gun)
	var have_hit: bool = tracked
	if tracked:
		var contact: Vector3 = contact_point(z, p, lk.row)
		var base: Vector3 = contact - z.global_basis.orthonormalized() * (z.get(&"_td_off") as Vector3) if alive else contact
		if not alive:
			# the falling body: the hand follows it down only so far (align.post_kill_drop_m below the kill point)
			if is_nan(lk.kill_y):
				lk.kill_y = base.y
			base.y = maxf(base.y, lk.kill_y - float(A.get("post_kill_drop_m", 0.3)))
		# the body closes part of the gap: toward the hand's own ray (perpendicular to the view), capped
		var drive: float = float((lk.row.get("body", {}) as Dictionary).get("drive", 0.0)) * a if alive else 0.0
		var shift: Vector3 = Vector3.ZERO
		if drive > EPS:
			var eye: Vector3 = holder.global_position
			var dir: Vector3 = rig_dir_world(holder, tip_rig)
			var dist: float = (base - eye).length()
			var want: Vector3 = eye + dir * dist - base
			want -= dir * want.dot(dir)
			want.y *= float(A.get("drive_up_share", 0.4))
			shift = (want * drive).limit_length(float(A.get("drive_max_m", 0.22)))
		if alive:
			lk.shift = shift
			z.takedown_offset(lk.shift, lk.lean)
		lk.contact_world = base + shift
		lk.contact_set = true
	elif lk.contact_set:
		have_hit = true   # the body went to its corpse (or the pool) at the kill: the hand stays where the blow landed
	if have_hit:
		var hit: Vector3 = lk.contact_world
		if a > EPS and gun and vm != null and str(lk.row.get("tip_part", "")) != "stock":
			# a gun points at the body: turned about its pivot so the barrel runs along the line to the contact (by
			# align.gun_aim_share of the anchor), then carried onto the ray as before; a low body gets the barrel down
			var piv: Vector3 = xf * vm.position   # the gun's pivot as the keys put it
			var q0: Vector3 = holder.call(&"vm_target", hit) as Vector3
			var barrel: Vector3 = tip_rig - piv
			var want_dir: Vector3 = q0 - piv
			if barrel.length_squared() > EPS and want_dir.length_squared() > EPS:
				var turn: Quaternion = Quaternion(barrel.normalized(), want_dir.normalized())
				var ang: float = turn.get_angle()
				var cap: float = deg_to_rad(float(A.get("gun_aim_max_deg", 30.0)))
				var share: float = clampf(a * float(A.get("gun_aim_share", 1.0)), 0.0, 1.0) * (minf(1.0, cap / ang) if ang > EPS else 1.0)
				turn = Quaternion.IDENTITY.slerp(turn, share)
				var TB: Basis = Basis(turn)
				xf = Transform3D(TB * xf.basis, piv + TB * (xf.origin - piv))
				tip_rig = piv + TB * (tip_rig - piv)
		if a > EPS:
			var dmax: float = float(A.get("reach_depth_max_gun", 1.2)) if gun else float(A.get("reach_depth_max", 0.62))
			var depth: float = clampf(-tip_rig.z, float(A.get("reach_depth_min", 0.3)), dmax)
			var q: Vector3 = holder.call(&"vm_target", hit) as Vector3
			if -q.z > EPS:
				q *= depth / -q.z
				xf.origin += (q - tip_rig) * a
				tip_rig += (q - tip_rig) * a
	holder.set(&"td_xf", xf)
	lk.tip_world = rig.global_transform * tip_rig
	var cam: Camera3D = p.camera
	if cam != null and cam.is_inside_tree():
		lk.tip_screen = cam.unproject_position(lk.tip_world)
		lk.contact_screen = cam.unproject_position(lk.contact_world) if have_hit else Vector2.INF
	_lh_pose(holder, lk, k, tracked)


## The right hand is on the body round the impact whatever the keys say (align.impact_hold [before, after] in k, a
## smoothstep shoulder of the same width either side): the blow lands where it is drawn.
static func impact_hold(k: float) -> float:
	var H: Array = (cfg().get("align", {}) as Dictionary).get("impact_hold", [0.05, 0.03]) as Array
	var fr: float = float(Takedowns.sec("timing").get("impact_frac", 0.55))
	var pre: float = maxf(EPS, float(H[0]))
	var post: float = maxf(EPS, float(H[1]))
	var d: float = k - fr
	if d >= -pre and d <= post:
		return 1.0
	if d < 0.0:
		return smoothstep(-2.0 * pre, -pre, d)
	return 1.0 - smoothstep(post, 2.0 * post, d)


## A rig-space point's direction in the world, as it is drawn (the rig's FOV scale undone: WeaponHolder.vm_target's
## inverse).
static func rig_dir_world(holder: Node, p_rig: Vector3) -> Vector3:
	var rig: Node3D = holder.get(&"_rig") as Node3D
	var k: float = rig.scale.x / maxf(EPS, rig.scale.z) if rig != null else 1.0
	var local: Vector3 = Vector3(p_rig.x * k, p_rig.y * k, p_rig.z)
	return ((holder as Node3D).global_basis.orthonormalized() * local).normalized()


static func _tip_rig(holder: Node, lk: Look, xf: Transform3D, gun: bool) -> Vector3:
	if gun:
		var rig: Node3D = holder.get(&"_rig") as Node3D
		var muzzle: Node3D = (holder.get(&"_muzzle") if is_instance_valid(holder.get(&"_muzzle")) else null) as Node3D
		if rig != null and muzzle != null and is_instance_valid(muzzle):
			# the muzzle as the pose put it this frame (before the offset), then moved by the offset
			var m0: Vector3 = rig.global_transform.affine_inverse() * muzzle.global_position
			if str(lk.row.get("tip_part", "")) == "stock":
				# the butt: as far behind the gun's pivot as the muzzle is ahead of it, by stock_share
				var vm: Node3D = holder.get(&"_vm") as Node3D
				var c: Vector3 = vm.position if vm != null else Vector3.ZERO
				m0 = c - (m0 - c) * float(cfg().get("stock_share", 0.6))
			return xf * m0
		return xf * Vector3(0.0, -0.1, -0.6)
	var tip: Array = lk.row.get("tip", cfg().get("knife_tip", [0, 0, -0.2]) if str(lk.row.get("item", "")) == "knife" else cfg().get("hand_tip", [0, 0, -0.06])) as Array
	return xf * Vector3(float(tip[0]), float(tip[1]), float(tip[2]))


## The world point a move's blow lands on: the contact bone + contact_off [toward the mover, up, to the mover's right].
static func contact_point(z: Zombie, p: Node3D, row: Dictionary) -> Vector3:
	return _bone_point(z, p, str(row.get("contact", "Chest")), row.get("contact_off", [0, 0, 0]) as Array)


static func _bone_point(z: Zombie, p: Node3D, bone: String, off: Array) -> Vector3:
	var at: Vector3 = z.global_position + Vector3.UP * 1.2
	var sk: Skeleton3D = z.skeleton()
	if sk != null:
		var i: int = sk.find_bone(ZombieRig.legacy_name(bone))
		if i < 0:
			i = sk.find_bone(bone)
		if i >= 0:
			at = sk.global_transform * sk.get_bone_global_pose(i).origin
	var to: Vector3 = p.global_position - z.global_position if p != null else -z.global_basis.z
	to.y = 0.0
	var toward: Vector3 = to.normalized() if to.length_squared() > EPS else Vector3.FORWARD
	var right: Vector3 = -toward.cross(Vector3.UP).normalized()   # the mover's right (the mover faces -toward)
	if off.size() >= 3:
		at += toward * float(off[0]) + Vector3.UP * float(off[1]) + right * float(off[2])
	return at


static func _lh_pose(holder: Node, lk: Look, k: float, alive: bool) -> void:
	var keys: Array = lk.row.get("lh", []) as Array
	if keys.is_empty():
		holder.call(&"clear_offhand", OFFHAND)
		return
	var res: Array = _eval(keys, k)
	var xf: Transform3D = res[0]
	var a: float = res[1]
	var bone: String = str(lk.row.get("lh_bone", ""))
	if alive and bone != "":
		lk.lh_world = _bone_point(lk.body, holder.get(&"player") as Node3D, bone, lk.row.get("lh_off", [0, 0, 0]) as Array)
		lk.lh_set = true
	if lk.lh_set and a > EPS and bone != "":
		var w: Vector3 = lk.lh_world
		var A: Dictionary = cfg().get("align", {}) as Dictionary
		var q: Vector3 = holder.call(&"vm_target", w) as Vector3
		var depth: float = clampf(-xf.origin.z, float(A.get("reach_depth_min", 0.3)), float(A.get("reach_depth_max", 0.62)))
		if -q.z > EPS:
			q *= depth / -q.z
			xf.origin = xf.origin.lerp(q, a)
	holder.call(&"set_offhand", OFFHAND, xf, StringName(str(lk.row.get("lh_pose", "take"))), int(cfg().get("offhand_priority", 40)))
	var req: Dictionary = (holder.get(&"_offhand") as Dictionary).get(OFFHAND, {}) as Dictionary
	if not req.is_empty():
		req["blend_in"] = maxf(EPS, float(cfg().get("offhand_blend_in_s", 0.06)))
		req["blend_out"] = maxf(EPS, float(cfg().get("offhand_blend_out_s", 0.16)))


# ================================================================== keys (pure)

## A key track at clock k: [Transform3D (rig space), anchor]. Positions on a Catmull-Rom spline through the keys,
## turns slerped with smoothstep, the anchor smoothstepped. Keys: [k, x, y, z, rx, ry, rz (deg), anchor].
static func _eval(keys: Array, k: float) -> Array:
	if keys.is_empty():
		return [Transform3D.IDENTITY, 0.0]
	var n: int = keys.size()
	if n == 1 or k <= float((keys[0] as Array)[0]):
		return [_key_xf(keys[0] as Array), _key_a(keys[0] as Array)]
	if k >= float((keys[n - 1] as Array)[0]):
		return [_key_xf(keys[n - 1] as Array), _key_a(keys[n - 1] as Array)]
	var i: int = 0
	while i < n - 2 and k > float((keys[i + 1] as Array)[0]):
		i += 1
	var k0: Array = keys[i] as Array
	var k1: Array = keys[i + 1] as Array
	var span: float = maxf(EPS, float(k1[0]) - float(k0[0]))
	var u: float = clampf((k - float(k0[0])) / span, 0.0, 1.0)
	var pm: Vector3 = _key_pos(keys[maxi(0, i - 1)] as Array)
	var p0: Vector3 = _key_pos(k0)
	var p1: Vector3 = _key_pos(k1)
	var pp: Vector3 = _key_pos(keys[mini(n - 1, i + 2)] as Array)
	var pos: Vector3 = _catmull(pm, p0, p1, pp, u)
	var e: float = smoothstep(0.0, 1.0, u)
	var q: Quaternion = _key_q(k0).slerp(_key_q(k1), e)
	var a: float = lerpf(_key_a(k0), _key_a(k1), e)
	return [Transform3D(Basis(q), pos), a]


static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2: float = t * t
	var t3: float = t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


static func _key_pos(key: Array) -> Vector3:
	return Vector3(float(key[1]), float(key[2]), float(key[3]))


static func _key_q(key: Array) -> Quaternion:
	return Basis.from_euler(Vector3(float(key[4]), float(key[5]), float(key[6])) * DEG).get_rotation_quaternion()


static func _key_a(key: Array) -> float:
	return float(key[7]) if key.size() > 7 else 0.0


static func _key_xf(key: Array) -> Transform3D:
	return Transform3D(Basis(_key_q(key)), _key_pos(key))


## The right hand's keys at k: [Transform3D, anchor].
static func _rh_xf(row: Dictionary, k: float) -> Array:
	return _eval(row.get("rh", []) as Array, k)


## The right hand's anchor alone (the third-person pose times its reach with it).
static func anchor_at(row: Dictionary, track: String, k: float) -> float:
	return float(_eval(row.get(track, []) as Array, k)[1])


## The body's lean at k: (back, roll) in radians, linear between the keys [k, back_deg, roll_deg].
static func _lean_at(row: Dictionary, k: float) -> Vector2:
	var keys: Array = (row.get("body", {}) as Dictionary).get("lean", []) as Array
	if keys.is_empty():
		return Vector2.ZERO
	var prev: Array = keys[0] as Array
	if k <= float(prev[0]):
		return Vector2(float(prev[1]), float(prev[2])) * DEG
	for i: int in range(1, keys.size()):
		var cur: Array = keys[i] as Array
		if k <= float(cur[0]):
			var u: float = smoothstep(0.0, 1.0, (k - float(prev[0])) / maxf(EPS, float(cur[0]) - float(prev[0])))
			return Vector2(lerpf(float(prev[1]), float(cur[1]), u), lerpf(float(prev[2]), float(cur[2]), u)) * DEG
		prev = cur
	return Vector2(float(prev[1]), float(prev[2])) * DEG


# ================================================================== the beats (sound, gore, rumble, kick)

## An impact beat: the kill's (`final`) or an extra hit before it (fx.hits).
static func _beat(p: Player, lk: Look, z: Zombie, final: bool) -> void:
	var fx: Dictionary = lk.row.get("fx", {}) as Dictionary
	var S: Dictionary = cfg().get("sounds", {}) as Dictionary
	var at: Vector3 = p.global_position + Vector3.UP * 1.2
	var alive: bool = z != null and is_instance_valid(z) and z.has_rig()
	if alive:
		at = contact_point(z, p, lk.row)
	var fp: bool = lk.fp
	if final and bool(fx.get("fire", false)):
		_fire(p, lk, fx, at)
	if str(fx.get("sound", "")) != "":
		_play_at(p, str(fx["sound"]), at, float(S.get("impact_db", -2.0)) - (0.0 if final else 3.0), fp)
	if alive:
		gore(z, p, str(fx.get("gore", "none")), at, final)
	if fp:
		var R: Array = fx.get("rumble", []) as Array
		var rs: float = float(cfg().get("rumble_scale", 1.0)) * (1.0 if final else 0.6)
		if R.size() >= 3:
			Totenglocke.rumble(p, float(R[0]) * rs, float(R[1]) * rs, float(R[2]))
		var K: Array = fx.get("shake", []) as Array
		if K.size() >= 4 and p.has_method(&"kick_camera"):
			var m: float = 1.0 if final else 0.6
			p.kick_camera(float(K[0]) * m, float(K[1]) * m * (1.0 if randf() < 0.5 else -1.0), 0.0, 9.0, float(K[2]) * m, float(K[3]) * m)


## A gun move fires: the gun's own sound and flash (the rounds were spent by the rules), on every machine.
static func _fire(p: Player, lk: Look, fx: Dictionary, at: Vector3) -> void:
	var S: Dictionary = cfg().get("sounds", {}) as Dictionary
	if lk.fp and p.weapons != null:
		var w: WeaponInstance = p.weapons.current()
		if w != null and p.weapons.has_method(&"_fire_key"):
			AudioDirector.play_2d(str(p.weapons.call(&"_fire_key", w)), float(S.get("fire_db", -2.0)))
		if p.weapons.has_method(&"_on_shot_fx"):
			p.weapons.call(&"_on_shot_fx", 0.05)
		return
	var rb: Node = p.get(&"remote_body") as Node
	var wid: StringName = &""
	if p.weapons != null and p.weapons.current() != null:
		wid = p.weapons.current().id
	if rb != null and rb.has_method(&"fire") and wid != &"":
		rb.call(&"fire", 0, wid, p.global_position + Vector3.UP * 1.3, at)


## Blood by the Gore setting (GLSettings "gore": off nothing; low the dust only; full the blood, GoreFx). No new
## dismemberment: a takedown's gore is what a hit of its kind already shows.
static func gore(z: Zombie, p: Node3D, kind: String, at: Vector3, final: bool) -> void:
	var G: Dictionary = (cfg().get("gore", {}) as Dictionary).get(kind, {}) as Dictionary
	if G.is_empty() or ZombieGore.level() == "off":
		return
	var away: Vector3 = (at - p.global_position)
	away.y = 0.0
	away = away.normalized() if away.length_squared() > EPS else Vector3.FORWARD
	if bool(G.get("glass", false)):
		Totenglocke.burst(z, at, Color(0.75, 0.9, 1.0), 14 if final else 6, 3.0, away)
	if not ZombieGore.blood_allowed():
		return
	var taker: Player = p as Player
	if final and taker != null and taker.weapons != null and taker.weapons.blood != null:
		taker.weapons.blood.takedown()   # T-386: blood on the gun and the knife in the taker's own hands
	if bool(G.get("through", false)):
		# a gun move: the shot's own hit (the weapon's class decides what it leaves, as any bullet)
		var wid: StringName = &""
		var up: bool = false
		var pl: Player = p as Player
		if pl != null and pl.weapons != null and pl.weapons.current() != null:
			wid = pl.weapons.current().id
			up = pl.weapons.current().upgraded
		Effects.zombie_hit(at, -away, wid, up)
	else:
		Effects.blood(at, away)   # the knife's and the shove's own blood (WeaponHolder's melee hit)
	if kind == "stab" or kind == "slash":
		# T-412 (the owner: "more gore with knife take downs"): the blade going in opens its cut on every beat (KnifeGore:
		# the stretched crater, the spray); the last one is a knife kill (the artery, blood on the lens) and the blade
		# coming out a gush a moment later
		var wid: StringName = taker.weapons.melee_id if taker != null and taker.weapons != null else &"trench_knife"
		KnifeGore.on_hit(z, final, p, away, wid, KnifeAnim.STAB if kind == "stab" else KnifeAnim.SLASH)
		if final and p.is_inside_tree():
			var pull_s: float = float((cfg().get("gore", {}) as Dictionary).get("pull_out_s", 0.22))
			var wz: WeakRef = weakref(z)   # (either may be gone by then: a pooled body freed, a player left)
			var wp: WeakRef = weakref(p)
			p.get_tree().create_timer(pull_s).timeout.connect(func() -> void:
				var z2: Zombie = wz.get_ref() as Zombie
				var p2: Player = wp.get_ref() as Player
				if z2 != null and p2 != null:
					KnifeGore.pull_out(z2, p2, wid))
		return
	var gfx: Node = Effects.gore
	if gfx == null or not is_instance_valid(gfx) or not final:
		return
	if int(G.get("chunks", 0)) > 0:
		gfx.call(&"chunks", at, away, int(G["chunks"]))
	if bool(G.get("spurt", false)):
		var nk: Node3D = z.bone_attachment("Neck")
		if nk != null:
			gfx.call(&"spurt", nk)


static func _play(p: Player, key: String, db: float, fp: bool) -> void:
	_play_at(p, key, p.global_position + Vector3.UP * 1.3, db, fp)


static func _play_at(_p: Player, key: String, at: Vector3, db: float, fp: bool) -> void:
	if not AudioDirector.has_sound(key):
		return
	if fp:
		AudioDirector.play_2d(key, db)
	else:
		AudioDirector.play_3d(key, at, db)


## The slow beat on a chain's last link (Takedowns.last_link: no other body in the chain radius at the impact), from
## slowmo.min_links links; Totenglocke.hitstop refuses online and never stacks.
static func _slowmo(p: Player) -> void:
	var SM: Dictionary = cfg().get("slowmo", {}) as Dictionary
	var st: Takedowns.State = Takedowns.state_of(p)
	if st == null or not st.last_link or st.chain + 1 < int(SM.get("min_links", 2)) or not p.is_inside_tree():
		return
	var T: Dictionary = Takedowns.sec("timing")   # the beat's numbers are the rules' (takedowns.json timing)
	Totenglocke.hitstop(p.get_tree(), float(T.get("last_link_slowmo", 0.45)), float(T.get("last_link_slowmo_s", 0.35)))


# ================================================================== the world, the third person

static func _mover_fwd(p: Node3D, z: Node3D) -> Vector3:
	var to: Vector3 = z.global_position - p.global_position
	to.y = 0.0
	if to.length_squared() < EPS:
		to = -p.global_basis.z
		to.y = 0.0
	return to.normalized() if to.length_squared() > EPS else Vector3.FORWARD


## A world move's spot (the wall, table, ledge, fire or window it uses), or null.
static func _world_spot(z: Zombie, move: Dictionary) -> Variant:
	if str(move.get("kind", "")) != "world":
		return null
	for n: Variant in move.get("needs", []) as Array:
		var s: String = str(n)
		if s.begins_with("spot:"):
			var spots: Dictionary = Takedowns.spots_near(z, float(Takedowns.sec("pick").get("world_reach_m", 1.6)))
			return spots.get(s.substr(5), null)
	return null


## The body other cameras see: a remote mover's or a bot's RemoteBody, or the local human's own outside body made for
## the cinematic camera (a Player built local has none: local_body).
static func body_of(p: Player) -> Node:
	if p == null:
		return null
	if p.remote_body != null:
		return p.remote_body
	return local_body(p, false)


## The local human's outside body for the cinematic camera (and the captures' second camera), made on first use and
## kept hidden between moves.
static func local_body(p: Player, make: bool) -> RemoteBody:
	if p == null or p.remote_body != null:
		return null
	if p.has_meta(BODY_META):
		var rb: RemoteBody = (p.get_meta(BODY_META) if is_instance_valid(p.get_meta(BODY_META)) else null) as RemoteBody
		if rb != null and is_instance_valid(rb):
			return rb
	if not make or not p.is_inside_tree():
		return null
	var nb: RemoteBody = RemoteBody.new()
	nb.name = "TakedownBody"
	p.add_child(nb)
	nb.setup(p.character_id, p.player_id)
	nb.visible = false
	p.set_meta(BODY_META, nb)
	return nb


## A remote mover's (or a bot's) RemoteBody: both hands to the body on the first-person anchor curves.
static func _tp_pose(p: Player, lk: Look, delta: float) -> void:
	var rb: Node = body_of(p)
	if rb == null or not rb.has_method(&"takedown_hands"):
		return
	var own: RemoteBody = local_body(p, false)
	if own != null and own == rb and own.visible:
		own.update_pose(delta, 0.0, 0.0, 0)   # nobody else poses the local human's outside body
	var z: Zombie = lk.body
	var alive: bool = z != null and is_instance_valid(z) and z.is_active() and z.state != Zombie.State.DEAD
	var ar: float = anchor_at(lk.row, "rh", lk.k)
	var al: float = anchor_at(lk.row, "lh", lk.k) if str(lk.row.get("lh_bone", "")) != "" else 0.0
	var rh: Vector3 = contact_point(z, p, lk.row) if alive else Vector3.INF
	var lh: Vector3 = _bone_point(z, p, str(lk.row.get("lh_bone", "Chest")), lk.row.get("lh_off", [0, 0, 0]) as Array) if alive and al > 0.0 else Vector3.INF
	rb.call(&"takedown_hands", rh, ar if alive else 0.0, lh, al if alive else 0.0, lk.k)


## The cinematic camera's shot for a move (shots.<id> over shots.default).
static func shot(move_id: StringName) -> Dictionary:
	var S: Dictionary = cfg().get("shots", {}) as Dictionary
	var out: Dictionary = (S.get("default", {}) as Dictionary).duplicate()
	out.merge(S.get(String(move_id), {}) as Dictionary, true)
	return out


## Tests: the screen distance between the item's tip and the contact at the last pose, in pixels at a 720 high view.
static func align_error_px(p: Player) -> float:
	var lk: Look = look_of(p)
	if lk == null or not lk.tip_screen.is_finite() or not lk.contact_screen.is_finite() or p.camera == null:
		return INF
	var h: float = maxf(1.0, p.camera.get_viewport().get_visible_rect().size.y)
	return lk.tip_screen.distance_to(lk.contact_screen) * REF_H / h
