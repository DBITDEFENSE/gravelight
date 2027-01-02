class_name TakedownCamera
extends RefCounted
## UPDATE 27 section 1 (T-361): the setting "Takedown camera: first person / cinematic" (`takedown_camera`). First
## person is the default: nothing here runs. Cinematic cuts to a quick third-person angle for the big moves only (a
## kind in takedowns.json camera.big_kinds, or a move of camera.big_min_seconds or longer), and only when it is safe and
## clear:
##   - the camera's spot (camera.distance_m behind and side_m beside the mover, height_m up) is ray-checked from the
##     mover's eye on camera.wall_mask with wall_pad_m to spare, and the body must be in clear sight from it: never
##     inside a wall (no clear spot = first person);
##   - online it never cuts out while a zombie stands within camera.threat_radius_m inside the rear arc
##     (threat_rear_arc_deg) behind the mover, or another player is that near (the shot could hide them); a threat that
##     turns up during the move cuts straight back to first person.
## The local player only; the camera is a Camera3D of its own beside the mover, made current for the move, then the
## player's own camera is current again. T-362's takedown_fx.json `camera` block overrides the numbers (the shots'
## look); the mover's third-person pose in the shot is the RemoteBody's (T-362).

const META: StringName = &"takedown_camera"
const MODE_FIRST: String = "first_person"
const MODE_CINEMATIC: String = "cinematic"
## A camera closer than this to its own spot is no shot.
const EPS: float = 0.0001


static func cfg() -> Dictionary:
	var c: Dictionary = (Takedowns.sec("camera") as Dictionary).duplicate()
	var fx: Dictionary = GLData.table("takedown_fx").get("camera", {}) as Dictionary
	c.merge(fx, true)
	return c


static func mode() -> String:
	var C: Dictionary = cfg()
	var m: String = str(GLSettings.values.get(str(C.get("setting", "takedown_camera")), MODE_FIRST))
	return m if (C.get("modes", [MODE_FIRST, MODE_CINEMATIC]) as Array).has(m) else MODE_FIRST


## Pure: is this move a big one (the cinematic's moves)?
static func is_big(move: Dictionary, seconds: float) -> bool:
	var C: Dictionary = cfg()
	return (C.get("big_kinds", []) as Array).has(str(move.get("kind", ""))) or seconds >= float(C.get("big_min_seconds", 0.9)) - EPS


## True while it would hide danger: online, a zombie (not the body) within threat_radius_m inside the rear arc behind
## the mover, or another player within that radius.
static func threat_behind(p: Player, body: Node3D) -> bool:
	if Net.session == null or p == null or not p.is_inside_tree():
		return false
	var C: Dictionary = cfg()
	var r: float = float(C.get("threat_radius_m", 8.0))
	var half: float = float(C.get("threat_rear_arc_deg", 160.0)) * 0.5
	var fwd: Vector3 = -p.global_basis.z
	for o: Variant in Takedowns._director_zombies(p):
		var z: Zombie = o as Zombie
		if z == null or z == body or not z.is_active():
			continue
		var to: Vector3 = z.global_position - p.global_position
		if to.length() > r:
			continue
		var ang: float = rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z)))
		if absf(ang) >= 180.0 - half:
			return true
	for n: Node in p.get_tree().get_nodes_in_group(&"players"):
		var o2: Player = n as Player
		if o2 != null and o2 != p and o2.is_alive() and o2.global_position.distance_to(p.global_position) <= r:
			return true
	return false


## The camera's spot for `p` looking at `body`, or null (no clear spot: first person).
static func spot(p: Player, body: Node3D) -> Variant:
	var C: Dictionary = cfg()
	var fwd: Vector3 = Takedowns._flat_fwd(p)
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var at: Vector3 = p.global_position - fwd * float(C.get("distance_m", 2.6)) + right * float(C.get("side_m", 1.4)) + Vector3.UP * float(C.get("height_m", 1.7))
	if not p.is_inside_tree():
		return at
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var eye: Vector3 = Takedowns._eye(p)
	var pad: float = float(C.get("wall_pad_m", 0.3))
	var mask: int = int(C.get("wall_mask", 1))
	var excl: Array[RID] = [p.get_rid()]
	if body is CollisionObject3D:
		excl.append((body as CollisionObject3D).get_rid())
	var past: Vector3 = at + (at - eye).normalized() * pad
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, past, mask, excl)).is_empty():
		return null
	var look: Vector3 = body.global_position + Vector3.UP * float(C.get("look_h_m", 1.1))
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(at, look, mask, excl)).is_empty():
		return null
	return at


## Pure-ish: would the cinematic cut out for this move now?
static func wants(p: Player, st: Takedowns.State) -> bool:
	if mode() != MODE_CINEMATIC or p == null or not p.is_local or p.is_bot or st == null or st.target == null:
		return false
	if not is_big(st.move, st.seconds) or threat_behind(p, st.target):
		return false
	return spot(p, st.target) != null


static func begin(p: Player, st: Takedowns.State) -> void:
	st.cinematic = false
	if not wants(p, st) or p.get_parent() == null:
		return
	var cam: Camera3D = Camera3D.new()
	cam.name = "TakedownCamera"
	cam.fov = p.camera.fov if p.camera != null else cam.fov
	p.get_parent().add_child(cam)
	p.set_meta(META, cam)
	_place(p, st, cam)
	cam.current = true
	if p.remote_body != null:
		p.set_meta(&"takedown_camera_body", p.remote_body.visible)
		p.remote_body.visible = true
	st.cinematic = true


static func _place(p: Player, st: Takedowns.State, cam: Camera3D) -> bool:
	var at: Variant = spot(p, st.target) if st.target != null and is_instance_valid(st.target) else null
	if at == null:
		return false
	cam.global_position = at as Vector3
	var look: Vector3 = st.target.global_position + Vector3.UP * float(cfg().get("look_h_m", 1.1))
	if (look - cam.global_position).length_squared() > EPS:
		cam.look_at(look, Vector3.UP)
	return true


## Each tick while the move runs: the shot follows; a threat behind or a wall in the way cuts back to first person.
static func tick(p: Player, st: Takedowns.State, delta: float) -> void:
	if not st.cinematic:
		return
	var cam: Camera3D = (p.get_meta(META, null) if is_instance_valid(p.get_meta(META, null)) else null) as Camera3D
	if cam == null or not is_instance_valid(cam) or not st.active or threat_behind(p, st.target) or not _place(p, st, cam):
		finish(p, st)
		return
	if p.remote_body != null and p.remote_body.has_method(&"update_pose"):
		p.remote_body.update_pose(delta, 0.0, 0.0, 0)


static func finish(p: Player, st: Takedowns.State) -> void:
	if p == null:
		return
	if st != null:
		st.cinematic = false
	var cam: Camera3D = p.get_meta(META, null) as Camera3D if p.has_meta(META) else null
	if cam != null and is_instance_valid(cam):
		cam.queue_free()
	if p.has_meta(META):
		p.remove_meta(META)
		if p.camera != null:
			p.camera.current = true
	if p.has_meta(&"takedown_camera_body"):
		if p.remote_body != null:
			p.remote_body.visible = bool(p.get_meta(&"takedown_camera_body"))
		p.remove_meta(&"takedown_camera_body")
