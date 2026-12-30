extends "res://gravelight/tools_src/m2_smoke_base.gd"
## T-625 smoke: the Moon's three bosses on the Moon. Which round brings which; each one fights a god-mode player for
## `--each=<s>` (default 16), uses its moves and dies; the body a co-op client gets; the Tide King's stones and tide.
## `--portraits` (a rendered run) saves posed pictures of each to user://moonboss.

const M04D: String = "res://gravelight/maps/map04_fernflug/map04d.tscn"
var _spot: Vector3 = Vector3(-46.0, 0.0, 112.0)


func _ready() -> void:
	tag = "moonboss"
	ProfileSave.path = "user://_qa_profile_moonboss.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_moonboss.cfg"
	GameState.character_id = &"wren"
	_map = (load(M04D) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	get_tree().create_timer(900.0).timeout.connect(func() -> void:
		_check(false, "finished in time")
		_finish())
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % k):
			return a.get_slice("=", 1)
	return d


func _look_at(b: Node3D) -> void:
	var d: Vector3 = b.global_position + Vector3.UP * 1.8 - _p.camera.global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	_p.head.rotation.x = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.2, 1.2)


func _go() -> void:
	await _frames(80)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	var bp: BossParade = _map.get_node_or_null("BossParade") as BossParade
	_check(bp != null, "the parade is on the Moon")
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if not (n as BuyDoor).requires_power:
			(n as BuyDoor).open(0)
	_spot = MoonGround.on(_spot.x, _spot.z, 0.1)
	await _tp(_spot)
	RoundManager.stop()
	_dir.kill_all()
	if OS.get_cmdline_user_args().has("--portraits"):
		await _portraits()
		_finish()
		return
	_check(Array(bp.allowed()) == ["first_man", "weaver", "first_weaver"], "only its own come: %s" % ",".join(bp.allowed()))
	var line: PackedStringArray = []
	for r: int in range(26, 34):
		line.append(str(BossParade.pick(r, 5, BossParade.dealt_for(bp.cfg, bp.own(), 26), bp.allowed())[0]))
	_check(line[0] == "" and line[1] == "first_man" and line[2] == "weaver" and line[3] == "first_weaver" and line[4] != "", "arrived on 26: quiet, then %s" % ",".join(line))
	RoundManager.current_round = 8
	for id: String in _arg("only", "first_man,weaver,first_weaver,tide_king").split(","):
		await _one(bp, id, float(_arg("each", "16")))
	await _puppets()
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
	await _tp(_spot)
	_check(bp.call_up(id), "%s was called up" % id)
	_check(await _until(func() -> bool: return not bp.up.is_empty(), 8.0), "%s: it arrives" % id)
	var bs: Array = bp.up.map(func(e: Array) -> Variant: return e[0])
	if bs.is_empty():
		return
	var p0: Vector3 = (bs[0] as Zombie).global_position
	var near: float = 999.0
	var low: float = 99.0
	var t: float = 0.0
	var hurt: float = 0.0
	GameState.god_mode = false
	_p.max_hp = 5000.0   # (he must not go down: a solo match would end there)
	_p.hp = 5000.0
	while t < each:
		await _secs(0.25)
		t += 0.25
		hurt += maxf(0.0, _p.max_hp - _p.hp)
		_p.hp = _p.max_hp
		if fmod(t, 5.0) < 0.2:   # he keeps moving, so every range comes up
			_p.global_position = MoonGround.on(_spot.x + randf_range(-12, 12), _spot.z + randf_range(-9, 9), 0.2)
		for b: Variant in bs:
			if is_instance_valid(b) and (b as Zombie).is_active():
				near = minf(near, (b as Zombie).global_position.distance_to(_p.global_position))
				low = minf(low, (b as Zombie).global_position.y - MoonGround.at((b as Zombie).global_position))
				_look_at(b)
				if t > each * 0.5 and (b as HomageBoss).hp_fraction() > 0.5:
					(b as HomageBoss).hp = (b as HomageBoss).max_hp * 0.35
	GameState.god_mode = true
	_check(near < 6.0 and low > -1.2, "%s: closes in (%.1f m) and stays on the ground (lowest %.2f), hp %d" % [id, near, low, int((bs[0] as Zombie).max_hp)])
	_check(hurt > 0.0, "%s: hurts somebody who stands about (%d)" % [id, int(hurt)])
	for b: Variant in bs:
		var hb: HomageBoss = b
		print("[moonboss]   %s moves used: %s" % [hb.boss_key, str(hb.moves_used)])
		_check(hb.moves_used.size() >= 2, "%s: more than one move" % hb.boss_key)
	if id == "tide_king":
		var k: TideKing = bs[0]
		_check(TideKing.guard(6, false) < 0.35 and is_equal_approx(TideKing.guard(0, false), 1.0) and is_equal_approx(TideKing.guard(3, true), 2.0), "his stones guard him, the tide bares him")
		k.stones = 6
		k.bstate = HomageBoss.B.MOVE
		k.hp = k.max_hp
		k.take_damage(100.0, &"torso", &"kar98k", 1, &"wonder")
		var plain: float = k.max_hp - k.hp
		k.hp = k.max_hp
		k.take_damage(100.0, &"torso", &"suncatcher", 1, &"wonder")
		_check(k.max_hp - k.hp > plain * 2.5, "the Suncatcher burns through his stones (%d against %d)" % [int(k.max_hp - k.hp), int(plain)])
	for b: Variant in bs:
		if is_instance_valid(b) and (b as Zombie).is_active():
			(b as Zombie).take_damage(1.0e7, &"torso", &"kar98k", 1)
	_check(await _until(func() -> bool: return bp._paid, 14.0), "%s: its death pays the squad" % id)
	bp._on_end(0)
	await _secs(1.5)
	var marks: int = 0
	for n: Node in _dir.get_parent().find_children("BossMark*", "", true, false) + _dir.find_children("BossMark*", "", true, false):
		marks += 1
	_check(marks == 0, "%s: no ring left on the ground (%d)" % [id, marks])


func _puppets() -> void:
	for k: Array in [[13, "first_man"], [14, "weaver"], [15, "tide_king"]]:
		var z: Zombie = _dir.make_puppet_extra(int(k[0]))
		z.net_id = 900
		z.puppet_activate(StringName(str(k[1])), &"run", "villager", 5000.0, _spot + Vector3(0, 0, -6), 0.0, int(Zombie.State.CHASE), 0, _p)
		await _frames(20)
		z.puppet_fx(&"m_move", ["leap", int(HomageBoss.B.TELEGRAPH)])
		z.puppet_fx(&"m_mark", [_spot, 3.0, 0.5])
		z.puppet_fx(&"m_rock", [_spot + Vector3.UP * 4.0, _spot, 0.4, 0.8])
		z.puppet_fx(&"m_wave", [_spot, 6.0, 12.0])
		await _frames(20)
		_check(z.is_active() and z.puppet and ZombieDirector.kind_class_of(z) == int(k[0]) and z.global_position.distance_to(_spot) < 9.0, "%s: a client sees its own body" % k[1])
		z.puppet_die(&"torso", &"bullet", 0, 0.0, false, z.global_position)
		await _frames(30)
		_check(z.state == Zombie.State.DEAD, "%s: and its death" % k[1])
		z.queue_free()
		await _frames(3)


func _pose(z: MoonBoss, id: String, st: int, seconds: float) -> void:
	z.puppet_fx(&"m_move", [id, st])
	for i: int in int(seconds * 60.0):
		await get_tree().process_frame


## Posed pictures from a camera of its own: standing, then a move or two.
func _portraits() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://moonboss"))
	await _secs(1.0)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 52.0
	_map.add_child(cam)
	_spot = MoonGround.on(-70.0, 131.0, 0.05)
	await _tp(_spot + Vector3(24, 0, 12))
	for n: Node in _map.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	for row: Array in [["first_man", 13, 6.6, [["", 0], ["sweep", 2], ["throw", 3], ["leap", 2]]], ["weaver", 14, 8.0, [["", 0], ["stab", 2], ["sow", 3]]], ["tide_king", 15, 13.0, [["", 0], ["tide", 3], ["hand", 3]]]]:
		var z: MoonBoss = _dir.make_puppet_extra(int(row[1])) as MoonBoss
		z.net_id = 900
		z.puppet_activate(StringName(str(row[0])), &"run", "villager", 5000.0, _spot, PI + 0.45, int(Zombie.State.CHASE), 0, _p)
		var tall: float = 1.9 if row[0] == "first_man" else (1.3 if row[0] == "weaver" else 3.2)
		var n: int = 0
		for m: Array in row[3]:
			z.puppet_fx(&"m_move", [str(m[0]), int(m[1]) if str(m[0]) != "" else int(HomageBoss.B.MOVE)])
			if str(m[0]) == "throw":
				z.puppet_fx(&"m_rock_up", [true])
			if str(m[0]) == "tide":
				z.puppet_fx(&"m_mark", [MoonGround.on(_spot.x + 4.0, _spot.z + 5.0), 3.4, 2.0])
			for i: int in (150 if n == 0 else 45):
				cam.global_position = _spot + Vector3(1.6 if n % 2 == 0 else -2.6, tall * (0.9 if n % 2 == 0 else 1.25), float(row[2]))
				cam.look_at(_spot + Vector3(0, tall, 0))
				cam.make_current()
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("user://moonboss/%s_%d.png" % [row[0], n])
			n += 1
		z.queue_free()
		await _frames(4)
