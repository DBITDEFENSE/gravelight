extends "res://gravelight/tools_src/smoke_u28_tonic_places.gd"
## Reuse the Fernflug four-way survey and U28's spawn path, player capsule
## and interaction ray. Use the actual joined map with the live machines.
const Facing := preload("res://gravelight/tools_src/interactable_facing.gd")
## 15 cabinets at the Inn, 15 in Kaltenbrunn and, since T-565, the harbour's own seven.
const SITES := 37
var _front: MapRoot
var _player: Player


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_perks.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_front_perks.cfg"
	GameState.bot_count = 0
	Campaign.reset()
	_run.call_deferred()


func _run() -> void:
	var file := "front_valley" if OS.get_cmdline_user_args().has("--valley") else "front_inn"
	_front = (load("res://gravelight/maps/%s.tscn" % file) as PackedScene).instantiate()
	_map = _front
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	GameState.god_mode = true
	await _frames(34)
	RoundManager.stop()
	_player = _front.player
	_player.set_physics_process(false)
	var pl := PerkLayout.current(get_tree())
	var before := _sites()
	pl.reshuffle(7128)
	pl._net_apply(3907)
	await _frames(4)
	_check(before.size() == SITES and _sites() == before, "%d stable cabinet paths and positions after re-deal and peer sync" % SITES)
	_check(PerkShuffle.valid(pl.deal, pl.spot_rows(), pl.perk_rows(), PerkLayout.rules()), "Inn pins respect near, price, outdoor and zone rules")
	_markers()
	GameState.power_on = true
	GLBus.power_activated.emit()
	for d: BuyDoor in get_tree().get_nodes_in_group(&"doors"):
		d.open(0)
	GameState.set_flag(&"deep_well", true)
	await _frames(600) # settle the opened cellar swap and the Rope Well climb link (the walk mesh is joined up off the main thread: 90 frames of a fast headless run were over before it was done)
	_audit()
	# The first drink applies at either counter. Clear it once to test
	# the opposite purchase on the same player and match.
	var a := _front.get_node("Gameplay/Perk_trigger_tonic") as PerkMachine
	var b := _front.get_node("Kaltenbrunn/Gameplay/Perk_trigger_tonic") as PerkMachine
	Economy.grant_raw(_player.player_id, 18000)
	await _buy(a, b)
	PerkManager.remove(_player.player_id, a.perk_id)
	await _buy(b, a)
	print("[tonics] ", _checks, " checks ", _fails)
	print("RESULT smoke_front_perks ", "PASS" if _fails.is_empty() else "FAIL")
	get_tree().quit(int(not _fails.is_empty()))


func _sites() -> Dictionary:
	var out := {}
	for m: PerkMachine in get_tree().get_nodes_in_group(&"perk_machines"):
		out[String(_map.get_path_to(m))] = m.global_transform
	return out


func _markers() -> void:
	var ms := MapState.current()
	var markers := {}
	for item: Dictionary in ms.data.pois:
		if item.type == "perk":
			var m := ms.poi_node(item) as PerkMachine
			if m and m.global_position.distance_to(item.pos) < 0.01 and item.data.perk_id == String(m.perk_id):
				markers[m] = 1 + int(markers.get(m, 0))
	_check(markers.size() == SITES and markers.values().all(func(n): return n == 1), "all %d markers match their own cabinet" % SITES)
	var pins: Dictionary = PerkLayout.rules().one_front
	for side: String in ["inn", "valley"]:
		var valley := side == "valley"
		var occupied := {}
		for s: PerkSpot in get_tree().get_nodes_in_group(&"perk_spots"):
			if s.is_in_group(&"front_valley_perks") == valley and not s.is_free():
				occupied[s.machine] = String(s.spot_id)
		var path := "Kaltenbrunn/Gameplay/" if valley else "Gameplay/"
		var count := 0
		for id: String in pins:
			var m := _map.get_node_or_null(path + "Perk_" + id) as PerkMachine
			if m and String(m.perk_id) == id and occupied.get(m, String(m.name)) == pins[id][side]:
				count += 1
		_check(count == 15, "%s exact sites %d/15" % [side,count])


func _audit() -> void:
	var geo := Facing.index_geometry(_map)
	var world := _map.get_world_3d()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	var valley := _front.valley.global_position + ClimbLink._v3(_front.links.valley_spawns[0])
	var inn := (_map.get_node("Gameplay/PlayerSpawn1") as Node3D).global_position
	# Both spawn markers are slightly below their baked surfaces. Assert
	# the projection before navigating, particularly over the Deep.
	var inn_nav := NavigationServer3D.map_get_closest_point(world.navigation_map,inn)
	var valley_nav := NavigationServer3D.map_get_closest_point(world.navigation_map,valley)
	_check(inn_nav.distance_to(inn) < 0.6, "Inn start %s on %s" % [inn,inn_nav])
	_check(valley_nav.distance_to(valley) < 0.6, "valley start %s on %s" % [valley,valley_nav])
	var checked := 0
	var modeled := 0
	for m: PerkMachine in get_tree().get_nodes_in_group(&"perk_machines"):
		var path := String(_map.get_path_to(m))
		if m._front != null and m._front.levels.size() == 3 and not m._front.pieces.is_empty():
			modeled += 1
		var rule := Facing.rule_for(m)
		Facing._perk_footprint(m, rule)
		var row := Facing.check_one(geo, {"name":String(m.name),"path":path,"xf":m.global_transform,"rule":rule})
		_check(row.verdict == "OK", "facing %s %s, at %s" % [row.verdict,path,m.global_position])
		var spawn := valley_nav if _front.valley.is_ancestor_of(m) else inn_nav
		var why := _legal(m,spawn,world.navigation_map,world.direct_space_state,cap)
		var front := BotBrain._front_of(m)
		var floor_hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
				front + Vector3.UP*0.18, front - Vector3.UP*0.18, 1))
		_check(why.is_empty() and not floor_hit.is_empty() and floor_hit.normal.y > 0.8, "stand %s %s" % [path, why])
		checked += 1
	_check(checked == SITES, "every joined machine audited")
	_check(modeled == SITES, "%d/%d new cabinets with three detail levels" % [modeled, SITES])


func _buy(m: PerkMachine, other: PerkMachine) -> void:
	var pid := _player.player_id
	_player.global_position = BotBrain._front_of(m) + Vector3.UP*0.03
	_player.camera.look_at(m.area.global_position)
	await _frames(2)
	var found := _player._probe_interactable()
	_check(found == m and m.can_interact(_player), "live use from %s" % _map.get_path_to(m))
	if found != m:
		return
	var cost := Economy.price_for(pid,PerkManager.price(m.perk_id))
	var cash := Economy.get_scrip(pid)
	_check(AudioDirector._perk_source(pid,m.perk_id) == m, "dispense sound at the selected machine")
	_player.use_interactable(found)
	_check(m._front != null and m._front.stage == 1, "real order opened the delivery hatch")
	await get_tree().create_timer(float(GLData.table("perks").drink_seconds)+0.15).timeout
	_check(cash-Economy.get_scrip(pid) == cost, "paid %d Scrip once" % cost)
	_check(PerkManager.can_buy(pid,other.perk_id) == &"owned" and PerkManager.owned(pid).count(m.perk_id) == 1, "shared ownership at the other counter")
