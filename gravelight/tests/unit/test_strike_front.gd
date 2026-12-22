extends GutTest
## T-568: the launch desk on the joined map. Which place a point of the world belongs to, and that every named stop
## of the chart lies where its name says. (The live strike is smoke_front_strike.)
const Routes := preload("res://gravelight/world/rocket/strike_routes.gd")
const Chart := preload("res://gravelight/world/rocket/strike_chart.gd")
const Sheet := preload("res://gravelight/world/front_chart.gd")
const World := preload("res://gravelight/world/front_world.gd")
const LINKS := "res://data/gravelight/world_links.json"


func test_a_point_of_the_joined_world_belongs_to_its_district() -> void:
	var links: Dictionary = GLData.load_json(LINKS)
	var home := Chart.HOME
	var alone: Dictionary = Routes.place_at({}, home, Vector3(210, 0, 166))
	assert_eq(alone.id, home, "a separate map is its own place, wherever the point is")
	var inn: Dictionary = Routes.place_at(links, home, Vector3(12, 0, 8))
	assert_eq(inn.id, home, "the Inn")
	assert_eq(inn.origin, Vector3.ZERO)
	var mine: Dictionary = Routes.place_at(links, home, Vector3(210, 0, 166))
	assert_eq(mine.id, &"map01_kaltenbrunn", "the minehead yard")
	assert_eq(mine.origin, Vector3(190, 0, 150), "a district's passages are surveyed in its own metres")
	assert_eq(mine.name, "Kaltenbrunn")
	assert_eq(mine.node, "Kaltenbrunn", "its own roofs and passages hang under its mount")
	var quay: Dictionary = Routes.place_at(links, home, Vector3(40, 0, -235))
	assert_eq(quay.id, &"map02_totenhafen", "the quay")
	assert_eq(quay.node, "Totenhafen")
	var country := Vector3(150, 0, -120)
	assert_false(MapData.for_map(home).world_rect.has_point(Vector2(country.x, country.z)), "the test point is off the Crossroads sheet")
	var open: Dictionary = Routes.place_at(links, home, country)
	assert_eq(open.id, &"", "the country between the districts is nobody's: a strike there opens no passage")
	assert_eq(open.name, str(Routes.config().front.open_name))


func test_every_stop_of_the_chart_lies_where_its_name_says() -> void:
	var links: Dictionary = GLData.load_json(LINKS)
	var home := Chart.HOME
	# a district's own stops, moved to where the district stands, are in that district and name one of its passages
	for row: Dictionary in World.rows(links):
		var id := StringName(str(row.place))
		assert_true(Chart.LANDMARKS.has(id), "%s has stops on its tab" % id)
		for label: String in Chart.LANDMARKS[id]:
			var stop: Vector2 = Chart.LANDMARKS[id][label]
			var at := Vector3(stop.x, 0, stop.y) + (row.origin as Vector3)
			var where: Dictionary = Routes.place_at(links, home, at)
			assert_eq(where.id, id, "%s / %s at %s" % [id, label, at])
			if label != "INN":
				assert_eq(Routes.district(id, at - (where.origin as Vector3)), label, "%s names its own passage" % label)
	# the whole sheet's stops: each district has one, and the two roads lie between the districts
	var seen := {}
	var names := {}
	for item: Array in Routes.config().front.landmarks:
		assert_false(names.has(str(item[0])), "%s is on the sheet once" % item[0])
		names[str(item[0])] = true
		var where: Dictionary = Routes.place_at(links, home, Vector3(item[1][0], 0, item[1][1]))
		seen[where.id] = int(seen.get(where.id, 0)) + 1
	for row: Dictionary in World.rows(links):
		assert_gt(int(seen.get(StringName(str(row.place)), 0)), 0, "%s has a stop on the whole sheet" % row.place)
	assert_gt(int(seen.get(&"", 0)), 0, "so has the country between them")


## The drawn sheet looks a district's level up by whole number. A data file's 1.0 never matched, and Totenhafen was
## missing from the picture (headless draws nothing, so only this asks).
func test_every_district_past_kaltenbrunn_has_a_level_on_the_surface_sheet() -> void:
	var links: Dictionary = GLData.load_json(LINKS)
	var surface: int = MapData.for_map(Chart.HOME).floor_at(Vector3(12, 0, 8))
	var asked := 0
	for row: Dictionary in World.rows(links):
		if not row.has("chart_floors"):
			continue
		asked += 1
		var levels: Array[int] = Sheet.whole(row.chart_floors)
		assert_true(levels.find(surface) >= 0, "%s is drawn on the surface sheet" % row.id)
		assert_eq(levels.size(), MapData.for_map(StringName(str(row.place))).floors.size(), "%s places each of its own levels" % row.id)
	assert_gt(asked, 0, "a district past Kaltenbrunn is on the sheet")
