extends Control
## One local bearing, plus permanent departure icons on the district chart.
## Never issues a bot order or shares the player's pins with a second peer.
const Region := preload("res://gravelight/world/front_stream.gd")
const World := preload("res://gravelight/world/front_world.gd")
const TITLES := ["Train", "Drive", "Fly", "Ropeway"]
const COLOURS := [Color("ffc071"), Color("e5dda8"), Color("9ddbe5"), Color("b9d8a6")]
## T-565: the route to a further district and that district's side number. The first three routes join the Inn
## (side 0) and Kaltenbrunn (side 1); the ropeway joins the Inn and the harbour (side 2).
const COAST := 3
const HARBOUR := 2
var map: MapRoot
var targets: Array[Array] = []
var cfg: Dictionary
var side := 0
var mode := 0
var automatic := true
var left := 0.0
var _update := 0.0
var _path_left := 0.0
var _corner := Vector3.INF
var _stations := PackedStringArray()
## T-565: the ropeway's two stops (the Inn's, the quay's); empty when the world has no further district.
var coast: Array[Vector3] = []
var _coast_line: Node

static func install(root: MapRoot) -> void:
	var guide = new()
	guide.name = "FrontTravel"
	guide.map = root
	guide.cfg = root.links.wayfinding
	guide.left = guide.cfg.initial_s
	guide.side = 1 if root.valley_start else 0
	var service = root.get_node("FrontExpress")
	var flights = root.get_node("FrontBomber")
	guide.targets.assign([service.platforms, [
		root.get_node("Motorcycles/KradInnStation").home_pos,
		root.get_node("Motorcycles/KradMinehead").home_pos], flights.platforms])
	guide._coast_line = root.get_node_or_null("FrontCoastLine")
	if guide._coast_line != null:
		guide.coast.assign(guide._coast_line.platforms)
		if str(root.start_row.get("id", "")) == str(guide._coast_line.cfg.district):
			guide.side = HARBOUR
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.hud.add_child(guide)
	guide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide.add_to_group(&"front_travel")
	guide._chart.call_deferred()


func _chart() -> void:
	var chart := MapState.current()
	if chart == null or chart.data == null:
		return
	# Motorcycles already register moving markers through RideRoutes.
	for i in 2:
		_stations.append(chart.data.zone_label_at(targets[0][i]))
		for slot: int in [0,2]:
			var service := "Express" if slot == 0 else "Flight"
			var label := "%s\n%s to %s\n%d Scrip per squad" % [_stop_name(slot, i), service, destination(i), _fare(slot)]
			chart.add_marker({"pos": targets[slot][i],
				"label":label, "kind":"note", "color":COLOURS[slot], "owner":0, "target":"any"})
	var express = map.get_node("FrontExpress")
	for i in range(2, targets[0].size()):   # T-568: the express's stops beyond the first two (the quay halt)
		_stations.append(chart.data.zone_label_at(targets[0][i]))
		chart.add_marker({"pos": targets[0][i], "label": "%s\nExpress to %s\n%d Scrip per squad" % [
			_stop_name(0, i), express.cfg.names[express.next_stop(i)], _fare(0)], "kind": "note", "color": COLOURS[0], "owner": 0, "target": "any"})
	for i in coast.size():
		chart.add_marker({"pos": coast[i], "label": "Ropeway station\nRopeway to %s\n%d Scrip per squad" % [
			_coast_line.cfg.names[1 - i], int(_coast_line.cfg.cost)], "kind": "note", "color": COLOURS[COAST], "owner": 0, "target": "any"})


## T-565: the route in force. The harbour's rides are the ropeway and (T-568) the express's quay halt, and
## Kaltenbrunn has no ropeway: from there the way to the coast is the express, which goes on to the quay.
func route() -> int:
	if mode < 0 or coast.is_empty():
		return mode
	if side == HARBOUR:
		return 0 if mode == 0 and targets[0].size() > HARBOUR else COAST
	if mode == COAST and side == 1:
		return 0
	return mode


## Where the route in force leaves from, on the side the player is on.
func target() -> Vector3:
	var r := route()
	if r == COAST:
		return coast[1 if side == HARBOUR else 0]
	return targets[r][side]


func _stop_name(slot: int, origin: int) -> String:
	if slot == COAST:
		return "Ropeway station"
	if slot == 2:
		return "Bomber radio"
	return _stations[origin] if origin < _stations.size() else "Station"


func _fare(slot: int) -> int:
	if slot == COAST:
		return int(_coast_line.cfg.cost)
	return int(map.get_node("FrontExpress").link.cost) if slot == 0 else int(map.links.bomber.cost)


func district() -> int:
	var part := Region.district(map.player.global_position, map.links)
	if part == Region.ROAD:
		return int(map.player.global_position.distance_squared_to(targets[0][0]) > map.player.global_position.distance_squared_to(targets[0][1]))
	if part > Region.ROAD:
		if coast.is_empty():
			return 0
		if World.is_road(map.links, part) and map.player.global_position.distance_squared_to(coast[0]) < map.player.global_position.distance_squared_to(coast[1]):
			return 0
		return HARBOUR
	return part


func destination(i: int) -> String:
	var express = map.get_node("FrontExpress")
	if i == HARBOUR:
		return str(express.cfg.names[express.next_stop(i)]) if route() == 0 else str(_coast_line.cfg.names[0])
	if route() == COAST:
		return str(_coast_line.cfg.names[1])
	return express.cfg.names[1-i]


func select_route(index: int) -> Vector3:
	side = district()
	automatic = false
	mode = index
	_corner = Vector3.INF
	_path_left = 0.0
	if route() == 1:
		_bike_target()
	visible = false
	return target() if mode >= 0 else Vector3.ZERO


func _bike_target() -> void:
	var best := INF
	for bike in map.get_node("Motorcycles").get_children():
		if not bike is Motorcycle or bike.rider != null or bike.health <= 0.0:
			continue
		var pos: Vector3 = bike.global_position
		if Region.district(pos, map.links) != side:
			continue
		var cost := map.player.global_position.distance_squared_to(pos)
		# Prefer a freight bike while it is parked beside the station.
		if bike.name == &"Krad":
			cost += map.player.global_position.distance_squared_to(targets[0][side])
		if cost < best:
			targets[1][side] = pos
			best = cost


func _gate() -> BuyDoor:
	if side == Region.INN and not GameState.is_zone_open(&"GROUNDS"):
		return map.get_node("Gameplay/Door_Front") as BuyDoor
	if route() == 2:
		var door := map.get_node("Gameplay/Door_Airfield" if side == 0 else "Kaltenbrunn/Gameplay/Door_RailYard") as BuyDoor
		if not door.is_open:
			return door
	return null


func _next_turn() -> Vector3:
	var door := _gate()
	var goal: Vector3 = door.global_position if door else target()
	var nav := map.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(nav) == 0:
		return goal
	var here := map.player.global_position
	var path := NavigationServer3D.map_get_path(nav,here,goal,true,map.director.nav_mask)
	if not path.is_empty() and path[-1].distance_to(goal) < float(cfg.arrival_m):
		for point in path:
			if point.distance_to(here) > float(cfg.corner_m):
				return point
	return goal


func _process(dt: float) -> void:
	if mode < 0:
		return
	var p := map.player
	if not is_instance_valid(p) or p.spectating or p.downed or not p.is_alive() or GameState.input_blocked \
			or GameState.phase != GameState.Phase.PLAYING or get_viewport().get_camera_3d() != p.camera:
		visible = false
		return
	if automatic:
		left -= dt
	if (automatic and left <= 0) or p.carry != null:
		select_route(-1)
		return
	_path_left -= dt
	_update -= dt
	if _update > 0:
		return
	_update = cfg.refresh_s
	if p.global_position.distance_to(target()) < float(cfg.arrival_m):
		select_route(-1)
		return
	if _path_left <= 0.0:
		if route() == 1:
			_bike_target()
		_corner = _next_turn()
		_path_left = cfg.path_s
	visible = true
	queue_redraw()


func _draw() -> void:
	if mode < 0:
		return
	var player := map.player
	var at: Vector3 = target()
	var way := route()
	var info := "MOTORCYCLE   /   FREIGHT ROAD"
	if way != 1:
		info = "%s   /   %d SCRIP PER SQUAD" % [_stop_name(way, side).to_upper(), _fare(way)]
	var gate := _gate()
	if gate:
		at = gate.global_position
		info = "OPEN " + gate.label.to_upper()
	var v := (_corner if _corner.is_finite() else at) - player.global_position
	var angle := wrapf(atan2(-v.x,-v.z) - player.global_rotation.y, -PI, PI)
	var heading := "%s   /   %s    %d m" % [TITLES[way].to_upper(), destination(side).to_upper(), ceili(at.distance_to(player.global_position))]
	var accent: Color = COLOURS[way]
	var face := MenuKit.stamp_font()
	var small := MenuKit.type_font()
	var width := maxf(face.get_string_size(heading,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x,small.get_string_size(info,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x) + 62.0
	var left_edge := clampf((size.x-width)*0.5 - angle/PI*size.x,18.0,maxf(18,size.x-width-18))
	var base := Vector2(left_edge,size.y*float(cfg.screen_y)).round()
	draw_rect(Rect2(base,Vector2(width,51)),Color("151818db"))
	draw_rect(Rect2(base,Vector2(3,51)),accent)
	var point := base + Vector2(25,25)
	var arrow := Vector2.UP.rotated(-angle)
	var across := arrow.orthogonal()
	draw_colored_polygon(PackedVector2Array([point+arrow*13,point-arrow*10+across*8,
		point-arrow*5,point-arrow*10-across*8]),accent)
	draw_string(face,base+Vector2(46,22),heading,HORIZONTAL_ALIGNMENT_LEFT,-1,18,accent)
	draw_string(small,base+Vector2(46,41),info,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("f5e6c7"))
