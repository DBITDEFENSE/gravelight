extends RefCounted
## Host-side crossing for a separated escort. Use the authored roadway,
## navigation and paid interactions. Ordinary squad formation resumes at
## the other end, including the Inn's own multi-shaft follow logic.
const Regions := preload("res://gravelight/world/front_stream.gd")
const Road := preload("res://gravelight/world/front_road.gd")
const Train := preload("res://gravelight/world/front_train.gd")
const World := preload("res://gravelight/world/front_world.gd")
const Coast := preload("res://gravelight/world/front_coast_road.gd")

var brain: BotBrain
var p: Player
var road: Road
var train: Train
var goal := Vector3.INF
var target: Interactable
var _points: Array[Vector3] = []
var _links: Dictionary
var _apron: Rect2
var _cfg: Dictionary
var _hold := 0.0
var _refresh := 0.0
var _approach: BuyDoor
var _bank := -1
var _shaft := false
var _destination := -1
## T-565: the roads to the districts past Kaltenbrunn: {road, points, region (the road's), place (its district's)}.
var _coasts: Array[Dictionary] = []


func _init(b: BotBrain) -> void:
	brain = b
	p = b.player
	var root := brain.squad.map
	road = root.get_node("FrontRoad") as Road
	_links = root.links
	_apron = Regions.rect(GLData.load_json("res://data/gravelight/front_strip.json").apron)
	_cfg = road._cfg.bots
	_points.append(ClimbLink._v3(road._cfg.link_from))
	_points.append_array(road.centres)
	_points.append(ClimbLink._v3(road._cfg.link_to))
	for row: Dictionary in World.rows(_links):
		if int(row.region) <= 2 or int(row.road_region) < 0:
			continue
		var way := root.get_node_or_null("FrontCoastRoad") as Coast
		var mount := root.get_node_or_null(str(row.node)) as Node3D
		if way == null or mount == null:
			continue
		var pts: Array[Vector3] = [ClimbLink._v3(way._cfg.link_from)]
		pts.append_array(way.centres)
		pts.append(mount.position + ClimbLink._v3(way._cfg.link_to))
		_coasts.append({"road": way, "points": pts, "region": int(row.road_region), "place": int(row.region),
			"quests": str(row.place).get_slice("_", 0) + "_"})


func local_quest(qid: StringName) -> bool:
	# Guard the pilots at the aircraft. Resume automatic errands after
	# leaving the apron. Explicit orders still go through try_brain.
	var at := Vector2(p.global_position.x,p.global_position.z)
	if _apron.has_point(at) or Regions.rect(_links.strip_rect).has_point(at):
		return false
	var zone := Regions.district(p.global_position, _links)
	for leg: Dictionary in _coasts:
		if String(qid).begins_with(str(leg.quests)):
			return zone == int(leg.place)
	if String(qid).begins_with("map01_"):
		return zone == Regions.MINE
	if String(qid).begins_with("map00_"):
		return zone == Regions.INN
	return true


func connected(other: Vector3) -> bool:
	var a := Regions.district(p.global_position, _links)
	var b := Regions.district(other, _links)
	if a == b:
		return true
	if a > Regions.ROAD or b > Regions.ROAD:
		return _chain_open(a, b)
	if (a == Regions.INN or b == Regions.INN) and not road.gates[0].is_open:
		return false
	return road.gates[1].is_open or (a != Regions.MINE and b != Regions.MINE)


## T-565: with a further district the places stand in a row (the mine, the freight road, the Inn, the coast road,
## the harbour): two of them are connected when every gate between them is open.
func _chain_open(a: int, b: int) -> bool:
	var order: Array[int] = [Regions.MINE, Regions.ROAD, Regions.INN]
	var between: Array[BuyDoor] = [road.gates[1], road.gates[0]]
	for leg: Dictionary in _coasts:
		var way: Coast = leg.road
		order.append(int(leg.region))
		order.append(int(leg.place))
		between.append(way.gates[0])
		between.append(way.gates[1])
		break   # (one further district stands on the Inn's other side; a second would branch the row)
	var i := order.find(a)
	var j := order.find(b)
	if i < 0 or j < 0:
		return false
	for k in range(mini(i, j), maxi(i, j)):
		if not between[k].is_open:
			return false
	return true


## T-565: the leg to or from a further district, walked the way the freight road is: the planner's first shut door
## on the way to the road's end, the road's points in order, and each of its gates paid from the side the bot is on.
## Returns [handled, result]: not handled = the leader and the bot are both on the Inn and Kaltenbrunn side.
func _coast(here: Vector3, there: Vector3, mine: int, theirs: int, now: float) -> Array:
	for leg: Dictionary in _coasts:
		var way: Coast = leg.road
		var place := int(leg.place)
		var lane := int(leg.region)
		if mine != place and mine != lane and theirs != place and theirs != lane:
			continue
		var pts: Array[Vector3] = leg.points
		var last := pts.size() - 1
		if mine == theirs and mine == place:
			if _destination != theirs:
				return [true, false]
			return [true, _move(there)]
		_destination = theirs
		var end := last if theirs == place else (_closest(pts, there) if theirs == lane else 0)
		var start := _closest(pts, here)
		if mine != lane:
			var entry := last if mine == place else 0
			if mine != place and mine != Regions.INN:
				return [false, false]   # (still on Kaltenbrunn's side: its own road first)
			if here.distance_to(pts[entry]) > float(_cfg.waypoint_m):
				if _bank != entry + 100 or now >= _refresh or (is_instance_valid(_approach) and _approach.is_open):
					_bank = entry + 100
					_refresh = now + float(_cfg.refresh_s)
					_approach = _first_door(pts[entry])
				if is_instance_valid(_approach):
					return [true, _door(_approach)]
				return [true, _move(pts[entry])]
			start = entry
		if start == end:
			return [true, _move(there) if theirs == lane else false]
		var dir := signi(end - start)
		var next := start
		if here.distance_to(pts[start]) < float(_cfg.waypoint_m) or (here - pts[start]).dot(pts[start + dir] - pts[start]) >= 0:
			next += dir
		while next != end and here.distance_to(pts[next]) < float(_cfg.waypoint_m):
			next += dir
		for i in way.gates.size():
			var gate := way.gates[i]
			if gate.is_open:
				continue
			var index := 1 if i == 0 else last - 1
			var at_gate := dir * (next - index) >= 0 or pts[next].distance_to(gate.global_position) <= float(_cfg.stand_m)
			if at_gate and dir * gate.global_basis.z.dot(here - gate.global_position) < 0.0:
				return [true, _door(gate)]
		return [true, _move(pts[next])]
	return [false, false]


static func _closest(pts: Array[Vector3], at: Vector3) -> int:
	var best := INF
	var index := 0
	for i in pts.size():
		var d := at.distance_squared_to(pts[i])
		if d < best:
			best = d
			index = i
	return index


func on_inn_side() -> bool:
	return Regions.district(p.global_position, _links) == Regions.INN


func choose(best: String, now: float) -> bool:
	if brain.action != "front_regroup":
		_hold = 0.0
	if p.carry != null or brain.is_player_bot or p.is_companion or not Net.is_authority():
		return false
	if best in ["setpiece", "retreat", "mark_order", "order"] or brain.actions.reviving() \
			or brain.perception.nearest_d < float(_cfg.fight_m) or brain.perception.bell_near != null:
		return false
	if brain.order_id() not in [&"", &"follow", &"save_scrip"] or (brain.ee != null and brain.ee.task.get("ordered", false)):
		return false
	var leader := brain.squad.leader_for(brain)
	if not is_instance_valid(leader) or leader == p or leader.spectating:
		_destination = -1
		return false
	var here := p.global_position
	var there := leader.global_position
	if here.distance_to(there) <= float(_cfg.regroup_m) and connected(there):
		_destination = -1
		return false
	var mine := Regions.district(here, _links)
	var theirs := Regions.district(there, _links)
	if leader.carry != null and (leader.carry.is_in_group(&"front_train") or leader.carry.is_in_group(&"front_bomber") or leader.carry is JetFlight):
		return false
	_shaft = false
	if not _coasts.is_empty() and (mine > Regions.ROAD or theirs > Regions.ROAD):
		var leg := _coast(here, there, mine, theirs, now)
		if leg[0]:
			return leg[1]
		# A leader at the harbour and a bot still in the valley: home to the Inn first, by Kaltenbrunn's own road.
		theirs = Regions.INN
	if mine == theirs and mine != Regions.ROAD:
		# Crossing the district boundary is not yet regrouping. An old
		# shopping or radio errand could otherwise pull us straight back.
		if _destination != theirs:
			return false
		if theirs == Regions.INN and (here.y < float(_links.mine_depth) or there.y < float(_links.mine_depth)):
			_destination = -1
			return false
		if theirs == Regions.MINE or _nearest(here) == 0:
			return _move(there)
	_destination = theirs
	# Kaltenbrunn's chapel overlaps the Deep's first floor in Y. It is
	# reachable by rail or on foot via the surface, never via a local shaft.
	if mine != Regions.ROAD and theirs != Regions.ROAD and maxf(here.y, there.y) <= float(_links.mine_depth):
		if _by_train(mine):
			return true
	if mine == Regions.INN and here.y < float(_links.mine_depth) and p.has_meta(&"deep"):
		if brain.crossroads == null:
			brain.crossroads = BotBrain.Crossroads.new(brain, p.get_meta(&"deep"))
		var floor_id := brain.crossroads.floor_id(here.y)
		if floor_id > 0:
			_shaft = brain.crossroads._change_floor(floor_id, 0)
			return _shaft
	var last := _points.size()-1
	var start := _nearest(here)
	var end := last if theirs == Regions.MINE else (0 if theirs == Regions.INN else _nearest(there))
	if mine != Regions.ROAD:
		var entry := 0 if mine == Regions.INN else last
		# Inside the districts ask the all-doors planner which ordinary
		# door the bot must approach first. Never issue a cross-map query.
		if (entry == 0 and here.z < _points[0].z) or (entry == last and here.z > _points[last].z):
			if _bank != entry or now >= _refresh or (is_instance_valid(_approach) and _approach.is_open):
				_bank = entry
				_refresh = now + float(_cfg.refresh_s)
				_approach = _first_door(_points[entry])
			if is_instance_valid(_approach):
				return _door(_approach)
			if here.distance_to(_points[entry]) > float(_cfg.waypoint_m):
				return _move(_points[entry])
			start = entry
	if start == end:
		return _move(there) if theirs == Regions.ROAD else false
	var dir := signi(end-start)
	var next := start
	if here.distance_to(_points[start]) < float(_cfg.waypoint_m) or \
			(here-_points[start]).dot(_points[start+dir]-_points[start]) >= 0:
		next += dir
	# A gate plane and its outer landing can be closer than the stopping
	# radius. Commit to the next leg but still pay any gate we would pass.
	while next != end and here.distance_to(_points[next]) < float(_cfg.waypoint_m):
		next += dir
	for i in road.gates.size():
		var gate := road.gates[i]
		if gate.is_open:
			continue
		var index := int(road._cfg.gates[i].row)+1
		# The Minehead seam ends 35 cm behind the gate plane. From the
		# valley its nav link would cross the closed gate before this
		# geometric endpoint, so approach the usable side first.
		var at_gate := dir*(next-index) >= 0 or _points[next].distance_to(gate.global_position) <= float(_cfg.stand_m)
		if at_gate and dir*gate.global_basis.z.dot(here-gate.global_position) < 0.0:
			return _door(gate)
	return _move(_points[next])


func _nearest(at: Vector3) -> int:
	var best := INF
	var index := 0
	for i in _points.size():
		var d := at.distance_squared_to(_points[i])
		if d < best:
			best = d
			index = i
	return index


func _first_door(at: Vector3) -> BuyDoor:
	var here := p.global_position
	var nav := p.get_world_3d().navigation_map
	var path := BotProf.nav_path(nav, here, at, true, ClimbLink.walk_mask())
	if path.is_empty() or path[-1].distance_to(at) > float(_cfg.waypoint_m):
		return null
	var nearest: BuyDoor
	var best := INF
	for gate: BuyDoor in brain.loco_doors():
		if not is_instance_valid(gate) or gate.is_open or not ZombieDirector.door_crossed(gate, path):
			continue
		var d := here.distance_squared_to(gate.global_position)
		if d < best:
			nearest = gate
			best = d
	return nearest


func _move(at: Vector3, use: Interactable = null) -> bool:
	if use != target:
		target = use
		_hold = 0.0
	goal = at
	return true


func _can_pay(cost: int) -> bool:
	return brain.order_id() != &"save_scrip" and bool(brain.options.get("shopping", true)) \
			and Economy.can_afford(p.player_id, Economy.price_for(p.player_id, cost))


func _door(gate: BuyDoor) -> bool:
	var normal := gate.global_basis.z
	if normal.dot(p.global_position-gate.global_position) < 0:
		normal = -normal
	if gate.can_interact(p) and _can_pay(gate.cost):
		return _move(gate.global_position + normal * float(_cfg.stand_m), gate)
	# Leave the controls and the lane clear for another paying player.
	var side := gate.global_basis.x * (1 if brain.index % 2 == 0 else -1)
	return _move(gate.global_position + normal * float(_cfg.wait_m) + side)


func _by_train(district: int) -> bool:
	if not is_instance_valid(train):
		train = brain.squad.map.get_node_or_null("FrontTrain") as Train
	if train == null or not train.unlocked() or (train.state != &"boarding" and not _can_pay(train.link.cost)):
		return false
	var side := int(district == Regions.MINE)
	var stand := train.platforms[side]
	if absf(p.global_position.y - stand.y) > float(_cfg.wait_m):
		return false
	if not BotLocomotion.path_reaches(brain.open_path(p.global_position, stand), stand):
		return false
	return _move(stand, train.terminals[side])


func run(dt: float) -> void:
	if _shaft:
		brain.crossroads.run(dt)
		return
	if is_instance_valid(target) and p.global_position.distance_to(target.global_position) <= float(_cfg.use_m):
		brain.loco.stop()
		if not target.can_interact(p) or (target is BuyDoor and not _can_pay(target.cost)):
			_hold = 0.0
			brain.aim.update(dt, true)
			return
		brain.loco.look_at_dir(BotBrain.use_point(target) - p.head.global_position)
		_hold += dt
		if _hold >= target.hold_time(p):
			p.use_interactable(target)
			_hold = 0.0
			brain.forget_reach()
		return
	_hold = 0.0
	brain.loco.move_to(goal, _cfg.pace, _cfg.stop_m)
	brain.aim.update(dt, true)
