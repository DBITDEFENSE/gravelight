extends "res://gravelight/tools_src/film_town.gd"
## The game guide's pictures (T-645): the player's own view with the HUD, in the running game, window off the screen:
##   Godot --path . --position -4000,-4000 --audio-driver Dummy res://gravelight/tools_src/shots_guide.tscn -- --front --out=<folder> [--takes=a,b]

var _dst: String = "user://shots_guide"


func _go() -> void:
	tag = "guide"
	_dst = _arg("out", _dst)
	DirAccess.make_dir_recursive_absolute(_dst)
	GLSettings.values["film_grain"] = false
	GLSettings.set_preset("high")
	ProfileSave.profile[FarmDog.TRICKS_KEY] = 10
	await _frames(90)
	_p = _map.get_node("Player1") as Player
	_dir = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	_town = _map.get_node("InnTown") as InnTown
	_dir.kill_all()
	RoundManager.stop()
	Economy.grant(1, 4350)
	var w: Weather = Weather.of(_map)
	if w != null:
		w.hold("snow")
	await _secs(2.0)
	await _station("window", _first(&"barricades"), 2.3, 1.1, _at_window)
	await _station("wallgun", _nearest("WallBuy"), 1.7, 1.45)
	await _station("power", _first(&"power_switch", -99.0), 1.9, 1.3)
	GameState.set(&"power_on", true)
	for m: Node in get_tree().get_nodes_in_group(&"perk_machines"):
		(m as PerkMachine).call(&"_refresh_power")
	await _station("perk", _perk(&"trigger_tonic"), 2.3, 1.15)
	await _station("crucible", _first(&"crucible", -99.0), 2.9, 1.25)
	await _station("ammo", _first(&"ammo_boxes"), 1.9, 0.7)
	await _station("bench", _nearest("ArmorersBench"), 1.9, 1.0)
	await _station("trainboard", _nearest("TrainWorks"), 2.0, 1.2)
	await _wheel()
	await _fight()
	await _drop()
	print("[guide] DONE")
	get_tree().quit()


func _snap(n: String, gun: bool = false) -> void:
	GameState.god_mode = false       # (its tag on the HUD)
	(GLVO.get("_subtitles") as CanvasLayer).visible = false
	_p.weapons.visible = gun
	for i: int in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(_dst.path_join(n + ".jpg"), 0.93)
	GameState.god_mode = true
	_p.weapons.visible = true
	print("[guide] ", n)


func _first(g: StringName, deepest: float = -1.0) -> Node3D:
	var best: Node3D = null
	for n: Node in get_tree().get_nodes_in_group(g):
		if n is Node3D and (n as Node3D).is_visible_in_tree() and (best == null or (n as Node3D).global_position.distance_to(Vector3(4, 0, 4)) < best.global_position.distance_to(Vector3(4, 0, 4))) and (n as Node3D).global_position.y > deepest:
			best = n as Node3D
	return best


func _nearest(cls: String) -> Node3D:
	var best: Node3D = null
	for n: Node in _map.find_children("*", cls, true, false):
		var d: Node3D = n as Node3D
		if cls == "TrainWorks":
			return ((n as TrainWorks).boards[0]) if not (n as TrainWorks).boards.is_empty() else null
		if d != null and d.is_visible_in_tree() and d.global_position.y > -1.0 and (best == null or d.global_position.length() < best.global_position.length()):
			best = d
	return best


func _perk(id: StringName) -> Node3D:
	for n: Node in get_tree().get_nodes_in_group(&"perk_machines"):
		if (n as PerkMachine).perk_id == id and (n as Node3D).global_position.length() < 120.0:
			return n as Node3D
	return null


func _look(at: Vector3) -> void:
	var d: Vector3 = at - _p.camera.global_position
	_p.rotation.y = atan2(-d.x, -d.z)
	_p.head.rotation.x = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.2, 1.2)


## In front of a thing, `far` metres off, looking at it `up` over its foot; its prompt is on the screen.
func _station(n: String, at: Node3D, far: float, up: float, then: Callable = Callable()) -> void:
	if not _want(n):
		return
	if at == null:
		print("[guide] nothing for ", n)
		return
	var f: Vector3 = -at.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var spot: Vector3 = at.global_position + f * far
	var foot: float = at.global_position.y
	if at is Barricade:   # from the room
		var room: Vector3 = (at as Barricade).inside_point()
		foot = room.y
		f = ((room - at.global_position) * Vector3(1, 0, 1)).normalized()
		spot = at.global_position + f * far
	await _tp(Vector3(spot.x, foot + 0.12, spot.z))
	await _secs(0.6)
	_look(at.global_position + Vector3.UP * up)
	if then.is_valid():
		await then.call(at, (spot - at.global_position).normalized())
	await _secs(0.9)
	_look(at.global_position + Vector3.UP * up)
	await _secs(0.3)
	await _snap(n)


func _at_window(at: Node3D, inward: Vector3) -> void:
	RoundManager.current_round = 4
	RoundManager.state = RoundManager.State.ROUND
	_dir.spawn_burst([at.global_position - inward * 1.6, at.global_position - inward * 3.2 + Vector3(1, 0, 0)], 2)
	await _secs(1.8)
	_look(at.global_position + Vector3.UP * 1.2)


func _wheel() -> void:
	if not _want("dogwheel"):
		return
	_dir.kill_all()
	var dog: FarmDog = _map.find_child("Bruno", true, false) as FarmDog
	var out: Vector3 = (Vector3(15.6, 0, 106.8) - Vector3(5, 0, 102)).normalized()
	var at: Vector3 = Vector3(5, 0, 102) + out * 7.4
	dog.apply_state(2, _p.player_id)
	dog.set_physics_process(false)
	await _tp(at + out * 2.3 + Vector3.UP * 0.1)
	dog.global_position = Vector3(at.x, dog.ground(NavigationServer3D.map_get_closest_point(_map.get_world_3d().navigation_map, at)), at.z)
	dog.rotation.y = atan2(-out.x, -out.z) + 0.7
	await _secs(0.8)
	_look(dog.global_position + Vector3.UP * 0.75)
	await _secs(0.5)
	await _snap("dogprompt")
	var w: SquadWheel = get_tree().root.find_children("*", "SquadWheel", true, false)[0] as SquadWheel
	Input.action_press(&"gesture_wheel")
	w.set(&"_dog", dog)
	w.open("dog")
	w.state.look(Vector2(-120, 60))
	await _secs(0.3)
	await _snap("dogwheel")
	Input.action_release(&"gesture_wheel")
	w.close()
	dog.request_trick("give")
	dog._net_trick("give", dog.rotation.y)
	await _secs(1.6)
	await _snap("dogpaw")
	dog.set_physics_process(true)
	dog.apply_state(0, 0)


## A round in the square: the dead come, the gun is up.
func _fight() -> void:
	if not _want("fight"):
		return
	RoundManager.current_round = 9
	RoundManager.state = RoundManager.State.ROUND
	await _tp(Vector3(14.4, 0.1, 86.0))
	var at: Array[Vector3] = []
	for i: int in 9:
		at.append(Vector3(9.5 + 1.7 * float(i % 5), 0.1, 93.0 + 2.4 * float(i / 5)))
	_dir.spawn_burst(at, 9)
	await _secs(2.3)
	_look(Vector3(13.4, 1.3, 94.0))
	Input.action_press(&"fire")
	await _secs(0.12)
	await _snap("fight", true)
	Input.action_release(&"fire")


func _drop() -> void:
	if not _want("drop"):
		return
	_dir.kill_all()
	var yard: Node3D = _perk(&"trigger_tonic")   # (a drop in the square would be moved inside the play space)
	var at: Vector3 = yard.global_position
	var f: Vector3 = -yard.global_basis.z
	var side: Vector3 = f.cross(Vector3.UP)
	await _tp(at + f * 5.6 + side * 0.2 + Vector3.UP * 0.1)
	PowerupManager.spawn(&"double_scrip", at + f * 3.1)
	PowerupManager.spawn(&"deaths_door", at + f * 3.0 + side * 1.1)
	PowerupManager.spawn(&"resupply", at + f * 3.0 - side * 1.1)
	await _secs(1.0)
	_look(at + f * 3.0 + Vector3.UP * 0.95)
	await _secs(0.4)
	for l: Node in get_tree().root.find_children("*", "Label", true, false):
		if (l as Label).text.contains("rope well"):
			(l as Label).modulate.a = 0.0
	await _snap("drop")
