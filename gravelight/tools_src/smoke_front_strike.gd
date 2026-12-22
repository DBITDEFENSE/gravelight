extends Node
## --headless --fixed-fps 60 --audio-driver Dummy res://gravelight/tools_src/smoke_front_strike.tscn
## T-568: the launch desk on the joined map. Its chart opens on the whole front with a tab per district. A point in
## Kaltenbrunn, on Totenhafen's quay and on the road between the districts is a live target: the rocket lands there
## this match, kills what stands under it and opens that district's passage. Open water, the forest and the sheet's
## margin are refused, and the Inn stands through all of it.
const Desk := preload("res://gravelight/world/rocket/launch_desk.gd")
const Chart := Desk.Chart
const Routes := Desk.Routes
const FAST := {"arm_down_at":0.2,"arm_down_seconds":0.5,"count_at":0.3,"ignite_at":1.1,"main_at":1.4,"liftoff_at":1.6,"gone_after":1.9}
const SEAT := Vector3(116.85,0,25.93)
const MINE := &"map01_kaltenbrunn"
var map: MapRoot
var p: Player
var desk: Desk
var rl: RocketLaunch
var fails := 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_strike.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_front_strike.cfg"
	GLSettings.values["bot_local_ai"] = false
	Campaign.reset()
	GameState.bot_count = 0
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
	print("[front_strike] ", "PASS " if ok else "FAIL ", label)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait for the rocket sent to `at`: put a zombie under it as it comes down, and return once it has burst.
func _strike(at: Vector2, label: String) -> Zombie:
	var before := desk.history.size()
	_check(rl.destination.is_equal_approx(at) and desk.marker >= 0, "%s: the rocket is on its way to %s, marked on the map" % [label, at])
	var left := 900
	while desk.remaining < 0.0 and left > 0:
		await get_tree().physics_frame
		left -= 1
	_check(left > 0, "%s: it comes down" % label)
	var victim: Zombie = null
	map.director.debug_spawn(1)
	await _frames(2)
	for z: Zombie in map.director.active_zombies():
		victim = z
		z.global_position = desk.landing + Vector3(1.5, 0.05, 0.0)
		break
	left = 240
	while desk.history.size() == before and left > 0:
		await get_tree().physics_frame
		left -= 1
	await _frames(3)
	_check(desk.history.size() == before + 1, "%s: one impact" % label)
	return victim


func _dead(z: Zombie) -> bool:
	return z != null and (not is_instance_valid(z) or not z.is_active() or z.hp <= 0.0)


func _run() -> void:
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	await _frames(80)
	RoundManager.stop()
	map.get_node("Gameplay/InnOpening").cancel()
	p = map.player
	desk = map.get_node("LaunchDesk")
	rl = desk.launch
	p.process_mode = Node.PROCESS_MODE_DISABLED
	GameState.input_blocked = false
	rl.cfg = rl.cfg.duplicate(true)
	rl.cfg.merge(FAST, true)
	map.get_node("Gameplay/Door_Rocket").open()
	p.global_position = SEAT
	await _frames(3)
	_check(map.one_front and map.districts.has("valley") and map.districts.has("harbour") and desk.can_interact(p),
		"the joined map with both districts, the crew at the desk")

	# --- what the host refuses
	for bad: Vector2 in [Vector2.INF, Vector2(900, 900), Vector2(60, -262), Vector2(150, -120)]:
		desk.net_by_select(p.player_id, bad)
	_check(rl.phase == RocketLaunch.Phase.READY and not rl.destination.is_finite(),
		"no rocket for a point off the sheet, in open water or in the forest")

	# --- the chart: the whole front first, a tab per district
	desk.interact(p)
	await _frames(2)
	var menu: Chart = desk.chart
	_check(menu != null and GameState.input_blocked, "the chart opens")
	if menu == null:
		_end()
		return
	var ids: Array = menu.places.map(func(row: Dictionary) -> StringName: return row.id)
	_check(ids == [Chart.FRONT, Chart.HOME, MINE, &"map02_totenhafen"] and menu.tabs.get_child_count() == 4,
		"tabs: the whole front and the three districts %s" % [ids])
	var front: Dictionary = menu.tab(Chart.FRONT)
	_check(menu.target == Chart.FRONT and menu.md == MapState.current().data
		and menu.landmarks.get_child_count() == (front.stops as Dictionary).size(), "it opens on the joined sheet with its own stops")
	for label: String in front.stops:
		_check(Chart.on_front(map, front.stops[label]), "the whole sheet's stop %s is a target" % label)
	menu.select(Vector2(60, -262))
	_check(menu.confirm.disabled, "open water cannot be launched at")
	menu.select(Vector2(120, 98))
	_check(not menu.confirm.disabled and menu.line.text.contains(str(Routes.config().front.open_name)),
		"the freight road can: %s" % menu.line.text)
	for row: Dictionary in menu.places:
		menu.switch_map(row.id)
		for label: String in row.stops:
			menu.select(row.stops[label])
			_check(not menu.confirm.disabled and Chart.on_front(map, menu.world_point()),
				"%s / %s is a target at %s" % [row.label, label, menu.world_point()])
	# a click on Kaltenbrunn's own sheet is a point of the world
	menu.switch_map(MINE)
	var yard: Vector2 = Chart.LANDMARKS[MINE]["RAIL YARD"]
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = menu.md.world_to_uv(Vector3(yard.x, 0, yard.y)) * menu.sheet.size
	menu._map_input(click)
	var world := yard + Vector2(190, 150)
	_check(menu.point.distance_to(yard) < 0.05 and menu.world_point().distance_to(world) < 0.05
		and menu.line.text.contains("Kaltenbrunn"), "a click on the district's sheet: %s -> %s, '%s'" % [menu.point, menu.world_point(), menu.line.text])
	menu._confirm()
	await _frames(2)
	_check(desk.chart == null and not GameState.input_blocked, "one press launches (only the Inn asks twice) and play goes on")

	# --- Kaltenbrunn, live
	var mine: Node3D = map.districts["valley"]
	_check(not mine.has_node("Strike_RAIL_YARD"), "no passage before the strike")
	var victim := await _strike(world, "Kaltenbrunn")
	var hit: Vector3 = desk.history[-1]
	_check(Vector2(hit.x, hit.z).distance_to(world) < 0.5 and absf(hit.y) < 0.5, "it lands in the rail yard, on the ground: %s" % hit)
	_check(_dead(victim), "the zombie under it is dead")
	_check(not desk.destroyed and not GameState.has_flag(Desk.Bomber.RUIN), "the Inn stands")
	var gate := mine.get_node_or_null("Strike_RAIL_YARD")
	_check(gate != null and gate.get_child_count() == 2 and not map.has_node("Strike_RAIL_YARD"), "Kaltenbrunn's own passage opens, under its mount")
	if gate != null:
		var spec: Dictionary = Routes.config().sites[MINE]["RAIL YARD"]
		var a := Vector3(spec.a[0], spec.a[1], spec.a[2]) + mine.position
		var b := Vector3(spec.b[0], spec.b[1], spec.b[2]) + mine.position
		var entry := gate.get_node("Entry")
		var back := gate.get_node("Return")
		_check(entry.global_position.distance_to(a) < 0.05 and back.global_position.distance_to(b) < 0.05
			and entry.destination.distance_to(b) < 0.05 and back.destination.distance_to(a) < 0.05, "both mouths stand in the district, each leading to the other")
		_check(entry.landing(p).is_finite() and back.landing(p).is_finite(), "both landings are free in the joined world")
	_check(desk.scars.size() == 1 and absf(desk.scars[0].global_position.y - hit.y) < 0.05, "the scar lies where it landed")

	# --- Totenhafen, from the whole sheet's stop
	rl.net_ready()
	p.global_position = SEAT
	await _frames(3)
	desk.interact(p)
	await _frames(2)
	menu = desk.chart
	_check(menu != null and menu.target == Chart.FRONT, "the chart opens on the whole front again")
	if menu == null:
		_end()
		return
	var quay: Vector2 = front.stops["TOTENHAFEN"]
	menu.select(quay)
	_check(menu.line.text.contains("Totenhafen"), "the stop names its district: '%s'" % menu.line.text)
	menu._confirm()
	await _frames(2)
	var sea: Node3D = map.districts["harbour"]
	victim = await _strike(quay, "Totenhafen")
	hit = desk.history[-1]
	_check(Vector2(hit.x, hit.z).distance_to(quay) < 0.5, "it lands on the quay: %s" % hit)
	_check(_dead(victim), "the zombie under it is dead")
	_check(sea.has_node("Strike_QUAY") and sea.get_node("Strike_QUAY").get_child_count() == 2, "Totenhafen's own passage opens")
	_check(desk.scars.size() == 2 and absf(desk.scars[1].global_position.y - hit.y) < 0.05,
		"the scar lies on what the rocket met (%.2f m up), not at the Inn's ground level" % hit.y)

	# --- the road between the districts
	rl.net_ready()
	p.global_position = SEAT
	await _frames(3)
	var passages := _passages()
	var road := Vector2(120, 98)
	desk.net_by_select(p.player_id, road)
	await _strike(road, "the freight road")
	hit = desk.history[-1]
	_check(Vector2(hit.x, hit.z).distance_to(road) < 0.5, "it lands on the road: %s" % hit)
	_check(_passages() == passages, "a strike on the country between the districts opens no passage")
	_check(not desk.destroyed and desk.history.size() == 3, "three impacts, the Inn stands")
	_end()


func _passages() -> int:
	var n := 0
	for holder: Node in [map, map.districts["valley"], map.districts["harbour"]]:
		for child: Node in holder.get_children():
			if String(child.name).begins_with("Strike_"):
				n += 1
	return n


func _end() -> void:
	print("[front_strike] RESULT ", "PASS" if fails == 0 else "FAIL %d" % fails)
	get_tree().quit(int(fails > 0))
