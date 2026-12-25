extends "res://gravelight/tools_src/smoke_evac_online.gd"
## A round strike in each district while the guest watches from another.
const Routes := preload("res://gravelight/world/rocket/strike_routes.gd")
const Desk := preload("res://gravelight/world/rocket/launch_desk.gd")
const FRONT := "res://gravelight/maps/front_inn.tscn"
const SITES := [Vector2(223,157), Vector2(38,-237), Vector2(-91,40)]
var sent := 0
var seen := 0
var warned := 0


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if _step == "lobby" and Net.roster.size() >= 2 and Net.all_ready():
		Net.start_match(FRONT)
		_goto("loading")
	if map == null or map.session == null or not map.session.begun:
		return
	var desk := map.get_node("LaunchDesk") as Desk
	if _step == "loading":
		GameState.god_mode = true
		RoundManager.stop()
		map.director.set_physics_process(false)
		map.get_node("Gameplay/InnOpening").cancel()
		_goto("strike")
	if not _client_result.is_empty():
		if desk.history.size() != SITES.size():
			_fail("missing host impacts")
		_host_report()
	elif _step_t >= 4.0 and sent < SITES.size() and desk.history.size() == sent:
		desk._scheduled(SITES[sent])
		sent += 1
		_step_t = 0.0


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var desk := map.get_node("LaunchDesk") as Desk
	if _step == "lobby":
		_goto("strike")
		map.player.process_mode = Node.PROCESS_MODE_DISABLED
	map.player.global_position = Vector3(210, 1, 166) if seen == 2 else Vector3(12, 1, 8)
	if desk.cycle.seconds > 0 and warned == seen:
		var target := Routes.place(map, desk.cycle.point)
		if target.id == Routes.place(map, map.player.global_position).id:
			_fail("guest still in target district")
		warned += 1
	if desk.history.size() <= seen:
		return
	var hit := desk.history[seen]
	if Vector2(hit.x, hit.z).distance_to(SITES[seen]) > 0.5 or warned <= seen:
		_fail("missing warning or wrong site %d" % seen)
	var district := Routes.place(map, hit)
	if seen < 2 and not district.root.has_node("FallenRoof"):
		_fail("no rubble in " + str(district.name))
	_log("impact %d at %s in %s" % [seen, hit, district.name])
	seen += 1
	if seen == SITES.size():
		_client_finish()
