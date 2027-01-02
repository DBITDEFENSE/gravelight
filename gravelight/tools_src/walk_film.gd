extends Node3D
## T-647 to look at: ten of the dead, two of every tier, hunt a mark that jumps to another corner every three seconds,
## on a bare floor. Once with the weight in their walk, once as they were (--old).
##   Godot --path . --position -4000,-4000 --audio-driver Dummy --resolution 1280x720 --fixed-fps 30 --write-movie <file.avi>
##     res://gravelight/tools_src/walk_film.tscn -- [--old] [--secs=14]
const TIERS: Array = ["shamble", "walk", "jog", "run", "sprint"]
const KITS: Array = ["soldier", "miner", "villager", "labstaff", "soldier"]
var _old: bool = false
var _secs: float = 14.0


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a == "--old": _old = true
		elif a.begins_with("--secs="): _secs = float(a.substr(7))
	ProfileSave.path = "user://_qa_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GameState.god_mode = true
	GameState.player_ids = [1]
	RoundManager.current_round = 8
	Economy.reset([1])
	(GLData.table("enemies")["walk_physics"] as Dictionary)["enabled"] = not _old
	_stage()
	_run.call_deferred()


func _stage() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.1, 0.12)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.62, 0.7)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 40, 0)
	sun.light_energy = 1.6
	sun.light_color = Color(1.0, 0.92, 0.82)
	sun.shadow_enabled = true
	add_child(sun)
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = Zombie.LAYER_WORLD
	var cs: CollisionShape3D = CollisionShape3D.new()
	var bx: BoxShape3D = BoxShape3D.new()
	bx.size = Vector3(40, 1, 40)
	cs.shape = bx
	cs.position.y = -0.5
	body.add_child(cs)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(40, 40)
	mi.mesh = pm
	var grid: Image = Image.create(64, 64, false, Image.FORMAT_RGB8)   # metre squares, so that the feet can be judged
	grid.fill(Color(0.3, 0.29, 0.28))
	for i: int in 64:
		for k: int in 2:
			grid.set_pixel(i, k, Color(0.19, 0.18, 0.18))
			grid.set_pixel(k, i, Color(0.19, 0.18, 0.18))
	var gm: StandardMaterial3D = StandardMaterial3D.new()
	gm.albedo_texture = ImageTexture.create_from_image(grid)
	gm.uv1_scale = Vector3(40, 40, 1)
	gm.roughness = 0.95
	mi.material_override = gm
	body.add_child(mi)
	add_child(body)
	var nr: NavigationRegion3D = NavigationRegion3D.new()
	var nm: NavigationMesh = NavigationMesh.new()
	nm.vertices = PackedVector3Array([Vector3(-19, 0, -19), Vector3(-19, 0, 19), Vector3(19, 0, 19), Vector3(19, 0, -19)])
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	nr.navigation_mesh = nm
	add_child(nr)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.position = Vector3(0.5, 4.4, 12.5)
	cam.look_at(Vector3(0, 0.5, 0), Vector3.UP)
	cam.current = true


func _run() -> void:
	var tree: SceneTree = get_tree()
	var p: Player = Player.new()
	add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	p.set_process_unhandled_input(false)
	p.visible = false
	for n: Node in p.find_children("*", "Camera3D", true, false):
		(n as Camera3D).current = false
	for n: Node in tree.root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	(find_children("*", "Camera3D", false, false)[0] as Camera3D).current = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var spawn: ZombieSpawn = ZombieSpawn.new()
	spawn.kind = &"ground"
	add_child(spawn)
	for i: int in 30:
		await tree.physics_frame
	seed(3)
	var zs: Array[Zombie] = []
	for i: int in 10:
		var z: Zombie = Zombie.new()
		add_child(z)
		z.activate({"enemy_id": "ganger", "tier": TIERS[i % 5], "health": 400.0, "variant": KITS[i % 5]}, spawn, p)
		z.global_position = Vector3(-4.0 - 0.9 * (i % 5) * 0.4, 0.02, -3.6 + 0.8 * i)
		z.rotation.y = -PI * 0.5
		z._enter(Zombie.State.CHASE)
		zs.append(z)
	print("[film] start ", Engine.get_frames_drawn(), " ", zs.size())
	var corners: Array[Vector3] = [Vector3(5.2, 0.05, 2.5), Vector3(4, 0.05, -5), Vector3(-5, 0.05, -4), Vector3(-5, 0.05, 3.5)]
	for f: int in int(_secs * 60.0):
		p.global_position = corners[int(f / 180.0) % corners.size()]
		for z: Zombie in zs:      # nobody stops to bite: they only walk
			z.set("_attack_cd", 1.0)
		if f % 60 == 30 and "--say" in OS.get_cmdline_user_args():
			print("[film] t ", f / 60.0, " budget ", Zombie.repath_budget)
			for z: Zombie in zs:
				print("   ", z.get("tier"), " st ", z.state, " at ", z.global_position.snapped(Vector3.ONE * 0.1), " v ", z.velocity.snapped(Vector3.ONE * 0.01), " safe ", (z.get("_safe_vel") as Vector3).snapped(Vector3.ONE * 0.01), " want ", z.get("_gait_want"), " fin ", z._agent.is_navigation_finished(), " tgt ", z._agent.target_position.snapped(Vector3.ONE * 0.1), " spd ", z.get("_gait_row_mps"), " side ", z.get("_sidestep_t"), " k ", z.get("_gait_k"))
		Zombie.repath_budget = int(GLData.table("enemies")["repath"]["budget_per_frame"])   # (the director's job in a match)
		await tree.physics_frame
	print("[film] end ", Engine.get_frames_drawn())
	tree.quit()
