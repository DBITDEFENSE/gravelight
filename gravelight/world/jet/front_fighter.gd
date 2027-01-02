extends Node
## One repaired wing, two airfields. Both ends of each strip remain usable.
## Never tow the plane on a flyover. Only an accepted rollout changes its dock.
var hub: JetHub
var jet: Ho229Airframe
var cfg: Dictionary
var docks: Array[Transform3D] = []
var strips: Array[Dictionary] = []
var _launch: Array[Transform3D] = []
var _exit: Array[Vector3] = []
var _wingmen: Array[Array] = []
var dock := 0
var _reserved := {}
var _reserved_at := -1


func setup(h: JetHub, plane: Ho229Airframe, links: Dictionary) -> void:
	hub = h
	jet = plane
	cfg = GLData.load_json("res://data/gravelight/front_fighter.json")
	var apron := GLData.load_json("res://data/gravelight/front_strip.json")
	var r: Array = links.strip_rect
	var start := Vector3(r[0], 0, r[1] + r[3] * 0.5)
	strips.append(jet.runway())
	strips.append({"center": start + Vector3.RIGHT * r[2] * 0.5, "dir": Vector3.RIGHT, "length": r[2], "width": r[3]})
	for side in strips.size():
		strips[side]["airport"] = cfg.airports[side]
		strips[side]["side"] = side
	_launch.append(jet.flight_start_transform())
	_launch.append(Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), start + Vector3.RIGHT * cfg.threshold_m))
	docks.append(jet.global_transform)
	docks.append(Transform3D(Basis(Vector3.UP, deg_to_rad(cfg.valley_yaw)), ClimbLink._v3(apron.fighter)))
	_exit.append(ClimbLink._v3(cfg.home_pilot))
	_exit.append(ClimbLink._v3(apron.pilot))
	_wingmen = [cfg.home_wingmen, apron.wingmen]
	park(0)


func strip(side: int) -> Dictionary:
	return strips[side]


func takeoff(side: int) -> Transform3D:
	return _launch[side]


func exit_point(side: int) -> Vector3:
	return _exit[side]


func closest(point: Vector3) -> int:
	return 0 if point.distance_squared_to(strips[0].center) < point.distance_squared_to(strips[1].center) else 1


func runway_busy(side: int) -> bool:
	for f: Node in hub.flights.values():
		if not is_instance_valid(f):
			continue
		var p := (f.pilot if is_instance_valid(f.pilot) else null) as Player
		if is_instance_valid(p) and p.global_position.y < float(cfg.taxi_clearance_m) and JetRules.on_strip(p.global_position, strips[side], 6.0, cfg.rollout_allowance_m):
			return true
	return false


func park(side: int) -> void:
	dock = side
	jet.global_transform = docks[side]
	jet.takeoff_pos = takeoff(side).origin
	jet.takeoff_yaw_deg = rad_to_deg(takeoff(side).basis.get_euler().y)
	jet.runway_length_m = strips[side].length
	jet.runway_width_m = strips[side].width
	jet.runway_end = strips[side].center - strips[side].dir * (strips[side].length * 0.5)
	jet.reset_physics_interpolation()


## In the circuit, select the nearer runway with hysteresis. Outside the
## circuit give the straight approach its strip, even when the other lies
## closer behind the cockpit. Once landing assist engages its choice holds.
static func select_strip(sites: Array[Dictionary], here: int, pos: Vector3, facing: Vector3, tuning: Dictionary) -> int:
	var forward := Vector3(facing.x, 0.0, facing.z).normalized()
	var best := here
	var score := INF
	for i in sites.size():
		var runway: Dictionary = sites[i]
		var delta: Vector3 = runway.center - pos
		delta.y = 0
		var axis: Vector3 = runway.dir
		var dist := delta.length()
		if JetRules.on_strip(pos, runway):
			return i
		if absf(delta.dot(axis.cross(Vector3.UP))) <= float(tuning.final_width_m) and absf(forward.dot(axis)) > 0.90 and delta.dot(forward) > 0.0:
			return i
		if i != here:
			dist += float(tuning.switch_margin_m)
		if dist < score:
			score = dist
			best = i
	return best


func guide(f: JetFlight) -> void:
	if f.airframe != jet or f.phase != JetFlight.Phase.AIR:
		return
	var mod := JetMods.find(f, &"JetLandingMod") as JetLandingMod
	if mod != null and mod.engaged:
		return
	f.strip = strips[select_strip(strips, f.strip.get("side", dock), f.s.pos, f.s.fwd(), cfg)]


## Remote confirmations must describe a plausible stop, not arbitrary
## coordinates. The reliable event can follow a final on-foot position.
func confirmed(p: Player, xf: Transform3D) -> bool:
	return is_instance_valid(p) and arrival_matches(p.global_position, xf)


func arrival_matches(actual: Vector3, xf: Transform3D) -> bool:
	if not actual.is_finite() or not xf.is_finite():
		return false
	var at := xf.origin
	var side := closest(at)
	if absf(at.y - strips[side].center.y) > 3.0 or not JetRules.on_strip(at, strips[side], cfg.taxi_clearance_m, cfg.rollout_allowance_m):
		return false
	return actual.distance_to(at) <= float(cfg.reported_end_range_m) or actual.distance_to(exit_point(side)) < float(cfg.launch_range_m)


## Unload off the concrete. Turnaround crew and subsequent wingmen use the
## same physical runway, so leave room even for back-to-back arrivals.
func unload(p: Player, side: int) -> Vector3:
	var frame := Engine.get_physics_frames()
	if frame != _reserved_at:
		_reserved.clear()
		_reserved_at = frame
	if _reserved.has(p.player_id):
		return _reserved[p.player_id]
	var space := p.get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.height = 1.8
	body.radius = 0.36
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = body
	q.collision_mask = 1 | 2 | 4 | (1 << 8)
	q.exclude = [p.get_rid()]
	var spots: Array[Vector3] = []
	if p.is_bot:
		for a: Array in _wingmen[side]:
			spots.append(ClimbLink._v3(a))
	for offset in [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		spots.append(exit_point(side) + offset * cfg.exit_gap_m)
	for at in spots:
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN, 1)
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			continue
		var foot: Vector3 = hit.position + Vector3.UP * 0.05
		q.transform = Transform3D(Basis.IDENTITY, foot + Vector3.UP * 0.9)
		if _reserved.values().has(foot) or not space.intersect_shape(q, 1).is_empty():
			continue
		_reserved[p.player_id] = foot
		return foot
	return exit_point(side)


func net_park(side: int, wait: float) -> void:
	park(side)
	hub.set_turnaround(jet, wait)


func resync(peer: int) -> void:
	var map := hub.get_parent()
	Net._rpc_world.rpc_id(peer, String(map.get_path_to(self)), &"net_park", [dock, hub.ready_in(jet)])
	for pid: int in hub.flights:
		var f: Node = hub.flights[pid]
		if is_instance_valid(f) and is_instance_valid(f.airframe):
			Net._rpc_world.rpc_id(peer, String(map.get_path_to(hub)), &"net_start", [pid, String(map.get_path_to(f.airframe))])


func drop(p: Player) -> void:
	var f: Node = hub.flights.get(p.player_id)
	if not is_instance_valid(f):
		return
	var at := dock
	if f is JetFlight and p.is_bot and f.airframe.is_in_group(&"front_escort"):
		# A human reclaiming their seat from an AI never inherits its flight.
		at = closest(f.airframe.global_position)
		f._finish(false)
	elif f.airframe == jet:
		hub.net_end(p.player_id, false, Transform3D.IDENTITY)
		hub._host_end(p.player_id, jet, false, Transform3D.IDENTITY)
	else:
		return
	p.global_position = unload(p, at)
	p.velocity = Vector3.ZERO
	if p.interp != null:
		p.interp.snap(float(Time.get_ticks_msec()), p.global_position, p.rotation.y)
	p.reset_physics_interpolation()
