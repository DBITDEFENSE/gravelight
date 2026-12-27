extends GutTest
## T-583 (the owner: "improve all the menus, condense things, make the map selection process better and make sure
## the map makes sense after One Front ... the background video and clips are old, make one similar to Black Ops 1
## zombies"): the five-row main menu and its columns, the reel behind it, the war map's One Front, the remembered
## survivor.

const MAIN_MENU: String = "res://gravelight/ui/main_menu.gd"


func _labels(rows: Array) -> Array:
	var out: Array = []
	for r: Array in rows:
		out.append(str(r[0]))
	return out


func test_the_first_column_is_five_rows_and_every_link_has_a_plain_line() -> void:
	var m: Control = (load(MAIN_MENU) as GDScript).new() as Control
	assert_eq(_labels(m.call("column_rows", "main")), ["Play", "Armory", "Extras", "Settings", "Quit"])
	assert_eq(_labels(m.call("column_rows", "play")), ["Solo", "Co-op", "Campaign", "Friends", "Back"], "no row for the joined map: it is Solo's and Co-op's own first map")
	assert_eq(_labels(m.call("column_rows", "armory")), ["Loadout", "Customize", "Store", "Collection", "Back"])
	assert_eq(_labels(m.call("column_rows", "extras")), ["Cutscenes", "Characters", "Stats", "Challenges", "Practice", "Credits", "Back"])
	var drills: Array = _labels(m.call("column_rows", "practice"))
	assert_eq(str(drills[0]), "Shooting Range")
	assert_eq(str(drills[drills.size() - 1]), "Back")
	var lessons: Dictionary = (load("res://gravelight/ui/front_practice.gd") as GDScript).get("LESSONS")
	for lesson: String in lessons.keys():
		assert_true(drills.has(lesson), "Practice offers " + lesson)
	assert_eq(str(m.call("lessons_home")), "practice", "a lesson's list goes back to Practice (Play.bat's column only in its own session)")
	var hints: Dictionary = m.get("LINK_HINTS")
	for col: String in ["main", "play", "armory", "extras", "practice"]:
		for label: Variant in _labels(m.call("column_rows", col)):
			assert_true(hints.has(str(label)), "%s > %s says in a plain line what it opens" % [col, label])
	m.free()


func test_the_reel_plays_only_where_it_can() -> void:
	assert_true(MenuReel.wanted(true, false, false, false, 12))
	assert_false(MenuReel.wanted(false, false, false, false, 12), "switched off in the data")
	assert_false(MenuReel.wanted(true, true, false, false, 12), "not in a browser")
	assert_false(MenuReel.wanted(true, false, true, false, 12), "not without a window")
	assert_false(MenuReel.wanted(true, false, false, true, 12), "a tool's run without it")
	assert_false(MenuReel.wanted(true, false, false, false, 0), "no clips: the live scene")
	assert_false(MenuReel.want(), "this run has no window: the menu keeps its live scene")
	assert_true(bool(MenuReel.cfg().get("show", false)), "the data has the reel on")


func test_every_clip_plays_once_a_pass_and_a_pass_never_opens_on_the_clip_before() -> void:
	for roll: int in [1, 7, 99, 2026]:
		var o: Array[int] = MenuReel.shuffled(12, roll)
		var seen: Dictionary = {}
		for i: int in o:
			seen[i] = true
		assert_eq(o.size(), 12)
		assert_eq(seen.size(), 12, "every clip once")
		assert_ne(MenuReel.shuffled(12, roll + 1, o[11])[0], o[11], "the next pass opens on another clip")
	assert_eq(MenuReel.shuffled(1, 5, 0), [0] as Array[int], "one clip plays again")
	assert_eq(MenuReel.shuffled(0, 5), [] as Array[int])


func test_a_clip_covers_the_screen_with_its_shape_kept() -> void:
	assert_eq(MenuReel.cover(Vector2(1920, 1080), Vector2(1280, 720)), Rect2(0, 0, 1920, 1080))
	var wide: Rect2 = MenuReel.cover(Vector2(3440, 1440), Vector2(1280, 720))
	assert_almost_eq(wide.size.x, 3440.0, 0.01)
	assert_almost_eq(wide.size.y, 1935.0, 0.01)
	assert_almost_eq(wide.position.y, -247.5, 0.01, "an ultrawide screen cuts top and bottom")
	var tall: Rect2 = MenuReel.cover(Vector2(1000, 1000), Vector2(1280, 720))
	assert_almost_eq(tall.size.y, 1000.0, 0.01)
	assert_lt(tall.position.x, 0.0)
	assert_eq(MenuReel.cover(Vector2(800, 600), Vector2.ZERO), Rect2(0, 0, 800, 600), "no picture yet: the whole view")


func test_the_reel_has_its_clips_and_its_paperwork() -> void:
	assert_gt(MenuReel.clips().size(), 5, "the reel's clips are in the repository")
	for f: String in MenuReel.clips():
		assert_true(f.get_file().begins_with("reel_") and f.ends_with(".ogv"), f)
	assert_true(FileAccess.file_exists(MenuReel.DIR + "LICENSE.txt"))
	assert_true(FileAccess.file_exists(MenuReel.DIR + "SOURCE.txt"))
	MenuReel.dir_override = "res://gravelight/ui/"
	assert_eq(MenuReel.clips().size(), 0, "a folder without clips: none, and the live scene")
	MenuReel.dir_override = ""


func test_the_war_map_draws_one_front_as_one_map() -> void:
	var hull: PackedVector2Array = WorldMap.front_outline()
	assert_gt(hull.size(), 12)
	for i: int in WorldMap.FRONT_STARTS:
		assert_true(Geometry2D.is_point_in_polygon(WorldMap.point(i), hull), "%s lies inside it" % WorldMap.PLACES[i][0])
	for i: int in range(WorldMap.FRONT_STARTS, WorldMap.PLACES.size()):
		assert_false(Geometry2D.is_point_in_polygon(WorldMap.point(i), hull), "%s is not part of it" % WorldMap.PLACES[i][0])
	var label: Rect2 = WorldMap.front_label_rect()
	assert_true(Rect2(Vector2.ZERO, WorldMap.REF).encloses(label), "its name is on the sheet")
	for r: Rect2 in WorldMap.plate_rects():
		assert_false(r.intersects(label), "and clear of every name plate")
	assert_false(WorldMap.title_rect().intersects(label))
	assert_false(WorldMap.inset_rect().intersects(label))
	for size_px: Vector2 in [Vector2(900, 415), Vector2(1700, 785)]:
		assert_true(Rect2(Vector2.ZERO, size_px).encloses(WorldMap.front_label_rect(size_px)), "on a sheet of %s too" % str(size_px))


func test_a_place_of_the_joined_map_says_so_in_its_panel() -> void:
	var panel: PanelContainer = WorldMap.make_panel()
	add_child_autofree(panel)
	var st: Dictionary = WorldMap.state("map01_kaltenbrunn", true, 14, "not done")
	st["link"] = ""
	st["front"] = true
	WorldMap.fill_panel(panel, st)
	var kicker: Label = panel.find_child("PlaceKicker", true, false) as Label
	var hint: Label = panel.find_child("PlaceHint", true, false) as Label
	assert_string_contains(kicker.text, "ONE FRONT")
	assert_string_contains(kicker.text, "START 2 OF 3")
	assert_string_contains(hint.text, "One Front")
	st["front"] = false
	WorldMap.fill_panel(panel, st)
	assert_string_contains(kicker.text, "STOP 2 OF 7", "the separate maps keep their stops")
	assert_eq(hint.text, "Press to start the match here.")


func test_the_lobby_lists_the_joined_places_as_starts_of_one_front() -> void:
	var on: Array = LobbyService.map_rows(true)
	var off: Array = LobbyService.map_rows(false)
	assert_eq(on.size(), MenuCharacter.MAPS.size(), "one row to a place, no repeats")
	for i: int in on.size():
		assert_eq(str(on[i][0]), str(MenuCharacter.MAPS[i][0]), "the ids are the places' own")
	assert_eq(str(on[0][1]), "One Front: start at Crossroads Inn")
	assert_eq(str(on[1][1]), "One Front: start at Kaltenbrunn")
	assert_eq(str(on[2][1]), "One Front: start at Totenhafen")
	assert_false(str(on[3][1]).begins_with("One Front"), "the Fernflug's acts are their own maps")
	assert_eq(str(off[0][1]), "Crossroads Inn", "with the joined map off the places are maps again")
	assert_eq(str(MenuCharacter.MAPS[0][1]), "Crossroads Inn", "and the table itself is untouched")


func test_the_survivor_picked_last_time_is_picked_again() -> void:
	assert_eq(MenuCharacter.last_pick("wren"), "wren")
	assert_eq(MenuCharacter.last_pick(""), "", "never picked: the survivors' page first")
	assert_eq(MenuCharacter.last_pick("nobody"), "", "a name that is no survivor is forgotten")
	var was_profile: Dictionary = ProfileSave.profile.duplicate(true)
	var was_path: String = ProfileSave.path
	var was_id: StringName = GameState.character_id
	ProfileSave.path = "user://_test_menu_front_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	var first: MenuCharacter = MenuCharacter.new()
	add_child_autofree(first)
	await wait_frames(2)
	assert_eq(str(first.get("_picked")), "", "a new profile starts at the survivors")
	first.call("_pick", "peg")
	assert_eq(str(ProfileSave.profile.get("last_character", "")), "peg")
	var again: MenuCharacter = MenuCharacter.new()
	add_child_autofree(again)
	await wait_frames(2)
	assert_eq(str(again.get("_picked")), "peg", "the next visit opens on the map")
	assert_not_null(again.world, "with the war map up")
	var camp: MenuCharacter = MenuCharacter.new()
	camp.campaign_only = true
	add_child_autofree(camp)
	await wait_frames(2)
	assert_eq(str(camp.get("_picked")), "", "the Campaign still asks who goes")
	for tail: String in ["", ".bak1", ".bak2", ".bak3"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path + tail))
	ProfileSave.path = was_path
	ProfileSave.profile = was_profile
	GameState.character_id = was_id
