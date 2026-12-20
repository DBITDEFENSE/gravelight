extends GutTest
## T-558 (the owner: "IT SHOULDNT BE HIDDEN FROM SOLO"): while the joined_world setting is on (the default, desktop
## only, never in a Play.bat session), Solo's Crossroads Inn and Kaltenbrunn start the joined One Front map there, and
## their panels say how to cross. Off, every place is its own map again, with the two One Front buttons below the
## sheet. The Campaign always keeps the separate maps. A joined match's records go to the district it started in (a
## valley start counts as the Inn while Kaltenbrunn is locked), and its loading screen reads that district's lore lines
## and clips. The co-op lists name each start once, the LAN list starts what Solo would, a Play.bat session greys the
## switch, and the One Front column's row says where it leads.

const LINKS: String = "res://data/gravelight/world_links.json"
const SWITCH: String = "Inn, Kaltenbrunn and Totenhafen as one map"   # (T-565: three places)


## The Solo page, but a press records the start instead of loading a map.
class StartRecorder extends MenuCharacter:
	var started: Array = []

	func _start(scene: String, campaign: bool = false) -> void:
		started.append([scene, campaign])


var _saved_profile: Dictionary = {}
var _saved_path: String = ""
var _saved_settings: Dictionary = {}
var _saved_settings_path: String = ""
var _saved_classic: bool = false
var _saved_game: Dictionary = {}


func before_each() -> void:
	_saved_profile = ProfileSave.profile.duplicate(true)
	_saved_path = ProfileSave.path
	ProfileSave.path = "user://_test_joined_solo_%d.json" % OS.get_process_id()
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.cur_match = {}
	_saved_settings = GLSettings.values.duplicate(true)
	_saved_settings_path = GLSettings.path
	GLSettings.path = "user://_test_joined_solo_%d.cfg" % OS.get_process_id()
	GLSettings.values["egg_mode"] = "off"
	_saved_classic = MenuCharacter.classic_session
	MenuCharacter.classic_session = false
	_saved_game = {"map_id": GameState.map_id, "joined_start": GameState.joined_start, "stats": GameState.stats.duplicate(true),
		"character_id": GameState.character_id}
	MenuMotion.force_reduced = -1


func after_each() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GLSettings.path))
	ProfileSave.path = _saved_path
	ProfileSave.profile = _saved_profile
	ProfileSave.cur_match = {}
	ProfileSave.practice = false
	GLSettings.values = _saved_settings
	GLSettings.path = _saved_settings_path
	MenuCharacter.classic_session = _saved_classic
	GameState.map_id = _saved_game["map_id"]
	GameState.joined_start = _saved_game["joined_start"]
	GameState.stats = _saved_game["stats"]
	GameState.character_id = _saved_game["character_id"]
	LoadingClips.dir_override = ""
	LoadingScreen.pending = {}
	MenuMotion.force_reduced = -1
	Campaign.reset()


## The Solo page at step 2 (the war map) with `unlocked` open and the setting at `joined`.
func _solo(joined: bool, unlocked: Array) -> StartRecorder:
	GLSettings.values["joined_world"] = joined
	ProfileSave.profile["maps_unlocked"] = unlocked
	var solo: StartRecorder = StartRecorder.new()
	add_child_autofree(solo)
	await wait_physics_frames(2)
	solo.call("_pick", "peg")
	await wait_physics_frames(4)
	return solo


# ================================================================== the pure parts

func test_a_place_starts_the_joined_map_only_while_joined() -> void:
	assert_eq(MenuCharacter.start_id("map00_crossroads", true), "front_inn")
	assert_eq(MenuCharacter.start_id("map01_kaltenbrunn", true), "front_valley")
	assert_eq(MenuCharacter.start_id("map02_totenhafen", true), "front_harbour", "T-565: Totenhafen starts the joined map at the harbour")
	assert_eq(MenuCharacter.start_id("map04a_thalbach", true), "map04a_thalbach", "the other places stay their own maps")
	assert_eq(MenuCharacter.start_id("front_valley", true), "front_valley", "a joined map starts itself")
	for id: String in ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen", "front_inn"]:
		assert_eq(MenuCharacter.start_id(id, false), id, "off: %s starts itself" % id)
	assert_eq(MenuCharacter.place_of("front_inn"), "map00_crossroads")
	assert_eq(MenuCharacter.place_of("front_valley"), "map01_kaltenbrunn")
	assert_eq(MenuCharacter.place_of("map04a_thalbach"), "map04a_thalbach")
	for f: Array in MenuCharacter.FRONTS:
		var id: String = str(f[0])
		assert_eq(MenuCharacter.start_id(MenuCharacter.place_of(id), true), id, "%s: its place starts it" % id)
		assert_true(ResourceLoader.exists(MenuCharacter.scene_of(id)), "%s has a scene" % id)
		assert_true(WorldMap.order().has(MenuCharacter.place_of(id)), "%s begins at a place on the war map" % id)
	assert_eq(str(GLData.load_json(LINKS).get("valley_map", "")), MenuCharacter.place_of("front_valley"),
		"world_links.json names the same district for the valley start")


func test_the_joined_map_is_on_by_default_desktop_only_and_never_in_a_play_bat_session() -> void:
	var fresh: Node = (load("res://gravelight/autoload/settings.gd") as GDScript).new() as Node
	assert_true(bool((fresh.get("values") as Dictionary)["joined_world"]), "a new player gets the joined map")
	fresh.free()
	assert_true(MenuCharacter.joined_rule({}, false, false), "a settings file from before T-558 gets it too")
	assert_true(MenuCharacter.joined_rule({"joined_world": true}, false, false))
	assert_false(MenuCharacter.joined_rule({"joined_world": false}, false, false), "switched off: the separate maps")
	assert_false(MenuCharacter.joined_rule({"joined_world": true}, true, false), "never in the web build")
	assert_false(MenuCharacter.joined_rule({"joined_world": true}, false, true), "never in a Play.bat session")
	GLSettings.values["joined_world"] = true
	assert_eq(MenuCharacter.joined_on(), not OS.has_feature("web"))
	MenuCharacter.classic_session = true
	assert_false(MenuCharacter.joined_on(), "Play.bat's Classic maps & co-op row keeps its word")
	MenuCharacter.classic_session = false
	GLSettings.values["joined_world"] = false
	assert_false(MenuCharacter.joined_on())


func test_the_war_map_lines_are_short_plain_and_name_the_way_across() -> void:
	var inn: String = WorldMap.link_text("map00_crossroads", false)
	var valley: String = WorldMap.link_text("map01_kaltenbrunn", false)
	var locked: String = WorldMap.link_text("map01_kaltenbrunn", true)
	assert_string_contains(inn, "Station Square", "the Inn says where the express leaves")
	assert_string_contains(inn, "Out Front", "and which door leads there")
	assert_string_contains(valley, "Minehead", "Kaltenbrunn says where its station is")
	assert_ne(locked, "")
	var harbour: String = WorldMap.link_text("map02_totenhafen", false)
	assert_string_contains(harbour, "ropeway", "T-565: Totenhafen says where its ride leaves")
	assert_eq(WorldMap.link_text("map04a_thalbach", false), "", "a place outside the joined map has no line")
	for line: String in [inn, valley, harbour, locked]:
		assert_between(line.length(), 40, 170, "short enough for the panel: %s" % line)
		assert_false(line.contains(String.chr(0x2014)), "no em dash: %s" % line)
		assert_false(line.to_lower().contains("gravelight"), "the players' name for the game only: %s" % line)


# ================================================================== the Solo page

func test_solo_starts_the_joined_map_at_the_inn_and_kaltenbrunn() -> void:
	var solo: StartRecorder = await _solo(true, ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen"])
	var w: WorldMap = solo.world
	assert_not_null(w, "the war map")
	assert_true(w.joined)
	w.buttons[0].pressed.emit()
	w.buttons[1].pressed.emit()
	w.buttons[2].pressed.emit()
	assert_eq(solo.started, [[MenuCharacter.scene_of("front_inn"), false], [MenuCharacter.scene_of("front_valley"), false],
		[MenuCharacter.scene_of("front_harbour"), false]], "T-565: the Inn, Kaltenbrunn and Totenhafen each start the joined map at their own place")
	var bottom: Node = solo.find_child("BottomRow", true, false)
	assert_not_null(bottom)
	for f: Array in MenuCharacter.FRONTS:
		assert_null(bottom.get_node_or_null(str(f[0])), "no second button for %s while the places start it" % f[0])
	var egg: Button = solo.find_child("EggModeButton", true, false) as Button
	assert_eq(w.buttons[4].find_valid_focus_neighbor(SIDE_BOTTOM), egg, "down from a place with nothing below it: the row below")
	assert_eq(egg.find_valid_focus_neighbor(SIDE_TOP), w.buttons[0], "and up from there: the place last looked at")
	var panel: Control = solo.find_child("PlacePanel", true, false) as Control
	var link: Label = panel.find_child("PlaceLink", true, false) as Label
	assert_true(w.buttons[0].has_focus())
	assert_true(link.visible, "the Inn says how to cross")
	assert_eq(link.text, WorldMap.link_text("map00_crossroads", false))
	w.buttons[1].grab_focus()
	await wait_physics_frames(1)
	assert_eq(link.text, WorldMap.link_text("map01_kaltenbrunn", false), "and Kaltenbrunn, from its side")
	assert_lte(panel.get_combined_minimum_size().y, w.get_combined_minimum_size().y + 0.5,
		"the longer panel still needs no more height than the sheet (%s, %s)" % [panel.get_combined_minimum_size(), w.get_combined_minimum_size()])
	w.buttons[2].grab_focus()
	await wait_physics_frames(1)
	assert_eq(link.text, WorldMap.link_text("map02_totenhafen", false), "T-565: and Totenhafen, from the quay")
	w.buttons[3].grab_focus()
	await wait_physics_frames(1)
	assert_false(link.visible, "a place outside the joined map has no crossing line")


func test_a_locked_kaltenbrunn_says_how_to_reach_it_and_stays_locked() -> void:
	var solo: StartRecorder = await _solo(true, ["map00_crossroads"])
	var w: WorldMap = solo.world
	var panel: Control = solo.find_child("PlacePanel", true, false) as Control
	w.buttons[1].grab_focus()
	await wait_physics_frames(1)
	assert_true(w.buttons[1].disabled, "Kaltenbrunn's unlock rule is unchanged")
	assert_false((panel.find_child("PlaceLink", true, false) as Label).visible, "no crossing line on a locked place")
	assert_eq((panel.find_child("PlaceHint", true, false) as Label).text, WorldMap.link_text("map01_kaltenbrunn", true),
		"it says how to reach it from the Inn")
	w.buttons[2].grab_focus()
	await wait_physics_frames(1)
	assert_true(w.buttons[2].disabled, "T-565: Totenhafen's unlock rule is unchanged")
	assert_eq((panel.find_child("PlaceHint", true, false) as Label).text, WorldMap.link_text("map02_totenhafen", true),
		"T-565: a locked Totenhafen says how to reach it from the Inn too")
	w.buttons[3].grab_focus()
	await wait_physics_frames(1)
	assert_eq((panel.find_child("PlaceHint", true, false) as Label).text, "Locked. You can look, but the road does not reach it yet.",
		"a locked place outside the joined map keeps its line")
	w.buttons[0].pressed.emit()
	assert_eq(solo.started, [[MenuCharacter.scene_of("front_inn"), false]], "the Inn still starts the joined map")


func test_solo_with_the_setting_off_keeps_the_separate_maps() -> void:
	var solo: StartRecorder = await _solo(false, ["map00_crossroads", "map01_kaltenbrunn"])
	var w: WorldMap = solo.world
	assert_false(w.joined)
	w.buttons[0].pressed.emit()
	w.buttons[1].pressed.emit()
	assert_eq(solo.started, [[MenuCharacter.scene_of("map00_crossroads"), false], [MenuCharacter.scene_of("map01_kaltenbrunn"), false]],
		"each place is its own map, as before")
	var panel: Control = solo.find_child("PlacePanel", true, false) as Control
	w.buttons[0].grab_focus()
	await wait_physics_frames(1)
	assert_false((panel.find_child("PlaceLink", true, false) as Label).visible, "no crossing line")
	assert_eq((panel.find_child("PlaceHint", true, false) as Label).text, "Press to start the match here.")
	var bottom: Node = solo.find_child("BottomRow", true, false)
	for f: Array in MenuCharacter.FRONTS:
		var b: Button = bottom.get_node_or_null(str(f[0])) as Button
		assert_not_null(b, "the One Front button for %s is back below the sheet" % f[0])
		if b != null:
			b.pressed.emit()
	assert_eq(solo.started.slice(2), [[MenuCharacter.scene_of("front_inn"), false], [MenuCharacter.scene_of("front_valley"), false],
		[MenuCharacter.scene_of("front_harbour"), false]])


func test_the_campaign_keeps_the_separate_maps() -> void:
	GLSettings.values["joined_world"] = true
	var camp: StartRecorder = StartRecorder.new()
	camp.campaign_only = true
	add_child_autofree(camp)
	await wait_physics_frames(2)
	camp.call("_pick", "peg")
	await wait_physics_frames(3)
	assert_null(camp.world, "no war map on the Campaign page")
	var card: Button = camp.find_child("Card_Campaign", true, false) as Button
	assert_not_null(card)
	card.pressed.emit()
	assert_eq(camp.started, [[Campaign.scene_for(Campaign.first_map()), true]], "the campaign's own first map")
	assert_false(MapCards.id_for_scene(str(camp.started[0][0])) in ["front_inn", "front_valley"])


func test_settings_offers_the_separate_maps() -> void:
	GLSettings.values["joined_world"] = true
	var m: MenuSettings = MenuSettings.new()
	add_child_autofree(m)
	await wait_process_frames(2)
	var sw: CheckButton = null
	for c: Node in m.content.find_children("*", "CheckButton", true, false):
		if (c as CheckButton).tooltip_text == SWITCH:
			sw = c as CheckButton
	var label: bool = false
	for l: Node in m.content.find_children("*", "Label", true, false):
		label = label or (l as Label).text == SWITCH
	if OS.has_feature("web"):
		assert_null(sw, "the web build has no joined map to switch")
		return
	assert_true(label, "Settings > Gameplay names the choice")
	assert_not_null(sw, "with a switch")
	if sw == null:
		return
	assert_true(sw.button_pressed, "on, as the setting is")
	sw.button_pressed = false
	assert_false(bool(GLSettings.values["joined_world"]), "off: the setting follows")
	assert_false(MenuCharacter.joined_on(), "and Solo starts the separate maps")


func test_settings_greys_the_switch_in_a_play_bat_session() -> void:
	if OS.has_feature("web"):
		pass_test("the web build has no switch")
		return
	GLSettings.values["joined_world"] = true
	MenuCharacter.classic_session = true
	var m: MenuSettings = MenuSettings.new()
	add_child_autofree(m)
	await wait_process_frames(2)
	var sw: CheckButton = null
	for c: Node in m.content.find_children("*", "CheckButton", true, false):
		if (c as CheckButton).tooltip_text == SWITCH:
			sw = c as CheckButton
	assert_not_null(sw, "the switch is still shown")
	if sw != null:
		assert_true(sw.disabled, "greyed: Solo and co-op use the separate maps in this session whatever it says")
	var why: bool = false
	for l: Node in m.content.find_children("*", "Label", true, false):
		why = why or (l as Label).text.begins_with("Started from Play.bat")
	assert_true(why, "and the page says why")


# ================================================================== co-op and the menus

func test_the_lobby_lists_name_each_start_once() -> void:
	var fronts: Array = MenuCharacter.FRONTS.map(func(f: Array) -> String: return str(f[0]))
	var on_ids: Array = LobbyService.map_rows(true).map(func(m: Array) -> String: return str(m[0]))
	var off_ids: Array = LobbyService.map_rows(false).map(func(m: Array) -> String: return str(m[0]))
	for f: Variant in fronts:
		assert_false(on_ids.has(f), "joined: no %s row beside the place that starts it" % f)
		assert_true(off_ids.has(f), "off: the %s row is listed, as before" % f)
	assert_eq(on_ids, off_ids.slice(0, on_ids.size()), "the places in the same order either way")
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads", "map01_kaltenbrunn", "map02_totenhafen"]
	GLSettings.values["joined_world"] = true
	if not OS.has_feature("web"):
		var v: Array = Lobbies.vote_maps("front_inn")
		assert_eq(str(v[0]), "map00_crossroads", "a lobby on the joined map votes for its place first")
		for f: Variant in fronts:
			assert_false(v.has(f), "no vote choice loads the same map as another: %s" % str(v))
	GLSettings.values["joined_world"] = false
	assert_eq(str(Lobbies.vote_maps("front_inn")[0]), "front_inn", "off: the lobby's own pick first, as before")


func test_the_lan_list_starts_the_joined_map_while_joined() -> void:
	GLSettings.values["joined_world"] = true
	if not OS.has_feature("web"):
		assert_eq(MenuLobby.lan_scene("map00_crossroads"), MenuCharacter.scene_of("front_inn"), "the Inn's button starts the joined map")
		assert_eq(MenuLobby.lan_scene("map01_kaltenbrunn"), MenuCharacter.scene_of("front_valley"), "and Kaltenbrunn's at the valley")
	if not OS.has_feature("web"):
		assert_eq(MenuLobby.lan_scene("map02_totenhafen"), MenuCharacter.scene_of("front_harbour"), "T-565: and Totenhafen's at the harbour")
	GLSettings.values["joined_world"] = false
	assert_eq(MenuLobby.lan_scene("map02_totenhafen"), MenuCharacter.scene_of("map02_totenhafen"), "off: Totenhafen itself")
	assert_eq(MenuLobby.lan_scene("map00_crossroads"), MenuCharacter.scene_of("map00_crossroads"), "off: the separate Inn")
	assert_eq(MenuLobby.lan_scene("front_inn"), MenuCharacter.scene_of("front_inn"), "a One Front row starts itself")
	GLSettings.values["joined_world"] = true
	MenuCharacter.classic_session = true
	assert_eq(MenuLobby.lan_scene("map00_crossroads"), MenuCharacter.scene_of("map00_crossroads"), "a Play.bat session: the separate Inn")


## From the launcher the One Front column's row leads to a Play column whose Solo and Co-op start the joined map, so
## it must not promise the classic maps; only a Play.bat session keeps that promise (smoke_front_shortcuts).
func test_the_one_front_columns_play_row_says_where_it_leads() -> void:
	var script: GDScript = load("res://gravelight/ui/main_menu.gd") as GDScript
	var hints: Dictionary = script.get_script_constant_map()["LINK_HINTS"]
	var mm: Control = autofree(script.new()) as Control   # (not in the tree: no menu scene, only its rows)
	var row: String = str((mm.call("column_rows", "One Front") as Array)[2][0])
	assert_eq(row, "All play modes", "a launcher session")
	assert_true(hints.has(row), "with a plain line")
	mm.set("_shortcuts", true)
	row = str((mm.call("column_rows", "One Front") as Array)[2][0])
	assert_eq(row, "Classic maps & co-op", "a Play.bat session")
	assert_true(hints.has(row), "with a plain line")


# ================================================================== records and the loading screen

func test_a_joined_match_counts_for_the_district_it_started_in() -> void:
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads", "map01_kaltenbrunn"]
	GameState.map_id = &"map00_crossroads"   # the joined map runs under the Inn's id from either start
	GameState.joined_start = &"map01_kaltenbrunn"
	assert_eq(ProfileSave.record_key(&"map00_crossroads"), &"map01_kaltenbrunn")
	assert_eq(ProfileSave.record_key(&"map02_totenhafen"), &"map02_totenhafen", "only the match's own id is redirected")
	ProfileSave._on_match_started(&"map00_crossroads")
	assert_eq(str(ProfileSave.cur_match.get("map", "")), "map01_kaltenbrunn", "its challenges and set pieces are Kaltenbrunn's")
	ProfileSave._on_round_started(30, false)
	assert_true(ProfileSave.is_map_unlocked(&"map02_totenhafen"), "round 30 from Kaltenbrunn opens Totenhafen, as on the separate map")
	GameState.stats[&"round"] = 31
	ProfileSave.finish_match()
	assert_eq(ProfileSave.best_round(&"map01_kaltenbrunn"), 31, "the best round is Kaltenbrunn's")
	assert_eq(ProfileSave.best_round(&"map00_crossroads"), 0, "not the Inn's")
	# an Inn start: round 10 opens Kaltenbrunn, as on the separate map
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads"]
	GameState.joined_start = &"map00_crossroads"
	ProfileSave._on_match_started(&"map00_crossroads")
	ProfileSave._on_round_started(10, false)
	assert_true(ProfileSave.is_map_unlocked(&"map01_kaltenbrunn"))
	GameState.stats[&"round"] = 12
	ProfileSave.finish_match()
	assert_eq(ProfileSave.best_round(&"map00_crossroads"), 12)
	# a separate match: its own id
	GameState.joined_start = &""
	assert_eq(ProfileSave.record_key(&"map00_crossroads"), &"map00_crossroads")


## A valley start while Kaltenbrunn is still locked (Host a Game, the lobby lists, Play.bat and the One Front buttons
## offer it with no lock check) counts as the Inn, as every joined match did before T-558: round 10 opens Kaltenbrunn,
## round 30 cannot open Totenhafen, and the locked map gets no best round.
func test_a_valley_start_counts_as_the_inn_while_kaltenbrunn_is_locked() -> void:
	var links: Dictionary = GLData.load_json(LINKS)
	ProfileSave.profile["maps_unlocked"] = ["map00_crossroads"]
	assert_eq(MapRoot.joined_start_of(&"map00_crossroads", links, true), &"map00_crossroads", "locked: the Inn's records")
	assert_eq(MapRoot.joined_start_of(&"map00_crossroads", links, false), &"map00_crossroads", "an Inn start: the Inn's")
	GameState.map_id = &"map00_crossroads"
	GameState.joined_start = MapRoot.joined_start_of(&"map00_crossroads", links, true)
	ProfileSave._on_match_started(&"map00_crossroads")
	assert_eq(str(ProfileSave.cur_match.get("map", "")), "map00_crossroads", "its challenges are the Inn's")
	ProfileSave._on_round_started(10, false)
	assert_true(ProfileSave.is_map_unlocked(&"map01_kaltenbrunn"), "round 10 opens Kaltenbrunn, as before T-558")
	ProfileSave._on_round_started(30, false)
	assert_false(ProfileSave.is_map_unlocked(&"map02_totenhafen"), "round 30 cannot open Totenhafen: the start was decided at load")
	GameState.stats[&"round"] = 31
	ProfileSave.finish_match()
	assert_eq(ProfileSave.best_round(&"map01_kaltenbrunn"), 0, "no best round for a map locked at the start")
	assert_eq(ProfileSave.best_round(&"map00_crossroads"), 31, "the Inn's best round")
	assert_eq(MapRoot.joined_start_of(&"map00_crossroads", links, true), &"map01_kaltenbrunn", "once open, the next valley start is Kaltenbrunn's")


func test_a_joined_start_loads_with_its_districts_lines_and_clips() -> void:
	assert_eq(MapCards.district_of("front_inn"), "map00_crossroads")
	assert_eq(MapCards.district_of("front_valley"), "map01_kaltenbrunn")
	assert_eq(MapCards.district_of("map02_totenhafen"), "map02_totenhafen")
	assert_eq(MapCards.preview_path("front_valley"), MapCards.preview_path("map01_kaltenbrunn"), "the preview, as before")
	var dir: String = "user://_test_joined_clips_%d" % OS.get_process_id()
	var own: String = dir.path_join("map01_kaltenbrunn")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(own))
	var files: Array[String] = [dir.path_join("load_01.ogv"), own.path_join("load_01.ogv")]
	for p: String in files:
		var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		f.store_string("not a clip")
		f.close()
	LoadingClips.dir_override = dir
	LoadingClips._last = ""
	LoadingScreen.pending = {}
	var ls: LoadingScreen = (load(LoadingScreen.SCENE) as PackedScene).instantiate() as LoadingScreen
	ls.map_id = "front_valley"
	add_child_autofree(ls)
	await wait_physics_frames(2)
	assert_true(LoadingScreen.lore_lines("map01_kaltenbrunn").has(ls.lore), "a Kaltenbrunn lore line: '%s'" % ls.lore)
	assert_eq(LoadingClips._last, own.path_join("load_01.ogv"), "drawn from Kaltenbrunn's own clip folder")
	assert_eq((ls.find_child("MapName", true, false) as Label).text, str(MapCards.row("front_valley")["name"]).to_upper(),
		"the title still names the joined start")
	LoadingClips._last = ""
	for p: String in files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(own))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
