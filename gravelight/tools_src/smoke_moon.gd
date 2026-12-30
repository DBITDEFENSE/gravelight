extends "res://gravelight/tools_src/smoke_m4d_u10_base.gd"
## T-617 to T-620: the rebuilt Moon, played headless. The dead can walk from the airlock to every place out on the
## plain and round the furniture inside; nothing stands in a machine's way; the glass is overhead; the ground carries a
## body everywhere; every launch plate lands its man where it says; the hut, the posts and the rover give air and the
## plain takes it; the rover drives, climbs out of the great crater, rams the dead and lets one off; the numbers come up
## near whoever is out there; a meteor falls on the ground, not on y = 0.
## Usage: godot --headless --fixed-fps 60 --audio-driver Dummy --path . res://gravelight/tools_src/smoke_moon.tscn


func _init() -> void:
	TAG = "moon"


func _walk(a: Vector3, b: Vector3, bits: int = 0xffffffff) -> float:
	var path: PackedVector3Array = NavigationServer3D.map_get_path(_map.get_world_3d().navigation_map, a, b, true, bits)
	return path[path.size() - 1].distance_to(b) if not path.is_empty() else INF


func _body() -> void:
	for n: Node in _map.get_node("Gameplay").get_children():
		if n is BuyDoor:
			(n as BuyDoor).open(0)
	await _frames(90)
	# --- the ground, and the way to everything on it
	_check(MoonGround.at(Vector3(34, 0, 131), 0.0) < -4.0, "the great crater is %.1f m deep" % MoonGround.at(Vector3(34, 0, 131)))
	var from: Vector3 = Vector3(0, 0.1, 63)
	var goals: Dictionary = {"the halt": MoonGround.on(-45, 158), "the lander": MoonGround.on(67, 124), "the sun farm": MoonGround.on(-62, 114.6),
		"the drill": MoonGround.on(34, 128), "in the hut": Vector3(-34, 0.6, 139), "the sample place": MoonGround.on(0, 105.5)}
	for i: int in MoonPlaces.AIR.size():
		goals["air post %d" % i] = MoonGround.on(MoonPlaces.AIR[i][0], MoonPlaces.AIR[i][1] - 1.5)
	for r: Array in MoonPlaces.PADS:
		goals[str(r[0])] = MoonGround.on(r[1][0], r[1][1])
		goals[str(r[0]) + " lands"] = MoonGround.on(r[2][0], r[2][1])
	for s: Array in MoonPlaces.SPAWNS:
		goals["rise %s" % str(s)] = MoonGround.on(s[0], s[1])
	var lost: PackedStringArray = []
	for k: String in goals:
		var off: float = _walk(from, goals[k])
		if off > 1.6:
			lost.append("%s (%.1f m short)" % [k, off])
	_check(lost.is_empty(), "the dead walk from the airlock to all %d places%s" % [goals.size(), "" if lost.is_empty() else ": NOT " + ", ".join(lost)])
	# --- indoors: every machine, wall gun, box and door still walked up to
	lost = []
	var asked: int = 0
	for n: Node in _map.get_node("Gameplay").get_children():
		var it: Interactable = n as Interactable
		if it == null or not it is Node3D or it.global_position.z > 60.0:
			continue
		asked += 1
		var at: Vector3 = Vector3(it.global_position.x, 0.1, it.global_position.z)
		var near: Vector3 = NavigationServer3D.map_get_closest_point(_map.get_world_3d().navigation_map, at)
		if Vector2(near.x - at.x, near.z - at.z).length() > 2.0 or _walk(Vector3(0, 0.1, 6), at) > 2.3:
			lost.append("%s (%.1f m) at %s" % [n.name, _walk(Vector3(0, 0.1, 6), at), str(at.snapped(Vector3.ONE * 0.1))])
	_check(asked > 15 and lost.is_empty(), "indoors %d things to use are walked up to%s" % [asked, "" if lost.is_empty() else ": NOT " + ", ".join(lost)])
	# --- nothing new stands inside a thing to use
	lost = []
	var space: PhysicsDirectSpaceState3D = _map.get_world_3d().direct_space_state
	for n: Node in _map.get_node("Gameplay").get_children():
		if not n is Interactable:
			continue
		var q: PhysicsPointQueryParameters3D = PhysicsPointQueryParameters3D.new()
		q.position = (n as Node3D).global_position + Vector3.UP * 0.7
		q.collision_mask = 1
		for hit: Dictionary in space.intersect_point(q):
			if String((hit["collider"] as Node).get_parent().name) in ["MoonBase", "MoonPlaces"]:
				lost.append(String(n.name))
	_check(lost.is_empty(), "no new furniture stands in a machine%s" % ("" if lost.is_empty() else ": " + ", ".join(lost)))
	# --- a body stands on the plain, all over it
	lost = []
	for p: Array in [[-70, 70], [-60, 150], [0, 90], [20, 150], [84, 90], [60, 170], [34, 125], [-20, 113], [88, 170], [-78, 176]]:
		await _tp(MoonGround.on(p[0], p[1], 0.6))
		await _until(func() -> bool: return _p.is_on_floor(), 3.0)
		if absf(_p.global_position.y - MoonGround.height(_p.global_position.x, _p.global_position.z)) > 0.35:
			lost.append("%s at %.1f" % [str(p), _p.global_position.y - MoonGround.height(_p.global_position.x, _p.global_position.z)])
	_check(lost.is_empty(), "the ground carries a body in ten places%s" % ("" if lost.is_empty() else ": NOT " + ", ".join(lost)))
	# --- the plates
	for r: Array in MoonPlaces.PADS:
		var pad: JumpPad = _map.find_child(str(r[0]), true, false) as JumpPad
		await _tp(pad.global_position + Vector3(0, 0.06, 0))
		await _until(func() -> bool: return pad.launches > 0, 2.0)
		await _frames(30)
		var top: float = -99.0
		var t: float = 0.0
		while t < pad.flight_s + 2.0 and not _p.is_on_floor():
			top = maxf(top, _p.global_position.y)
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
		var off: float = Vector2(_p.global_position.x - pad.target.x, _p.global_position.z - pad.target.z).length()
		_check(pad.launches > 0 and off < 4.0, "%s: up to %.0f m, down %.1f m from its mark" % [r[0], top, off])
	# --- air
	GameState.god_mode = false
	await _tp(MoonGround.on(20, 104, 0.1))
	await _secs(1.0)
	_check(_p.in_vacuum, "no air on the plain")
	await _tp(Vector3(-34, 0.6, 139))
	await _secs(0.5)
	_check(not _p.in_vacuum, "air in the hut")
	await _tp(MoonGround.on(6, 131, 0.1))
	await _secs(0.5)
	_check(not _p.in_vacuum, "air at a post out on the plain")
	GameState.god_mode = true
	# --- the rover
	var m: MoonBuggy = _first(&"moon_buggies") as MoonBuggy
	_check(get_tree().get_nodes_in_group(&"moon_buggies").size() == MoonPlaces.ROVERS.size(), "every rover stands ready")
	await _tp(m.global_position + Vector3(-1.9, 0.1, 0))
	_check(m.can_use(_p) and m.prompt_for(_p).contains("rover"), "it can be driven: %s" % m.prompt_for(_p))
	m.on_use(_p)
	await _until(func() -> bool: return m.seated(), 3.0)
	_check(m.seated() and _p.carry == m, "in the seat")
	m.input_override = Vector3(0, 1, 0)
	await _secs(3.0)
	_check(m.speed > 7.0 and m.global_position.distance_to(m.home_pos) > 12.0, "it drives: %.1f m/s, %.0f m from its stand" % [m.speed, m.global_position.distance_to(m.home_pos)])
	_check(not _p.in_vacuum, "whoever drives it breathes")
	# to the drill and out again: steered at marks
	var worst: float = 0.0
	var back: float = 0.0
	var still: float = 0.0
	for goal: Vector3 in [MoonGround.on(24, 108), MoonGround.on(38, 124), MoonGround.on(50, 138), MoonGround.on(56, 156), MoonGround.on(10, 146), MoonGround.on(-10, 152), MoonGround.on(2, 124)]:
		var t2: float = 0.0
		while t2 < 22.0 and Vector2(m.global_position.x - goal.x, m.global_position.z - goal.z).length() > 5.5:
			var to: Vector3 = goal - m.global_position
			var turn: float = wrapf(atan2(-to.x, -to.z) - m.rotation.y, -PI, PI)
			m.input_override = Vector3(clampf(-turn * 1.8, -1.0, 1.0), 0.12 if absf(turn) > 0.9 and m.speed > 3.0 else 0.7, 0)
			worst = maxf(worst, m.global_position.y - MoonGround.height(m.global_position.x, m.global_position.z))
			still = still + get_physics_process_delta_time() if absf(m.speed) < 0.7 else 0.0
			if back <= 0.0 and still > 0.8:
				back = 3.0
			if back > 0.0:   # against a rock: back off in a bend, then on past it
				back -= get_physics_process_delta_time()
				m.input_override = Vector3(1.0, -1.0, 0) if back > 1.4 else Vector3(-0.7, 0.8, 0)
			await get_tree().physics_frame
			t2 += get_physics_process_delta_time()
		_check(Vector2(m.global_position.x - goal.x, m.global_position.z - goal.z).length() <= 6.0, "driven to (%.0f, %.0f) in %.0f s, ground %.1f, now at %s, %.1f m/s, on floor %s" % [goal.x, goal.z, t2, goal.y, str(m.global_position.snapped(Vector3.ONE * 0.1)), m.speed, str(m.is_on_floor())])
	_check(m.global_position.y - MoonGround.height(m.global_position.x, m.global_position.z) > -0.4 and m.refusals == 0, "never through the ground, never turned back (highest hop %.1f m, %d refusals, health %.0f)" % [worst, m.refusals, m.health])
	# one of the dead in front of it
	m.input_override = Vector3.ZERO
	await _until(func() -> bool: return absf(m.speed) < 0.5, 8.0)
	m.global_position = MoonGround.on(3, 78, 0.1)   # (on the trodden way, where no boulder lies)
	m.rotation.y = atan2(-15.0, -20.0)
	m._last_ok = m.global_position
	await _frames(5)
	var ahead: Vector3 = m.global_position - m.global_basis.z * 12.0
	var z: Zombie = await _zombie_at(MoonGround.lie(ahead) + Vector3.UP * 0.1)
	m.input_override = Vector3(0, 1, 1)
	await _until(func() -> bool: return m.tramples > 0, 5.0)
	_check(z != null and m.tramples > 0, "it rams the dead (%d)" % m.tramples)
	m.input_override = Vector3.ZERO
	await _until(func() -> bool: return absf(m.speed) < 0.3, 10.0)
	m.dismount_wanted = true
	await _until(func() -> bool: return m.rider == null, 4.0)
	await _until(func() -> bool: return _p.is_on_floor(), 3.0)
	_check(m.rider == null and _p.carry == null and Vector2(_p.global_position.x - m.global_position.x, _p.global_position.z - m.global_position.z).length() > 1.2, "off it, beside it")
	# --- where the numbers come up
	await _tp(MoonGround.on(-45, 158, 0.1))
	var far: int = 0
	var got: int = 0
	for i: int in 40:
		var sp: ZombieSpawn = _dir.call("_choose_spawn") as ZombieSpawn
		if sp == null:
			continue
		got += 1
		if sp.zone_id == &"C_YARD" and sp.global_position.distance_to(_p.global_position) > MoonPlaces.SPAWN_REACH + 1.0:
			far += 1
	_check(got > 20 and far == 0, "out at the halt %d of 40 draws have a place, none of the plain's from afar" % got)
	# --- a meteor
	var ms: Node = _first(&"meteor_shower")
	if ms != null:
		ms.call("incoming", Vector3(34, 0, 131))
		await _secs(2.5)
		var marks: Array = ms.get("_marks")
		_check(not marks.is_empty() and absf((marks.back()[0] as Node3D).global_position.y - MoonGround.height(34, 131)) < 0.3, "a meteor strikes the crater's floor, not the air above it")
