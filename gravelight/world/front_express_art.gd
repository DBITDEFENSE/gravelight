extends RefCounted
## T-588: the Express is a streamlined set (the owner: "make it look like this train ... improve the track to work
## with this type of design"): a power car at each end with a long prow, a luggage van and a galley car, and the two
## open-sided coaches the squad rides in, all on one section and in one livery, joined by bellows over the bogies
## they share (T-593: `gangways`, pleated sleeves that bend with the set: RideGangway). Every car is one mesh that
## carries its own textures (RideMesh); its skin is lofted over rings of the section (`Shape`). The line it runs on
## is a concrete deck on blade piers (`bridge`), batched by finish.
## The section, the finishes and the cars' lengths are data/gravelight/front_express.json "stock", "coach", "wagon"
## and "power"; what the service reads too (the floor's height, the cars' places on the train) is where it was.
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Track := preload("res://gravelight/world/front_train_art.gd")
const Ride := preload("res://gravelight/world/ride_mesh.gd")
const CrateFx := preload("res://gravelight/world/crate_fx.gd")


## The body's section: a ring of 4 points each side (the skirt's foot, the sill, the waist, the cantrail) and the
## roof's arc between the cantrails, from the -Z side over the crown to the +Z side. Heights are metres over the
## rail, widths metres from the middle. The bands between those points take their own finishes.
class Shape:
	var floor_y: float
	var skirt_y: float
	var skirt_z: float
	var sill_y: float
	var side_z: float
	var waist_y: float
	var cant_y: float
	var cant_z: float
	var crown_y: float
	var facets: int
	var body: String
	var band: String
	var roof: String
	var skirt: String
	var lining: String
	var trim: String
	var wood: String
	var seat: String
	var lit: String
	var dark: String
	var collar: Dictionary

	func _init(cfg: Dictionary) -> void:
		var s: Dictionary = cfg.stock
		floor_y = float(cfg.deck_m)
		skirt_y = float(s.skirt[0])
		skirt_z = float(s.skirt[1])
		sill_y = float(s.sill[0])
		side_z = float(s.sill[1])
		waist_y = floor_y + float(s.waist_m)
		cant_y = floor_y + float(s.cant[0])
		cant_z = float(s.cant[1])
		crown_y = float(s.crown_m)
		facets = int(s.roof_facets)
		body = str(s.body)
		band = str(s.band)
		roof = str(s.roof)
		skirt = str(s.skirt_finish)
		lining = str(s.lining)
		trim = str(s.trim)
		wood = str(s.wood)
		seat = str(s.seat)
		lit = str(s.lit)
		dark = str(s.dark)
		collar = s.collar

	## The ring at `x`. `w` scales its width below the waist and `top` above it, `up` (0..1) is how much of the
	## height above the waist is left, `chin` lifts the skirt's foot (all 1, 1, 1, 0 but in a power car's nose).
	func ring(x: float, w: float = 1.0, up: float = 1.0, top: float = 1.0, chin: float = 0.0) -> Array:
		var cant := waist_y + (cant_y - waist_y) * up
		var crown := waist_y + (crown_y - waist_y) * up
		var half: Array[Vector3] = [Vector3(x, skirt_y + chin, skirt_z * w), Vector3(x, sill_y + chin * 0.4, side_z * w),
			Vector3(x, waist_y, side_z * w), Vector3(x, cant, cant_z * top)]
		for j in range(1, facets):
			var a := PI * 0.5 * float(j) / float(facets)
			half.append(Vector3(x, cant + (crown - cant) * sin(a), cant_z * top * cos(a)))
		var out: Array = []
		for p: Vector3 in half:
			out.append(Vector3(p.x, p.y, -p.z))
		out.append(Vector3(x, crown, 0.0))
		for j in range(half.size() - 1, -1, -1):
			out.append(half[j])
		return out

	## The same ring a little inside the skin (a lining).
	func inner(x: float) -> Array:
		var out: Array = []
		for p: Vector3 in ring(x):
			out.append(Vector3(p.x, p.y - (0.05 if p.y > cant_y - 0.001 else 0.0), p.z * 0.965))   # literal-ok: an epsilon (at the cantrail or over it), not a tunable
		return out

	## The roof's first and last point in a ring (the two cantrails).
	func roof_span() -> Array[int]:
		return [3, 3 + facets * 2]

	## How many of the roof's facets a coach keeps each side of its hatch (its shoulders); the hatch is the rest.
	func shoulder() -> int:
		return facets - 2

	## A strip of the skin between ring points `lo` and `hi` (on the -Z side; mirrored to the +Z side too unless
	## `both` is off) over `rings`.
	func strip(k: Ride, rings: Array, lo: int, hi: int, key: String, both: bool = true, inside: bool = false) -> void:
		var near: Array = []
		var far: Array = []
		var n := (rings[0] as Array).size() - 1
		for r: Array in rings:
			near.append(r.slice(lo, hi + 1))
			far.append(r.slice(n - hi, n - lo + 1))
		k.loft(near, key, false, inside)
		if both:
			k.loft(far, key, false, inside)

	func skirts(k: Ride, rings: Array) -> void:
		strip(k, rings, 0, 1, skirt)

	func panels(k: Ride, rings: Array, key: String) -> void:
		strip(k, rings, 1, 2, key)

	func windows(k: Ride, rings: Array, key: String) -> void:
		strip(k, rings, 2, 3, key)

	func roofs(k: Ride, rings: Array, key: String) -> void:
		strip(k, rings, 3, 3 + facets * 2, key, false)

	## How far from the middle the skin is at height `y` between the waist and the cantrail (it leans in).
	func band_z(y: float) -> float:
		return lerpf(side_z, cant_z, clampf((y - waist_y) / (cant_y - waist_y), 0.0, 1.0))

	## The turn of a plate that lies on the band on `side` (+1: the +Z side).
	func lean(side: float) -> Basis:
		return Basis(Vector3.RIGHT, -side * atan2(side_z - cant_z, cant_y - waist_y))

	## A plate on the band: `size` is its length, height and thickness, `out` how far its middle stands off the skin.
	func plate(k: Ride, x: float, y: float, side: float, size: Vector3, key: String, out: float = 0.012) -> void:
		k.box(Vector3(x, y, side * (band_z(y) + out)), size, key, lean(side))

	## The chrome lines along a straight body from `a` to `b`: at the sill, the waist and the cantrail.
	func trims(k: Ride, a: float, b: float) -> void:
		for side: float in [-1.0, 1.0]:
			k.box(Vector3((a + b) * 0.5, sill_y + 0.04, side * (side_z + 0.008)), Vector3(b - a, 0.035, 0.02), trim)
			k.box(Vector3((a + b) * 0.5, waist_y - 0.03, side * (side_z + 0.008)), Vector3(b - a, 0.06, 0.02), trim)
			k.box(Vector3((a + b) * 0.5, cant_y - 0.03, side * (cant_z + 0.01)), Vector3(b - a, 0.04, 0.02), trim)

	## A car's closed end at `x`, facing `face` (+1/-1 along X): dark outside, lined inside.
	func end_wall(k: Ride, x: float, face: float) -> void:
		var pts: Array = ring(x).slice(1, 4 + facets * 2 + 2)
		pts.append(pts[0])   # (closed under the middle too, from one sill to the other)
		var mid := Vector3(x, (sill_y + crown_y) * 0.5, 0)
		k.fan(mid, pts, skirt, Vector3(face, 0, 0))
		k.fan(mid - Vector3(face * 0.02, 0, 0), pts, lining, Vector3(-face, 0, 0))

	## A bogie under `x`: its frame, two axles, four wheels (the skirts hide all but their feet).
	func bogie(k: Ride, x: float) -> void:
		k.box(Vector3(x, 0.5, 0), Vector3(2.5, 0.22, 1.9), skirt)
		for ax: float in [-0.9, 0.9]:
			k.tube(Vector3(x + ax, 0.42, -0.62), Vector3(x + ax, 0.42, 0.62), 0.07, "iron", 8)
			for side: float in [-1.0, 1.0]:
				k.tube(Vector3(x + ax, 0.42, side * 0.70), Vector3(x + ax, 0.42, side * 0.84), 0.42, "loco_black", 16)
				k.tube(Vector3(x + ax, 0.42, side * 0.84), Vector3(x + ax, 0.42, side * 0.90), 0.2, "steel", 10)

	## A louvred grille on the band: a black back, slats, a chrome frame.
	func grille(k: Ride, x: float, long: float, side: float) -> void:
		var y := (waist_y + cant_y) * 0.5 - 0.02
		plate(k, x, y, side, Vector3(long + 0.1, 0.98, 0.02), trim, 0.004)
		plate(k, x, y, side, Vector3(long, 0.88, 0.02), "loco_black", 0.012)
		for j in 7:
			var sy := waist_y + 0.2 + j * 0.115
			k.box(Vector3(x, sy, side * (band_z(sy) + 0.03)), Vector3(long - 0.04, 0.05, 0.05), skirt, Basis(Vector3.RIGHT, side * 0.5))


## The gaps between the cars' end walls on straight track: [a coach to the van or the galley, those to a power car].
static func gaps(cfg: Dictionary) -> Array[float]:
	var inner := float(cfg.wagon_offset_m) - float(cfg.wagon.half_m) - float(cfg.seat_spacing_m) * 0.5 - float(cfg.coach.out_m)
	var outer := float(cfg.engine_offset_m) + float(cfg.power.rear_m) - float(cfg.wagon_offset_m) - float(cfg.wagon.half_m)
	return [inner, outer]


## T-593: where the set's five gangways are, from the head to the tail, as numbers: [the wall's x in the car it
## hangs on (that wall faces its car's -X), the next car's wall's x, 1 when that wall faces its own car's +X (the
## tail's faces its -X: it is turned round), which kind of joint it is (0: a power car and the van or the galley,
## 1: one of those and a coach, 2: the two coaches), metres from wall to wall on straight track, where along the
## train the bogie under it is]. The cars are, in order: the head, the van, the first coach, the second, the
## galley, the tail. Pure.
static func gangway_rows(cfg: Dictionary) -> Array:
	var body: Dictionary = cfg.coach
	var half := float(cfg.wagon.half_m)
	var rear := float(cfg.power.rear_m)
	var between := gaps(cfg)
	var room := float(cfg.seat_spacing_m) - 2.0 * float(body.in_m)
	var outer := float(cfg.engine_offset_m) - float(cfg.engine_wheelbase_m) * 0.5
	var inner := float(cfg.wagon_offset_m) - float(cfg.wagon_wheelbase_m) * 0.5
	return [
		[rear, half, 1.0, 0.0, between[1], outer],
		[-half, float(body.out_m), 1.0, 1.0, between[0], inner],
		[-float(body.in_m), float(body.in_m), 1.0, 2.0, room, 0.0],
		[-float(body.out_m), half, 1.0, 1.0, between[0], -inner],
		[-half, rear, -1.0, 0.0, between[1], -outer]]


## T-593: what a gangway between two closed ends is made of (RideGangway.hang's `parts`): the body's own section a
## little inside the skin, so the set reads as one body and bends as one. "skin": [width, height above the waist]
## as shares of the body's, in a fold and at a crest.
static func collar_body(s: Shape) -> Array:
	var sections: Array = []
	for row: Array in s.collar.skin:
		sections.append(PackedVector3Array(s.ring(0.0, float(row[0]), float(row[1]), float(row[0]))))
	return [{"crest": sections[1], "fold": sections[0], "finish": str(s.collar.finish)}]


## T-593: what the gangway between the two coaches is made of. They are one room, and each coach's roof is open
## over its inner end but for its shoulders (the hatch the boarders drop in by: `coach`), so this one is the same
## sleeve with the same hatch: a side from the skirt over the cantrail to the hatch's edge, the other, and between
## them a steel plate to walk on, just under the coaches' floor ("plate": under_m below it, thick_m thick, inset_m
## inside the sleeve's folds).
static func collar_room(s: Shape) -> Array:
	var whole: Dictionary = collar_body(s)[0]
	var crest: PackedVector3Array = whole.crest
	var fold: PackedVector3Array = whole.fold
	var upto := s.roof_span()[0] + s.shoulder()
	var last := crest.size() - 1
	var parts: Array = []
	for run: Array in [[0, upto], [last - upto, last]]:
		parts.append({"crest": crest.slice(int(run[0]), int(run[1]) + 1), "fold": fold.slice(int(run[0]), int(run[1]) + 1), "finish": whole.finish})
	var plate: Dictionary = s.collar.plate
	var pw := s.side_z * float((s.collar.skin as Array)[0][0]) - float(plate.inset_m)
	var y1 := s.floor_y - float(plate.under_m)
	var y0 := y1 - float(plate.thick_m)
	var slab := PackedVector3Array([Vector3(0.0, y1, -pw), Vector3(0.0, y1, pw), Vector3(0.0, y0, pw), Vector3(0.0, y0, -pw), Vector3(0.0, y1, -pw)])
	parts.append({"crest": slab, "fold": slab, "finish": str(plate.finish)})
	return parts


## T-593 (the owner's brief: "Connecting carriages / Articulated moving gangways"): the set's gangways, each hung
## on the car nearer the head and reaching the next car's end wall (RideGangway: a pleated sleeve that bends with
## the two cars and is knocked by the bogie under it). `stock`: the set's six vehicles from the head to the tail
## (see `gangway_rows`).
static func gangways(cfg: Dictionary, stock: Array) -> Array[RideGangway]:
	var s := Shape.new(cfg)
	var turn := Basis(Vector3.UP, PI)
	var joint := float(((cfg.get("feel", {}) as Dictionary).get("rattle", {}) as Dictionary).get("joint_m", 12.5))
	var out: Array[RideGangway] = []
	var rows := gangway_rows(cfg)
	for i in rows.size():
		var row: Array = rows[i]
		var wall := Transform3D(turn, Vector3(float(row[0]), 0.0, 0.0))
		var next_wall := Transform3D(turn if float(row[2]) > 0.0 else Basis.IDENTITY, Vector3(float(row[1]), 0.0, 0.0))
		out.append(RideGangway.hang(stock[i], wall, stock[i + 1], next_wall, collar_room(s) if int(row[3]) == 2 else collar_body(s),
			s.collar, float(row[4]), float(row[5]), joint, float(cfg.bridge_draw_m)))
	return out


## T-594: how far each of the set's six vehicles' bodies runs along its own X, from the head to the tail (the
## order of `gangway_rows`): [from, to, the flat stretches of its flank as [from, to] pairs]. A power car's nose is
## not flat, and a coach's flank is broken by its doorway. Pure.
static func spans(cfg: Dictionary) -> Array:
	var body: Dictionary = cfg.coach
	var half := float(cfg.wagon.half_m)
	var door := float(body.door_half_m) + 0.07   # (the doorway and its posts)
	var engine := [float(cfg.power.rear_m), float(cfg.power.tip_m), [[float(cfg.power.rear_m), float(cfg.power.nose_m)]]]
	var middle := [-half, half, [[-half, half]]]
	return [engine, middle,
		[-float(body.in_m), float(body.out_m), [[-float(body.in_m), -door], [door, float(body.out_m)]]],
		[-float(body.out_m), float(body.in_m), [[-float(body.out_m), -door], [door, float(body.in_m)]]],
		middle, engine]


## T-594: a soot mark for a car's flank, hidden until a blast puts it somewhere (Service._mark): a pale ring of
## burnt paint on a plate and, over its middle, the black of the soot itself ("Core"), both soft stains
## (CrateFx.soot_mat). The ring is what shows on a dark panel in the shade, the black on a lit one. `seed_v`: which
## stain; `c`: "rock" "soot" (ash, ash_share, core, core_share); drawn out to `far` metres.
static func soot(seed_v: float, c: Dictionary, far: float) -> MeshInstance3D:
	var plate := QuadMesh.new()
	plate.size = Vector2.ONE
	var mark := MeshInstance3D.new()
	mark.name = "Soot"
	mark.mesh = plate
	mark.material_override = CrateFx.soot_mat(float(c.ash_share), seed_v, Color(str(c.ash)))
	mark.visible = false
	var core := MeshInstance3D.new()
	core.name = "Core"
	core.mesh = plate
	core.material_override = CrateFx.soot_mat(float(c.core_share), seed_v + 3.1)
	core.scale = Vector3(float(c.core[0]), float(c.core[1]), 1.0)
	core.position = Vector3(0.0, 0.0, 0.004)   # (the plate faces +Z: a hair further out than the ring)
	core.sorting_offset = 0.05                  # and drawn after it
	mark.add_child(core)
	for stain: MeshInstance3D in [mark, core]:
		stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stain.visibility_range_end = far
	return mark


## T-594: the dust a blast shakes out of coach `i`'s ceiling: a puff along the roof's middle that falls through
## the coach and rides with it (CrateFx.puff, in the coach's own frame); off until Service.blast starts it.
static func dust(car: Node3D, i: int, cfg: Dictionary) -> CPUParticles3D:
	var s := Shape.new(cfg)
	var c: Dictionary = cfg.rock.dust
	var body: Dictionary = cfg.coach
	var inner := -1.0 if i == 0 else 1.0
	var long := (float(body.in_m) + float(body.out_m)) * 0.5
	var p: CPUParticles3D = CrateFx.puff(Color(str(c.color)), int(c.amount), Vector3(long - 0.5, 0.03, s.cant_z - 0.4), 0.15)
	p.name = "RoofDust"
	p.local_coords = true
	p.scale_amount_min = float(c.size[0])
	p.scale_amount_max = float(c.size[1])
	p.lifetime = float(c.fall_s)
	p.direction = Vector3.DOWN
	p.spread = 25.0
	p.gravity = Vector3(0.0, -float(c.gravity), 0.0)
	p.position = Vector3(inner * (float(body.in_m) - float(body.out_m)) * 0.5, s.crown_y - 0.22, 0.0)
	car.add_child(p)
	return p


## T-594: the rack over coach `i`'s bench: the galley's bottles and glasses (ShatterSet: a shot breaks one, a
## blast breaks what it reaches, and broken stays broken for the match). Its board and rail are in the coach's
## mesh (`coach`); the numbers are "rock" "rack".
static func rack(car: Node3D, i: int, cfg: Dictionary) -> ShatterSet:
	var spec: Dictionary = cfg.rock.rack
	var inner := -1.0 if i == 0 else 1.0
	var x := -inner * float(cfg.coach.out_m) + inner * float(spec.in_m)
	var glass := ShatterSet.new()
	glass.name = "Rack"
	var items: Array = []
	for row: Array in spec.items:   # [metres across, kind, height scale]
		items.append([Vector3(x, float(cfg.deck_m) + float(spec.up_m), float(row[0])), str(row[1]), float(row[2])])
	glass.items = items
	car.add_child(glass)
	return glass


## The raised line under `path` from `from` metres along it to its end: a concrete deck (a slab with a kerb each
## side on a girder), the rails on their plinths, a blade pier with a head and two haunches every pier_spacing_m, a
## small lamp on the kerb over every pier. `clear`: ground no pier stands on ([x0, z0, x1, z1], world). `foot`: the
## height a pier at a place stands on (Callable(Vector3) -> float; the Inn's yard level without one). `dip`:
## [metres from `from`, how far down]: the first stretch of a branch lies a hair under the line it leaves (T-568).
## `to`: where along `path` it ends (T-584: the branch and the ring are two decks on one curve, so the branch's
## piers stand where they always have). T-588: it was a timber trestle with sleepers.
static func bridge(parent: Node3D, path: Curve3D, cfg: Dictionary, from := 0.0, label := "Viaduct", clear: Array = [], foot := Callable(), dip: Array = [], to := -1.0) -> Node3D:
	var deck := StaticBody3D.new()
	deck.name = label
	parent.add_child(deck)
	var b := Batch.new()
	var d: Dictionary = cfg.deck
	var length := (path.get_baked_length() if to < 0.0 else to) - from
	var n := ceili(length / float(cfg.span_m))
	var width := float(cfg.track_span_m)
	var girder := float(d.girder_m)       # how deep the girder is under the slab
	var under := 0.42 + girder             # the girder's foot, under the rail
	for i in n:
		var sink := Vector3.UP * (float(dip[1]) if not dip.is_empty() and length * i / n < float(dip[0]) else 0.0)
		var a := path.sample_baked(from + length * i / n) - sink
		var c := path.sample_baked(from + length * (i+1) / n) - sink
		var middle := Track.pose(path, from + length*(i+0.5)/n)
		var z := middle.basis.z
		b.span(a-Vector3.UP*0.31, c-Vector3.UP*0.31, 0.22, width, str(d.finish))
		b.span(a-Vector3.UP*(0.42+girder*0.5), c-Vector3.UP*(0.42+girder*0.5), girder, float(d.girder_wide_m), str(d.finish))
		b.span(a-Vector3.UP*(under+0.025), c-Vector3.UP*(under+0.025), 0.05, float(d.girder_wide_m)+0.12, str(d.dark))
		for sign_z: float in [-1.0,1.0]:
			var rail := z * sign_z * float(cfg.rail_gauge_m) * 0.5
			b.span(a+rail-Vector3.UP*0.06, c+rail-Vector3.UP*0.06, 0.12, 0.075, "steel")
			b.span(a+rail-Vector3.UP*0.16, c+rail-Vector3.UP*0.16, 0.09, 0.34, str(d.dark))
			var kerb := z * sign_z * (width*0.5-0.08)
			b.span(a+kerb-Vector3.UP*0.1, c+kerb-Vector3.UP*0.1, 0.22, 0.16, str(d.finish))
		Track._collision(deck,middle.translated(Vector3.DOWN*(0.2+(under-0.2)*0.5)),Vector3(a.distance_to(c)+0.1,under-0.2,width))
	var piers := ceili(length / float(cfg.pier_spacing_m))
	for i in range(1 if from > 0.0 else 0, piers+1):   # a branch's first pier would stand in the main line's
		var pose := Track.pose(path, from + length*i/piers)
		var at := pose.origin
		var skip := false
		for r: Array in clear:
			if at.x >= float(r[0]) and at.x <= float(r[2]) and at.z >= float(r[1]) and at.z <= float(r[3]):
				skip = true
		if skip:
			continue
		var out := Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized()
		var on := out.cross(Vector3.UP).normalized() * -1.0
		var turn := Basis(on, Vector3.UP, out)
		var low := float(foot.call(at)) if foot.is_valid() else -0.4
		var head := at.y - under               # the girder sits on the pier's head here
		var blade := Vector2(float(d.pier[0]), float(d.pier[1]))   # along the line, across it
		for side: float in [-1.0,1.0]:
			var lamp := at + pose.basis.z*side*(width*0.5-0.08)
			b.box(lamp+Vector3.UP*0.08, Vector3(0.05,0.14,0.05), "iron", pose.basis)
			b.box(lamp+Vector3.UP*0.17, Vector3(0.09,0.07,0.09), str(d.lamp), pose.basis)
		if head - low < 0.9:   # (the ground comes up to the girder here: the deck lies on it)
			continue
		b.box(Vector3(at.x, head-0.215, at.z), Vector3(blade.x+0.25, 0.4, float(d.head_wide_m)), str(d.pier_finish), turn)
		b.box(Vector3(at.x, (low+head-0.4)*0.5, at.z), Vector3(blade.x, head-0.4-low, blade.y), str(d.pier_finish), turn)
		b.box(Vector3(at.x, low+0.23, at.z), Vector3(blade.x+0.55, 0.4, blade.y+0.6), str(d.dark), turn)
		for side: float in [-1.0,1.0]:
			var knee := Vector3(at.x, head-1.5, at.z) + out*side*(blade.y*0.5-0.05)
			if knee.y > low + 0.4:
				b.span(knee, Vector3(at.x, head-0.38, at.z) + out*side*(float(d.head_wide_m)*0.5-0.08), 0.5, blade.x*0.62, str(d.pier_finish))
		Track._collision(deck,Transform3D(turn,Vector3(at.x,(low+head)*0.5,at.z)),Vector3(blade.x,head-low,blade.y+0.1))
	b.emit(deck,float(cfg.bridge_draw_m))
	return deck


## T-590 (the owner's brief: "Passing electrical poles / Rapid moving shadows"): where the line's masts stand on
## `path` between `from` and `to` (-1: its end): one at every pier, as `bridge` spaces them. None on ground `clear`
## keeps free of piers or the masts' own `clear` keeps free of masts ([x0, z0, x1, z1], world), none within the
## masts' keep_m of a point of `quiet` (the stops' middles), and none whose post would stand nearer a track of
## `tracks` than it stands to its own (a junction's other road). Each is the track's own pose there. Pure.
static func mast_marks(path: Curve3D, cfg: Dictionary, from := 0.0, to := -1.0, clear: Array = [], quiet: Array = [], tracks: Array = []) -> Array[Transform3D]:
	var marks: Array[Transform3D] = []
	var m: Dictionary = cfg.masts
	var length := (path.get_baked_length() if to < 0.0 else to) - from
	var piers := ceili(length / float(cfg.pier_spacing_m))
	var keep := float(m.keep_m)
	var out_m := float(m.out_m)
	var boxes: Array = clear.duplicate()
	boxes.append_array(m.get("clear", []))
	for i in range(1 if from > 0.0 else 0, piers + 1):
		var pose := Track.pose(path, from + length * i / piers)
		var at := pose.origin
		var skip := false
		for r: Array in boxes:
			if at.x >= float(r[0]) and at.x <= float(r[2]) and at.z >= float(r[1]) and at.z <= float(r[3]):
				skip = true
		for stop: Vector3 in quiet:
			if Vector2(at.x - stop.x, at.z - stop.z).length() < keep:
				skip = true
		var foot := mast_foot(pose, m)
		for other: Curve3D in tracks:
			var near := other.get_closest_point(foot)
			if absf(near.y - at.y) < float(m.tall_m) + 4.0 and Vector2(near.x - foot.x, near.z - foot.z).length() < out_m - 0.15:
				skip = true
		if not skip:
			marks.append(pose)
	return marks


## Where the post of the mast at `pose` (a mark of `mast_marks`) stands, at the rails' height. Pure.
static func mast_foot(pose: Transform3D, m: Dictionary) -> Vector3:
	return pose.origin + Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized() * float(m.side) * float(m.out_m)


## T-590: the masts along a stretch of the line (`mast_marks`): at every pier a concrete post on a bracket off the
## girder, outside the kerb on the masts' own side, with a steel arm that reaches in over the near rail above the
## boosters. Two feeders hang from the arm on insulators and two more wires run on its outer end, from mast to
## mast. Something near for the open coaches to pass, and the posts and arms throw their shadows across the train.
## Nothing collides with them.
static func masts(parent: Node3D, path: Curve3D, cfg: Dictionary, from := 0.0, to := -1.0, clear: Array = [], quiet: Array = [], tracks: Array = [], label := "Masts") -> Node3D:
	var holder := Node3D.new()
	holder.name = label
	parent.add_child(holder)
	var m: Dictionary = cfg.masts
	var posts := Batch.new()   # what throws a shadow
	var fine := Batch.new()    # the wires, the insulators, the lamps: too thin to
	var out_m := float(m.out_m)
	var post := float(m.post_m)
	var tall := float(m.tall_m)
	var arm := float(m.arm_m)
	var reach := float(m.arm_in_m)
	var stub := float(m.arm_out_m)
	var gap := float(cfg.pier_spacing_m) * 1.6
	var last: Array[Vector3] = []
	var feet := PackedVector3Array()
	var marks := mast_marks(path, cfg, from, to, clear, quiet, tracks)
	for i in marks.size():
		var pose := marks[i]
		var rail := pose.origin
		var out := Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized() * float(m.side)
		var on := out.cross(Vector3.UP).normalized() * -1.0
		var turn := Basis(on, Vector3.UP, on.cross(Vector3.UP))
		var foot := rail + out * out_m
		feet.append(foot)
		posts.box(rail + out * (out_m * 0.5 + 0.4) + Vector3.DOWN * 0.62, Vector3(0.5, 0.36, out_m - 0.3), str(m.finish), turn)
		posts.box(foot + Vector3.UP * (tall - 0.8) * 0.5, Vector3(post, tall + 0.8, post), str(m.finish), turn)
		posts.box(foot + Vector3.UP * (tall + 0.03), Vector3(post + 0.08, 0.06, post + 0.08), str(m.steel), turn)
		posts.span(rail + out * (out_m - reach) + Vector3.UP * arm, rail + out * (out_m + stub) + Vector3.UP * arm, 0.12, 0.1, str(m.steel))
		posts.span(foot + Vector3.UP * (arm - 0.95), rail + out * (out_m - reach * 0.8) + Vector3.UP * (arm - 0.06), 0.07, 0.07, str(m.steel))
		if i % int(m.lamp_every) == 0:
			fine.box(foot - out * (post * 0.5 + 0.07) + Vector3.UP * (arm - 0.55), Vector3(0.12, 0.2, 0.12), str(m.lamp), turn)
			fine.box(foot - out * (post * 0.5 + 0.07) + Vector3.UP * (arm - 0.42), Vector3(0.2, 0.05, 0.2), str(m.steel), turn)
		# where this mast holds its wires: the feeders under the arm, then the pair on its outer end
		var holds: Array[Vector3] = []
		for hang: float in m.feeders_in_m:
			holds.append(rail + out * (out_m - reach + hang) + Vector3.UP * (arm - 0.36))
			fine.box(holds[holds.size() - 1] + Vector3.UP * 0.16, Vector3(0.1, 0.28, 0.1), str(m.pot), turn)
		for k in int(m.wires):
			holds.append(rail + out * (out_m + stub - 0.05) + Vector3.UP * (arm + 0.1 - 0.3 * k))
			fine.box(holds[holds.size() - 1] + Vector3.DOWN * 0.05, Vector3(0.07, 0.12, 0.07), str(m.pot), turn)
		# they run on from the last mast when it stands at the next pier back (a stop or a road breaks the run)
		if not last.is_empty() and last[0].distance_to(holds[0]) < gap:
			for k in holds.size():
				fine.span(last[k], holds[k], 0.025, 0.025, str(m.steel))
		last = holds
	posts.emit(holder, float(cfg.bridge_draw_m))
	for view: Node in holder.get_children():
		(view as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	fine.emit(holder, float(m.fine_draw_m))
	holder.set_meta("masts", marks.size())
	holder.set_meta("feet", feet)   # (T-591: RideSound plays each one's passing where it stands)
	return holder


## T-592 (the owner's brief: "Passing tunnels / Dynamic exposure and lighting"): where the snow gallery stands on
## the deck that `bridge` lays on `path` from `from` (to `to`, -1: the curve's end): [metres along the curve of its
## first frame, of its last, how many bays], from the pier nearest gallery.from_m metres along that deck to the pier
## nearest gallery.to_m, an even number of bays (so a post stands in both portals). Empty without a "gallery". Pure.
static func gallery_span(path: Curve3D, cfg: Dictionary, from := 0.0, to := -1.0) -> Array[float]:
	var out: Array[float] = []
	if not cfg.has("gallery"):
		return out
	var g: Dictionary = cfg.gallery
	var length := (path.get_baked_length() if to < 0.0 else to) - from
	var piers := ceili(length / float(cfg.pier_spacing_m))
	var bay := length / float(piers)
	var first := clampi(roundi(float(g.from_m) / bay), 0, piers - 2)
	var last := clampi(roundi(float(g.to_m) / bay), first + 2, piers)
	if (last - first) % 2 == 1:
		last -= 1
	out = [from + bay * first, from + bay * last, float(last - first)]
	return out


## T-592: the gallery's lines across the track, one every gallery.per_bay-th of a bay from its first frame to its
## last (`gallery_span`), each the track's own pose there. A post stands on every gallery.post_every-th (and in
## both portals), a lamp hangs on every gallery.lamp_every-th from half that in. Pure.
static func gallery_marks(path: Curve3D, cfg: Dictionary, from := 0.0, to := -1.0) -> Array[Transform3D]:
	var marks: Array[Transform3D] = []
	var span := gallery_span(path, cfg, from, to)
	if span.is_empty():
		return marks
	var n := int(span[2]) * maxi(1, int(cfg.gallery.get("per_bay", 3)))
	for i in n + 1:
		marks.append(Track.pose(path, lerpf(span[0], span[1], float(i) / float(n))))
	return marks


## Which side of the track the gallery's wall is on at `pose` (a unit vector, level): the masts' side, which is the
## hillside's all along it.
static func gallery_wall(pose: Transform3D, cfg: Dictionary) -> Vector3:
	return Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized() * float((cfg.get("masts", {}) as Dictionary).get("side", 1.0))


## T-592: the snow gallery (an avalanche shed) where the ring runs along the hillside above the coast road: a
## concrete wall on the hill's side from under the ground to the roof, posts on the valley's side with a parapet
## between them, a roof slab on beams with the snow lying on it and a bank of slid snow from its edge down into the
## hillside, a walkway each side of the deck on cross girders at the piers, the feeders hung under the roof (no
## mast stands inside), and lamps on the wall that light the coaches as they pass. The wall and the roof collide
## (a shot stops at them, and no snow falls round a camera under the roof: VfxAtmosphere); the posts, the parapet
## and the walkways do not. The day cycle does not take it for a room (its meta "open_air"): what darkens it for a
## rider is his own eye (RideLight). `foot`: the ground's height at a place (Callable(Vector3) -> float).
## Its metas: "marks" (`gallery_marks`), "posts" (where each post stands, at the rails' height: RideSound plays
## each one's passing as a mast's), "lamps" (how many are lit).
static func gallery(parent: Node3D, path: Curve3D, cfg: Dictionary, from := 0.0, to := -1.0, foot := Callable()) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Gallery"
	body.set_meta(&"open_air", true)   # (a roof, but no room: DayCycle keeps the day's air under it)
	parent.add_child(body)
	var g: Dictionary = cfg.gallery
	var heavy := Batch.new()   # what throws a shadow
	var fine := Batch.new()    # the wires, the lamps, the cable run
	var marks := gallery_marks(path, cfg, from, to)
	var per_bay := maxi(1, int(g.get("per_bay", 3)))
	var post_every := maxi(1, int(g.get("post_every", 2)))
	var lamp_every := maxi(1, int(g.get("lamp_every", 4)))
	var inner := float(g.in_m)                    # the wall's and the posts' inner faces from the track's middle
	var wall := float(g.wall_m)
	var clear := float(g.clear_m)                 # the roof slab's underside over the rails
	var roof := float(g.roof_m)
	var post := Vector2(float(g.post[0]), float(g.post[1]))   # along the line, across it
	var beam := Vector2(float(g.beam[0]), float(g.beam[1]))   # wide, deep
	var eave := float(g.eave_m)
	var deck_half := float(cfg.track_span_m) * 0.5 - 0.1
	var valley := inner + post.y + eave           # the roof's edge on the valley's side
	var hill := inner + wall + 0.3                # and on the hill's
	var roof_mid := (hill - valley) * 0.5
	var roof_wide := hill + valley
	var bank_out := float(g.bank[0])
	var bank_thick := float(g.bank[1])
	var finish := str(g.finish)
	var dark := str(g.dark)
	var steel := str(g.steel)
	var lamp: Dictionary = g.lamp
	var posts := PackedVector3Array()
	var lamps := 0
	var m: Dictionary = cfg.get("masts", {})
	for i in marks.size():
		var pose := marks[i]
		var at := pose.origin
		var out := gallery_wall(pose, cfg)
		var on := out.cross(Vector3.UP).normalized() * -1.0
		var turn := Basis(on, Vector3.UP, on.cross(Vector3.UP))
		var end := i == 0 or i == marks.size() - 1
		if i < marks.size() - 1:
			var next := marks[i + 1]
			var b := next.origin
			var out_b := gallery_wall(next, cfg)
			# the wall, down into the hillside
			var low := minf(at.y, b.y) - float(g.wall_foot_m)
			if foot.is_valid():
				low = minf(low, minf(float(foot.call(at + out * (inner + wall))), float(foot.call(b + out_b * (inner + wall)))) - 0.3)
			var top := clear + roof
			var wa := at + out * (inner + wall * 0.5)
			var wb := b + out_b * (inner + wall * 0.5)
			var mid_y := ((at.y + b.y) * 0.5 + top + low) * 0.5
			var tall := (at.y + b.y) * 0.5 + top - low
			heavy.span(Vector3(wa.x, mid_y - (b.y - at.y) * 0.5, wa.z), Vector3(wb.x, mid_y + (b.y - at.y) * 0.5, wb.z), tall, wall, finish)
			_gallery_solid(body, Vector3(wa.x, mid_y - (b.y - at.y) * 0.5, wa.z), Vector3(wb.x, mid_y + (b.y - at.y) * 0.5, wb.z), tall, wall)
			heavy.span(at + out * (inner + 0.01) + Vector3.UP * 0.55, b + out_b * (inner + 0.01) + Vector3.UP * 0.55, 1.3, 0.06, dark)
			fine.span(at + out * (inner - 0.11) + Vector3.UP * 3.2, b + out_b * (inner - 0.11) + Vector3.UP * 3.2, 0.1, 0.2, steel)
			# the roof with the snow on it, and the beam along its valley edge
			var ra := at + out * roof_mid + Vector3.UP * (clear + roof * 0.5)
			var rb := b + out_b * roof_mid + Vector3.UP * (clear + roof * 0.5)
			_gallery_solid(body, ra, rb, roof, roof_wide)
			# (in a bend the slabs are straight: each reaches on at its ends by what the bend opens at the roof's outer edge)
			var run := (rb - ra).normalized()
			ra -= run * roof_wide * 0.5 * tan(_gallery_bend(marks, i) * 0.5)
			rb += run * roof_wide * 0.5 * tan(_gallery_bend(marks, i + 1) * 0.5)
			heavy.span(ra, rb, roof, roof_wide, finish)
			heavy.span(ra + Vector3.UP * (roof + float(g.snow_m)) * 0.5, rb + Vector3.UP * (roof + float(g.snow_m)) * 0.5, float(g.snow_m), roof_wide - 0.3, str(g.snow))
			heavy.span(at - out * (inner + post.y * 0.5) + Vector3.UP * (clear - 0.3), b - out_b * (inner + post.y * 0.5) + Vector3.UP * (clear - 0.3), 0.6, post.y, finish)
			# the snow that has slid down against it: from the roof's edge into the hillside
			var ta := at + out * hill + Vector3.UP * (clear + roof)
			var tb := b + out_b * hill + Vector3.UP * (clear + roof)
			var fa := at + out * bank_out
			var fb := b + out_b * bank_out
			var along := ((ta + fa) - (tb + fb)).normalized() * -1.0
			var down := ((fa + fb) - (ta + tb)).normalized()
			down = (down - along * down.dot(along)).normalized()
			var slope := (ta + tb).distance_to(fa + fb) * 0.5
			var over := down.cross(along)            # off the bank's face, up and out
			if over.y < 0.0:
				over = -over
			heavy.box((ta + tb + fa + fb) * 0.25 + over * (float(g.snow_m) - bank_thick * 0.5), Vector3((ta + fa).distance_to(tb + fb) * 0.5 + 0.15, bank_thick, slope),
				str(g.snow), Basis(along, down.cross(along), down))
			# the walkways each side of the deck, the valley's on its edge beam under the parapet
			var walk_v := (deck_half + inner + post.y) * 0.5
			heavy.span(at - out * walk_v - Vector3.UP * 0.225, b - out_b * walk_v - Vector3.UP * 0.225, 0.25, inner + post.y - deck_half, finish)
			heavy.span(at + out * (deck_half + inner) * 0.5 - Vector3.UP * 0.225, b + out_b * (deck_half + inner) * 0.5 - Vector3.UP * 0.225, 0.25, inner - deck_half, finish)
			heavy.span(at - out * (inner + post.y * 0.5) - Vector3.UP * 0.65, b - out_b * (inner + post.y * 0.5) - Vector3.UP * 0.65, 0.6, post.y, dark)
			var rail_y := float(g.parapet_m) * 0.5 - 0.1
			heavy.span(at - out * (inner + post.y - 0.1) + Vector3.UP * rail_y, b - out_b * (inner + post.y - 0.1) + Vector3.UP * rail_y, float(g.parapet_m), 0.2, finish)
			# the feeders, hung under the roof where the masts' arms hold them outside
			if not m.is_empty():
				for hang: float in m.feeders_in_m:
					var reach := float(m.out_m) - float(m.arm_in_m) + hang
					fine.span(at + out * reach + Vector3.UP * (float(m.arm_m) - 0.36), b + out_b * reach + Vector3.UP * (float(m.arm_m) - 0.36), 0.025, 0.025, str(m.steel))
		if i % post_every == 0 or end:
			# a frame: the post on the valley's side, the beam across under the roof, the rib on the wall
			var wide := 1.35 if end else 1.0
			posts.append(at - out * (inner + post.y * 0.5))
			heavy.box(at - out * (inner + post.y * wide * 0.5) + Vector3.UP * (clear - 0.1) * 0.5, Vector3(post.x * wide, clear + 0.1, post.y * wide), finish, turn)
			heavy.span(at - out * (inner + post.y) + Vector3.UP * (clear - beam.y * wide * 0.5), at + out * (inner + wall) + Vector3.UP * (clear - beam.y * wide * 0.5),
				beam.y * wide, beam.x * wide * (1.6 if end else 1.0), finish)
			heavy.span(at - out * (inner + 0.05) + Vector3.UP * (clear - beam.y - 0.75), at - out * (inner - 0.7) + Vector3.UP * (clear - beam.y * 0.5), 0.3, beam.x, finish)
			heavy.box(at + out * (inner - 0.06) + Vector3.UP * (clear - 0.1) * 0.5, Vector3(0.9 if end else 0.5, clear + 0.1, 0.12), finish, turn)
			if not m.is_empty():
				for hang: float in m.feeders_in_m:
					fine.box(at + out * (float(m.out_m) - float(m.arm_in_m) + hang) + Vector3.UP * (float(m.arm_m) - 0.36 + (clear - beam.y - float(m.arm_m) + 0.36) * 0.5),
						Vector3(0.06, clear - beam.y - float(m.arm_m) + 0.36, 0.06), str(m.pot), turn)
		if i % per_bay == 0:
			# the cross girder on the pier's head that carries the walkways and the posts' edge beam
			heavy.span(at - out * (inner + post.y) - Vector3.UP * 0.8, at + out * (inner + wall) - Vector3.UP * 0.8, 0.9, 0.55, dark)
		if i % lamp_every == lamp_every / 2 and not end:
			var up := Vector3.UP * float(lamp.up_m)
			fine.box(at + out * (inner - 0.09) + up + Vector3.UP * 0.2, Vector3(0.22, 0.05, 0.2), steel, turn)
			fine.box(at + out * (inner - 0.12) + up, Vector3(0.16, 0.3, 0.16), str(lamp.glow), turn)
			var glow := OmniLight3D.new()
			glow.name = "GalleryLamp%d" % lamps
			glow.position = at + out * (inner - 0.7) + up - Vector3.UP * 0.1
			glow.light_color = Color(str(lamp.color))
			glow.light_energy = float(lamp.energy)
			glow.omni_range = float(lamp.range_m)
			glow.omni_attenuation = 1.2
			glow.shadow_enabled = false
			glow.distance_fade_enabled = true
			glow.distance_fade_begin = float(lamp.fade_begin_m)
			glow.distance_fade_length = float(lamp.fade_length_m)
			body.add_child(glow)
			lamps += 1
	heavy.emit(body, float(cfg.bridge_draw_m))
	for view: Node in body.get_children():
		if view is GeometryInstance3D:
			(view as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	fine.emit(body, float(g.fine_draw_m))
	body.set_meta("marks", marks)
	body.set_meta("posts", posts)
	body.set_meta("lamps", lamps)
	return body


## How far the gallery's line turns at its mark `i` (radians, level): nothing at either end.
static func _gallery_bend(marks: Array[Transform3D], i: int) -> float:
	if i <= 0 or i >= marks.size() - 1:
		return 0.0
	var a := marks[i].origin - marks[i - 1].origin
	var b := marks[i + 1].origin - marks[i].origin
	return absf(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z)))


## One box of the gallery that stops a shot and counts as a roof: as Batch.span lays its picture.
static func _gallery_solid(body: StaticBody3D, a: Vector3, b: Vector3, height: float, depth: float) -> void:
	var x := (b - a).normalized()
	var z := x.cross(Vector3.UP).normalized()
	Track._collision(body, Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5), Vector3(a.distance_to(b) + 0.05, height, depth))


## T-590 (the owner's brief: "Directional wind and debris"): the snow that streams in at one open side of a coach
## under way (`side`: 1 its +Z side, -1 the other). Short soft streaks in the coach's own frame, each laid along
## the coach, which is the way they fly (`streak`); each comes and goes softly and none is drawn near the lens.
## The service sets how many and how fast by its speed (Train._blow); nothing at a stand.
static func drift(car: Node3D, cfg: Dictionary, side: float) -> GPUParticles3D:
	var spec: Dictionary = cfg.feel.drift
	var p := GPUParticles3D.new()
	p.name = "Drift%s" % ("Right" if side > 0.0 else "Left")
	var k := 1.0
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root.has_node("Effects"):
		k = clampf(float(tree.root.get_node("Effects").call("quality").get("near_snow", 1.0)), 0.3, 1.0)
	p.amount = maxi(8, int(float(spec.amount) * k * Snowfall.density_scale))
	p.lifetime = float(spec.life_s)
	p.local_coords = true
	p.emitting = false
	p.amount_ratio = 0.0
	var half := Vector3(float(spec.box[0]), float(spec.box[1]), float(spec.box[2])) * 0.5
	p.position = Vector3(0.0, float(cfg.deck_m) + float(spec.up_m), side * float(spec.side_m))
	p.visibility_aabb = AABB(-half - Vector3(12, 2, 2), half * 2.0 + Vector3(24, 4, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = half
	pm.direction = Vector3(-1, 0, 0)
	pm.spread = float(spec.spread_deg)
	pm.gravity = Vector3(0, -0.5, 0)
	pm.scale_min = 0.7
	pm.scale_max = 1.15
	var life := Gradient.new()
	life.offsets = PackedFloat32Array([0.0, 0.15, 0.7, 1.0])
	life.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = life
	pm.color_ramp = ramp
	p.process_material = pm
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	look.vertex_color_use_as_albedo = true   # (the particle's ramp)
	look.albedo_color = Color(str(spec.color))
	look.albedo_texture = Snowfall.flake_texture()
	look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA   # nothing in the rider's face
	look.distance_fade_min_distance = float(spec.fade[0])
	look.distance_fade_max_distance = float(spec.fade[1])
	p.draw_pass_1 = streak(float(spec.streak[1]), float(spec.streak[0]), look)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = float(spec.draw_m)
	car.add_child(p)
	return p


## T-590: the mesh of one streak of blown snow: two quads crossed along +X, `length` by `width`, each with the
## whole of the material's picture on it, so that a soft flake drawn out shows as a soft line from any side. (The
## engine's own turning of a particle to its flight and to the eye laid quads at any angle in a coach that is
## itself turned in the world, and edge-on on some headings; a plain bar showed on all of them but hard-edged.)
static func streak(length: float, width: float, look: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var uvs: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
	for across: Vector3 in [Vector3.UP, Vector3.BACK]:
		var along := Vector3.RIGHT * length * 0.5
		var out := across * width * 0.5
		var corners: Array[Vector3] = [-along - out, along - out, along + out, -along - out, along + out, -along + out]
		for i in 6:
			st.set_uv(uvs[i])
			st.add_vertex(corners[i])
	st.set_material(look)
	return st.commit()


## T-568: the buffer stop at the end of a line: two posts, a beam across them at the couplings' height and a red lamp.
static func buffer(parent: Node3D, pose: Transform3D, cfg: Dictionary) -> void:
	var stop := Node3D.new()
	stop.name = "Buffer"
	stop.transform = pose
	parent.add_child(stop)
	var k := Batch.new()
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(0, 0.55, side * 0.72), Vector3(0.22, 1.3, 0.22), "beam")
		k.span(Vector3(-1.1, 0.0, side * 0.72), Vector3(-0.1, 1.0, side * 0.72), 0.16, 0.16, "beam")
		k.pole(Vector3(0.11, 0.78, side * 0.72), Vector3(0.3, 0.78, side * 0.72), 0.34, "iron")
	k.box(Vector3(0, 0.78, 0), Vector3(0.24, 0.3, 1.9), "red_paint")
	k.box(Vector3(0, 1.32, 0), Vector3(0.16, 0.2, 0.16), "iron")
	k.box(Vector3(0.09, 1.32, 0), Vector3(0.03, 0.13, 0.11), str((cfg.branch.buffer as Dictionary).lamp))
	k.emit(stop, float(cfg.bridge_draw_m))


## The rings of a power car's nose, from where the body ends (`nose_m`) to the prow (`tip_m`). The section narrows
## in plan to a rounded point and the roof comes down to the waist there, so the nose is a long sloping bonnet
## over a prow as tall as the body's panels; the skirt's foot rises a little toward the tip.
static func nose_rings(shape: Shape, p: Dictionary) -> Array:
	var rings: Array = []
	var n := int(p.rings)
	for i in n + 1:
		var t := float(i) / float(n)
		var w := maxf(0.03, pow(1.0 - pow(t, float(p.plan[0])), float(p.plan[1])))
		var up := maxf(0.0, pow(1.0 - pow(t, float(p.drop[0])), float(p.drop[1])))
		var top := maxf(0.02, w * (1.0 - float(p.pinch) * t))
		rings.append(shape.ring(lerpf(float(p.nose_m), float(p.tip_m), t), w, up, top, float(p.chin[0]) * pow(t, float(p.chin[1]))))
	return rings


## T-588: a power car (the old name: the rest of the game asks for the Express's locomotives). Its origin is the
## rail midway between the bogie it shares with the next car (behind it, at -engine_wheelbase_m / 2) and its own
## under the cab; +X is the way its prow points. An engine room with three lit portholes and a grille, a cab door,
## a dark windscreen wrapped round the nose in a chrome frame, the cream band running on to a point at the lamp,
## a plough under the prow, an intake fairing, two exhaust stubs and the horns on the roof.
static func locomotive(parent: Node3D, cfg: Dictionary = {}) -> Node3D:
	var engine := Node3D.new()
	engine.name = "ExpressEngine"
	parent.add_child(engine)
	var s := Shape.new(cfg)
	var p: Dictionary = cfg.power
	var k := Ride.new()
	var rear := float(p.rear_m)
	var front := float(p.nose_m)
	var tip := float(p.tip_m)
	var mid_y := (s.waist_y + s.cant_y) * 0.5
	var body: Array = [s.ring(rear), s.ring(front)]
	s.skirts(k, body)
	s.panels(k, body, s.body)
	s.windows(k, body, s.band)
	s.roofs(k, body, s.roof)
	s.trims(k, rear, front)
	for side: float in [-1.0, 1.0]:
		for x: float in [-3.3, -2.1, -0.9]:
			var z := s.band_z(mid_y)
			k.tube(Vector3(x, mid_y, side * (z - 0.05)), Vector3(x, mid_y, side * (z + 0.022)), 0.31, s.trim, 16)
			k.tube(Vector3(x, mid_y, side * (z - 0.04)), Vector3(x, mid_y, side * (z + 0.03)), 0.25, s.lit, 16)
		s.grille(k, 1.15, 1.46, side)
		# the cab door: a seam round it, a dark light, a hand rail each side
		for x: float in [2.8, 3.5]:
			k.box(Vector3(x, (s.sill_y + s.waist_y) * 0.5 + 0.03, side * (s.side_z + 0.004)), Vector3(0.025, s.waist_y - s.sill_y - 0.06, 0.012), s.skirt)
			s.plate(k, x, mid_y, side, Vector3(0.025, s.cant_y - s.waist_y - 0.08, 0.012), s.skirt, 0.004)
			k.tube(Vector3(x + (0.14 if x > 3.0 else -0.14), s.floor_y + 0.35, side * (s.side_z + 0.05)), Vector3(x + (0.14 if x > 3.0 else -0.14), s.floor_y + 0.88, side * (s.side_z + 0.05)), 0.018, s.trim, 6)
		s.plate(k, 3.15, mid_y + 0.04, side, Vector3(0.46, 0.62, 0.02), s.dark)
	# the roof: an intake fairing with a grille each side, two exhaust stubs, the horns
	k.box(Vector3(-1.9, s.crown_y + 0.07, 0), Vector3(3.2, 0.2, 0.95), s.roof)
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(-1.9, s.crown_y + 0.07, side * 0.48), Vector3(2.9, 0.12, 0.02), "loco_black")
		k.tube(Vector3(1.2, s.crown_y - 0.02, side * 0.22), Vector3(1.2, s.crown_y + 0.16, side * 0.22), 0.09, "loco_black", 10)
		k.tube(Vector3(3.55, s.crown_y + 0.05, side * 0.14), Vector3(4.1, s.crown_y + 0.05, side * 0.14), 0.045, s.trim, 8)
		k.tube(Vector3(4.1, s.crown_y + 0.05, side * 0.14), Vector3(4.24, s.crown_y + 0.05, side * 0.14), 0.08, s.trim, 8)
	# the nose
	var rings := nose_rings(s, p)
	var n := rings.size() - 1
	var glass_a := int(p.glass[0])
	var glass_b := int(p.glass[1])
	var crown := 3 + s.facets          # the ring's point on the middle line
	var last := 3 + s.facets * 2       # the +Z cantrail
	s.skirts(k, rings)
	s.panels(k, rings, s.body)
	s.windows(k, rings.slice(0, glass_a + 1), s.band)
	s.roofs(k, rings.slice(0, glass_a + 1), s.roof)
	s.windows(k, rings.slice(glass_a, glass_b + 1), s.dark)
	s.roofs(k, rings.slice(glass_a, glass_b + 1), s.dark)
	s.windows(k, rings.slice(glass_b), s.band)     # the cream band runs on to a point at the lamp
	s.roofs(k, rings.slice(glass_b), s.body)       # the bonnet
	# the windscreen's frame: a spine up the middle, two posts each side, a chrome edge where the glass begins and ends
	for i in range(glass_a, glass_b):
		k.span((rings[i][crown] as Vector3) + Vector3.UP * 0.012, (rings[i + 1][crown] as Vector3) + Vector3.UP * 0.012, 0.035, 0.16, s.roof)
		for j: int in [3, last, 3 + s.facets - 2, 3 + s.facets + 2]:
			k.span(rings[i][j], rings[i + 1][j], 0.05, 0.05, s.trim)
	for ri: int in [glass_a, glass_b]:
		for j in range(3, last):
			k.span(rings[ri][j], rings[ri][j + 1], 0.05, 0.05, s.trim)
	for i in n:
		for j: int in [2, last + 1]:
			k.span(rings[i][j], rings[i + 1][j], 0.06, 0.035, s.trim)   # the waist's chrome runs round the prow
	# the prow: a chrome cutwater, the lamp's housing over it, a marker lamp each side
	var foot: Vector3 = rings[n][0]
	k.box(Vector3(tip + 0.01, (foot.y + s.waist_y) * 0.5, 0), Vector3(0.07, s.waist_y - foot.y, 0.1), s.trim)
	var lamp: Vector3 = rings[n - 2][crown]
	k.tube(Vector3(lamp.x - 0.42, lamp.y, 0), Vector3(lamp.x + 0.2, lamp.y - 0.05, 0), 0.21, s.trim, 16)
	for side: float in [-1.0, 1.0]:
		var m: Vector3 = rings[n - 6][last + 1 if side > 0.0 else 2]
		k.tube(Vector3(m.x - 0.1, m.y - 0.22, m.z), Vector3(m.x + 0.08, m.y - 0.22, m.z + side * 0.02), 0.075, s.trim, 10)
		k.tube(Vector3(m.x + 0.06, m.y - 0.22, m.z + side * 0.018), Vector3(m.x + 0.09, m.y - 0.22, m.z + side * 0.022), 0.055, str(p.marker), 10)
		# the plough under the prow: two raked blades to a point, a chrome edge
		var a := Vector3(tip - 0.05, 0.4, 0.0)
		var b := Vector3(tip - 1.55, 0.4, side * 1.2)
		k.span(a, b, 0.46, 0.05, s.skirt)
		k.span(a + Vector3.UP * 0.24, b + Vector3.UP * 0.24, 0.035, 0.07, s.trim)
		k.span(b, Vector3(tip - 2.6, 0.4, side * 1.3), 0.46, 0.05, s.skirt)
	s.bogie(k, float(p.bogie_m))
	s.end_wall(k, rear, -1.0)
	k.emit(engine, float(cfg.bridge_draw_m))
	for side: float in [-1.0, 1.0]:
		var plate := SurfaceText.make(engine, str(p.text), Vector3(-2.1, (s.sill_y + s.waist_y) * 0.5, side * (s.side_z + 0.012)), 30, Color("ffe1ae"), 0.006)
		plate.rotation.y = PI if side < 0 else 0.0
		plate.visibility_range_end = float(cfg.sign_distance_m)
	if cfg.has("smoke"):   # (T-567: the engine is running, wherever it stands: a haze over its exhaust stubs now)
		var puff: Dictionary = cfg.smoke
		Props.smoke(engine, ClimbLink._v3(puff.at), float(puff.extent), float(puff.rise), int(puff.amount))
	if cfg.has("headlamp"):
		var beam: Dictionary = (cfg.headlamp as Dictionary).duplicate()
		beam["at"] = [lamp.x + 0.21, lamp.y - 0.052, 0.0]
		headlamp(engine, beam)
	return engine


## T-588: one coach. Panelled to the waist and open above it on slim posts (the squad shoots out, and the boarders
## climb in over the panels), a streamlined roof, a half door in the middle of each side that slides along the wall
## inside (`art.door_leaves`: the leaf, and the end of the line whose platform it faces), a bench across its outer
## end. Its inner end is open to the other coach and the roof stops hatch_m short of it: the two are one room, and
## the boarders who come over the roof drop in there. +X is the way to Kaltenbrunn; the origin is the rail under
## the coach's middle. Nothing collides with it.
static func coach(parent: Node3D, i: int, cfg: Dictionary, art: Track = null) -> Node3D:
	var car := Node3D.new()
	car.name = "Coach%d" % (i+1)
	parent.add_child(car)
	var k := Ride.new()
	var s := Shape.new(cfg)
	var raid: Dictionary = GLData.load_json("res://data/gravelight/front_train.json").express_raid
	var body: Dictionary = cfg.coach
	var door := float(body.door_half_m)
	var inner := -1.0 if i == 0 else 1.0     # the end that faces the other coach
	var x_in := inner * float(body.in_m)
	var x_out := -inner * float(body.out_m)
	var lo := minf(x_in, x_out)
	var hi := maxf(x_in, x_out)
	var top := s.floor_y
	# the skirt, and the panels to the waist but for the doorway: lined inside, capped, a chrome line under the cap
	s.skirts(k, [s.ring(lo), s.ring(hi)])
	for run: Array in [[lo, -door], [door, hi]]:
		var a := float(run[0])
		var b := float(run[1])
		s.panels(k, [s.ring(a), s.ring(b)], s.body)
		s.strip(k, [s.inner(a), s.inner(b)], 1, 2, s.wood, true, true)
		for side: float in [-1.0, 1.0]:
			k.box(Vector3((a + b) * 0.5, s.waist_y + 0.025, side * (s.side_z - 0.03)), Vector3(b - a, 0.05, 0.11), s.wood)
			k.box(Vector3((a + b) * 0.5, s.waist_y - 0.03, side * (s.side_z + 0.008)), Vector3(b - a, 0.06, 0.02), s.trim)
			k.box(Vector3((a + b) * 0.5, s.sill_y + 0.04, side * (s.side_z + 0.008)), Vector3(b - a, 0.035, 0.02), s.trim)
	# the posts that carry the roof (one each side of the door, two between, one at each end), the cantrail on them
	var posts: Array[float] = [-(door + 0.07), door + 0.07, -1.72, 1.72, x_out + inner * 0.08, x_in - inner * 0.08]
	for side: float in [-1.0, 1.0]:
		for x: float in posts:
			k.span(Vector3(x, s.waist_y + 0.05, side * (s.side_z - 0.04)), Vector3(x, s.cant_y, side * (s.cant_z - 0.035)), 0.11, 0.07, s.band)
		k.box(Vector3((lo + hi) * 0.5, s.cant_y + 0.03, side * (s.cant_z - 0.03)), Vector3(hi - lo, 0.16, 0.09), s.band)
		k.box(Vector3((lo + hi) * 0.5, s.cant_y - 0.04, side * (s.cant_z + 0.012)), Vector3(hi - lo, 0.035, 0.02), s.trim)
		# hand holds on the door posts, the brass sill, the door's runner inside the wall
		for x: float in [-(door + 0.07), door + 0.07]:
			k.tube(Vector3(x, top + 1.05, side * (s.side_z - 0.16)), Vector3(x, top + 1.9, side * (s.side_z - 0.16)), 0.018, s.trim, 6)
		k.box(Vector3(0, top + 0.005, side * (s.side_z - 0.03)), Vector3(door * 2.0, 0.03, 0.1), "brass")
		k.box(Vector3(door * 0.5 + 0.35, s.waist_y + 0.06, side * (s.side_z - 0.19)), Vector3(door * 3.0 + 0.5, 0.03, 0.03), "steel")
		# the inner end: the panel's end is capped where the gangway's sleeve meets it (T-593: the sleeve is as wide
		# as the body, so nothing stands in the way from one coach into the other)
		k.box(Vector3(x_in - inner * 0.025, (s.sill_y + s.waist_y + 0.05) * 0.5, side * (s.side_z - 0.05)), Vector3(0.05, s.waist_y + 0.05 - s.sill_y, 0.09), s.band)
	# the roof and its lining, short of the inner end by the hatch; beside the hatch only its shoulders
	var hatch := x_in - inner * float(raid.hatch_m)
	var roof: Array[int] = s.roof_span()
	s.roofs(k, [s.ring(minf(hatch, x_out)), s.ring(maxf(hatch, x_out))], s.roof)
	s.strip(k, [s.inner(minf(hatch, x_out)), s.inner(maxf(hatch, x_out))], roof[0], roof[1], s.lining, false, true)
	var open: Array = [s.ring(minf(hatch, x_in)), s.ring(maxf(hatch, x_in))]
	var open_in: Array = [s.inner(minf(hatch, x_in)), s.inner(maxf(hatch, x_in))]
	var shoulder := s.shoulder()
	s.strip(k, open, roof[0], roof[0] + shoulder, s.roof)
	s.strip(k, open_in, roof[0], roof[0] + shoulder, s.lining, true, true)
	for j: int in [roof[0] + shoulder, roof[1] - shoulder]:
		k.span((open[0][j] as Vector3) + Vector3.UP * 0.02, (open[1][j] as Vector3) + Vector3.UP * 0.02, 0.08, 0.08, s.trim)   # the hatch's coaming
	var edge: Array = s.ring(hatch)
	k.span((edge[roof[0] + shoulder] as Vector3) + Vector3.UP * 0.02, (edge[roof[1] - shoulder] as Vector3) + Vector3.UP * 0.02, 0.08, 0.08, s.trim)
	# the outer end: a wall, a bench across it
	s.end_wall(k, x_out, -inner)
	var bench := (s.side_z - 0.14) * 2.0
	k.box(Vector3(x_out + inner * 0.3, top + 0.4, 0), Vector3(0.46, 0.1, bench), s.seat)
	k.box(Vector3(x_out + inner * 0.1, top + 0.75, 0), Vector3(0.08, 0.6, bench), s.seat)
	k.box(Vector3(x_out + inner * 0.3, top + 0.18, 0), Vector3(0.4, 0.34, bench - 0.1), s.wood)
	# (T-594) the rack over the bench: a board on two brackets and a rail to keep the glass on it (`rack`)
	if (cfg.get("rock", {}) as Dictionary).has("rack"):
		var shelf: Dictionary = cfg.rock.rack
		var at := x_out + inner * float(shelf.in_m)
		var up := top + float(shelf.up_m)
		var deep := float(shelf.deep_m)
		var wide := float(shelf.wide_m)
		k.box(Vector3(at, up - 0.015, 0), Vector3(deep, 0.03, wide), s.wood)
		k.tube(Vector3(at + inner * (deep * 0.5 - 0.012), up + 0.07, -wide * 0.5), Vector3(at + inner * (deep * 0.5 - 0.012), up + 0.07, wide * 0.5), 0.008, s.trim, 6)
		for side: float in [-1.0, 1.0]:
			k.box(Vector3(at, up - 0.09, side * (wide * 0.5 - 0.06)), Vector3(deep - 0.04, 0.12, 0.03), s.wood)
			k.tube(Vector3(at + inner * (deep * 0.5 - 0.012), up - 0.015, side * wide * 0.5), Vector3(at + inner * (deep * 0.5 - 0.012), up + 0.07, side * wide * 0.5), 0.008, s.trim, 6)
	# the floor; a rail under the ceiling to hold on to, a lamp's dish at each lantern
	k.box(Vector3((lo + hi) * 0.5, top - 0.05, 0), Vector3(hi - lo, 0.1, s.side_z * 2.0 - 0.06), s.wood)
	k.tube(Vector3(-2.1, top + 2.12, 0), Vector3(2.1, top + 2.12, 0), 0.02, s.trim, 8)
	for x: float in [-2.1, -0.75, 0.75, 2.1]:
		k.tube(Vector3(x, top + 2.12, 0), Vector3(x, s.crown_y - 0.1, 0), 0.012, s.trim, 6)
	for x: float in cfg.lantern.x:
		k.tube(Vector3(x, s.crown_y - 0.17, 0), Vector3(x, s.crown_y - 0.1, 0), 0.15, str(cfg.lantern.dish), 12)
		k.tube(Vector3(x, s.crown_y - 0.19, 0), Vector3(x, s.crown_y - 0.165, 0), 0.17, s.trim, 12)
	k.emit(car, float(cfg.bridge_draw_m))   # (the bellows at both ends are the set's: `gangways`)
	for side: float in [-1.0, 1.0]:
		var plate := SurfaceText.make(car, "KALTENBRUNN    /    0%d" % (i+1), Vector3(-inner * 1.6, (s.sill_y + s.waist_y) * 0.5, side * (s.side_z + 0.012)), 34, Color("ffe1ae"), 0.006)
		plate.rotation.y = PI if side < 0 else 0.0
		plate.visibility_range_end = float(cfg.sign_distance_m)
		# the half door: a panel in a chrome frame, hung from the runner inside the wall; it slides toward +X
		var leaf := Node3D.new()
		leaf.name = "DoorNorth" if side < 0 else "DoorSouth"
		leaf.position = Vector3(0, top, side * (s.side_z - 0.1))
		car.add_child(leaf)
		var d := Ride.new()
		var h := s.waist_y - top
		d.box(Vector3(0, h * 0.5, 0), Vector3(door * 2.0, h - 0.04, 0.03), s.body)
		for y: float in [0.05, h - 0.03]:
			d.box(Vector3(0, y, 0), Vector3(door * 2.0, 0.06, 0.04), s.trim)
		for x: float in [-door + 0.03, door - 0.03]:
			d.box(Vector3(x, h * 0.5, 0), Vector3(0.06, h, 0.04), s.trim)
		d.box(Vector3(-door + 0.16, h * 0.7, -side * 0.035), Vector3(0.05, 0.16, 0.04), "brass")
		d.emit(leaf, float(cfg.bridge_draw_m))
		leaf.set_meta("shut", leaf.position)
		leaf.set_meta("slide", Vector3(door * 2.0 + 0.05, 0, 0))
		if art != null:
			art.door_leaves.append([leaf, 0 if side < 0 else 1])
	# T-566: two lamps under the roof that light the coach (T-588: dishes on the ceiling; they were storm lanterns)
	for x: float in cfg.lantern.x:
		lantern(car, Vector3(x, s.crown_y - 0.3, 0), cfg.lantern)
	return car


## The light of a lamp under a coach's roof (no shadows; its dish is in the coach's mesh).
static func lantern(car: Node3D, at: Vector3, lamp: Dictionary) -> void:
	var glow := OmniLight3D.new()
	glow.name = "LanternLight"
	glow.set_meta(&"lantern", true)
	glow.position = at
	glow.light_color = Color(str(lamp.color))
	glow.light_energy = float(lamp.energy)
	glow.omni_range = float(lamp.range_m)
	glow.omni_attenuation = 1.2
	glow.shadow_enabled = false
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = float(lamp.fade_begin_m)
	glow.distance_fade_length = float(lamp.fade_length_m)
	car.add_child(glow)


## The lamps `lantern` hung in a vehicle. (Told by their mark, not by their name: the engine gives the second
## of two that are named alike a name of its own as it is added.)
static func lanterns(car: Node3D) -> Array[OmniLight3D]:
	var out: Array[OmniLight3D] = []
	for child: Node in car.get_children():
		if child is OmniLight3D and child.has_meta(&"lantern"):
			out.append(child as OmniLight3D)
	return out


## T-594: the glow of the lamps' dishes in a coach's ceiling, as a material of that coach's own (the dishes are
## in its body's mesh with the finish every such dish shares): so a coach whose lamps a blast puts out can dim
## its dishes with them. Null when the body has no such glowing surface.
static func dish_glow(car: Node3D, cfg: Dictionary) -> StandardMaterial3D:
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var shared := Ride.mat(str(cfg.lantern.dish)) as StandardMaterial3D
	if body == null or body.mesh == null or shared == null or not shared.emission_enabled:
		return null
	for surface in body.mesh.get_surface_count():
		if body.mesh.surface_get_material(surface) == shared:
			var own := shared.duplicate() as StandardMaterial3D
			body.set_surface_override_material(surface, own)
			return own
	return null


## T-584: an engine's lamp: a lit lens over the smokebox lamp and the beam it throws up the line (no shadows).
static func headlamp(engine: Node3D, lamp: Dictionary) -> void:
	var at := ClimbLink._v3(lamp.at)
	var lens := MeshInstance3D.new()
	lens.name = "HeadlampLens"
	var disc := CylinderMesh.new()
	disc.top_radius = float(lamp.lens_m)
	disc.bottom_radius = float(lamp.lens_m)
	disc.height = 0.02
	disc.radial_segments = 12
	disc.rings = 1
	lens.mesh = disc
	lens.position = at
	lens.rotation.z = PI * 0.5
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(str(lamp.color))
	glow.emission_enabled = true
	glow.emission = Color(str(lamp.color))
	glow.emission_energy_multiplier = 3.0
	lens.material_override = glow
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	engine.add_child(lens)
	var beam := SpotLight3D.new()
	beam.name = "Headlamp"
	beam.position = at + Vector3(0.1, 0, 0)
	beam.rotation = Vector3(deg_to_rad(float(lamp.tilt)), -PI * 0.5, 0)
	beam.light_color = Color(str(lamp.color))
	beam.light_energy = float(lamp.energy)
	beam.spot_range = float(lamp.range_m)
	beam.spot_angle = float(lamp.angle)
	beam.spot_attenuation = 1.1
	beam.shadow_enabled = false
	beam.distance_fade_enabled = true
	beam.distance_fade_begin = 150.0
	beam.distance_fade_length = 30.0
	engine.add_child(beam)


## T-588: a car between a power car and the coaches, on the same section (the old name: they were goods wagons):
## "van" (mail and luggage: a pair of doors each side in a chrome frame, a lit window toward each end, two
## ventilators) or "flat" (the galley and the dynamo: two lit windows, a long grille, a fairing and a stove pipe on
## the roof). The origin is the rail under its middle, between the two bogies it shares with its neighbours; it
## carries both of them. Nobody rides in it and nothing collides with it.
static func wagon(parent: Node3D, kind: String, cfg: Dictionary) -> Node3D:
	var car := Node3D.new()
	car.name = "Wagon" + kind.capitalize()
	parent.add_child(car)
	var k := Ride.new()
	var s := Shape.new(cfg)
	var spec: Dictionary = cfg.wagon
	var half := float(spec.half_m)
	var mid_y := (s.waist_y + s.cant_y) * 0.5
	var ends: Array = [s.ring(-half), s.ring(half)]
	s.skirts(k, ends)
	s.panels(k, ends, s.body)
	s.roofs(k, ends, s.roof)
	s.trims(k, -half, half)
	var lights: Array = spec.van_lights if kind == "van" else spec.galley_lights   # [from, to] along the car
	var at := -half
	for light: Array in lights:
		s.windows(k, [s.ring(at), s.ring(float(light[0]))], s.band)
		s.windows(k, [s.ring(float(light[0])), s.ring(float(light[1]))], s.lit)
		at = float(light[1])
	s.windows(k, [s.ring(at), s.ring(half)], s.band)
	for side: float in [-1.0, 1.0]:
		if kind == "van":
			# the luggage doors: two leaves in a chrome frame with a dark light each, a hand rail beside them
			k.box(Vector3(0, (s.sill_y + s.waist_y) * 0.5 + 0.02, side * (s.side_z + 0.004)), Vector3(1.82, s.waist_y - s.sill_y - 0.12, 0.02), s.trim)
			for x: float in [-0.45, 0.45]:
				k.box(Vector3(x, (s.sill_y + s.waist_y) * 0.5 + 0.02, side * (s.side_z + 0.012)), Vector3(0.87, s.waist_y - s.sill_y - 0.16, 0.02), s.body)
				s.plate(k, x, mid_y, side, Vector3(0.87, s.cant_y - s.waist_y - 0.12, 0.02), s.trim, 0.004)
				s.plate(k, x, mid_y, side, Vector3(0.83, s.cant_y - s.waist_y - 0.16, 0.02), s.body, 0.012)
				s.plate(k, x, mid_y + 0.04, side, Vector3(0.5, 0.5, 0.02), s.dark, 0.02)
			k.tube(Vector3(-1.15, s.floor_y + 0.3, side * (s.side_z + 0.05)), Vector3(-1.15, s.floor_y + 0.86, side * (s.side_z + 0.05)), 0.018, s.trim, 6)
		else:
			s.grille(k, 1.3, 2.36, side)
	if kind == "van":
		for x: float in [-1.6, 1.6]:
			k.tube(Vector3(x, s.crown_y - 0.03, 0), Vector3(x, s.crown_y + 0.12, 0), 0.2, s.roof, 12)
	else:
		k.box(Vector3(1.3, s.crown_y + 0.06, 0), Vector3(2.2, 0.18, 0.9), s.roof)
		k.tube(Vector3(-1.8, s.crown_y - 0.03, 0.3), Vector3(-1.8, s.crown_y + 0.3, 0.3), 0.07, "loco_black", 8)
	var pivot := float(cfg.wagon_wheelbase_m) * 0.5
	for end: float in [-1.0, 1.0]:
		s.end_wall(k, end * half, end)
		s.bogie(k, end * pivot)
	k.emit(car, float(cfg.bridge_draw_m))
	for side: float in [-1.0, 1.0]:
		var plate := SurfaceText.make(car, str(spec.van_text if kind == "van" else spec.galley_text), Vector3(-2.2 if kind == "van" else -0.9, (s.sill_y + s.waist_y) * 0.5, side * (s.side_z + 0.03)), 26, Color("ffe1ae"), 0.006)
		plate.rotation.y = PI if side < 0 else 0.0
		plate.visibility_range_end = float(cfg.sign_distance_m)
	return car
