extends Node
## T-567, the looking pass for the express stations and the coast ropeway: each platform from the ground and from its
## deck, the coach and the cabin, and one whole boarding from the rider's own eyes (at the gate, through the door,
## aboard, under way, stepping out). The Inn's views come first, then the ride, so the far platform is seen with the
## train standing at it. Noon (DayCycle.hold_hour) so the surfaces read under the software renderer; `--night` adds
## the game's own night for the views marked so.
## Rendered runs only through WSL + Xvfb, one at a time:
##   sh tools/wsl_godot.sh --res=1280x720 --path . res://gravelight/tools_src/shots_transit.tscn -- --out=morning/screenshots/u42
##   [--only=express|ropeway|branch|halt|kaue|desk, several with commas] [--night] [--no-ride]
## T-568 adds views without a ride: the Express's branch to the quay, its quay halt with the train standing at it, the
## Waschkaue where a Kaltenbrunn match starts, and the launch desk's chart on the joined map.
## Headless it loads the map, visits every view, takes both rides and saves nothing.
const SCENE := "res://gravelight/maps/front_inn.tscn"
## [service node, tag, views at the first platform, views at the far platform]; a view is [name, eye, target, night too].
## The far platform of the ropeway is in the harbour's frame (`harbour`: true adds the district's position).
const LINES := [
	{"node": "FrontExpress", "tag": "express", "harbour": false,
		"near": [
			["inn_yard", [30.5, 1.7, 52.5], [26.5, 5.2, 63.0], true],
			["inn_stair", [35.6, 1.7, 61.2], [27.0, 5.6, 62.4], false],
			["inn_under", [29.2, 1.7, 57.6], [26.2, 4.4, 63.6], false],
			["inn_deck_east", [32.3, 8.4, 64.0], [23.5, 7.5, 65.7], true],
			["inn_deck_west", [19.8, 8.4, 64.0], [28.5, 7.6, 65.7], false],
			["inn_from_line", [26.0, 9.6, 73.5], [26.0, 7.6, 65.0], false],
			["inn_engine", [34.6, 8.3, 64.2], [38.6, 8.0, 67.0], false],
			["inn_prow", [60.5, 8.0, 60.2], [49.0, 7.4, 67.0], true],   # T-588: the power car's nose from beside the line
			["inn_set", [58.0, 13.0, 46.0], [30.0, 7.0, 67.0], true],    # and the whole set on its deck
			["inn_set_low", [44.0, 1.7, 50.0], [36.0, 7.0, 67.0], false],
		],
		"far": [
			["mine_yard", [207.8, 1.7, 158.2], [218.5, 5.2, 149.5], true],
			["mine_stair", [209.6, 1.7, 152.4], [218.0, 5.4, 151.2], false],
			["mine_deck_west", [214.5, 8.4, 149.2], [223.0, 7.5, 146.9], true],
			["mine_deck_east", [226.6, 8.4, 149.0], [218.0, 7.6, 146.9], false],
		]},
	{"node": "FrontCoastLine", "tag": "ropeway", "harbour": true,
		"near": [
			["inn_approach", [44.0, 1.7, -4.0], [53.2, 4.8, -15.0], true],
			["inn_stair", [52.4, 1.7, -3.2], [52.3, 4.8, -12.5], false],
			["inn_from_east", [62.5, 2.6, -13.0], [53.6, 5.2, -16.5], false],
			["inn_deck", [52.0, 5.95, -12.2], [53.6, 5.5, -19.0], true],
			["inn_cabin", [51.7, 5.9, -15.6], [54.6, 5.3, -13.8], false],
		],
		"far": [
			["quay_approach", [7.0, 1.7, 12.5], [14.0, 4.8, 5.5], true],
			["quay_stair", [4.6, 1.7, 5.3], [12.0, 4.6, 5.5], false],
			["quay_deck", [13.4, 5.95, 9.5], [15.4, 5.4, 2.5], true],
			["quay_from_water", [24.5, 3.0, 12.0], [14.5, 5.4, 5.5], false],
		]},
]

## T-568: places looked at without a ride. `frame`: the mounted district the views are measured in ("" the world);
## `stand`: the stop the Express is stood at first.
const PLACES := [
	{"tag": "branch", "frame": "", "views": [
		["junction", [166.0, 5.4, 84.0], [147.0, 6.5, 100.0], true],   # (T-588: the eye stood 3 m up, under the bank the far battle runs on)
		["salient_from_the_line", [157.2, 8.35, 107.9], [172.0, 4.0, 84.0], false],   # T-588: a rider's eye where the main line passes the far battle by the junction
		["past_the_rocket_site", [112.0, 2.2, 40.0], [132.75, 8.4, 18.0], false],
		["over_the_crossroads_road", [118.0, 1.7, -24.0], [132.75, 9.4, -8.0], false],
		["stream_and_forest", [143.0, 13.5, -52.0], [124.0, 10.4, -92.0], false],
		["ridge", [124.0, 13.2, -128.0], [106.0, 11.4, -143.0], false],
	]},
	{"tag": "halt", "frame": "Totenhafen", "stand": 2, "views": [
		["from_the_quay", [20.0, 1.7, 15.0], [17.0, 6.8, -3.5], true],
		["round_the_workshop", [36.0, 1.7, 14.0], [62.0, 7.2, -2.0], false],
		["deck", [11.2, 8.35, -2.3], [22.0, 7.5, -3.4], false],
		["flight_from_the_ropeway", [13.6, 5.9, 7.2], [13.55, 6.9, -2.0], false],
		["from_the_line", [44.0, 9.0, -9.5], [20.0, 7.0, -4.0], false],
	]},
	{"tag": "kaue", "frame": "Kaltenbrunn", "views": [
		["spawn", [10.0, 1.6, 29.8], [9.6, 1.5, 22.0], true],
		["west_wall", [12.4, 1.6, 28.9], [4.2, 1.7, 28.4], false],
		["east_wall", [7.6, 1.6, 28.7], [15.8, 1.6, 29.3], false],
		["back_wall", [10.6, 1.6, 26.9], [10.9, 2.3, 31.8], false],
		["pier", [12.6, 1.6, 29.6], [10.4, 1.6, 26.2], false],
		["front", [10.0, 1.7, 19.6], [10.0, 2.1, 26.0], true],
		["west_door", [5.2, 1.6, 22.6], [5.6, 1.5, 26.4], false],
		["roof_and_wires", [20.5, 6.6, 22.0], [10.0, 3.6, 28.0], false],
	]},
]

var _out := "res://morning/screenshots/u42"
var _night := false
var _ride := true
var _only := ""
var _headless := false
var _saved := 0
var _n := 0
var map: MapRoot
var cam: Camera3D
var day: DayCycle
## Every screen layer that was showing (the HUD, the subtitles, the world marks): hidden for the views, shown again
## for the one frame that is about what the player reads at the gate.
var _layers: Array[CanvasLayer] = []


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7)
		elif a == "--night":
			_night = true
		elif a == "--no-ride":
			_ride = false
	if not _out.begins_with("res://") and not _out.is_absolute_path():
		_out = "res://" + _out
	_headless = DisplayServer.get_name() == "headless"
	if not _headless:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	ProfileSave.path = "user://_qa_shots_transit_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_shots_transit_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	_run.call_deferred()


func _run() -> void:
	GameState.bot_count = 0
	Campaign.reset()
	map = (load(SCENE) as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	for i in 60:
		await get_tree().physics_frame
	GameState.god_mode = true
	RoundManager.stop()
	map.director.set_physics_process(false)
	var opening := map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.cancel()
	for zone: StringName in [&"GROUNDS", &"FRIEDHOF", &"COAST", &"HARBOUR_GATE", &"A_QUAY", &"A_MINEHEAD"]:
		GameState.open_zone(zone)
	for layer: CanvasLayer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if layer.visible:
			_layers.append(layer)
	_screen(false)
	Economy.grant_raw(map.player.player_id, 20000)
	cam = Camera3D.new()
	cam.far = 1200.0
	cam.fov = 70.0
	cam.cull_mask &= ~WeaponHolder.VM_LAYER
	map.add_child(cam)
	day = get_tree().get_first_node_in_group(&"day_cycle") as DayCycle
	var only := _only.split(",", false)
	for line: Dictionary in LINES:
		if not only.is_empty() and not only.has(str(line.tag)):
			continue
		var service: Node3D = map.get_node(str(line.node))
		var far_at: Vector3 = (map.get_node("Totenhafen") as Node3D).position if bool(line.harbour) else Vector3.ZERO
		if service.dock != 0:
			await _go(service, false)
		for view: Array in line.near:
			await _view(str(line.tag), view, Vector3.ZERO)
		if _ride:
			await _go(service, true, str(line.tag))
		else:   # only for a look at the far platform: stand the cars there without the ride
			_stand(service, 1)
		for view: Array in line.far:
			await _view(str(line.tag), view, far_at)
	for place: Dictionary in PLACES:
		if not only.is_empty() and not only.has(str(place.tag)):
			continue
		if place.has("stand"):
			var express: Node3D = map.get_node("FrontExpress")
			while express.state != &"idle":
				await get_tree().physics_frame
			_stand(express, int(place.stand))
		var shift: Vector3 = (map.get_node(str(place.frame)) as Node3D).position if str(place.frame) != "" else Vector3.ZERO
		for view: Array in place.views:
			await _view(str(place.tag), view, shift)
	if only.is_empty() or only.has("desk"):
		await _desk()
	print("RESULT shots_transit %s (%d frames%s)" % ["PASS" if _saved > 0 else "FAIL", _saved, ", headless: nothing saved" if _headless else ""])
	get_tree().quit(0 if _saved > 0 else 1)


## Stands a service's cars at stop `i` without a ride (T-584: the Express keeps its place along the ring in `u_at`,
## so naming the stop alone left it where it was).
func _stand(service: Node3D, i: int) -> void:
	service.dock = i
	if "u_at" in service:
		service.u_at = service.stop_u(i)
	service._update_cars()
	service._doors(true)


## One fixed view. The player stands under the camera, so the streamer and the view cells show what a player there gets.
func _view(tag: String, view: Array, shift: Vector3) -> void:
	var eye := Vector3(view[1][0], view[1][1], view[1][2]) + shift
	var aim := Vector3(view[2][0], view[2][1], view[2][2]) + shift
	var p := map.player
	p.set_physics_process(false)
	p.global_position = eye - Vector3.UP * 1.6
	p.velocity = Vector3.ZERO
	cam.global_position = eye
	cam.look_at(aim, Vector3.UP)
	cam.current = true
	if day != null:
		day.hold_hour(12.0)
	await _settle()
	await _shot("%s_%s" % [tag, view[0]])
	if _night and bool(view[3]) and day != null:
		day.hold_hour(0.0)
		await _settle()
		await _shot("%s_%s_night" % [tag, view[0]], false)


## Takes the service from the platform it stands at to the other one, as a rider. `tag` not empty: frames from the
## rider's own eyes on the way (the prompt at the gate, the door, the seat, the run, the far platform).
func _go(service: Node3D, paid_look: bool, tag: String = "") -> void:
	var p := map.player
	var side: int = service.dock
	var gate: Node3D = service.terminals[side]
	while service.state != &"idle":
		await get_tree().physics_frame
	p.set_physics_process(true)
	p.global_position = (service.platforms[side] as Vector3) + Vector3.UP * 0.08
	p.velocity = Vector3.ZERO
	# look at the nearer car's door, the way a player walks up to it
	var door: Vector3 = service.car_door(0)
	if (service.car_door(1) as Vector3).distance_squared_to(p.global_position) < door.distance_squared_to(p.global_position):
		door = service.car_door(1)
	p.look_at(Vector3(door.x, p.global_position.y, door.z))
	p.set_look_pitch(-0.1)
	p.reset_physics_interpolation()
	if day != null:
		day.hold_hour(12.0)
	var eyes := paid_look and tag != ""
	if eyes:
		p.camera.current = true
		_screen(true)
		await _settle()
		await _shot(tag + "_ride_1_at_the_gate")
		_screen(false)
	p.look_at(Vector3(gate.global_position.x, p.global_position.y, gate.global_position.z))
	p.set_look_pitch(-0.1)
	for i in 6:
		await get_tree().physics_frame
	p.use_interactable(gate)
	if eyes:
		# through the door: the walk-in takes about a second, so the frame is taken part of the way along it
		var steps := 0
		while service._step_in.has(p.player_id) and float(service._step_in[p.player_id].t) < float(service._step_in[p.player_id].s) * 0.45 and steps < 240:
			await get_tree().physics_frame
			steps += 1
		await _shot(tag + "_ride_2_through_the_door")
		while service._step_in.has(p.player_id):
			await get_tree().physics_frame
		for i in 20:
			await get_tree().process_frame
		await _shot(tag + "_ride_3_aboard")
	while service.state == &"boarding":
		await get_tree().physics_frame
	if eyes:
		while service.state == &"ride" and service.elapsed < float(service.link.duration) * 0.42:
			await get_tree().physics_frame
		await _shot(tag + "_ride_4_under_way")
		# and the cars from beside the line at the same moment
		var car: Node3D = service.art.cars[0]
		cam.global_position = car.global_position + car.global_basis.x * 9.0 - car.global_basis.z * 13.0 + Vector3.UP * 4.0
		cam.look_at(car.global_position - car.global_basis.x * 2.5 + Vector3.UP * 1.4, Vector3.UP)
		cam.current = true
		for i in 12:
			await get_tree().process_frame
		await _shot(tag + "_ride_5_from_beside")
		p.camera.current = true
	while service.state in [&"ride", &"call"]:
		await get_tree().physics_frame
	if service.state == &"dwell":   # T-568: the express waits at a stop of its round; this rider gets off here
		p.use_interactable(service.terminals[service.dock])
		for i in 3:
			await get_tree().physics_frame
	if eyes:
		var steps := 0
		while service._step_out.has(p.player_id) and float(service._step_out[p.player_id].t) < float(service._step_out[p.player_id].s) * 0.5 and steps < 240:
			await get_tree().physics_frame
			steps += 1
		await _shot(tag + "_ride_6_stepping_out")
	while p.carry != null:
		await get_tree().physics_frame
	if eyes:
		for i in 30:
			await get_tree().process_frame
		await _shot(tag + "_ride_7_on_the_far_platform")
	p.set_physics_process(false)


## T-568: the launch desk's chart as the crew sees it on the joined map: the whole front with Kaltenbrunn chosen, then
## Kaltenbrunn's own sheet with the rail yard chosen. Nothing is launched.
func _desk() -> void:
	var desk := map.get_node("LaunchDesk")
	var p := map.player
	(map.get_node("Gameplay/Door_Rocket") as BuyDoor).open()
	p.set_physics_process(false)
	p.global_position = Vector3(116.85, 0, 25.93)
	p.velocity = Vector3.ZERO
	p.camera.current = true
	if day != null:
		day.hold_hour(12.0)
	for i in 6:
		await get_tree().physics_frame
	desk.interact(p)
	for i in 4:
		await get_tree().process_frame
	if desk.chart == null:
		print("[shots_transit] the launch desk's chart did not open")
		return
	var menu: CanvasLayer = desk.chart
	menu.select((menu.tab(menu.target).stops as Dictionary)["KALTENBRUNN"])
	await _settle()
	await _shot("desk_whole_front")
	menu.switch_map(&"map01_kaltenbrunn")
	menu.select((menu.tab(menu.target).stops as Dictionary)["RAIL YARD"])
	await _settle()
	await _shot("desk_kaltenbrunn_tab")
	menu.close()
	for i in 4:
		await get_tree().process_frame


func _screen(on: bool) -> void:
	for layer: CanvasLayer in _layers:
		if is_instance_valid(layer):
			layer.visible = on


func _settle() -> void:
	for i in (20 if _headless else 45):
		await get_tree().process_frame


func _shot(name_: String, count := true) -> void:
	if count:
		_n += 1
	_saved += 1
	var file := "%02d_%s" % [_n, name_]
	if _headless:
		print("[shots_transit] (headless) visited %s" % file)
		return
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(_out.path_join(file + ".png"))
	get_viewport().get_texture().get_image().save_png(path)
	print("[shots_transit] saved ", path)
