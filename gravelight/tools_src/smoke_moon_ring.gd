extends "res://gravelight/tools_src/m2_smoke_base.gd"
## T-626 smoke: the Ring of Nine from the first step to the last, on the Moon, the way a player does it: everything he
## has to hold is walked up to (the walk mesh reaches it), looked at (the interaction ray finds it) and held. A wrong
## stone, the basin filled with kills inside the Ring, the three parts and the bench, the Suncatcher's beam on the basin,
## the Tide King called and killed, the rewards; then the same Ring as WorldMemory puts it back. Also the two stands.
## `--shots` (a rendered run) saves a picture at each step to user://moonring.

const M04D: String = "res://gravelight/maps/map04_fernflug/map04d.tscn"
const Q: StringName = &"map04d_ring"
var _ring: MoonRing


func _ready() -> void:
	tag = "moonring"
	ProfileSave.path = "user://_qa_profile_moonring.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_moonring.cfg"
	GameState.character_id = &"wren"
	_map = (load(M04D) as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	get_tree().create_timer(900.0).timeout.connect(func() -> void:
		_check(false, "finished in time")
		_finish())
	_go.call_deferred()


func _shot(n: String) -> void:
	if not OS.get_cmdline_user_args().has("--shots"):
		return
	await _frames(20)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://moonring"))
	get_viewport().get_texture().get_image().save_png("user://moonring/%s.png" % n)


func _face(at: Vector3) -> void:
	for i: int in 2:
		var d: Vector3 = at - _p.camera.global_position
		_p.rotation.y = atan2(-d.x, -d.z)
		_p._pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.4, 1.4)
		_p.head.rotation.x = _p._pitch
		await _frames(2)


## Walks up to `it` from its front (or the nearest walkable side), looks at it: true when the player's own ray finds it.
func _stand_at(it: Interactable, what: String, gap: float = 1.0) -> bool:
	var mid: Vector3 = it.global_transform * it.interact_offset
	var nav: RID = _map.get_world_3d().navigation_map
	var best: Vector3 = Vector3.INF
	var front: Vector3 = -it.global_basis.z
	for i: int in 16:
		var a: float = (i / 2 + (i % 2) * 0.0) * TAU / 16.0 * (1.0 if i % 2 == 0 else -1.0)
		var p: Vector3 = mid + front.rotated(Vector3.UP, a) * (gap + it.interact_size.z * 0.4)
		p.y = MoonGround.at(p) + 0.1
		var c: Vector3 = NavigationServer3D.map_get_closest_point(nav, p)
		if Vector2(c.x - p.x, c.z - p.z).length() < 0.55:
			best = c
			break
	_check(best.is_finite(), "%s: there is ground to stand on in front of it" % what)
	if not best.is_finite():
		return false
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, MoonGround.on(0.0, 80.0), best, true, 0xFFFFFFFF)
	_check(path.size() > 1 and path[path.size() - 1].distance_to(best) < 1.0, "%s: the walk mesh leads there from the base (%d m)" % [what, int(_length(path))])
	await _tp(best + Vector3.UP * 0.1)
	await _face(mid)
	await _frames(6)
	var seen: bool = _looks_at() == it
	_check(seen, "%s: the player can reach it (%s, %.1f m to its box)%s" % [what, _looks_at().name if _looks_at() != null else "nothing", _p.camera.global_position.distance_to(mid), "" if seen else " he is at %s (put at %s), pitch %.2f, the thing at %s, front %s, ground there %.2f, looks at %s" % [_p.global_position, best, _p.head.rotation.x, mid, front, MoonGround.at(mid), _what()]])
	return seen


static func _length(p: PackedVector3Array) -> float:
	var d: float = 0.0
	for i: int in range(1, p.size()):
		d += p[i].distance_to(p[i - 1])
	return d


func _what() -> String:
	var cam: Camera3D = _p.camera
	var h: Dictionary = _p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_basis.z * 30.0, 1, [_p.get_rid()]))
	return "%s at %s from %s" % [str(h["collider"]), str(h["position"]), str(cam.global_position)] if not h.is_empty() else "nothing from %s" % str(cam.global_position)


func _looks_at() -> Interactable:
	return _p._probe_interactable()


func _hold(it: Interactable, what: String) -> bool:
	if not await _stand_at(it, what):
		pass
	var ok: bool = it.can_interact(_p)
	_check(ok and it.get_prompt(_p) != "", "%s: \"%s\"" % [what, it.get_prompt(_p)])
	if ok:
		it.interact(_p)
	await _frames(4)
	return ok


func _go() -> void:
	if DisplayServer.get_name() != "headless":   # (a hidden window is held to a few frames a second otherwise)
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(80)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	_ring = _map.get_node_or_null("MoonRing") as MoonRing
	_check(_ring != null and QuestManager.has_quest(Q), "the Ring and its quest are on the map")
	for n: Node in get_tree().get_nodes_in_group(&"doors"):   # (all but the Account's: its Manager would hold the floor)
		if not (n as BuyDoor).requires_power and (n as Node3D).global_position.z > 10.0:
			(n as BuyDoor).open(0)
	RoundManager.stop()
	_dir.kill_all()
	Economy.grant(1, 60000)
	await _secs(1.0)
	var seq: Array = MoonRing.order()
	_check(seq.size() == 5 and seq.min() >= 0 and seq.max() <= 8, "five faces are dealt: %s" % str(seq))
	# the stands
	for n: String in ["FrostFanStand", "MoonSickleStand"]:
		var st: MoonGunStand = _ring.get_node(n) as MoonGunStand
		await _hold(st, n)
		_check(_p.weapons.find_weapon_base(st.weapon_id) != null, "%s: sold (%d)" % [n, st.price()])
		await _shot(n)
	# too early
	_check(not _ring.stones[0].can_interact(_p) and _ring.stones[0].get_prompt(_p) == "", "the stones say nothing yet")
	# 1 the log
	await _hold(_ring.get_node("WreckLog") as Interactable, "the log")
	await _shot("1_log")
	_check(QuestManager.is_step_done(Q, &"s1_log"), "step 1 done")
	# 2 the Ear
	var yaw: float = _ring.west.dish.rotation.y
	await _hold(_ring.get_node("EarDesk") as Interactable, "the Ear's desk")
	_check(QuestManager.is_step_done(Q, &"s2_ear"), "step 2 done")
	await _secs(7.0)
	_check(absf(_ring.west.dish.rotation.y - yaw) > 0.5, "the dish turned")
	_check(_ring._screen.all(func(m: MeshInstance3D) -> bool: return m.visible and m.mesh != null), "five faces on the screen")
	await _face(_ring._screen[2].global_position)
	await _shot("2_ear")
	# 3 the stones: a wrong one first
	for i: int in 9:
		await _stand_at(_ring.stones[i], "stone %d" % i, 0.9)
	_ring.stones[int(seq[0])].interact(_p)
	await _secs(0.6)
	_check(_ring.stones[int(seq[0])].lit, "the first one stays lit")
	var wrong: int = 0
	while seq.has(wrong):
		wrong += 1
	_ring.stones[wrong].interact(_p)
	await _secs(0.8)
	_check(not _ring.stones[int(seq[0])].lit and _dir.active_zombies().size() >= 3, "a wrong stone puts them out and calls the dead (%d)" % _dir.active_zombies().size())
	_dir.kill_all()
	for v: Variant in seq:
		_ring.stones[int(v)].interact(_p)
		await _secs(0.5)
	_check(QuestManager.is_step_done(Q, &"s3_ring") and _ring.stones.all(func(s: RingStone) -> bool: return s.lit), "step 3 done, all nine are lit")
	await _tp(MoonGround.on(-126.5, 121.0, 0.2))
	await _face(MoonWest.RING + Vector3.UP * 2.0)
	await _shot("3_ring")
	# 4 the basin
	RoundManager.current_round = 10
	RoundManager.state = RoundManager.State.ROUND
	var made: int = 0
	for k: int in 40:
		if QuestManager.is_step_done(Q, &"s4_fill"):
			break
		made += _dir.spawn_special(&"ganger", 1, [MoonWest.RING + Vector3(6.0, 0, 1.0)])
		await _secs(0.25)
		for z: Zombie in _dir.active_zombies():
			z.take_damage(1.0e6, &"torso", &"kar98k", 1)
		await _secs(0.2)
		if k == 9:
			await _shot("4_fill")
	_check(QuestManager.is_step_done(Q, &"s4_fill") and made >= 18, "step 4 done after %d of the dead" % made)
	# 5, 6 the gun
	for p: MoonPart in _ring.parts:
		await _hold(p, "the %s" % p.part_id)
		await _secs(0.4)
		_check(p.taken and not p.visible, "the %s is taken" % p.part_id)
	_check(QuestManager.is_step_done(Q, &"s5_parts"), "step 5 done")
	await _hold(_ring.bench, "the bench")
	await _secs(0.5)
	_check(QuestManager.is_step_done(Q, &"s6_build") and _ring.bench.built, "step 6 done")
	await _shot("6_bench")
	await _hold(_ring.bench, "the bench, the gun on it")
	var w: WeaponInstance = _p.weapons.find_weapon_base(&"suncatcher")
	_check(w != null, "the Suncatcher is in hand")
	# 7 the Sun: the real trigger on the real basin
	await _tp(MoonWest.RING + Vector3(4.6, 0.2, 0.0))
	_p.weapons.equip(_p.weapons.slots.find(w)) if _p.weapons.has_method("equip") else null
	await _secs(1.2)
	for k: int in 260:
		if QuestManager.is_step_done(Q, &"s7_sun"):
			break
		await _face(MoonWest.RING + Vector3.UP * 0.35)
		w.mag = maxi(w.mag, 20)
		_p.head.rotation.x = _p._pitch
		_p.weapons.sun_logic().tick(w, 0.05, true, k == 0)
		await _frames(1)
		if k == 20:
			await _shot("7_sun")
	_check(QuestManager.is_step_done(Q, &"s7_sun"), "step 7 done: the beam on the basin (%d burnt, looks at %s)" % [_ring._burn, _what()])
	# 8 the king
	var bp: BossParade = _map.get_node("BossParade") as BossParade
	for i: int in 40:   # (whoever the round brought goes first: the king waits for him)
		if not bp.up.any(func(e: Array) -> bool: return is_instance_valid(e[0]) and (e[0] as Zombie).is_active() and not e[0] is TideKing) and bp._due < 0.0:
			break
		for e: Array in bp.up:
			if is_instance_valid(e[0]) and (e[0] as Zombie).is_active() and not e[0] is TideKing:
				(e[0] as Zombie).take_damage(1.0e7, &"torso", &"kar98k", 1)
		await _secs(0.5)
	RoundManager.state = RoundManager.State.ROUND
	_check(await _until(func() -> bool: return bp.up.any(func(e: Array) -> bool: return e[0] is TideKing), 30.0), "the king comes")
	await _secs(2.0)
	if not bp.up.is_empty():
		var k: TideKing = bp.up[0][0] as TideKing
		_check(k.global_position.distance_to(MoonWest.RING) < 9.0, "he comes in the Ring (%.1f m from its middle)" % k.global_position.distance_to(MoonWest.RING))
		await _tp(MoonGround.on(-124.0, 121.0, 0.2))
		await _face(k.global_position + Vector3.UP * 2.5)
		await _shot("8_king")
		await _secs(3.0)
		k.take_damage(1.0e7, &"torso", &"suncatcher", 1, &"wonder")
	await _secs(1.5)
	_check(QuestManager.is_complete(Q), "the quest is complete")
	_check(PerkManager.owned(1).size() >= 8, "every tonic (%d)" % PerkManager.owned(1).size())
	_check((ProfileSave.profile.get("intel", []) as Array).has("INT_M4_NINE") and (ProfileSave.profile.get("intel", []) as Array).has("INT_M4_VOSSLOG"), "both papers are in the Archive")
	var gate: MoonGate = _map.get_node("MoonGate") as MoonGate
	_check(gate.cost() == 0, "the Moon Gate costs nothing now")
	await _secs(2.0)
	_check(bp._paid and not bp.fighting(), "and the parade is over")
	await _shot("9_over")
	_finish()
