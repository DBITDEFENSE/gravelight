extends "res://gravelight/tools_src/smoke_front_online.gd"
## --headless --audio-driver Dummy res://gravelight/tools_src/smoke_front_tide_online.tscn
## T-565: a real host and client in the joined map. The host stays at the Inn, the client stands in Totenhafen's
## lower pens through one tide: round 3's high water, then the pump crank. The client must get all of it (the banner,
## the Operator, the water, the wading) and the host none of it.
const World := preload("res://gravelight/world/front_world.gd")
const HARBOUR := 3
const PEN := Vector3(42.0, -3.3, 67.0)   # (the harbour's own frame: the lower pens' flood box)

var seen := {}          # every banner text this peer's HUD showed
var wet := false
var dry := false
var waded := false
var top_y := -99.0


func _tide(map: MapRoot) -> TideController:
	return map.get_node_or_null("Totenhafen/Gameplay/Tide") as TideController


func _banners() -> Array:
	var c: Dictionary = GLData.load_json("res://data/gravelight/map02.json").tide
	return [str(c.banner_rising), str(c.banner_falling), str(c.banner_warn), str(c.banner_spring), str(c.banner_spring_warn)]


func _tide_lines() -> int:
	var n := 0
	for key: String in GLVO.fired:
		if key.contains("TIDE"):
			n += int(GLVO.fired[key])
	return n


func _watch(map: MapRoot) -> void:
	var label: Variant = map.hud.get("_banner") if map.hud != null else null
	if label != null and str(label.text) != "" and float(label.modulate.a) > 0.0:
		seen[str(label.text)] = true


func _interior(map: MapRoot) -> bool:
	return bool((map.get_node("FrontStream").get("_sets") as Array)[0].resident)


## What the peer at the Inn must never get while the harbour floods.
func _quiet(map: MapRoot) -> void:
	_watch(map)
	for text: String in _banners():
		if seen.has(text):
			_fail("the Inn's player was shown the tide's banner: " + text)
			seen.erase(text)
	if map.player.has_status(&"wading"):
		_fail("the Inn's player is wading")
	if _tide_lines() > 0:
		_fail("the Inn's player heard the Operator's tide line")
		GLVO.fired.clear()
	if _interior(map):
		_fail("the harbour's interior is drawn for the player at the Inn")


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if _step == "lobby":
		if Net.roster.size() >= 2 and Net.all_ready():
			Net.start_match(FRONT)
			_goto("loading")
		return
	if map == null or map.session == null or not map.session.begun:
		return
	var tide := _tide(map)
	if tide == null:
		_fail("no tide under the harbour's mount")
		_finish()
		return
	if not _client_result.is_empty() and _step != "mirror":
		_fail("the peer quit before the tide was over")
		_host_report()
		return
	var other: Player = map.players[2]
	match _step:
		"loading":
			map.get_node("Gameplay/InnOpening").cancel()
			GameState.god_mode = true
			map.director.set_physics_process(false)
			RoundManager.stop()
			for zone: StringName in [&"GROUNDS", &"COAST", &"HARBOUR_GATE", &"A_QUAY", &"D_PENHALL", &"F_LOWERPENS"]:
				GameState.open_zone(zone)
			GameState.set_flag(&"tide_qa", true)
			_goto("split")
		"split":
			if Region.district(other.global_position, map.links) == HARBOUR and _step_t > 3.0:
				if Region.district(map.player.global_position, map.links) != Region.INN:
					_fail("the host is not at the Inn: %s" % map.player.global_position)
				_log("host at the Inn %s, peer in the harbour %s" % [map.player.global_position, other.global_position])
				GLVO.fired.clear()
				seen.clear()
				RoundManager.debug_set_round(3)
				RoundManager.advance_round()
				RoundManager.to_spawn = 24   # (nothing spawns: the round stays open while the water moves)
				if tide.stage != TideController.STAGE_HIGH:
					_fail("round 3 is not a high tide (%s)" % tide.stage)
				_goto("rising")
			elif _step_t > 40.0:
				_fail("the peer never reached the harbour: %s" % other.global_position)
				_finish()
		"rising":
			_quiet(map)
			if tide.flooded and GameState.has_flag(&"flooded") and tide.is_wading(other.global_position) and _step_t > 16.0:
				_log("flooded at level %.2f, the peer wades at %s" % [tide.level, other.global_position])
				if World.inside(tide, map.player.global_position) or tide.is_wading(map.player.global_position):
					_fail("the tide reaches the Inn")
				_goto("high")
			elif _step_t > 60.0:
				_fail("no flood on the host (level %.2f, flooded %s, peer wading %s)" % [tide.level, tide.flooded, tide.is_wading(other.global_position)])
				_finish()
		"high":
			_quiet(map)
			if _step_t > 3.0:
				for i: int in 8:   # (the pump crank's own call: each one shortens the hold, the last lets the water out)
					if tide.target > tide.level - 0.5 and tide.can_crank():
						tide.crank_completed()
				if tide.target > -3.9:
					_fail("the pump crank did not let the water out (target %.2f)" % tide.target)
				_goto("falling")
		"falling":
			_quiet(map)
			if not tide.flooded and not GameState.has_flag(&"flooded") and tide.level < -3.9:
				GameState.set_flag(&"tide_done", true)
				_goto("mirror")
			elif _step_t > 60.0:
				_fail("the water never fell (level %.2f)" % tide.level)
				_finish()
		"mirror":
			_quiet(map)
			if not _client_result.is_empty():
				_host_report()
			elif _step_t > 40.0:
				_fail("the peer never reported")
				_finish()


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	var tide := _tide(map)
	var harbour := map.get_node_or_null("Totenhafen") as Node3D
	if tide == null or harbour == null:
		_fail("no harbour on the peer")
		_client_finish()
		return
	_watch(map)
	match _step:
		"lobby":
			if GameState.has_flag(&"tide_qa"):
				map.get_node("Gameplay/InnOpening").cancel()
				var at: Vector3 = NavigationServer3D.map_get_closest_point(map.get_world_3d().navigation_map, harbour.to_global(PEN))
				if at.distance_to(harbour.to_global(PEN)) > 3.0:
					_fail("no floor in the lower pens near %s (%s)" % [harbour.to_global(PEN), at])
				map.player.global_position = at + Vector3.UP * 0.05
				map.player.velocity = Vector3.ZERO
				_goto("low")
		"low":
			if tide.stage == TideController.STAGE_HIGH:
				_goto("rising")
			elif _step_t > 60.0:
				_fail("the peer never saw round 3's tide")
				_client_finish()
		"rising":
			var water := harbour.get_node_or_null("TideWater") as Node3D
			if water != null and water.is_inside_tree():
				top_y = maxf(top_y, water.global_position.y)
			waded = waded or map.player.has_status(&"wading")
			if tide.flooded and tide.is_wading(map.player.global_position) and waded:
				wet = true
			if wet and (tide.target < tide.level - 0.5 or GameState.has_flag(&"tide_done")):
				_goto("falling")
			elif _step_t > 90.0:
				_fail("the peer in the pens never got wet (level %.2f, flooded %s, wading %s, at %s)" % [tide.level, tide.flooded, waded, map.player.global_position])
				_client_finish()
		"falling":
			if not tide.flooded and tide.level < -3.9:
				dry = true
				_goto("report")
			elif _step_t > 60.0:
				_fail("the water never fell for the peer (level %.2f)" % tide.level)
				_client_finish()
		"report":
			if _step_t < 4.0:   # (the falling line comes vo_delay after the banner)
				return
			var c: Dictionary = GLData.load_json("res://data/gravelight/map02.json").tide
			_log("peer saw %s, tide lines %d, water top %.2f, interior %s" % [str(seen.keys()), _tide_lines(), top_y, _interior(map)])
			if Region.district(map.player.global_position, map.links) != HARBOUR:
				_fail("the peer was pulled out of the harbour: %s" % map.player.global_position)
			if not seen.has(str(c.banner_rising)):
				_fail("the peer in the harbour never saw '%s'" % c.banner_rising)
			if not seen.has(str(c.banner_falling)):
				_fail("the peer in the harbour never saw '%s'" % c.banner_falling)
			if _tide_lines() < 2:
				_fail("the peer in the harbour heard %d of the Operator's two tide lines" % _tide_lines())
			if top_y < float(c.wade_min_y):   # (the crank lets it out before the top of the tide)
				_fail("the peer's water never rose to wading depth (%.2f)" % top_y)
			if not _interior(map):
				_fail("the harbour's interior is not drawn for the peer inside it")
			if not (wet and dry):
				_fail("the peer missed the flood or the ebb")
			_client_finish()
