extends "res://gravelight/tools_src/film_town.gd"
## T-612 to T-615, headless: the new ground of One Front can be reached and walked by the living and the dead: the timber
## yard and the wharf (the bigger start areas), the silo battery, hangar two's front shut and open, the control tower.
##   godot --headless --fixed-fps 60 --audio-driver Dummy --path . res://gravelight/tools_src/smoke_new_ground.tscn

const WALKS: Array = [
	["the old yard at the mine to the timber yard", Vector3(196, 0.3, 163), Vector3(163, 0.3, 182)],
	["the timber yard's window to its far corner", Vector3(154, 0.3, 160.5), Vector3(170, 0.3, 193)],
	["the old quay to the wharf's east end", Vector3(46, 0.3, -240), Vector3(78, 0.3, -256)],
	["the wharf's first gap to the old quay", Vector3(42, 0.3, -265), Vector3(50, 0.3, -238)],
	["the wharf's second gap to its west end", Vector3(70, 0.3, -265), Vector3(36, 0.3, -256)],
	["the launch clearing to the battery's far corner", Vector3(98, 0.3, 34), Vector3(123, 0.3, -10.8)],
	["the dead's first lane to the clearing", Vector3(97, 0.3, -16), Vector3(90, 0.3, 40)],
	["the dead's second lane to the clearing", Vector3(115, 0.3, -16), Vector3(110, 0.3, 50)],
	["the battery round its last silo", Vector3(86, 0.3, 14), Vector3(124.6, 0.3, 1.3)]]
const LANDING: float = 1.3


func _ready() -> void:
	tag = "ground"
	ProfileSave.path = "user://_qa_profile_ground.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_settings_ground.cfg"
	GameState.character_id = &"wren"
	_map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate() as MapRoot
	get_tree().root.add_child.call_deferred(_map)
	get_tree().set_deferred("current_scene", _map)
	GameState.god_mode = true
	get_tree().create_timer(600.0).timeout.connect(func() -> void:
		_check(false, "finished in time")
		_finish())
	_go.call_deferred()


func _go() -> void:
	await _frames(200)
	RoundManager.stop()
	for w: Array in WALKS:
		_mask = 1 if str(w[0]).contains("lane") else 1 | 1 << 10   # (only the living are held out of the dead's lanes)
		_walk(str(w[0]), w[1], w[2])
	_mask = 1 | 1 << 10
	# --- hangar two: shut, a door bought, open
	var front: EvacFront = _map.get_node_or_null("EvacFront") as EvacFront
	_check(front != null and front.open_k < 0.01, "hangar two stands shut")
	_check(_blocked(Vector3(-107.4, 1.2, 33), Vector3(-107.4, 1.2, 25)), "its leaves stop a man")
	var d: BuyDoor = _map.get_node("Gameplay/Door_Hangar2") as BuyDoor
	d.open(0)
	await _frames(330)
	_check(front.open_k > 0.99, "both leaves roll apart for one door")
	_check(not _blocked(Vector3(-107.4, 1.2, 33), Vector3(-107.4, 1.2, 25)), "the way in is free between them")
	_walk("the field into hangar two", Vector3(-106, 0.3, 40), Vector3(-106, 0.3, 24))
	# --- the control tower: up its ladder and onto the deck
	var tower: Node3D = _map.get_node_or_null("ControlTower") as Node3D
	var head: LadderClimb = _map.get_node_or_null("Ladders/TowerCab_Head") as LadderClimb
	_check(tower != null and head != null, "the tower has its ladder")
	_check(_floor(Vector3(-49.2, 15.5, 46.5)) > 13.0, "the cab has a floor")
	var gun: WallBuy = _map.get_node_or_null("WallBuys/WallBuy_TowerCab") as WallBuy
	_check(gun != null and gun.global_position.y > 13.0, "a launcher hangs in the cab")
	_walk_up("the field to the cab", Vector3(-62, 0.3, 40), Vector3(-49.2, 13.9, 42.7))
	await _chase("the tower's cab", Vector3(-49.2, 13.9, 46.5), Vector3(-55, 0.2, 38))
	# --- the dead rise on the new ground and get to a player there
	for spot: Array in [["the timber yard", Vector3(163, 0.2, 185), &"A_MINEHEAD"], ["the wharf", Vector3(60, 0.2, -256), &"A_QUAY"], ["the battery", Vector3(98, 0.2, 1), &"STELLUNG"]]:
		var n: int = 0
		for s: Node in get_tree().get_nodes_in_group(&"zombie_spawns"):
			var sp: ZombieSpawn = s as ZombieSpawn
			if sp != null and sp.enabled and sp.global_position.distance_to(spot[1]) < 34.0:
				n += 1
		_check(n >= 3, "%d spawn places by %s" % [n, spot[0]])
		await _chase(str(spot[0]), spot[1])
	# --- the lamps (T-616)
	var la: LampAudit = _map.get_node_or_null("LampAudit") as LampAudit
	_check(la != null and int(la.stats["keys"]) > 20, "%d lamps cast a shadow that did not" % (int(la.stats["keys"]) if la != null else 0))
	if la != null:
		la.look(Vector3(12, 1.7, 40))
		var up: int = int(la.stats["out"])
		la.look(Vector3(12, -9.0, 12))
		_check(up > 60 and int(la.stats["out"]) > 60, "%d lamps under the ground are not drawn from the yard, %d over it from below" % [up, int(la.stats["out"])])
	_finish()


## A path on the walk mesh that ends where it should, with room for a man all along it.
func _walk(what: String, a: Vector3, b: Vector3) -> void:
	var nav: RID = _map.get_world_3d().navigation_map
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, a, b, true, 0xFFFFFFFF)
	var ok: bool = not path.is_empty() and Vector2(path[-1].x - b.x, path[-1].z - b.z).length() < LANDING and Vector2(path[0].x - a.x, path[0].z - a.z).length() < LANDING
	var far: float = 0.0
	var stop: String = ""
	for i: int in range(1, path.size()):
		far += path[i].distance_to(path[i - 1])
		if stop == "" and _blocked(path[i - 1] + Vector3.UP * 0.9, path[i] + Vector3.UP * 0.9):
			stop = "%s..%s by %s" % [str(path[i - 1].snapped(Vector3.ONE * 0.1)), str(path[i].snapped(Vector3.ONE * 0.1)), _hit_name]
	_check(ok and stop == "", "%s: %.0f m%s%s" % [what, far, "" if ok else " (does not arrive: %s)" % (str(path[-1]) if not path.is_empty() else "no path"), "" if stop == "" else " (blocked %s)" % stop])


## A path that goes up a ladder: only where it ends is checked.
func _walk_up(what: String, a: Vector3, b: Vector3) -> void:
	var path: PackedVector3Array = NavigationServer3D.map_get_path(_map.get_world_3d().navigation_map, a, b, true, 0xFFFFFFFF)
	_check(not path.is_empty() and path[-1].distance_to(b) < LANDING, "%s (ends at %s)" % [what, str(path[-1].snapped(Vector3.ONE * 0.1)) if not path.is_empty() else "-"])


var _hit_name: String = ""
var _mask: int = 1 | 1 << 10


func _blocked(a: Vector3, b: Vector3) -> bool:
	if a.distance_to(b) < 0.05:
		return false
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(a, b, _mask)
	var hit: Dictionary = _map.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return false
	_hit_name = str(_map.get_path_to(hit["collider"]))
	return true


func _floor(p: Vector3) -> float:
	var hit: Dictionary = _map.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 20.0, 1))
	return (hit["position"] as Vector3).y if not hit.is_empty() else -INF


## One of the dead out of the nearest spawn place (or risen at `from`) reaches a player on the new ground.
func _chase(where: String, at: Vector3, from: Vector3 = Vector3.INF) -> void:
	var p: Player = _map.get_node("Player1") as Player
	p.global_position = at
	p.velocity = Vector3.ZERO
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	await _frames(60)
	var by: ZombieSpawn = null
	for s: Node in get_tree().get_nodes_in_group(&"zombie_spawns"):
		var sp: ZombieSpawn = s as ZombieSpawn
		if sp != null and sp.enabled and (by == null or sp.global_position.distance_to(at) < by.global_position.distance_to(at)):
			by = sp
	var z: Zombie = null
	if from.is_finite():
		z = dir.rise_at(from, "soldier", 1.0)
	elif by != null and dir.free_count() > 0:
		z = dir._free.pop_back() as Zombie
	if z == null:
		_check(false, "the dead rise at %s" % where)
		return
	if not from.is_finite():
		z.activate({"enemy_id": "ganger", "tier": "walk", "health": 150.0, "variant": "soldier"}, by, p)
		print("[ground] at %s one comes from %s, %.1f m off" % [where, by.name, by.global_position.distance_to(at)])
	var near: float = INF
	for i: int in 2400:
		await get_tree().process_frame
		if not is_instance_valid(z) or not z.is_active():
			break
		near = minf(near, z.global_position.distance_to(p.global_position))
		if near < 2.2:
			break
	_check(near < 2.2, "one of the dead gets to a man at %s (%.1f m)" % [where, near])
	dir.kill_all()
	await _frames(30)
