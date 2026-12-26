extends Node
## T-558 headless check that the joined world is where a player looks for it, the normal way: the main menu (no
## Play.bat flag), Play > Solo, a character, a place on the war map. In one process, with its own profile and settings:
##   1 joined, the Inn      the Solo line under the column and the Inn's panel say how to cross; the Inn starts the
##                          joined map (the loading screen names front_inn with an Inn lore line); both districts, the
##                          express, Station Square, the opening bearing and the pause map's Train / Drive / Fly are
##                          there; the match counts for the Inn, and a quit to the menu commits it there
##   2 separate             with the setting off the Inn starts the separate Crossroads Inn (no joined parts), and the
##                          two One Front buttons are back under the sheet
##   3 joined, Kaltenbrunn  once open, Kaltenbrunn starts the joined map at the valley; its record is Kaltenbrunn's,
##                          also after a quit to the menu
##   4 campaign             Play > Campaign still starts the separate Crossroads Inn with the campaign running
##   Godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_solo_joined.tscn
## One RESULT line; exit code 0 = PASS.

const MENU: String = "res://gravelight/ui/main_menu.tscn"
const NO_CLIPS: String = "user://_qa_solo_joined_no_clips"

var _tree: SceneTree = null
var _fails: PackedStringArray = []
var _checks: int = 0
var _notes: PackedStringArray = []


func _ready() -> void:
	if name != "SoloJoinedDriver":
		# the scene is replaced on the first change_scene; a driver under the root outlives it
		var d: Node = (load("res://gravelight/tools_src/smoke_solo_joined.gd") as GDScript).new() as Node
		d.name = "SoloJoinedDriver"
		get_tree().root.add_child.call_deferred(d)
		queue_free.call_deferred()
		return
	_tree = get_tree()
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	ProfileSave.path = "user://_qa_solo_joined_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_solo_joined_settings.cfg"
	GLSettings.values["bots"] = 0
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values[EggMode.SETTING] = EggMode.MODES[0]
	GLSettings.values["joined_world"] = true   # the default (a run's own settings file could say otherwise)
	MenuCharacter.classic_session = false
	LoadingClips.dir_override = NO_CLIPS   # the plain loading screen: this smoke is about where the match starts
	LoadingComic.disabled = true   # T-581: and no comic either
	Campaign.reset()
	_tree.create_timer(1100.0, true, false, true).timeout.connect(func() -> void:
		print("[solo_joined] RESULT: FAIL (timeout) %s" % "; ".join(_fails))
		_tree.quit(2))
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails.append(what)
	print("[solo_joined] %s %s" % ["ok  " if ok else "FAIL", what])


func _secs(s: float) -> void:
	await _tree.create_timer(s, true, false, true).timeout


func _wait(cond: Callable, limit: float) -> bool:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(limit * 1000.0):
		if cond.call():
			return true
		await _tree.process_frame
	return bool(cond.call())


## The main menu, Play, then Solo or Campaign (the links a player presses), then a character. Returns the page.
func _to_page(tag: String, campaign: bool) -> MenuCharacter:
	_tree.paused = false
	GameState.input_blocked = false
	if not (_tree.current_scene != null and _tree.current_scene.has_method("show_column")):
		_tree.change_scene_to_file(MENU)
	await _wait(func() -> bool: return _tree.current_scene != null and _tree.current_scene.has_method("show_column"), 60.0)
	await _secs(1.0)
	var menu: Node = _tree.current_scene
	menu.call("show_column", "main", false)
	await _secs(0.3)
	var play: Button = menu.call("link", "Play") as Button
	_check(play != null, "%s: the main menu has Play" % tag)
	if play == null:
		return null
	play.pressed.emit()
	await _secs(0.5)
	var pick: Button = menu.call("link", "Campaign" if campaign else "Solo") as Button
	_check(pick != null, "%s: Play has %s" % [tag, "Campaign" if campaign else "Solo"])
	if pick == null:
		return null
	if not campaign:
		pick.grab_focus()
		await _secs(0.2)
		var hint: Label = menu.find_child("LinkHint", true, false) as Label
		var says: bool = hint != null and hint.text.contains(str(menu.get("JOINED_SOLO_HINT")))
		_check(says == MenuCharacter.joined_on(), "%s: the Solo line names the joined map only while it is on ('%s')" % [tag, hint.text if hint != null else "-"])
	pick.pressed.emit()
	await _secs(0.5)
	var mc: MenuCharacter = menu.get("_screen") as MenuCharacter
	_check(mc != null, "%s: the page opens" % tag)
	if mc == null:
		return null
	mc.call("_pick", "wren")
	await _secs(0.5)
	return mc


## The war map's place button for `map_id`.
func _place(mc: MenuCharacter, map_id: String) -> Button:
	if mc == null or mc.world == null:
		return null
	for b: Button in mc.world.buttons:
		if str(b.get_meta("map_id", "")) == map_id:
			return b
	return null


## Presses `b`, follows the loading screen to the map. Returns {map_id, lore, scene, loaded_at, map}.
func _start(b: Button) -> Dictionary:
	var out: Dictionary = {"map_id": "", "lore": "", "scene": "", "loaded_at": -1.0, "map": null}
	LoadingScreen.last = {}
	b.pressed.emit()
	if not await _wait(func() -> bool: return _tree.current_scene is LoadingScreen, 20.0):
		return out
	var ls: LoadingScreen = _tree.current_scene as LoadingScreen
	out["map_id"] = ls.map_id
	out["lore"] = ls.lore
	out["scene"] = ls.scene_path
	await _wait(func() -> bool: return _tree.current_scene is MapRoot, 400.0)
	out["loaded_at"] = float(LoadingScreen.last.get("loaded_at", -1.0))
	out["map"] = _tree.current_scene as MapRoot
	return out


## Pause > Quit to menu (MapRoot._to_menu), with the round set to `round_reached` so the quit has a record to commit.
func _quit(map: MapRoot, round_reached: int) -> void:
	if map == null:
		return
	if round_reached > 0:
		GameState.stats[&"round"] = round_reached
	map.call("_to_menu")
	await _wait(func() -> bool: return _tree.current_scene != null and _tree.current_scene.has_method("show_column"), 60.0)
	await _secs(0.5)


## The joined map's own parts: both districts, the express, Station Square, the opening bearing and the pause map's
## three ways across.
func _joined_parts(tag: String, map: MapRoot, side: int) -> void:
	_check(map.one_front and map.valley_start == (side == 1), "%s: the joined map, started %s" % [tag, "at Kaltenbrunn" if side else "at the Inn"])
	_check(not GameState.world_links.is_empty() and map.valley != null, "%s: both districts are loaded" % tag)
	var express: Node = map.get_node_or_null("FrontExpress")
	_check(express != null and int(express.get("dock")) == side, "%s: the express waits on this side (dock %s)" % [tag, str(express.get("dock")) if express != null else "-"])
	var halls: Node = map.get_node_or_null("Stations")
	_check(halls != null and halls.find_child("InnStation", true, false) != null and halls.find_child("MineheadStation", true, false) != null,
		"%s: Station Square and the Minehead station are built" % tag)
	var guide: Node = _tree.get_first_node_in_group(&"front_travel")
	_check(guide != null and float(guide.get("left")) > 0.0 and int(guide.get("mode")) == 0 and int(guide.get("side")) == side,
		"%s: the opening bearing points to the train (%s)" % [tag, "left %.1f s, mode %d, side %d" % [float(guide.get("left")), int(guide.get("mode")), int(guide.get("side"))] if guide != null else "no guide"])
	var view: PauseMapView = PauseMapView.new()
	map.hud.add_child(view)
	await _secs(0.3)
	var ways: PackedStringArray = []
	for title: String in ["Train", "Drive", "Fly"]:
		if view.find_child(title, true, false) is Button:
			ways.append(title)
	_check(ways.size() == 3, "%s: the pause map offers Train, Drive and Fly (%s)" % [tag, ", ".join(ways)])
	view.queue_free()


func _run() -> void:
	# 1: joined, the Inn (the setting's default)
	var mc: MenuCharacter = await _to_page("joined/inn", false)
	var inn: Button = _place(mc, "map00_crossroads")
	_check(inn != null and not inn.disabled, "joined/inn: the war map's Crossroads Inn is open")
	if mc != null and inn != null:
		inn.grab_focus()
		await _secs(0.3)
		var link: Label = mc.find_child("PlaceLink", true, false) as Label
		_check(link != null and link.visible and link.text.contains("Station Square"), "joined/inn: the Inn's panel says how to cross ('%s')" % (link.text if link != null else "-"))
		var bottom: Node = mc.find_child("BottomRow", true, false)
		_check(bottom != null and bottom.get_node_or_null("front_inn") == null, "joined/inn: no second One Front button under the sheet")
		var r: Dictionary = await _start(inn)
		_check(str(r["map_id"]) == "front_inn" and str(r["scene"]) == MenuCharacter.scene_of("front_inn"), "joined/inn: the loading screen loads the joined map (%s)" % str(r["map_id"]))
		_check(LoadingScreen.lore_lines("map00_crossroads").has(str(r["lore"])), "joined/inn: with a Crossroads Inn lore line ('%s')" % str(r["lore"]))
		var map: MapRoot = r["map"] as MapRoot
		_check(map != null, "joined/inn: the map starts (loaded after %.2f s)" % float(r["loaded_at"]))
		_notes.append("joined Inn load %.2f s" % float(r["loaded_at"]))
		if map != null:
			await _secs(3.0)
			await _joined_parts("joined/inn", map, 0)
			_check(GameState.joined_start == &"map00_crossroads" and str(ProfileSave.cur_match.get("map", "")) == "map00_crossroads"
				and bool(ProfileSave.cur_match.get("active", false)), "joined/inn: the match counts for the Crossroads Inn")
			await _quit(map, 3)
			_check(ProfileSave.best_round(&"map00_crossroads") == 3, "joined/inn: a quit to the menu commits the Inn's best round (%d)" % ProfileSave.best_round(&"map00_crossroads"))
	# 2: the setting off: the separate Crossroads Inn
	GLSettings.set_value("joined_world", false)
	mc = await _to_page("separate", false)
	inn = _place(mc, "map00_crossroads")
	if mc != null and inn != null:
		var bottom2: Node = mc.find_child("BottomRow", true, false)
		_check(bottom2 != null and bottom2.get_node_or_null("front_inn") != null and bottom2.get_node_or_null("front_valley") != null,
			"separate: the two One Front buttons are back under the sheet")
		var r2: Dictionary = await _start(inn)
		_check(str(r2["map_id"]) == "map00_crossroads", "separate: the loading screen loads the Crossroads Inn (%s)" % str(r2["map_id"]))
		var map2: MapRoot = r2["map"] as MapRoot
		_check(map2 != null and not map2.one_front and GameState.world_links.is_empty() and GameState.joined_start == &""
			and map2.get_node_or_null("FrontExpress") == null and _tree.get_first_node_in_group(&"front_travel") == null,
			"separate: the classic map, with no joined parts")
		_notes.append("separate Inn load %.2f s" % float(r2["loaded_at"]))
		await _quit(map2, 0)
	else:
		_check(false, "separate: the Crossroads Inn place")
	# 3: joined, Kaltenbrunn, once it is open
	GLSettings.set_value("joined_world", true)
	ProfileSave.unlock_map(&"map01_kaltenbrunn")
	mc = await _to_page("joined/kaltenbrunn", false)
	var valley: Button = _place(mc, "map01_kaltenbrunn")
	_check(valley != null and not valley.disabled, "joined/kaltenbrunn: the war map's Kaltenbrunn is open")
	if mc != null and valley != null:
		valley.grab_focus()
		await _secs(0.3)
		var link3: Label = mc.find_child("PlaceLink", true, false) as Label
		_check(link3 != null and link3.visible and link3.text.contains("Minehead"), "joined/kaltenbrunn: its panel says where the express leaves")
		var r3: Dictionary = await _start(valley)
		_check(str(r3["map_id"]) == "front_valley", "joined/kaltenbrunn: the loading screen loads the joined map (%s)" % str(r3["map_id"]))
		_check(LoadingScreen.lore_lines("map01_kaltenbrunn").has(str(r3["lore"])), "joined/kaltenbrunn: with a Kaltenbrunn lore line ('%s')" % str(r3["lore"]))
		var map3: MapRoot = r3["map"] as MapRoot
		_check(map3 != null, "joined/kaltenbrunn: the map starts (loaded after %.2f s)" % float(r3["loaded_at"]))
		_notes.append("joined Kaltenbrunn load %.2f s" % float(r3["loaded_at"]))
		if map3 != null:
			await _secs(3.0)
			await _joined_parts("joined/kaltenbrunn", map3, 1)
			_check(GameState.map_id == &"map00_crossroads" and GameState.joined_start == &"map01_kaltenbrunn"
				and str(ProfileSave.cur_match.get("map", "")) == "map01_kaltenbrunn", "joined/kaltenbrunn: the match counts for Kaltenbrunn")
			await _quit(map3, 4)
			_check(ProfileSave.best_round(&"map01_kaltenbrunn") == 4 and ProfileSave.best_round(&"map00_crossroads") == 3,
				"joined/kaltenbrunn: a quit commits Kaltenbrunn's best round, not the Inn's (%d, %d)" % [ProfileSave.best_round(&"map01_kaltenbrunn"), ProfileSave.best_round(&"map00_crossroads")])
	# 4: Play > Campaign keeps the separate maps, joined setting on
	mc = await _to_page("campaign", true)
	var camp: Button = mc.find_child("Card_Campaign", true, false) as Button if mc != null else null
	_check(camp != null, "campaign: its card is there")
	if camp != null:
		var r4: Dictionary = await _start(camp)
		var map4: MapRoot = r4["map"] as MapRoot
		_check(map4 != null and Campaign.active and not map4.one_front and GameState.joined_start == &""
			and MapCards.id_for_scene(map4.scene_file_path) == String(Campaign.first_map()),
			"campaign: the campaign's own first map, not the joined one (%s)" % (map4.scene_file_path if map4 != null else "-"))
		await _quit(map4, 0)
	var ok: bool = _fails.is_empty()
	for n: String in _notes:
		print("[solo_joined] note: %s" % n)
	print("[solo_joined] RESULT: %s (%d checks; %s)%s" % ["PASS" if ok else "FAIL", _checks, "; ".join(_notes),
		"" if ok else " failed: " + "; ".join(_fails)])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GLSettings.path))
	_tree.paused = false
	_tree.quit(0 if ok else 1)
