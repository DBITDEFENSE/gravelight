extends "res://gravelight/tools_src/smoke_front_online.gd"
## --headless --audio-driver Dummy res://gravelight/tools_src/smoke_front_lf_online.tscn
## T-565: Letzte Fahrt to its end inside the joined map, on a real host and client, started at Totenhafen (the co-op
## host's Totenhafen start). The host opens the curtain, casts off, sails and dives; the client walks off to
## Kaltenbrunn first and stands there. While she sails the client must keep its world, its place, its health and a
## clean HUD; the host on the deck must lose the world outside the harbour. The ending is the squad's.
const World := preload("res://gravelight/world/front_world.gd")
const START := "res://gravelight/maps/front_harbour.tscn"
const QUEST: StringName = &"map02_letzte_fahrt"
const HARBOUR := 3
const SAIL_S := 24.0

var seen := {}
var veiled := false
var staged := false
var sailed := false
var health := 0.0
var scrip := 0
var spot := Vector3.ZERO


func _hide_list() -> Array:
	return (GLData.load_json("res://data/gravelight/front_harbour.json").sail as Dictionary).hide


func _sail(map: MapRoot) -> UboatSail:
	return map.get_node_or_null("Totenhafen/Gameplay/UboatSail") as UboatSail


## How many of the listed branches this peer does not draw (the streamer hides some of them on its own account).
func _hidden(map: MapRoot) -> int:
	var n := 0
	for path: String in _hide_list():
		var node := map.get_node_or_null(path) as Node3D
		if node != null and not node.visible:
			n += 1
	return n


## The branches the sail itself took from this peer's view.
func _veil(sail: UboatSail) -> int:
	return (sail.get("_veiled") as Array).size() if sail != null else 0


func _tide_banner() -> String:
	var c: Dictionary = GLData.load_json("res://data/gravelight/map02.json").tide
	for text: String in [str(c.banner_rising), str(c.banner_falling), str(c.banner_warn), str(c.banner_spring), str(c.banner_spring_warn)]:
		if seen.has(text):
			return text
	return ""


func _watch(map: MapRoot) -> void:
	var label: Variant = map.hud.get("_banner") if map.hud != null else null
	if label != null and str(label.text) != "" and float(label.modulate.a) > 0.0:
		seen[str(label.text)] = true


func _host_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if _step == "lobby":
		if Net.roster.size() >= 2 and Net.all_ready():
			Net.start_match(START)
			_goto("loading")
		return
	if map == null or map.session == null or not map.session.begun:
		return
	if not _client_result.is_empty() and _step != "mirror":
		_fail("the peer quit before the egg was over")
		_host_report()
		return
	var other: Player = map.players[2]
	var sail := _sail(map)
	var tide := map.get_node_or_null("Totenhafen/Gameplay/Tide") as TideController
	match _step:
		"loading":
			var opening := map.get_node_or_null("Gameplay/InnOpening")
			if opening != null:
				opening.cancel()
			if Region.district(map.player.global_position, map.links) != HARBOUR:
				_fail("the host of a Totenhafen start is not in the harbour: %s" % map.player.global_position)
			var missing: Array = []
			for path: String in _hide_list():
				if map.get_node_or_null(path) == null:
					missing.append(path)
			if not missing.is_empty():
				_fail("the sail's hide list names nodes the map does not have: %s" % str(missing))
			GameState.god_mode = true
			map.director.set_physics_process(false)
			RoundManager.stop()
			GameState.power_on = true
			GLBus.power_activated.emit()
			for zone: StringName in [&"GROUNDS", &"SWITCH", &"MINE_GATE", &"A_QUAY", &"D_PENHALL", &"E_UBOAT"]:
				GameState.open_zone(zone)
			if not (QuestManager.is_active(QUEST, &"s0a_load") or QuestManager.is_step_done(QUEST, &"s0a_load")):
				_fail("Letzte Fahrt is not loaded in the joined map")
			GameState.set_flag(&"lf_qa", true)
			_goto("split")
		"split":
			if Region.district(other.global_position, map.links) == Region.MINE and _step_t > 3.0:
				QuestManager.debug_skipto(QUEST, &"s8_curtain")
				GameState.set_flag(&"lf_key_turned", true)
				_goto("curtain")
			elif _step_t > 40.0:
				_fail("the peer never reached the valley: %s" % other.global_position)
				_finish()
		"curtain":
			if _step_t < 0.5:
				return
			var lever := map.get_node_or_null("Totenhafen/Gameplay/CurtainLever") as Interactable
			if lever == null or not QuestManager.is_active(QUEST, &"s8_curtain"):
				_fail("no curtain lever under the harbour, or s8 is not active")
				_finish()
				return
			map.player.global_position = lever.global_position + Vector3(0, 0.2, 1.0)
			map.player.velocity = Vector3.ZERO
			lever.interact(map.player)
			_goto("ready")
		"ready":
			if _step_t < 0.5:
				return
			if not GameState.has_flag(&"curtain_open") or not QuestManager.is_step_done(QUEST, &"s8_curtain"):
				_fail("the curtain did not open")
			if tide == null or tide.stage != TideController.STAGE_SPRING:
				_fail("the curtain did not flood the dock to spring height")
			if sail == null or sail.state != UboatSail.State.READY:
				_fail("the boat is not ready under Totenhafen/Gameplay/UboatSail")
				_finish()
				return
			sail._cfg["sail_seconds"] = SAIL_S
			sail._cfg["board_every_s"] = 2.0
			map.player.global_position = sail.global_position + sail.global_basis * Vector3(0.8, 0.2, 0.6)
			map.player.velocity = Vector3.ZERO
			scrip = Economy.get_scrip(1)
			spot = other.global_position
			sail.interact(map.player)
			_goto("sailing")
		"sailing":
			if _step_t < 0.3:
				return
			if _step_t < 1.0 and (sail.state != UboatSail.State.SAILING or not GameState.has_flag(&"sailing")):
				_fail("cast off did not start the sail")
				_finish()
				return
			staged = staged or (sail.get("_stage") != null and (sail.get("_stage") as Node3D).visible)
			if _veil(sail) > 0 and _hidden(map) == _hide_list().size():
				veiled = true
			if Region.district(other.global_position, map.links) != Region.MINE or other.global_position.distance_to(spot) > 2.0:
				_fail("the sail moved the player in the valley: %s" % other.global_position)
				spot = other.global_position
			if GameState.has_flag(&"lf_sailed"):
				_log("sailed: boarders %d, hauled back %d, stage %s, veiled %s" % [sail.boarders_sent, sail.overboard_saves, staged, veiled])
				if not staged:
					_fail("the deck never saw the sea stage")
				if not veiled:
					_fail("the deck still saw the world outside the harbour (%d of %d branches hidden)" % [_hidden(map), _hide_list().size()])
				if sail.overboard_saves > 0:
					_fail("a player was hauled aboard (%d): only the host was in the harbour, and on the deck" % sail.overboard_saves)
				if sail.boarders_sent <= 0:
					_fail("no boarders came aboard")
				if not QuestManager.is_step_done(QUEST, &"s9_sail"):
					_fail("s9_sail is not done at the depth mark")
				_goto("dive")
			elif _step_t > SAIL_S + 30.0:
				_fail("the sail never reached the depth mark (t %.2f)" % sail.sail_t)
				_finish()
		"dive":
			if QuestManager.is_complete(QUEST):
				if not GameState.has_flag(&"dived"):
					_fail("the quest completed without the dive")
				if Economy.get_scrip(1) < scrip + 2500:
					_fail("the egg did not pay 2500 Scrip (%d -> %d)" % [scrip, Economy.get_scrip(1)])
				if not ProfileSave.has_intel(&"INT_M2_HALE_TELEGRAM"):
					_fail("the Hale telegram is not in the Archive")
				if not (ProfileSave.profile.get("calling_cards", []) as Array).has("CARD_LETZTE_FAHRT"):
					_fail("no calling card CARD_LETZTE_FAHRT")
				_goto("after")
			elif _step_t > 90.0:
				_fail("the dive never ended (dived %s)" % GameState.has_flag(&"dived"))
				_finish()
		"after":
			if _step_t < 1.5:
				return
			if GameState.has_flag(&"sailing") or _veil(sail) != 0:
				_fail("after the dive: sailing %s, %d branches still veiled" % [GameState.has_flag(&"sailing"), _veil(sail)])
			if Region.district(map.player.global_position, map.links) != HARBOUR:
				_fail("the host left the harbour during the egg: %s" % map.player.global_position)
			if Region.district(other.global_position, map.links) != Region.MINE:
				_fail("the ending moved the player in the valley: %s" % other.global_position)
			GameState.set_flag(&"lf_done", true)
			_goto("mirror")
		"mirror":
			if not _client_result.is_empty():
				_host_report()
			elif _step_t > 40.0:
				_fail("the peer never reported")
				_finish()


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun:
		return
	_watch(map)
	var sail := _sail(map)
	match _step:
		"lobby":
			if GameState.has_flag(&"lf_qa"):
				if Region.district(map.player.global_position, map.links) != HARBOUR:
					_fail("a guest of a Totenhafen start is not in the harbour: %s" % map.player.global_position)
				if map.get_node_or_null("Totenhafen/Gameplay/CurtainLever") == null and map.get_node_or_null("Totenhafen/Systems") == null:
					_fail("the guest has no harbour systems")
				var opening := map.get_node_or_null("Gameplay/InnOpening")
				if opening != null:
					opening.cancel()
				var site: Array = map.links.valley_spawns[1]
				map.player.global_position = map.valley.to_global(ClimbLink._v3(site))
				map.player.velocity = Vector3.ZERO
				spot = map.player.global_position
				seen.clear()
				_goto("valley")
		"valley":
			if GameState.has_flag(&"sailing"):
				if sail == null:
					_fail("the guest has no boat at Totenhafen/Gameplay/UboatSail")
				health = map.player.hp
				seen.clear()
				GLVO.fired.clear()
				_goto("sailing")
			elif _step_t > 80.0:
				_fail("the guest never saw the sail start")
				_client_finish()
		"sailing":
			# (the ending is the squad's: its camera is at the boat, so the checks stop when it starts)
			if GameState.has_flag(&"lf_sailed") or GameState.has_flag(&"cutscene") or not GameState.has_flag(&"sailing"):
				_goto("ending")
				return
			sailed = true
			if _veil(sail) != 0:
				_fail("the sail took %d of the world's branches from the player in the valley" % _veil(sail))
			if sail != null and sail.get("_stage") != null and (sail.get("_stage") as Node3D).visible:
				_fail("the sea stage is drawn for the player in the valley")
			if Region.district(map.player.global_position, map.links) != Region.MINE or map.player.global_position.distance_to(spot) > 2.0:
				_fail("the valley's player was moved: %s" % map.player.global_position)
				spot = map.player.global_position
			if map.player.hp < health - 0.01:
				_fail("the valley's player was hurt by the sail (%.0f -> %.0f)" % [health, map.player.hp])
				health = map.player.hp
			if map.player.has_status(&"wading"):
				_fail("the valley's player is wading")
			if _tide_banner() != "":   # (the egg's own guide banners are the squad's; the harbour's are not)
				_fail("the valley's player was shown a harbour banner while she sailed: " + _tide_banner())
				seen.clear()
			for key: String in GLVO.fired:
				if key.contains("TIDE") or key.contains("LF_SAIL") or key.contains("LF_HELM"):
					_fail("the valley's player heard a harbour line: " + key)
			if _step_t > SAIL_S + 40.0:
				_fail("the sail never ended for the guest")
				_client_finish()
		"ending":
			if GameState.has_flag(&"lf_done"):
				_goto("report")
			elif _step_t > 120.0:
				_fail("the guest never saw the egg end")
				_client_finish()
		"report":
			if _step_t < 1.0:
				return
			_log("guest: banners after the sail %s, quest complete %s, at %s" % [str(seen.keys()), QuestManager.is_complete(QUEST), map.player.global_position])
			if not sailed:
				_fail("the guest missed the sail")
			if not QuestManager.is_complete(QUEST):
				_fail("Letzte Fahrt is not complete for the guest")
			if Region.district(map.player.global_position, map.links) != Region.MINE:
				_fail("the guest is no longer in the valley: %s" % map.player.global_position)
			if _veil(sail) != 0:
				_fail("%d branches still veiled for the guest after the egg" % _veil(sail))
			if map.player.camera == null or not map.player.camera.current:
				_fail("the guest's own camera did not come back after the ending")
			_client_finish()
