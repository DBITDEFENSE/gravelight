extends Node
## T-587: the bots in every district of the joined map. One match from each start (the Inn, Kaltenbrunn, Totenhafen)
## with three squad bots and no rounds, and in each: the squad stands in the start's district; the squad's training
## loop is one of that district's; a bot leaves the objects of a district behind a shut gate alone; bot mode's agent
## reads that district's plan, buys the plan's first gun and takes that district's loops; a relief squad walks in
## from that district's own edge and reaches the players; and the live navmesh has no patch under the hull of
## Totenhafen's cutter (NavIslands).
##   --headless --audio-driver Dummy res://gravelight/tools_src/smoke_front_bots.tscn   [-- --only=front_harbour]
var map: MapRoot
var p: Player
var fails := 0
var tag := ""


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_bots_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen"]
	GLSettings.path = "user://_qa_front_bots_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	GameState.bot_ai_mode = "off"
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
	print("[front bots] ", "PASS " if ok else "FAIL ", tag, ": ", label)


func _wait(seconds: float) -> void:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _key(at: Vector3) -> String:
	return TrainingRoute.key_at(String(map.map_id), at)


func _run() -> void:
	var only := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	for start: Array in [["front_inn", "map00"], ["front_valley", "map01"], ["front_harbour", "map02"]]:
		if only != "" and only != start[0]:
			continue
		tag = start[0]
		await _match(start[0], start[1])
	print("RESULT smoke_front_bots ", "FAIL" if fails else "PASS")
	get_tree().quit(1 if fails else 0)


func _match(scene: String, key: String) -> void:
	Campaign.reset()
	GameState.bot_count = 3
	map = (load("res://gravelight/maps/%s.tscn" % scene) as PackedScene).instantiate()
	map.auto_rounds = false
	map.intro_text = ""
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _wait(1.5)
	var opening := map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.cancel()
	p = map.player
	_check(map.squad != null and map.squad.brains.size() == 3, "three squad bots")
	if map.squad == null or map.squad.brains.is_empty():
		map.queue_free()
		await _wait(0.5)
		return
	# ---- where everyone stands
	var here: Array = [_key(p.global_position)]
	for b: BotBrain in map.squad.brains:
		here.append(_key(b.player.global_position))
	_check(here.count(key) == 4, "the player and the bots start in %s (%s)" % [key, here])
	# ---- the squad's training loop
	map.squad.call(&"_pick_route")
	var loop: TrainingRoute = map.squad.blackboard.route as TrainingRoute
	_check(loop != null and loop.map == key, "the squad's loop here is one of the district's (%s)" % (loop.id if loop != null else "none"))
	# ---- objects behind a shut gate
	var bot: BotBrain = map.squad.brains[0]
	var far: PerkMachine = null
	var near: PerkMachine = null
	for n: Node in get_tree().get_nodes_in_group(&"perk_machines"):
		var pm := n as PerkMachine
		if pm == null or not pm.is_visible_in_tree():
			continue
		if _key(pm.global_position) == key:
			near = pm if near == null else near
		elif far == null and not bot.front.connected(pm.global_position):
			far = pm
	_check(far != null and near != null, "a tonic machine here and one in a district behind a shut gate")
	if far != null and near != null:
		_check(bot.front.connected(near.global_position), "this district's machine counts as within reach of the squad")
		_check(bot.ee != null and not bot.ee.call(&"_eligible", far, {}), "a bot leaves %s in %s alone" % [far.name, _key(far.global_position)])
	# ---- bot mode
	await _agent(key)
	# ---- a relief squad
	await _relief(key)
	# ---- the harbour's quay (NavIslands): the floor under the beached cutter's hull is nobody's nearest navmesh
	for place: Dictionary in TrainingRoute.joined_places(String(map.map_id)):
		if str(place.key) != "map02":
			continue
		var under: Vector3 = (place.origin as Vector3) + Vector3(25.5, 0.5, 5.0)   # the middle of the cutter's bake box
		var nearest: Vector3 = NavigationServer3D.map_get_closest_point(map.get_world_3d().navigation_map, under)
		_check(nearest.distance_to(under) > 1.5, "no navmesh under the cutter's hull (the nearest is %.1f m from the middle of its box)" % nearest.distance_to(under))
	_check(BoundsGuard.rescues_total == 0, "no out-of-bounds rescue (%d)" % BoundsGuard.rescues_total)
	map.queue_free()
	await _wait(0.5)


## Bot mode in this district: the district's plan, its first gun bought, the district's loops.
func _agent(key: String) -> void:
	var pb := PlayerBot.of(get_tree())
	Economy.grant_raw(p.player_id, 3000 - Economy.get_scrip(p.player_id))
	_check(pb != null and pb.set_on(true, "smoke"), "bot mode switches on")
	if pb == null or not pb.is_on():
		return
	var steps: Array = AgentPlan.plan_for(key).get("steps", [])
	_check(AgentPlan.key_for(pb.brain) == key and not steps.is_empty(), "the agent reads %s's plan" % key)
	var first: Dictionary = steps[0] if not steps.is_empty() else {}
	_check(first.has("gun") and AgentPlan.current_for(pb.brain) == first, "its first step is that plan's first: %s" % [AgentPlan.current_for(pb.brain)])
	var left := 70.0
	while left > 0.0 and pb.is_on() and not AgentPlan.step_done(first, AgentPlan.state_of(pb.brain)):
		await _wait(0.5)
		left -= 0.5
	var guns: Array = []
	for w: WeaponInstance in p.weapons.slots:
		guns.append(String(w.id))
	_check(pb.is_on() and left > 0.0, "the agent bought the plan's first gun in %.0f s (holds %s, at %s)" % [70.0 - left, guns, p.global_position])
	_check(_key(p.global_position) == key, "and stayed in its district")
	if pb.is_on() and pb.trainer != null:
		pb.trainer.call(&"_refresh_routes", map.squad.time())
		var routes: Array = pb.trainer.get(&"_routes")
		var ids: Array = routes.map(func(r: TrainingRoute) -> String: return r.id)
		_check(not routes.is_empty() and routes.all(func(r: TrainingRoute) -> bool: return r.map == key), "the trainer takes the district's loops: %s" % [ids])
	pb.set_on(false, "smoke")


## A relief squad for players in this district: from the district's own edge, and it reaches them.
func _relief(key: String) -> void:
	var rs := ReliefSquad.instance(get_tree())
	_check(rs != null, "the map has its relief squads")
	if rs == null:
		return
	# The district's own doors open (an edge behind a shut door waits for it); the road gates between the districts
	# stay shut: that is the case that went wrong.
	var gates: Array = []
	for road: String in ["FrontRoad", "FrontCoastRoad"]:
		var way := map.get_node_or_null(road)
		if way != null:
			gates.append_array(way.get(&"gates"))
	for node: Node in get_tree().get_nodes_in_group(&"doors"):
		var d := node as BuyDoor
		if d != null and not d.is_open and not d.boss_locked and not gates.has(d) and _key(d.global_position) == key:
			d.open()
	await _wait(1.0)
	_check(gates.size() == 4 and gates.all(func(g: BuyDoor) -> bool: return not g.is_open), "the four road gates are shut")
	var fs: Array[Dictionary] = rs.map_factions()
	_check(not fs.is_empty() and fs.all(func(f: Dictionary) -> bool: return str(f.get("map_key", "")) == key), "the factions that can come are %s's" % key)
	var count := rs.spawn_squad()
	_check(count >= 3, "a squad of %d walks in (%s)" % [count, rs.events])
	if count <= 0:
		return
	_check(_key(rs.entry_point) == key, "from an edge of this district (%s)" % rs.entry_point.snapped(Vector3.ONE * 0.1))
	var start := _nearest(rs)
	var left := 45.0
	while left > 0.0 and _nearest(rs) > 14.0:
		await _wait(0.5)
		left -= 0.5
	_check(left > 0.0, "the squad reached the players in %.0f s (%.0f m away at first, %.0f m now)" % [45.0 - left, start, _nearest(rs)])
	rs.despawn_all("smoke")
	await _wait(0.3)


## How far the nearest living soldier is from the nearest living player.
func _nearest(rs: ReliefSquad) -> float:
	var best := INF
	for s: Soldier in rs.soldiers:
		if not is_instance_valid(s) or not s.is_alive():
			continue
		for k: Variant in map.players.keys():
			var pl: Player = map.players[k] as Player
			if pl != null and is_instance_valid(pl) and pl.is_alive():
				best = minf(best, s.global_position.distance_to(pl.global_position))
	return best
