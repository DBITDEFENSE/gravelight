extends Node
## T-647: do zombies with weight in their walk still get everywhere? Twenty of every tier hunt a player who is moved to a
## new place on the navmesh every few seconds; printed: how many were on him in time, how long they took, how often one
## had to step round something it was stuck on. The same places with the old walk: --old.
##   Godot --headless ... res://gravelight/tools_src/walk_soak.tscn -- [--map=res://...] [--spawn=x,y,z | start] [--old] [--stops=10]
const TIERS: Array = [&"shamble", &"walk", &"jog", &"run", &"sprint"]
var _map_path: String = "res://gravelight/maps/map02_totenhafen/map02.tscn"
var _spawn: Vector3 = Vector3(17, 0, 38)
var _stops: int = 10
var _old: bool = false


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--map="): _map_path = a.substr(6)
		elif a == "--spawn=start":
			_spawn = Vector3.INF
		elif a.begins_with("--spawn="):
			var f: PackedFloat64Array = a.substr(8).split_floats(",")
			_spawn = Vector3(f[0], f[1], f[2])
		elif a.begins_with("--stops="): _stops = int(a.substr(8))
		elif a == "--old": _old = true
	ProfileSave.path = "user://_qa_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.values["bot_local_ai"] = false
	GameState.bot_count = 0
	(GLData.table("enemies")["walk_physics"] as Dictionary)["enabled"] = not _old
	GameState.god_mode = true
	_run.call_deferred()


func _run() -> void:
	var tree: SceneTree = get_tree()
	var map: Node3D = (load(_map_path) as PackedScene).instantiate() as Node3D
	tree.root.add_child(map)
	tree.current_scene = map
	var p: Player = null
	var dir: ZombieDirector = null
	while p == null or dir == null:
		await tree.physics_frame
		p = map.get_node_or_null("Player1") as Player
		dir = map.get_node_or_null("ZombieDirector") as ZombieDirector
	p.set_process_unhandled_input(false)
	RoundManager.stop()
	for n: Node in tree.get_nodes_in_group(&"doors"):
		if n is BuyDoor:
			(n as BuyDoor).open(0)
	RoundManager.debug_set_round(20)
	RoundManager.stop()
	Engine.time_scale = 4.0
	for i: int in 420:
		await tree.physics_frame
	var nav: RID = p.get_world_3d().navigation_map
	seed(647)
	var at: Vector3 = NavigationServer3D.map_get_closest_point(nav, _spawn if _spawn != Vector3.INF else p.global_position)
	p.global_position = at + Vector3.UP * 0.1
	p.set_physics_process(false)
	dir.spawn_burst([at, at + Vector3(1.5, 0, 0), at + Vector3(-1.5, 0, 0), at + Vector3(0, 0, 1.5)], 20)
	var zs: Array[Zombie] = dir.active_zombies()
	print("[soak] %d zombies at %s" % [zs.size(), at])
	for i: int in zs.size():
		zs[i].debug_set_tier(TIERS[i % TIERS.size()])
	for i: int in 200:
		await tree.physics_frame
	var came: int = 0
	var of: int = 0
	var took: Dictionary = {}
	var steps: int = 0
	var ticks_ms: float = 0.0
	for s: int in _stops:
		var here: Vector3 = p.global_position
		var goal: Vector3 = Vector3.INF
		for t: int in 400:
			var c: Vector3 = NavigationServer3D.map_get_closest_point(nav, here + Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * randf_range(10.0, 20.0) + Vector3.UP * randf_range(-2.0, 2.0))
			var d: float = c.distance_to(here)
			if d < 9.0 or d > 22.0 or absf(c.y - here.y) > 5.0:
				continue
			var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, here), c, true, dir.nav_mask)
			if path.size() > 1 and path[path.size() - 1].distance_to(c) < 0.6:
				var l: float = 0.0
				for k: int in range(1, path.size()):
					l += path[k].distance_to(path[k - 1])
				if l < 30.0:
					goal = c
					break
		if goal == Vector3.INF:
			var c0: Vector3 = NavigationServer3D.map_get_closest_point(nav, here + Vector3(0, 0, -12))
			var w0: PackedVector3Array = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, here), c0, true, dir.nav_mask)
			print("[soak] no place found from ", here, " try ", c0, " path ", w0.size(), " ends ", w0[w0.size() - 1] if w0.size() > 0 else Vector3.INF, " mask ", dir.nav_mask, " regions ", NavigationServer3D.map_get_regions(nav).size())
			continue
		p.global_position = goal + Vector3.UP * 0.1
		var done: Dictionary = {}
		var side: Dictionary = {}
		for f: int in 60 * 18:
			await tree.physics_frame
			p.global_position = goal + Vector3.UP * 0.1
			for z: Zombie in zs:
				if not is_instance_valid(z) or not z.is_active():
					continue
				var st: float = float(z.get("_sidestep_t"))
				if st > float(side.get(z, 0.0)) + 0.1:
					steps += 1
				side[z] = st
				if not done.has(z) and z.global_position.distance_to(goal) < 3.2:
					done[z] = f / 60.0
		of += zs.filter(func(z: Zombie) -> bool: return is_instance_valid(z) and z.is_active()).size()
		came += done.size()
		for z: Zombie in done:
			var k2: String = String(z.tier)
			if not took.has(k2): took[k2] = []
			(took[k2] as Array).append(done[z])
	var line: String = ""
	for k: String in took:
		var a: Array = took[k]
		var sum: float = 0.0
		for v: float in a: sum += v
		line += "  %s %.1f s (%d)" % [k, sum / a.size(), a.size()]
	print("[soak] %s: %d of %d came, %d side steps, mean time%s" % ["old walk" if _old else "weight", came, of, steps, line])
	tree.quit()
