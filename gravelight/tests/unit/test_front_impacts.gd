extends GutTest

const Cycle := preload("res://gravelight/world/rocket/impact_cycle.gd")
const Chart := preload("res://gravelight/world/rocket/strike_chart.gd")
const Routes := preload("res://gravelight/world/rocket/strike_routes.gd")
const Ruins := preload("res://gravelight/world/rocket/front_ruins.gd")
const World := preload("res://gravelight/world/front_world.gd")


func test_auto_strikes_use_three_translated_surfaces() -> void:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var sheets: Array[Dictionary] = [{"id": Chart.FRONT}]
	for row in World.rows(links):
		var at: Vector3 = row.origin
		sheets.append({"id": StringName(row.place), "data": MapData.for_map(StringName(row.place)), "origin": Vector2(at.x, at.z)})
	var rng := RandomNumberGenerator.new()
	rng.seed = 571
	var seen := {}
	var previous := Vector2.INF
	for i in 90:
		var target := Cycle.pick_front(sheets, rng, previous)
		assert_true(target.is_finite())
		var where := Routes.place_at(links, Chart.HOME, Vector3(target.x, 0, target.y))
		var offset: Vector3 = where.origin
		assert_true(Chart.on_chart(MapData.for_map(where.id), target - Vector2(offset.x, offset.z)), str(target))
		seen[where.id] = true
		previous = target
	for id in Chart.MAPS:
		assert_true(seen.has(id), str(id))


func test_ruins_cut_a_private_walk_mesh() -> void:
	var cfg := GLData.load_json(Ruins.FILE)
	for row: Dictionary in cfg.sites.values():
		var center := Ruins.vec(row.fall)
		var mesh := NavigationMesh.new()
		mesh.set_vertices(PackedVector3Array([center+Vector3(-6,0,-6), center+Vector3(6,0,-6),
			center+Vector3(6,0,6), center+Vector3(-6,0,6)]))
		mesh.add_polygon(PackedInt32Array([0,1,2,3]))
		var cut := Ruins.alternate(mesh, row, cfg)
		assert_not_null(cut)
		assert_eq(mesh.get_polygon_count(), 1)
		if cut != null:
			assert_gt(cut.get_polygon_count(), 1)
			for i in cut.get_polygon_count():
				var polygon := PackedVector2Array()
				for idx in cut.get_polygon(i):
					var v := cut.get_vertices()[idx]
					polygon.append(Vector2(v.x, v.z))
				assert_false(Geometry2D.is_point_in_polygon(Vector2(center.x,center.z), polygon))
