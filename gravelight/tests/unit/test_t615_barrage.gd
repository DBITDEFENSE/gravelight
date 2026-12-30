extends GutTest
## T-611 to T-615: a launcher's shot after a rocket in the sky, what stays of a wall beside a hole, the silo battery's
## table, the arcs, and the cut that turns a building into a ruin.

const STATION := Rect2(1.0, 120.0, 28.0, 12.0)


func _cfg() -> Dictionary:
	return GLData.load_json("res://data/gravelight/barrage.json")


func _job(piece: Dictionary, id: String = "x") -> FrontRuins.Job:
	return FrontRuins.make_job(3, {"id": id, "aim": [0, 6, 0]}, piece)


# ---------------------------------------------------------------- the launcher (T-611)

func test_a_shot_turns_toward_where_the_rocket_will_be() -> void:
	var v: Vector3 = Vector3(0, 0, -90)
	var out: Vector3 = RocketHunt.steer(Vector3.ZERO, v, Vector3(20, 0, -100), Vector3.ZERO, 26.0, 0.1)
	assert_almost_eq(out.length(), 90.0, 0.01, "its speed is kept")
	assert_gt(out.x, 0.0, "it bends to the rocket")
	assert_almost_eq(rad_to_deg(out.angle_to(v)), 2.6, 0.01, "no faster than its fins turn it")
	var led: Vector3 = RocketHunt.steer(Vector3.ZERO, v, Vector3(0, 0, -100), Vector3(30, 0, 0), 26.0, 0.1)
	assert_gt(led.x, 0.0, "it leads a rocket that moves")


func test_a_shot_goes_off_beside_the_body_not_past_it() -> void:
	var axis: Array = [Vector3(0, 0, -50), Vector3(0, 14, -50)]
	assert_true(RocketHunt.touch(Vector3(2, 7, -45), Vector3(2, 7, -55), axis, 3.5).is_finite())
	assert_false(RocketHunt.touch(Vector3(5, 7, -45), Vector3(5, 7, -55), axis, 3.5).is_finite())
	assert_false(RocketHunt.touch(Vector3.ZERO, Vector3.ONE, [], 3.5).is_finite(), "nothing to hit")


# ---------------------------------------------------------------- the bigger yards (T-614)

func test_what_stays_of_a_wall_beside_a_hole() -> void:
	var wall: AABB = AABB(Vector3(0, 0, 0), Vector3(20, 3, 0.4))
	var left: Array[AABB] = StartYards.rest(wall, AABB(Vector3(8, 0, -1), Vector3(4, 5, 2)))
	assert_eq(left.size(), 2)
	assert_almost_eq(left[0].size.x + left[1].size.x, 16.0, 0.001)
	assert_eq(StartYards.rest(wall, AABB(Vector3(-1, 0, -1), Vector3(30, 5, 2))).size(), 0, "a hole wider than the wall leaves none")


# ---------------------------------------------------------------- the table (T-615)

func test_the_buildings_table() -> void:
	var c: Dictionary = _cfg()
	var seen: Dictionary = {}
	var rows: Array = c["buildings"]
	assert_eq(int(c["round"]), 35, "the owner's round")
	assert_lt(rows.size(), 53, "a bit each in one match flag")
	for r: Dictionary in rows:
		assert_false(seen.has(r["id"]), "one row for %s" % str(r["id"]))
		seen[r["id"]] = true
		assert_false(str(r["name"]).to_lower().contains("v2"))
		if str(r.get("kind", "")) == "inn":
			continue
		var held: bool = false
		for p: Dictionary in r["pieces"]:
			var rect: Rect2 = Rect2(float(p["rect"][0]), float(p["rect"][1]), float(p["rect"][2]), float(p["rect"][3]))
			assert_false(rect.intersects(STATION), "%s does not touch the station" % str(r["id"]))
			assert_lt(float(p["low"]), float(p["high"]))
			held = held or rect.has_point(Vector2(float(r["aim"][0]), float(r["aim"][2])))
		assert_true(held, "%s is aimed at" % str(r["id"]))


func test_the_launches_come_silo_by_silo() -> void:
	var c: Dictionary = _cfg()
	var n: int = SiloField.SILOS.size()
	var before: float = -1.0
	for i: int in 40:
		var at: float = Barrage.launch_at(i, c, n)
		assert_gt(at, before)
		before = at
	var again: float = Barrage.launch_at(n, c, n) - Barrage.launch_at(0, c, n)
	assert_gt(again, 12.0, "a silo has time to load")


func test_a_rocket_leaves_upright_and_comes_down_on_its_nose() -> void:
	var from: Vector3 = Vector3(91, Barrage.DEPTH, 7.6)
	var to: Vector3 = Vector3(-2.5, 8.4, 102.5)
	assert_eq(Barrage.way(from, to, 235.0, 0.0), from)
	var up: Vector3 = (Barrage.way(from, to, 235.0, 0.01) - from).normalized()
	assert_gt(up.y, 0.99, "straight out of the shaft")
	var tail: Vector3 = Barrage.way(from, to, 235.0, 1.0)
	var down: Vector3 = (tail - Barrage.way(from, to, 235.0, 0.99)).normalized()
	assert_lt(down.y, -0.9, "steeply down")
	assert_lt((tail + down * V2Model.LENGTH).distance_to(to), 2.0, "its nose is on the roof")
	var top: float = 0.0
	for i: int in 21:
		top = maxf(top, Barrage.way(from, to, 235.0, i / 20.0).y)
	assert_between(top, 140.0, 230.0)
	var last: float = 0.0
	for i: int in range(1, 11):
		assert_gt(Barrage.pace(i / 10.0), last)
		last = Barrage.pace(i / 10.0)
	assert_almost_eq(last, 1.0, 0.0001)


# ---------------------------------------------------------------- the ruin

func test_every_peer_breaks_the_same_walls() -> void:
	var p: Dictionary = {"rect": [10, 20, 9, 7], "low": 1.2, "high": 3.0}
	assert_eq(_job(p).h, _job(p).h)
	assert_ne(_job(p).h, _job(p, "y").h, "another building breaks another way")
	for y: float in _job(p).h:
		assert_between(y, 1.2, 3.0)


func test_an_upper_floor_keeps_what_stands_on_it() -> void:
	var j: FrontRuins.Job = _job({"rect": [0, 0, 10, 10], "low": 1.0, "high": 2.0, "floors": [[-1, -1, 6, 12, 3.5]]})
	assert_gt(j.top_at(1.5, 5.0), 4.4)
	assert_lt(j.top_at(8.5, 5.0), 2.1)


func _box_mesh(lo: Vector3, hi: Vector3) -> Array:
	var b: BoxMesh = BoxMesh.new()
	b.size = hi - lo
	var st: SurfaceTool = SurfaceTool.new()
	st.append_from(b, 0, Transform3D(Basis.IDENTITY, (lo + hi) * 0.5))
	return st.commit_to_arrays()


func _area(a: Array) -> float:
	var s: float = 0.0
	if a.is_empty():
		return s
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var f: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	for i: int in range(0, f.size(), 3):
		s += (v[f[i + 1]] - v[f[i]]).cross(v[f[i + 2]] - v[f[i]]).length() * 0.5
	return s


func test_the_cut_parts_a_wall_and_loses_nothing() -> void:
	var j: FrontRuins.Job = _job({"rect": [0, 0, 11, 11], "low": 1.2, "high": 3.0})
	var a: Array = _box_mesh(Vector3(-4, 0, 2), Vector3(9, 6, 2.4))   # a wall that runs out of the rectangle
	var whole: float = _area(a)
	var r: Array = FrontRuins.split(a, Transform3D.IDENTITY, j)
	assert_true(r[2])
	var kept: Array = FrontRuins.pack(a, r[0])
	var sum: float = _area(kept)
	for q: int in 4:
		var g: Array = FrontRuins.pack(a, r[1][q])
		sum += _area(g)
		if not g.is_empty():
			for v: Vector3 in g[Mesh.ARRAY_VERTEX]:
				assert_gt(v.y, 1.15, "nothing under the ruin falls")
				assert_gt(v.x, -0.001, "nothing outside the building falls")
	assert_almost_eq(sum, whole, whole * 0.002)
	for v: Vector3 in kept[Mesh.ARRAY_VERTEX]:
		if v.x > 0.01:
			assert_lt(v.y, 3.05, "nothing stands over the ruin")


func test_what_lies_under_the_ruin_is_left_alone() -> void:
	var j: FrontRuins.Job = _job({"rect": [0, 0, 11, 11], "low": 1.2, "high": 3.0})
	assert_false(FrontRuins.split(_box_mesh(Vector3(2, 0, 2), Vector3(5, 1, 4)), Transform3D.IDENTITY, j)[2])
	assert_false(FrontRuins.split(_box_mesh(Vector3(20, 0, 2), Vector3(25, 9, 4)), Transform3D.IDENTITY, j)[2])
