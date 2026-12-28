extends GutTest
## T-593: the gangways of the Express (gravelight/world/ride_gangway.gd; gravelight/world/front_express_art.gd
## gangways, gangway_rows, collar_body, collar_room; the numbers are "stock" "collar" in
## data/gravelight/front_express.json). What these hold: a point's three bones share it whole and hand it on
## without a step; a sleeve is crests and folds from wall to wall and the skin leaves it alone on straight track;
## the set has five gangways, each from one car's end wall to the next one's over the bogie the two share; a
## sleeve is the body's own section a little inside the skin, and the one between the coaches has the coaches'
## hatch and a plate to walk on; folded as far as it is made for, about its bogie, no pleat passes through its
## neighbour; nowhere on the line does a gangway bend further than that or do two cars' ends come nearer than they
## may; the middle is knocked at a rail joint and only under way; and a gangway is posed when its two cars move
## against one another and not otherwise.
const Train := preload("res://gravelight/world/front_train.gd")
const Express := preload("res://gravelight/world/front_express.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const MoonLine := preload("res://gravelight/world/front_moon_line.gd")
const FILE := "res://data/gravelight/front_express.json"


## The Express as the map would make it, but off the tree: its numbers and its tracks (as test_ride_light's).
func _service() -> Express.Service:
	var links := GLData.load_json("res://data/gravelight/world_links.json")
	var line: Express.Service = autofree(Express.Service.new())
	line.cfg = GLData.load_json(FILE)
	line.link = line.cfg
	line.path = Express.Service.main_curve(line.cfg)
	var at := Vector3.ZERO
	for row: Dictionary in links.districts:
		if str(row.id) == str(line.cfg.branch.district):
			at = ClimbLink._v3(row.origin)
	line.north = Express.Service.branch_curve(line.path, line.cfg, at)
	line.measure(at)
	return line


## The set's six vehicles from the head to the tail as numbers: [where along the train its middle is, its
## wheelbase, 1 when its +X is the train's (the tail's is turned round)].
func _cars(cfg: Dictionary) -> Array:
	var seat := float(cfg.seat_spacing_m) * 0.5
	return [
		[float(cfg.engine_offset_m), float(cfg.engine_wheelbase_m), 1.0],
		[float(cfg.wagon_offset_m), float(cfg.wagon_wheelbase_m), 1.0],
		[seat, float(cfg.coach_wheelbase_m), 1.0],
		[-seat, float(cfg.coach_wheelbase_m), 1.0],
		[-float(cfg.wagon_offset_m), float(cfg.wagon_wheelbase_m), 1.0],
		[-float(cfg.engine_offset_m), float(cfg.engine_wheelbase_m), -1.0]]


## Those six on the rails `rail` describes (Callable(float) -> Vector3), the train's middle `mid` metres along
## them (as Service.stand_stock stands them).
func _on_rails(cfg: Dictionary, rail: Callable, mid: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for car: Array in _cars(cfg):
		out.append(Train.ride(rail, mid + float(car[0]), float(car[1]), Basis.IDENTITY if float(car[2]) > 0.0 else Basis(Vector3.UP, PI)))
	return out


## And on one of the ring's two tracks.
func _stand(line: Express.Service, on_north: bool, mid: float) -> Array[Transform3D]:
	return _on_rails(line.cfg, func(m: float) -> Vector3: return line._rail(on_north, m), mid)


## And on a straight, level track along X, the train's middle at `mid`.
func _straight(cfg: Dictionary, mid: Vector3) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for car: Array in _cars(cfg):
		out.append(Transform3D(Basis.IDENTITY if float(car[2]) > 0.0 else Basis(Vector3.UP, PI), mid + Vector3(float(car[0]), 0.0, 0.0)))
	return out


## A gangway's two walls in their cars' frames (as Stock.gangways hangs it): [the wall it hangs on, the next one].
func _walls(row: Array) -> Array[Transform3D]:
	var turn := Basis(Vector3.UP, PI)
	return [Transform3D(turn, Vector3(float(row[0]), 0.0, 0.0)),
		Transform3D(turn if float(row[2]) > 0.0 else Basis.IDENTITY, Vector3(float(row[1]), 0.0, 0.0))]


## The next car's wall in the sleeve's frame, the two cars standing at `near` and `next`.
func _rel(row: Array, near: Transform3D, next: Transform3D) -> Transform3D:
	var walls := _walls(row)
	return (near * walls[0]).affine_inverse() * (next * walls[1])


## How far from the wall a gangway hangs on its bogie is (metres along the sleeve's +X).
func _hinge(cfg: Dictionary, rows: Array, i: int) -> float:
	var car: Array = _cars(cfg)[i]
	return float(car[0]) + float(car[2]) * float(rows[i][0]) - float(rows[i][5])


## The next car's wall in the sleeve's frame when that car has turned `deg` level about the bogie `hinge` metres
## from the wall the sleeve hangs on.
func _folded(gap: float, hinge: float, deg: float) -> Transform3D:
	var turn := Basis(Vector3.UP, deg_to_rad(deg))
	var pivot := Vector3(hinge, 0.0, 0.0)
	return Transform3D(turn, pivot + turn * (Vector3(gap, 0.0, 0.0) - pivot))


func _parts(s: Stock.Shape, row: Array) -> Array:
	return Stock.collar_room(s) if int(row[3]) == 2 else Stock.collar_body(s)


func _outline(parts: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for part: Dictionary in parts:
		out.append_array(part.crest)
	return out


## The least step from a crest to the next crest and from a fold to the next fold, along the way each point of the
## section runs from wall to wall, once B lies at `rel` (nothing or less: a pleat has reached its neighbour or
## passed through it).
func _least_step(parts: Array, gap: float, pleats: int, rel: Transform3D) -> float:
	var mid := Transform3D(Basis.IDENTITY.slerp(rel.basis.orthonormalized(), 0.5), rel.origin * 0.5)
	var least := INF
	for part: Dictionary in parts:
		var sleeve := RideGangway.rings(part.crest, part.fold, gap, pleats)
		for j in sleeve[0].size():
			var run: Array[Vector3] = []
			for ring: PackedVector3Array in sleeve:
				run.append(RideGangway.skinned(ring[j], gap, mid, rel))
			var way := (run[run.size() - 1] - run[0]).normalized()
			for k in range(2, run.size()):
				least = minf(least, (run[k] - run[k - 2]).dot(way))
	return least


# ---------------------------------------------------------------- the skin

func test_three_bones_share_a_point_whole_and_hand_it_on_without_a_step() -> void:
	assert_eq(RideGangway.weights(0.0), Vector3(1, 0, 0), "at the wall it hangs on: all that wall's")
	assert_eq(RideGangway.weights(0.5), Vector3(0, 1, 0), "in the middle: all the middle's")
	assert_eq(RideGangway.weights(1.0), Vector3(0, 0, 1), "at the next car's wall: all that wall's")
	assert_eq(RideGangway.weights(-0.4), Vector3(1, 0, 0), "and nothing past either wall")
	assert_eq(RideGangway.weights(1.7), Vector3(0, 0, 1))
	var was := RideGangway.weights(0.0)
	for i in range(1, 201):
		var w := RideGangway.weights(float(i) / 200.0)
		assert_almost_eq(w.x + w.y + w.z, 1.0, 1e-6, "the shares are the whole point")
		assert_true(w.x >= 0.0 and w.y >= 0.0 and w.z >= 0.0)
		assert_lt((w - was).length(), 0.02, "no step from one place to the next")
		was = w


func test_a_sleeve_is_crests_and_folds_from_wall_to_wall() -> void:
	var crest := PackedVector3Array([Vector3(9, 2, -1), Vector3(9, 0, -1), Vector3(9, 0, 1), Vector3(9, 2, 1)])
	var fold := PackedVector3Array([Vector3(9, 1.9, -0.9), Vector3(9, 0.1, -0.9), Vector3(9, 0.1, 0.9), Vector3(9, 1.9, 0.9)])
	var sleeve := RideGangway.rings(crest, fold, 0.6, 4)
	assert_eq(sleeve.size(), 9, "two rings to a pleat and one more")
	for k in sleeve.size():
		assert_eq(sleeve[k].size(), 4)
		assert_almost_eq(sleeve[k][0].x, 0.6 * k / 8.0, 1e-6, "evenly from one wall to the other (the section's own x is not read)")
		assert_almost_eq(sleeve[k][0].z, -1.0 if k % 2 == 0 else -0.9, 1e-6, "a crest, a fold, a crest")
	assert_almost_eq(sleeve[0][3].y, 2.0, 1e-6, "a crest at the wall it hangs on")
	assert_almost_eq(sleeve[8][3].y, 2.0, 1e-6, "and at the next car's")
	# on straight track the skin leaves it where it was made
	var rest_mid := Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0))
	var rest_end := Transform3D(Basis.IDENTITY, Vector3(0.6, 0, 0))
	for ring: PackedVector3Array in sleeve:
		for p: Vector3 in ring:
			assert_almost_eq(RideGangway.skinned(p, 0.6, rest_mid, rest_end).distance_to(p), 0.0, 1e-6)
	assert_almost_eq(RideGangway.room(crest, rest_end), 0.6, 1e-6, "and the walls keep the whole gap")
	# when the next car turns, the last ring turns with it and the first stays
	var turned := Transform3D(Basis(Vector3.UP, deg_to_rad(15.0)), Vector3(0.58, 0.02, -0.05))
	var half := Transform3D(Basis(Vector3.UP, deg_to_rad(7.5)), turned.origin * 0.5)
	assert_almost_eq(RideGangway.skinned(sleeve[0][1], 0.6, half, turned).distance_to(sleeve[0][1]), 0.0, 1e-6)
	var moved := RideGangway.skinned(sleeve[8][2], 0.6, half, turned)
	assert_almost_eq(moved.distance_to(turned * Vector3(0.0, 0.0, 1.0)), 0.0, 1e-5, "the far ring is the next car's own wall")
	# the walls' room is at the side that closes: 0.58 less a metre's width at 15 degrees
	assert_almost_eq(RideGangway.room(crest, turned), 0.58 - sin(deg_to_rad(15.0)), 1e-5)
	assert_lt(RideGangway.room(crest, Transform3D(Basis(Vector3.UP, deg_to_rad(40.0)), Vector3(0.58, 0, 0))), 0.0, "under nothing when the ends have passed through one another")


# ---------------------------------------------------------------- the set

func test_the_set_has_five_gangways_each_over_the_bogie_two_cars_share() -> void:
	var cfg := GLData.load_json(FILE)
	var rows := Stock.gangway_rows(cfg)
	var cars := _cars(cfg)
	assert_eq(rows.size(), 5, "between six vehicles")
	var kinds: Array = []
	for i in rows.size():
		var row: Array = rows[i]
		var near := float(cars[i][0]) + float(cars[i][2]) * float(row[0])
		var far := float(cars[i + 1][0]) + float(cars[i + 1][2]) * float(row[1])
		var gap := float(row[4])
		assert_gt(gap, 0.3, "room for a sleeve between the walls of gangway %d" % i)
		assert_almost_eq(near - far, gap, 0.002, "gangway %d reaches from one wall to the next (%.3f to %.3f along the train)" % [i, near, far])
		assert_almost_eq(float(cars[i][0]) - float(cars[i][1]) * 0.5, float(row[5]), 0.002, "the bogie under gangway %d is the last one of the car it hangs on" % i)
		assert_almost_eq(float(cars[i + 1][0]) + float(cars[i + 1][1]) * 0.5, float(row[5]), 0.002, "and the first of the next: the two share it")
		assert_between(float(row[5]), far - 0.001, near + 0.001, "and it stands between the two walls")
		kinds.append(int(row[3]))
		# the tail is turned round: its wall toward the galley faces its own -X
		assert_eq(float(row[2]), -1.0 if i == rows.size() - 1 else 1.0)
	assert_eq(kinds, [0, 1, 2, 1, 0], "a power car's, a coach's outer end, the room between the coaches, and back")
	assert_almost_eq(float(rows[2][5]), 0.0, 1e-6, "the room is over the bogie at the train's middle")
	for i in 2:
		assert_almost_eq(float(rows[i][5]), -float(rows[4 - i][5]), 1e-6, "the set is the same from either end")
		assert_almost_eq(float(rows[i][4]), float(rows[4 - i][4]), 1e-6)
	assert_eq((cfg.stock.collar.bend_deg as Array).size(), 3, "what each kind is made for")


func test_a_sleeve_is_the_bodys_section_and_the_one_between_the_coaches_has_their_hatch() -> void:
	var cfg := GLData.load_json(FILE)
	var s := Stock.Shape.new(cfg)
	var c: Dictionary = cfg.stock.collar
	var body := Stock.collar_body(s)
	assert_eq(body.size(), 1)
	var skin: Array = s.ring(0.0)
	var crest: PackedVector3Array = body[0].crest
	var fold: PackedVector3Array = body[0].fold
	assert_eq(crest.size(), skin.size(), "the body's own section")
	assert_eq(fold.size(), crest.size())
	for j in crest.size():
		var on: Vector3 = skin[j]
		assert_true(absf(crest[j].z) <= absf(on.z) + 1e-6 and crest[j].y <= on.y + 1e-6, "a crest is inside the skin")
		assert_true(absf(fold[j].z) <= absf(crest[j].z) + 1e-6 and fold[j].y <= crest[j].y + 1e-6, "and a fold inside a crest")
	assert_gt(absf(crest[1].z) - absf(fold[1].z), 0.03, "a pleat one can see: %.3f m deep at the sill" % (absf(crest[1].z) - absf(fold[1].z)))
	assert_lt(absf((skin[1] as Vector3).z) - absf(crest[1].z), 0.04, "and a crest nearly flush with the body")
	# the room between the coaches: the same sleeve with the coaches' hatch, and the plate
	var room := Stock.collar_room(s)
	assert_eq(room.size(), 3, "two sides and the plate to walk on")
	var edge := s.roof_span()[0] + s.shoulder()
	var left: PackedVector3Array = room[0].crest
	var right: PackedVector3Array = room[1].crest
	assert_eq(left.size(), edge + 1, "from the skirt's foot over the cantrail to the hatch's edge")
	assert_eq(right.size(), left.size())
	for j in left.size():
		assert_eq(left[j], crest[j], "the body's sleeve, as far as it goes")
		assert_almost_eq(right[right.size() - 1 - j].distance_to(Vector3(left[j].x, left[j].y, -left[j].z)), 0.0, 1e-6, "and its mirror")
	assert_eq(str(room[0].finish), str(body[0].finish))
	assert_eq(str(room[1].finish), str(body[0].finish))
	var lip := left[left.size() - 1]
	assert_almost_eq(lip.distance_to(skin[edge] as Vector3), 0.0, 0.05, "its edge is the edge of a coach's roof beside its hatch")
	var raid: Dictionary = GLData.load_json("res://data/gravelight/front_train.json").express_raid
	assert_gt(absf(lip.z) * 2.0, 1.2, "the hatch is %.2f m wide over the gangway: a boarder drops in there" % (absf(lip.z) * 2.0))
	assert_gt(absf(left[2].z), float(raid.aisle_m) + 0.3, "and a rider who walks through (within aisle_m of the middle) keeps clear of the rubber")
	var plate: PackedVector3Array = room[2].crest
	assert_true(room[2].fold == plate, "the plate is flat")
	assert_ne(str(room[2].finish), str(body[0].finish))
	var top := -INF
	var low := INF
	for p: Vector3 in plate:
		top = maxf(top, p.y)
		low = minf(low, p.y)
		assert_lt(absf(p.z), absf(fold[1].z), "inside the sleeve's folds")
		assert_gt(absf(p.z), float(raid.aisle_m), "and wider than the way a rider walks")
	assert_between(s.floor_y - top, 0.0, 0.02, "the plate lies just under the coaches' floor (%.3f m)" % (s.floor_y - top))
	assert_almost_eq(top - low, float(c.plate.thick_m), 1e-6)
	assert_lt(float(c.ride.up_m), float(c.plate.thick_m), "the rails' knock lifts the plate by less than it is thick")


# ---------------------------------------------------------------- the bend

func test_folded_as_far_as_it_is_made_for_no_pleat_passes_through_its_neighbour() -> void:
	var cfg := GLData.load_json(FILE)
	var s := Stock.Shape.new(cfg)
	var c: Dictionary = cfg.stock.collar
	var rows := Stock.gangway_rows(cfg)
	for i in 3:   # (the other two are the first two again, from the tail)
		var row: Array = rows[i]
		var gap := float(row[4])
		var parts := _parts(s, row)
		var made := float((c.bend_deg as Array)[int(row[3])])
		var hinge := _hinge(cfg, rows, i)
		assert_almost_eq(_least_step(parts, gap, int(c.pleats), _folded(gap, hinge, 0.0)), gap / float(c.pleats), 1e-5, "at rest the pleats are even")
		for way: float in [-1.0, 1.0]:
			var rel := _folded(gap, hinge, way * made)
			var room := RideGangway.room(_outline(parts), rel)
			var step := _least_step(parts, gap, int(c.pleats), rel)
			if way > 0.0:
				gut.p("gangway %d folded %.0f degrees about its bogie: the ends keep %.3f m, a crest %.1f mm from the next" % [i, made, room, step * 1000.0])
			assert_gt(room, float(c.room_m), "gangway %d folded %.0f degrees: the two ends keep %.3f m of room" % [i, way * made, room])
			assert_gt(step, 0.004, "and its pleats keep apart (%.1f mm from one crest to the next at the least)" % (step * 1000.0))
			# a sleeve of 5 pleats closes to a fifth of the room a pleat, or near it: the bones share the turn evenly
			assert_lt(step, gap / float(c.pleats))
		# further than that it does give out: the figure is a real limit, not a slack one
		var beyond := minf(
			RideGangway.room(_outline(parts), _folded(gap, hinge, made + 8.0)),
			RideGangway.room(_outline(parts), _folded(gap, hinge, -made - 8.0)))
		assert_lt(beyond, float(c.room_m), "8 degrees further the ends meet (%.3f m)" % beyond)


## Along both tracks, every metre: how far each gangway bends and how near its two walls come. Then, where they
## are nearest: the sleeve is on both walls and no pleat has passed through its neighbour.
func test_nowhere_on_the_line_does_a_gangway_fold_further_than_it_is_made_for() -> void:
	var line := _service()
	var cfg: Dictionary = line.cfg
	var c: Dictionary = cfg.stock.collar
	var s := Stock.Shape.new(cfg)
	var rows := Stock.gangway_rows(cfg)
	var outlines: Array[PackedVector3Array] = []
	for row: Array in rows:
		outlines.append(_outline(_parts(s, row)))
	var reach := float(cfg.engine_offset_m) + float(cfg.engine_wheelbase_m) * 0.5 + 1.0
	var most: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var least: Array[float] = [INF, INF, INF, INF, INF]
	var where: Array = [null, null, null, null, null]   # the next wall in the sleeve's frame where the walls are nearest
	var steep := 0.0
	for on_north: bool in [false, true]:
		var track: Curve3D = line.north if on_north else line.path
		var mid := reach
		while mid <= track.get_baked_length() - reach:
			var stock := _stand(line, on_north, mid)
			for i in rows.size():
				var rel := _rel(rows[i], stock[i], stock[i + 1])
				most[i] = maxf(most[i], rad_to_deg(absf(atan2(rel.basis.x.z, rel.basis.x.x))))
				steep = maxf(steep, rad_to_deg(absf(asin(clampf(rel.basis.x.y, -1.0, 1.0)))))
				var room := RideGangway.room(outlines[i], rel)
				if room < least[i]:
					least[i] = room
					where[i] = rel
			mid += 1.0
	gut.p("gangways bend by up to %s degrees on the line and %.2f up and down; their walls keep %s m" % [str(most), steep, str(least)])
	for i in rows.size():
		var gap := float(rows[i][4])
		var made := float((c.bend_deg as Array)[int(rows[i][3])])
		var rel: Transform3D = where[i]
		assert_gt(most[i], 8.0, "the line bends gangway %d (%.1f degrees at the most)" % [i, most[i]])
		assert_lt(most[i], made, "and no further than it is made for (%.0f)" % made)
		assert_gt(least[i], float(c.room_m), "its two walls keep %.3f m of room where they are nearest" % least[i])
		assert_lt(least[i], gap, "(less than on straight track)")
		var parts := _parts(s, rows[i])
		var step := _least_step(parts, gap, int(c.pleats), rel)
		assert_gt(step, 0.0, "gangway %d: no pleat passes through its neighbour there (%.1f mm from crest to crest)" % [i, step * 1000.0])
		# the far ring is on the next car's wall, the near one where it was hung
		var mid_pose := Transform3D(Basis.IDENTITY.slerp(rel.basis.orthonormalized(), 0.5), rel.origin * 0.5)
		for part: Dictionary in parts:
			var sleeve := RideGangway.rings(part.crest, part.fold, gap, int(c.pleats))
			for j in sleeve[0].size():
				var near_at := RideGangway.skinned(sleeve[0][j], gap, mid_pose, rel)
				var far_at := RideGangway.skinned(sleeve[sleeve.size() - 1][j], gap, mid_pose, rel)
				assert_almost_eq(near_at.distance_to(sleeve[0][j]), 0.0, 1e-5)
				assert_almost_eq(far_at.distance_to(rel * Vector3(0.0, sleeve[0][j].y, sleeve[0][j].z)), 0.0, 1e-5)
	assert_almost_eq(most[0], most[4], 1.0, "the two ends of the set bend alike")
	assert_almost_eq(most[1], most[3], 1.0)
	assert_gt(most[0], most[2], "and the long power cars bend their gangways the most")
	assert_gt(steep, 1.0, "the line's gradients fold them up and down too (%.2f degrees)" % steep)


## T-585's way to the Moon: the same set runs on from Kaltenbrunn and up the ramp at the launch (MoonLine.pose_stock
## stands it with Service.stand_stock, gangways and all), as far as it gets before the picture goes white.
func test_the_way_to_the_moon_folds_them_no_further() -> void:
	var line := _service()
	var cfg: Dictionary = line.cfg
	var c: Dictionary = cfg.stock.collar
	var s := Stock.Shape.new(cfg)
	var rows := Stock.gangway_rows(cfg)
	var lever: Variant = autofree(MoonLine.new())
	lever.service = line
	lever.spec = cfg.moon
	lever.end_m = line.path.get_baked_length()
	lever.stand_m = line.stop_u(1)
	var laid: Dictionary = MoonLine.lay(line.path.sample_baked(lever.end_m), lever.spec, line.path.bake_interval)
	lever.flight = laid.flight
	lever.rail_m = float(laid.rail)
	var launch: Dictionary = cfg.moon.launch
	var far := MoonLine.run_at(float(launch.seconds), launch)
	assert_gt(far, float(lever.rail_m), "it leaves the rails before the picture goes white")
	var rail := func(m: float) -> Vector3: return lever.rail_at(m)
	var most: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var least: Array[float] = [INF, INF, INF, INF, INF]
	var steep := 0.0
	var run := 0.0
	while run <= far:
		var stock := _on_rails(cfg, rail, float(lever.stand_m) + run)
		for i in rows.size():
			var rel := _rel(rows[i], stock[i], stock[i + 1])
			most[i] = maxf(most[i], rad_to_deg(absf(atan2(rel.basis.x.z, rel.basis.x.x))))
			steep = maxf(steep, rad_to_deg(absf(asin(clampf(rel.basis.x.y, -1.0, 1.0)))))
			least[i] = minf(least[i], RideGangway.room(_outline(_parts(s, rows[i])), rel))
		run += 1.0
	gut.p("on the way to the Moon (%.0f m, %.0f of them on rails) the gangways bend by up to %s degrees and %.2f up and down; their walls keep %s m" % [far, float(lever.rail_m), str(most), steep, str(least)])
	for i in rows.size():
		assert_lt(most[i], float((c.bend_deg as Array)[int(rows[i][3])]), "gangway %d bends %.1f degrees there at the most" % [i, most[i]])
		assert_gt(least[i], float(c.room_m), "and its walls keep %.3f m" % least[i])


# ---------------------------------------------------------------- the rails

func test_the_middle_is_knocked_at_a_rail_joint_and_only_under_way() -> void:
	var cfg := GLData.load_json(FILE)
	var c: Dictionary = cfg.stock.collar.ride
	var joint := float(cfg.feel.rattle.joint_m)
	var full := float(c.full_mps)
	assert_eq(RideGangway.lift(3.0, 0.0, joint, c), Vector2.ZERO, "nothing at a stand")
	assert_eq(RideGangway.lift(0.4, -2.0, joint, c), Vector2.ZERO)
	# just past a joint it jumps, and it has rung out before the next
	var peak := 0.0
	var d := 0.0
	while d < joint:
		peak = maxf(peak, RideGangway.lift(d, full, joint, c).x)
		d += 0.01
	assert_between(peak, float(c.up_m) * 0.5, float(c.up_m), "it jumps by most of up_m (%.4f m)" % peak)
	assert_gt(peak, 0.01, "a centimetre and more: a rider sees it from his seat")
	assert_almost_eq(RideGangway.lift(0.0, full, joint, c).x, 0.0, 1e-6, "from nothing, at the joint itself")
	assert_lt(absf(RideGangway.lift(joint - 0.05, full, joint, c).x), float(c.up_m) * 0.05, "and it has rung out before the next")
	for at: float in [0.3, 1.1, 2.5, 7.0]:
		assert_almost_eq(RideGangway.lift(at, full, joint, c).x, RideGangway.lift(at + joint * 3.0, full, joint, c).x, 1e-6, "the same at every joint")
		assert_almost_eq(RideGangway.lift(at, full * 0.5, joint, c).x, RideGangway.lift(at, full, joint, c).x * 0.5, 1e-6, "by the train's speed")
		assert_almost_eq(RideGangway.lift(at, full * 3.0, joint, c).x, RideGangway.lift(at, full, joint, c).x, 1e-6, "all of it from full_mps")
	# the sway from side to side stays inside side_m
	var run := 0.0
	var wide := 0.0
	while run < 200.0:
		wide = maxf(wide, absf(RideGangway.lift(run, full, joint, c).y))
		run += 0.05
	assert_between(wide, float(c.side_m) * 0.6, float(c.side_m) + 1e-6, "it slides %.4f m to either side" % wide)


# ---------------------------------------------------------------- the built thing

func test_a_hung_gangway_is_posed_when_its_cars_move_against_one_another_and_not_otherwise() -> void:
	var line := _service()
	var cfg: Dictionary = line.cfg
	var c: Dictionary = cfg.stock.collar
	var holder: Node3D = add_child_autofree(Node3D.new())
	var stock: Array = []
	for i in 6:
		var car := Node3D.new()
		holder.add_child(car)
		stock.append(car)
	var straight := _straight(cfg, Vector3(40.0, 6.0, -12.0))
	for i in 6:
		(stock[i] as Node3D).transform = straight[i]
	var gangways := Stock.gangways(cfg, stock)
	assert_eq(gangways.size(), 5)
	var rows := Stock.gangway_rows(cfg)
	for i in gangways.size():
		var g := gangways[i]
		assert_eq(g.get_parent(), stock[i], "hung on the car nearer the head")
		assert_eq(g.far, stock[i + 1])
		assert_eq(g.get_bone_count(), 3)
		assert_almost_eq(g.gap, float(rows[i][4]), 1e-6)
		assert_almost_eq(g.along, float(rows[i][5]), 1e-6)
		assert_eq(g.joint_m, float(cfg.feel.rattle.joint_m), "knocked at the joints the view and the sound knock at")
		var view := g.get_node("Sleeve") as MeshInstance3D
		assert_not_null(view)
		assert_not_null(view.skin, "a skinned sleeve")
		assert_eq(view.skin.get_bind_count(), 3)
		assert_eq(view.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "it throws its shadow with the cars'")
		assert_eq(view.mesh.get_surface_count(), 2 if int(rows[i][3]) == 2 else 1, "one surface to a finish: the room's rubber and its plate")
		for surface in view.mesh.get_surface_count():
			var arrays := view.mesh.surface_get_arrays(surface)
			assert_gt((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 20)
			assert_eq((arrays[Mesh.ARRAY_BONES] as PackedInt32Array).size(), (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() * 4, "every point has its bones")
			assert_not_null(view.mesh.surface_get_material(surface))
		assert_gt(g.outline.size(), 10, "it knows its own section")
		assert_false(g.pose(), "gangway %d: two cars on straight track keep their places against one another" % i)
		assert_almost_eq(g.end().origin.distance_to(Vector3(g.gap, 0.0, 0.0)), 0.0, 0.002, "the next wall is `gap` on")
		assert_almost_eq(RideGangway.room(g.outline, g.end()), g.gap, 0.002)
	# the whole set somewhere else, turned and on a gradient: still nothing to pose
	var moved := Transform3D(Basis.from_euler(Vector3(0.0, 1.1, 0.04)), Vector3(-80.0, 3.0, 25.0))
	for i in 6:
		(stock[i] as Node3D).transform = moved * straight[i]
	for g: RideGangway in gangways:
		assert_false(g.pose(), "a set that has only moved on bends nothing")
	# into the tightest bend of the ring's track, where the two coaches bend the most
	var worst := 0.0
	var at := 0.0
	var m := 30.0
	while m < line.north.get_baked_length() - 30.0:
		var here := _stand(line, true, m)
		var bend := rad_to_deg(here[2].basis.x.angle_to(here[3].basis.x))
		if bend > worst:
			worst = bend
			at = m
		m += 1.0
	assert_gt(worst, 8.0)
	var bent := _stand(line, true, at)
	for i in 6:
		(stock[i] as Node3D).transform = bent[i]
	var posed := 0
	for i in gangways.size():
		var g := gangways[i]
		var want := _rel(rows[i], bent[i], bent[i + 1])
		var moved_now := g.pose()
		if want.basis.x.angle_to(Vector3.RIGHT) > deg_to_rad(1.0):
			assert_true(moved_now, "gangway %d is posed when its cars have turned against one another" % i)
		if not moved_now:
			continue
		posed += 1
		assert_false(g.pose(), "and not again while they keep that bend")
		assert_almost_eq(g.end().origin.distance_to(want.origin), 0.0, 1e-4, "B is the next car's wall")
		assert_almost_eq(g.end().basis.x.angle_to(want.basis.x), 0.0, 1e-3)
		assert_almost_eq(g.middle().origin.distance_to(want.origin * 0.5), 0.0, 1e-4, "M halfway")
		assert_almost_eq(g.middle().basis.x.angle_to(want.basis.x), g.middle().basis.x.angle_to(Vector3.RIGHT), 1e-3, "and turned half as far")
		assert_almost_eq(g.get_bone_pose_position(RideGangway.B).distance_to(want.origin), 0.0, 1e-4, "the skeleton has it")
		assert_almost_eq(g.get_bone_pose_position(RideGangway.M).distance_to(want.origin * 0.5), 0.0, 1e-4)
	assert_true(gangways[2].end().basis.x.angle_to(Vector3.RIGHT) > deg_to_rad(8.0), "the room's sleeve is bent with the coaches")
	assert_gt(posed, 2, "most of the set is in the bend")
	# the rails: the middle of the room between the coaches jumps and comes back
	var room := gangways[2]
	var rest := room.middle().origin
	room.ride(0.6, float(c.ride.full_mps))
	assert_gt(room.middle().origin.distance_to(rest), 0.005, "under way the middle moves over the rails")
	assert_almost_eq(room.get_bone_pose_position(RideGangway.M).distance_to(room.middle().origin), 0.0, 1e-6)
	assert_almost_eq(room.end().origin.distance_to(_rel(rows[2], bent[2], bent[3]).origin), 0.0, 1e-4, "the walls' ends do not")
	room.ride(0.6, 0.0)
	assert_almost_eq(room.middle().origin.distance_to(rest), 0.0, 1e-6, "and stands where it was when the train does")
