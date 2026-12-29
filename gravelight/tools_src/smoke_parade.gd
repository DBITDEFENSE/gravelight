extends "res://gravelight/tools_src/m2_smoke_base.gd"
## T-601 smoke: the boss parade on Map 0. Calls up every boss of bosses/parade.json one after another, lets each fight
## for `--each=<s>` seconds (default 12) beside a god-mode player, kills it, and checks the bar, the reward, the round
## count and the co-op puppet of each. `--only=<id,id>` limits it; `--shot` saves a picture of each (a rendered run).

const M00: String = "res://gravelight/maps/map00_crossroads/map00.tscn"
const YARD: Vector3 = Vector3(18.0, 0.1, 41.0)


func _ready() -> void:
	tag = "parade"
	ProfileSave.path = "user://_qa_profile_parade.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_parade.cfg"
	GameState.character_id = &"wren"
	_map = (load("res://gravelight/maps/front_inn.tscn" if OS.get_cmdline_user_args().has("--front") else M00) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	get_tree().create_timer(1500.0).timeout.connect(func() -> void:
		_check(false, "finished in time")
		_finish())
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % k):
			return a.get_slice("=", 1)
	return d


func _shot(n: String) -> void:
	if not OS.get_cmdline_user_args().has("--shot"):
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://parade"))
	get_viewport().get_texture().get_image().save_png("user://parade/%s.png" % n)


func _look_at(b: Node3D) -> void:
	var d: Vector3 = b.global_position + Vector3.UP * 1.1 - _p.camera.global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	_p.head.rotation.x = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.2, 1.2)


func _go() -> void:
	await _frames(60)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	var bp: BossParade = _map.get_node_or_null("BossParade") as BossParade
	_check(bp != null, "the parade is on the map")
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if not (n as BuyDoor).requires_power:
			(n as BuyDoor).open(0)
	await _tp(YARD)
	RoundManager.current_round = 8
	if OS.get_cmdline_user_args().has("--portraits"):
		await _portraits()
		_finish()
		return
	if OS.get_cmdline_user_args().has("--puppets"):
		await _puppets()
		_finish()
		return
	if _arg("rounds", "") != "":
		await _rounds(bp, int(_arg("rounds", "14")))
		_finish()
		return
	var each: float = float(_arg("each", "12"))
	var ids: PackedStringArray = _arg("only", ",".join(bp.allowed())).split(",")
	for id: String in ids:
		await _one(bp, id, each)
	# the dogs
	if _arg("dogs", "4") != "0":
		var made: int = _dir.send_dogs(int(_arg("dogs", "4")))
		_check(made > 0, "%d dead dogs were sent in" % made)
		GameState.god_mode = false
		var hp0: float = _p.hp
		var bitten: bool = false
		for i: int in 120:
			await _secs(0.1)
			_p.global_position = YARD
			for z: Zombie in _dir.active_zombies():
				if z is ZombieDog and z.global_position.distance_to(YARD) < 6.0:
					_look_at(z)
			if i == 25 or i == 45:
				await _shot("dogs_%d" % i)
			if _p.hp < hp0 - 10.0:
				bitten = true
				break
		GameState.god_mode = true
		_check(bitten, "a dog that reaches the player bites")
		for z: Zombie in _dir.active_zombies():
			if z is ZombieDog:
				z.take_damage(99999.0, &"torso", &"kar98k", 1)
		await _secs(0.4)
		await _shot("dogs_dead")
		await _secs(8.0)
		_check(_dir._kennel.size() == made, "the dead dogs went back to the kennel (%d of %d)" % [_dir._kennel.size(), made])
	_finish()


func _one(bp: BossParade, id: String, each: float) -> void:
	RoundManager.stop()
	_dir.kill_all()
	await _secs(0.6)
	RoundManager.current_round += 1
	RoundManager.state = RoundManager.State.ROUND
	RoundManager.to_spawn = 0
	RoundManager.round_total = 1
	RoundManager.alive = 0
	bp._clear_bodies()
	bp.cfg["spawn_after_s"] = 0.5
	var ev: bool = str(bp.cfg["entries"][id].get("kind", "")) == "event"
	var before: int = Economy.scrip(1) if Economy.has_method("scrip") else 0
	_check(bp.call_up(id), "%s was called up" % id)
	if ev:
		var come: bool = await _until(func() -> bool: return not get_tree().get_nodes_in_group(&"homage_bosses").filter(func(n: Node) -> bool: return (n as Zombie).is_active()).is_empty(), 40.0)
		_check(come, "%s: its boss arrives" % id)
	else:
		_check(await _until(func() -> bool: return not bp.up.is_empty(), 8.0), "%s: it arrives" % id)
	var bs: Array = get_tree().get_nodes_in_group(&"homage_bosses").filter(func(n: Node) -> bool: return (n as Zombie).is_active()) if ev else bp.up.map(func(e: Array) -> Variant: return e[0])
	if bs.is_empty():
		return
	var b: Zombie = bs[0]
	var p0: Vector3 = b.global_position
	var far: float = 0.0
	var near: float = 999.0
	var t: float = 0.0
	var shots: int = 0
	while t < each and is_instance_valid(b) and b.is_active():
		await _secs(0.25)
		t += 0.25
		if not is_instance_valid(b):
			break
		far = maxf(far, b.global_position.distance_to(p0))
		near = minf(near, b.global_position.distance_to(_p.global_position))
		_look_at(b)
		if near < 7.0 and shots < 3 and int(t * 4.0) % 6 == 0:
			shots += 1
			await _shot("%s_%d" % [id, shots])
	_check(far > 1.0 or near < 4.0 or id == "alix", "%s: moves (%.1f m) and closes in (%.1f m), hp %d" % [id, far, near, int(b.max_hp)])
	if b is HomageBoss:
		print("[parade]   moves used: ", (b as HomageBoss).moves_used)
	for z: Variant in bs:
		if is_instance_valid(z) and (z as Zombie).is_active():
			(z as Zombie).take_damage(1.0e7, &"torso", &"kar98k", 1)
	await _secs(0.8)
	await _shot("%s_dead" % id)
	if not ev:
		_check(await _until(func() -> bool: return bp._paid, 14.0), "%s: its death pays the squad" % id)
	else:
		await _secs(3.0)
	bp._on_end(0)
	await _secs(1.0)


## Real rounds from the sixth on: the horde is cut down as it comes, the boss after 12 s, and every round must have had one.
func _rounds(bp: BossParade, last: int) -> void:
	RoundManager.stop()
	_dir.kill_all()
	await _secs(1.0)
	RoundManager.current_round = 5
	RoundManager.advance_round()
	var guard: float = 0.0
	var seen: int = 6
	while RoundManager.current_round <= last and guard < 1200.0:
		await _secs(0.5)
		guard += 0.5
		if RoundManager.current_round != seen:
			seen = RoundManager.current_round
			guard = 0.0
		if guard > 200.0:
			_check(false, "round %d ends (alive %d, queued %d, staging %s)" % [seen, RoundManager.alive, RoundManager.to_spawn, str(RoundManager.staging())])
			return
		if RoundManager.state == RoundManager.State.BREAK:
			RoundManager.break_left = minf(RoundManager.break_left, 0.3)
			continue
		for z: Zombie in _dir.active_zombies():
			var boss: bool = z is HomageBoss or z is Foreman
			if not boss or guard > 45.0 or z.get_meta("t0", -1.0) >= 0.0 and Time.get_ticks_msec() * 0.001 - float(z.get_meta("t0")) > 8.0:
				z.take_damage(1.0e7, &"torso", &"kar98k", 1)
			elif not z.has_meta("t0"):
				z.set_meta("t0", Time.get_ticks_msec() * 0.001)
				print("[parade]   round %d: %s is here, %d hp" % [RoundManager.current_round, z.enemy_id, int(z.max_hp)])
	for r: int in range(6, last + 1):
		_check(bp.rounds.has(r), "round %d had a boss: %s" % [r, str(bp.rounds.get(r, "-"))])


## The bodies a co-op client gets for each kind the host announces: they come up, take a snapshot, die and go.
func _puppets() -> void:
	RoundManager.stop()
	_dir.kill_all()
	for k: Array in [[3, "totenhund"], [4, "hoellenhund"], [5, "cousin_hammer"], [6, "cousin_reach"], [7, "cousin_alix"], [8, "der_koloss"], [9, "paul"], [10, "testpilot"], [11, "totenross"], [12, "totenross_fuhrmann"]]:
		var z: Zombie = _dir.make_puppet_extra(int(k[0]))
		z.net_id = 900
		z.puppet_activate(StringName(str(k[1])), &"run", "villager", 5000.0, YARD + Vector3(0, 0, -5), 0.0, int(Zombie.State.CHASE), 0, _p)
		await _frames(20)
		_check(z.is_active() and z.puppet and ZombieDirector.kind_class_of(z) == int(k[0]) and z.global_position.distance_to(YARD) < 8.0, "%s: a client sees its own body (%s)" % [k[1], z.enemy_id])
		z.puppet_die(&"torso", &"bullet", 0, 0.0, false, z.global_position)
		await _frames(30)
		_check(z.state == Zombie.State.DEAD, "%s: and its death" % k[1])
		z.queue_free()
		await _frames(3)


## Posed pictures: the hound, the pack, the Cousins, in the yard, from a fixed camera.
func _portraits() -> void:
	RoundManager.stop()
	_dir.kill_all()
	await _secs(1.0)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 58.0
	_map.add_child(cam)
	var at: Vector3 = Vector3(17.0, 0.0, 39.0)
	for set_: Array in [["hound", [[4, "hoellenhund", 0.0]], 4.6], ["dogs", [[3, "totenhund", -1.1], [3, "totenhund", 0.1], [3, "totenhund", 1.2]], 2.9], ["cousins", [[5, "cousin_hammer", -1.4], [7, "cousin_alix", 0.0], [6, "cousin_reach", 1.4]], 3.6]]:
		var made: Array[Zombie] = []
		for k: Array in set_[1]:
			var z: Zombie = _dir.make_puppet_extra(int(k[0]))
			z.net_id = 900 + made.size()
			var p: Vector3 = at + Vector3(float(k[2]), 0.0, 0.4 * float(made.size() % 2))
			z.puppet_activate(StringName(str(k[1])), &"run", "villager", 5000.0, p, PI + 0.35 * float(made.size()) + 0.3, int(Zombie.State.CHASE), 0, _p)
			made.append(z)
		await _tp(Vector3(26, 0.1, 46))
		for v: int in 2:
			cam.global_position = at + Vector3(1.4 if v == 0 else -2.0, 1.5 if v == 0 else 0.9, float(set_[2]))
			cam.look_at(at + Vector3(0, 1.0 if str(set_[0]) != "dogs" else 0.5, 0))
			cam.make_current()
			for i: int in 40:
				await get_tree().process_frame
				cam.make_current()
			await _shot("p_%s_%d" % [set_[0], v])
		for z: Zombie in made:
			z.queue_free()
		await _frames(4)
