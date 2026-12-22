extends RefCounted
## T-567: a raised boarding stage. The owner asked for a better station, a better ropeway and a better way aboard:
## the Express and the coast ropeway used to sell their ticket at a lever on the ground and lift the rider into a
## car that hung overhead. A stage is the place the car now stands at: a timber deck at the car's floor, stairs up
## to it, a rail round it, a picket fence with a sliding gate at each car door, a roof, lanterns and signs.
## It is part of the map: a collider to stand on, its own walk mesh joined to the ground at the stair foot (so
## the squad's bots and the dead climb it), and a zone volume that puts whoever stands on it in the zone below.
## One stage per end of a line, written in the line's own file under `stages` (see front_express.json for the
## keys); the numbers every stage shares are in data/gravelight/transit_stage.json.
## Coordinates in a stage's rows are in the frame the caller passes as `shift` (the world, or a mounted district).
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Site := preload("res://gravelight/world/transit_site.gd")
const Lamp := preload("res://gravelight/world/front_coast_line_art.gd")
const DATA := "res://data/gravelight/transit_stage.json"


## Builds the stage under `parent`. The node it returns carries what its service drives: meta "gates" (the sliding
## leaves at the car doors, see `swing`), "boards" (the live notice's two faces, Label3D) and "signal" (the lamp
## whose colour says whether a car is in, or null).
## `fill`: what a sign's text may name in braces ({to}, {from}, {cost}).
static func build(parent: Node3D, spec: Dictionary, shift: Vector3, fill: Dictionary = {}) -> Node3D:
	var stage := Node3D.new()
	stage.name = "Stage_" + str(spec.name)
	stage.position = shift
	parent.add_child(stage)
	var kit := Kit.new()
	kit.stage = stage
	kit.spec = spec
	kit.fill = fill
	kit.look = GLData.load_json(DATA)
	kit.run()
	return stage


## Opens or shuts the gates of a stage (the leaves slide along the fence).
static func swing(stage: Node3D, open: bool, seconds: float) -> void:
	for gate: Node3D in stage.get_meta("gates", []):
		slide(gate, open, seconds)


## Slides one leaf (a stage's gate, a car's door) to its open or its shut place. Meta "shut": where it stands shut;
## meta "slide": how far it moves, in its parent's frame.
static func slide(leaf: Node3D, open: bool, seconds: float) -> void:
	var to: Vector3 = leaf.get_meta("shut") + (leaf.get_meta("slide") as Vector3 if open else Vector3.ZERO)
	if leaf.has_meta("tween"):
		var old := leaf.get_meta("tween") as Tween
		if old != null and old.is_valid():
			old.kill()
	if seconds <= 0.0 or not leaf.is_inside_tree():
		leaf.position = to
		return
	var tween := leaf.create_tween()
	tween.tween_property(leaf, "position", to, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	leaf.set_meta("tween", tween)


static func v3(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


class Kit extends RefCounted:
	var stage: Node3D
	var spec: Dictionary
	var look: Dictionary
	var fill: Dictionary
	var b := Batch.new()
	var body: StaticBody3D
	var top := 0.0
	var ground := 0.0
	var thick := 0.3
	var timber := "beam"
	var posts: Array[Vector3] = []
	## What stands on the ground, as rectangles in the stage's frame: `_footprints` takes them out of the walk mesh.
	var marks: Array[Rect2] = []

	func run() -> void:
		top = float(spec.top)
		ground = float(spec.get("ground", 0.0))
		thick = float(look.deck_thick_m)
		timber = str(spec.get("timber", "beam"))
		body = StaticBody3D.new()
		body.name = "Structure"
		stage.add_child(body)
		stage.set_meta("gates", [])
		stage.set_meta("boards", [])
		stage.set_meta("signal", null)
		for d: Array in spec.get("decks", []):
			_deck(d)
		for f: Dictionary in spec.get("flights", []):
			_flight(f)
		for p: Array in spec.get("posts", []):
			_post(p)
		for pair: Array in spec.get("braces", []):
			_brace(pair)
		for r: Array in spec.get("rails", []):
			_rail(r, false)
		for r: Array in spec.get("screens", []):
			_rail(r, true)
		for g: Array in spec.get("gates", []):
			_gate(g)
		if spec.has("roof"):
			_roof(spec.roof)
		for l: Array in spec.get("lamps", []):
			_lamp(l)
		for s: Dictionary in spec.get("signs", []):
			_sign(s)
		for p: Dictionary in spec.get("props", []):
			_prop(p)
		if spec.has("board"):
			_board(spec.board)
		if spec.has("signal"):
			_signal(spec.signal)
		b.emit(stage, float(look.draw_m))
		_footprints()
		_navigation()

	## A box collider. `cut`: it stands on the ground, and its footprint leaves the ground's walk mesh.
	func _solid(centre: Vector3, size: Vector3, rot: Basis = Basis.IDENTITY, cut := false) -> void:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.transform = Transform3D(rot, centre)
		body.add_child(shape)
		if cut:
			var reach := Vector2(absf(rot.x.x) * size.x + absf(rot.z.x) * size.z, absf(rot.x.z) * size.x + absf(rot.z.z) * size.z) * 0.5
			marks.append(Rect2(Vector2(centre.x, centre.z) - reach, reach * 2.0))

	## The footprints TransitSite.finish cuts from the ground's walk mesh: one flat marker (no collision) for every
	## group of things that stand on the ground. Each is grown by the cut's margin and its sides moved out to a
	## `cut_grid_m` lattice of the world, and markers nearer than `cut_join_m` to each other become one, so no two
	## cuts leave a strip of walk mesh between them too thin to walk (the navigation server refuses slivers).
	func _footprints() -> void:
		var margin := float(GLData.load_json(Site.DATA).nav_margin_m)
		var grid := float(look.cut_grid_m)
		var origin := Vector2(stage.global_position.x, stage.global_position.z)
		var blocks: Array[Rect2] = []
		for m: Rect2 in marks:
			var low := ((m.position + origin - Vector2(margin, margin)) / grid).floor() * grid
			var high := ((m.end + origin + Vector2(margin, margin)) / grid).ceil() * grid
			blocks.append(Rect2(low, high - low))
		var joined := true
		while joined:
			joined = false
			for i in blocks.size():
				for j in range(i + 1, blocks.size()):
					if blocks[i].grow(float(look.cut_join_m) - 0.01).intersects(blocks[j]):
						blocks[i] = blocks[i].merge(blocks[j])
						blocks.remove_at(j)
						joined = true
						break
				if joined:
					break
		for r: Rect2 in blocks:
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(r.size.x - margin * 2.0, 0.2, r.size.y - margin * 2.0)
			shape.shape = box
			shape.disabled = true
			var mid := r.get_center() - origin
			shape.position = Vector3(mid.x, ground + 0.1, mid.y)
			body.add_child(shape)
			shape.add_to_group(Site.GROUP)
			shape.set_meta("aprons", Vector2.ZERO)
			shape.set_meta("stage", true)

	static func _yaw(dir: Vector3) -> Basis:
		return Basis(dir, Vector3.UP, dir.cross(Vector3.UP))

	## A flat deck [x0, z0, x1, z1, (y)]: boards across its short side on joists and two edge beams.
	func _deck(d: Array) -> void:
		var y := float(d[4]) if d.size() > 4 else top
		var size := Vector3(float(d[2]) - float(d[0]), thick, float(d[3]) - float(d[1]))
		var mid := Vector3((float(d[0]) + float(d[2])) * 0.5, y, (float(d[1]) + float(d[3])) * 0.5)
		_solid(mid - Vector3.UP * thick * 0.5, size)
		var along_x := size.x >= size.z
		var run := size.x if along_x else size.z
		var across := size.z if along_x else size.x
		var way := Vector3.RIGHT if along_x else Vector3.BACK
		var side := Vector3.BACK if along_x else Vector3.RIGHT
		var turn := _yaw(way)
		var n := maxi(1, roundi(run / float(look.plank_m)))
		for i in n:
			b.box(mid + way * ((i + 0.5) / n - 0.5) * run - Vector3.UP * 0.03, Vector3(run / n - 0.012, 0.06, across), "floorboards", turn)
		b.box(mid - Vector3.UP * 0.085, Vector3(run - 0.04, 0.05, across - 0.04), timber, turn)
		for s: float in [-1.0, 1.0]:
			b.box(mid + side * s * (across * 0.5 - 0.07) - Vector3.UP * 0.21, Vector3(run + 0.06, 0.3, 0.14), timber, turn)
		var joists := maxi(1, ceili(run / float(look.joist_m)))
		for i in joists + 1:
			b.box(mid + way * (float(i) / joists - 0.5) * (run - 0.14) - Vector3.UP * 0.19, Vector3(0.11, 0.2, across - 0.3), timber, turn)

	## A straight flight {foot, head, width}: a ramp to walk on, treads and risers over it, a handrail each side,
	## trestle frames under its high part and a boarded base under its low part (`open`: neither: it lands on a deck).
	func _flight(f: Dictionary) -> void:
		var a: Vector3 = ClimbLink._v3(f.foot)
		var c: Vector3 = ClimbLink._v3(f.head)
		var w := float(f.width)
		var x := (c - a).normalized()
		var flat := Vector3(x.x, 0, x.z).normalized()
		var z := flat.cross(Vector3.UP)
		var slope := Basis(x, z.cross(x), z)
		var level := _yaw(flat)
		var length := a.distance_to(c)
		var rise := c.y - a.y
		var run := Vector2(c.x - a.x, c.z - a.z).length()
		var rail_h := float(look.rail_h_m)
		_solid((a + c) * 0.5 - slope.y * thick * 0.5, Vector3(length, thick, w), slope)
		for s: float in [-1.0, 1.0]:
			var edge := z * s * (w * 0.5 - 0.05)
			_solid((a + c) * 0.5 + edge + Vector3.UP * (rail_h * 0.5 + 0.1), Vector3(length, rail_h + 0.2, 0.07), slope)
			b.span(a + edge - Vector3.UP * 0.2, c + edge - Vector3.UP * 0.2, 0.36, 0.09, timber)
			b.span(a + edge + Vector3.UP * rail_h, c + edge + Vector3.UP * rail_h, 0.08, 0.1, timber)
			b.span(a + edge + Vector3.UP * rail_h * 0.52, c + edge + Vector3.UP * rail_h * 0.52, 0.05, 0.05, timber)
			# newels: a taller post with a cap at the foot and the head
			for end: Vector3 in [a, c]:
				b.box(end + edge + Vector3.UP * (rail_h * 0.5 + 0.1), Vector3(0.14, rail_h + 0.2, 0.14), timber)
				b.box(end + edge + Vector3.UP * (rail_h + 0.24), Vector3(0.2, 0.06, 0.2), "iron")
		var n := maxi(1, ceili(rise / float(look.rise_m)))
		var going := run / n
		for i in n:
			var at := a + flat * (i + 0.5) * going + Vector3.UP * ((i + 0.5) * rise / n - 0.025)
			b.box(at, Vector3(going + 0.03, 0.05, w - 0.16), "floorboards", level)
			b.box(a + flat * (i * going + 0.012) + Vector3.UP * (i * rise / n - 0.02), Vector3(0.024, rise / n, w - 0.18), timber, level)
			if i % 4 == 2:
				for s: float in [-1.0, 1.0]:
					b.box(at + z * s * (w * 0.5 - 0.05) + Vector3.UP * (rail_h * 0.5), Vector3(0.07, rail_h, 0.07), timber)
		if bool(f.get("open", false)):   # T-568: a flight from one deck down to another has nothing under it
			return
		# the low part: nobody fits under it, so it is boarded in and its footprint leaves the ground's walk mesh
		var low := run * minf(1.0, (float(look.headroom_m) + thick * 1.25) / rise)
		# (a box under the flight where it is high enough for one; at the foot a slab sunk in the ground, which only
		# marks the footprint)
		for step in 3:
			var s0 := low * step / 3.0
			var s1 := low * (step + 1) / 3.0
			var h := rise * s0 / run - 0.08
			var mid := Vector3(a.x, ground, a.z) + flat * (s0 + s1) * 0.5
			if h < 0.15:
				_solid(mid - Vector3.UP * 0.06, Vector3(s1 - s0, 0.12, w), level, true)
			else:
				_solid(mid + Vector3.UP * h * 0.5, Vector3(s1 - s0, h, w), level, true)
		var boarded := minf(low, float(f.get("boarded_m", low)))
		var skirt := float(look.skirt_board_m)
		var finish := str(f.get("skirt", "wood_red"))
		for i in floori(boarded / skirt):
			var s := (i + 0.5) * skirt
			var h := rise * s / run - 0.3 + (a.y - ground)
			if h < 0.08:
				continue
			for side: float in [-1.0, 1.0]:
				b.box(Vector3(a.x, ground + h * 0.5, a.z) + flat * s + z * side * (w * 0.5 - 0.02), Vector3(skirt - 0.012, h, 0.03), finish, level)
		# trestle frames under the rest (`bents`: where, in metres along the ground from the foot)
		var frames: Array = f.get("bents", [])
		if not f.has("bents"):
			var next := low + 0.5
			while next < run - 0.3:
				frames.append(next)
				next += float(look.bent_m)
		var post := float(look.post_m) * 0.85
		for s: float in frames:
			var deck_y := a.y + rise * s / run - 0.38
			var centre := Vector3(a.x, ground, a.z) + flat * s
			for side: float in [-1.0, 1.0]:
				var base := centre + z * side * (w * 0.5 - 0.1)
				b.box(base + Vector3.UP * ((deck_y - ground) * 0.5 - 0.15), Vector3(post, deck_y - ground + 0.3, post), timber)
				b.box(base + Vector3.UP * 0.16, Vector3(post + 0.2, 0.36, post + 0.2), "cellar_stone")
				_solid(base + Vector3.UP * (deck_y - ground) * 0.5, Vector3(post, deck_y - ground, post), Basis.IDENTITY, true)
			b.box(centre + Vector3.UP * (deck_y - ground - 0.08), Vector3(0.16, 0.18, w + 0.1), timber, level)
			b.span(centre + z * (w * 0.5 - 0.1) + Vector3.UP * 0.5, centre - z * (w * 0.5 - 0.1) + Vector3.UP * (deck_y - ground - 0.4), 0.05, 0.05, "iron")

	## A leg [x, z, (top y), (base y)]: from the ground to under the deck unless it says otherwise.
	func _post(p: Array) -> void:
		var base := float(p[3]) if p.size() > 3 else ground
		var head := float(p[2]) if p.size() > 2 else top - thick
		var size := float(look.post_m)
		var at := Vector3(p[0], base, p[1])
		posts.append(at)
		b.box(at + Vector3.UP * ((head - base) * 0.5 - (0.15 if base <= ground + 0.01 else 0.0)), Vector3(size, head - base + (0.3 if base <= ground + 0.01 else 0.0), size), timber)
		if base <= ground + 0.01:
			b.box(at + Vector3.UP * 0.18, Vector3(size + 0.24, 0.4, size + 0.24), "cellar_stone")
		b.box(Vector3(at.x, head - 0.03, at.z), Vector3(size + 0.1, 0.06, size + 0.1), "iron")
		_solid(at + Vector3.UP * (head - base) * 0.5, Vector3(size, head - base, size), Basis.IDENTITY, base <= ground + 0.01)

	## Crossed iron rods and a tie between two legs [i, j, (y0), (y1)] of `posts`.
	func _brace(pair: Array) -> void:
		var p := posts[int(pair[0])]
		var q := posts[int(pair[1])]
		var y0 := float(pair[2]) if pair.size() > 2 else ground + 0.5
		var y1 := float(pair[3]) if pair.size() > 3 else top - thick - 0.45
		b.span(Vector3(p.x, y0, p.z), Vector3(q.x, y1, q.z), 0.05, 0.05, "iron")
		b.span(Vector3(q.x, y0, q.z), Vector3(p.x, y1, p.z), 0.05, 0.05, "iron")
		b.span(Vector3(p.x, y1 + 0.12, p.z), Vector3(q.x, y1 + 0.12, q.z), 0.16, 0.12, timber)

	## A rail [x0, z0, x1, z1, (y)] round the deck; `tall`: the picket fence on the side the cars run, with a
	## collider nobody hops.
	func _rail(r: Array, tall: bool) -> void:
		var y := float(r[4]) if r.size() > 4 else top
		var a := Vector3(r[0], y, r[1])
		var c := Vector3(r[2], y, r[3])
		var length := a.distance_to(c)
		if length < 0.05:
			return
		var dir := (c - a) / length
		var turn := _yaw(dir)
		var h := float(look.screen_h_m) if tall else float(look.rail_h_m)
		var n := maxi(1, ceili(length / float(look.rail_post_gap_m)))
		for i in n + 1:
			b.box(a + dir * (length * i / n) + Vector3.UP * h * 0.5, Vector3(0.09, h, 0.09), "iron" if tall else timber)
		b.span(a + Vector3.UP * h, c + Vector3.UP * h, 0.07, 0.11, "iron" if tall else timber)
		b.span(a + Vector3.UP * 0.1, c + Vector3.UP * 0.1, 0.16, 0.035, timber)
		if tall:
			b.span(a + Vector3.UP * 0.32, c + Vector3.UP * 0.32, 0.05, 0.05, "iron")
			var bars := maxi(1, floori(length / float(look.picket_gap_m)))
			for i in bars:
				b.box(a + dir * (length * (i + 0.5) / bars) + Vector3.UP * (h * 0.5 + 0.12), Vector3(0.026, h - 0.36, 0.026), "iron")
		else:
			b.span(a + Vector3.UP * h * 0.52, c + Vector3.UP * h * 0.52, 0.06, 0.05, timber)
		var wall := float(look.wall_h_m) if tall else h
		_solid((a + c) * 0.5 + Vector3.UP * wall * 0.5, Vector3(length, wall, 0.1), turn)

	## A sliding gate [x, z, yaw degrees, width, (y), (-1: it slides the other way)] in the fence at a car door. It
	## is always shut to a body (the rider is handed through by the service); the leaf slides aside for the eye.
	func _gate(g: Array) -> void:
		var y := float(g[4]) if g.size() > 4 else top
		var w := float(g[3])
		var h := float(look.screen_h_m) - 0.06
		var turn := Basis(Vector3.UP, deg_to_rad(float(g[2])))
		var leaf := Node3D.new()
		leaf.name = "Gate%d" % ((stage.get_meta("gates") as Array).size() + 1)
		leaf.transform = Transform3D(turn, Vector3(g[0], y, g[1]) + turn.z * -0.07)
		stage.add_child(leaf)
		var k := Batch.new()
		for side: float in [-1.0, 1.0]:
			k.box(Vector3(side * (w * 0.5 - 0.03), h * 0.5 + 0.04, 0), Vector3(0.06, h, 0.05), "iron")
		for level: float in [0.1, h * 0.5, h]:
			k.box(Vector3(0, level, 0), Vector3(w, 0.06, 0.045), "iron")
		var bars := maxi(2, floori(w / float(look.picket_gap_m)))
		for i in bars:
			k.box(Vector3(((i + 0.5) / bars - 0.5) * (w - 0.1), h * 0.5 + 0.05, 0), Vector3(0.024, h - 0.1, 0.024), "iron")
		k.span(Vector3(-w * 0.5 + 0.05, 0.14, 0.03), Vector3(w * 0.5 - 0.05, h - 0.05, 0.03), 0.04, 0.012, "iron")
		k.box(Vector3(w * 0.5 - 0.12, h * 0.62, -0.05), Vector3(0.05, 0.16, 0.05), "brass")
		k.emit(leaf, float(look.draw_m))
		leaf.set_meta("shut", leaf.position)
		leaf.set_meta("slide", turn.x * w * (float(g[5]) if g.size() > 5 else 1.0))
		(stage.get_meta("gates") as Array).append(leaf)
		_solid(Vector3(g[0], y + float(look.wall_h_m) * 0.5, g[1]), Vector3(w, float(look.wall_h_m), 0.1), turn)

	## A gable roof {rect, eave, rise, ridge "x"|"z", posts [[x, z, (base y)]], finish}: tin on rafters, a snow
	## cap, plates on the posts, a toothed valance along both eaves and boarded gable ends.
	func _roof(r: Dictionary) -> void:
		var q: Array = r.rect
		var eave := float(r.eave)
		var rise := float(r.rise)
		var along_x := str(r.get("ridge", "x")) == "x"
		var length := (float(q[2]) - float(q[0])) if along_x else (float(q[3]) - float(q[1]))
		var half := ((float(q[3]) - float(q[1])) if along_x else (float(q[2]) - float(q[0]))) * 0.5
		var mid := Vector3((float(q[0]) + float(q[2])) * 0.5, eave, (float(q[1]) + float(q[3])) * 0.5)
		var way := Vector3.RIGHT if along_x else Vector3.BACK
		var out := Vector3.BACK if along_x else Vector3.RIGHT
		var turn := _yaw(way)
		var pitch := atan2(rise, half)
		var slant := sqrt(half * half + rise * rise)
		var finish := str(r.get("finish", "m2_corrugated"))
		var inset := float(look.roof_inset_m)
		var rafters := maxi(2, ceili(length / float(look.rafter_m)))
		for side: float in [-1.0, 1.0]:
			# (for a body turned so its long side is `way`, the slope across it is a turn about that long side)
			var tilt := turn * Basis(Vector3.RIGHT, side * out.dot(turn.z) * pitch)
			var centre := mid + out * side * half * 0.5 + Vector3.UP * rise * 0.5
			b.box(centre + Vector3.UP * 0.1, Vector3(length + 0.5, 0.035, slant + 0.12), finish, tilt)
			b.box(centre + Vector3.UP * 0.15, Vector3(length + 0.3, 0.07, slant - 0.2), "snow", tilt)
			for i in rafters + 1:
				b.box(centre + way * (float(i) / rafters - 0.5) * length, Vector3(0.07, 0.13, slant), timber, tilt)
			var edge := mid + out * side * half
			b.box(edge + Vector3.UP * 0.02, Vector3(length + 0.5, 0.2, 0.05), timber, turn)
			b.box(edge - out * side * inset - Vector3.UP * 0.07, Vector3(length, 0.18, 0.16), timber, turn)
			var teeth := maxi(4, roundi(length / 0.42))
			for i in teeth:
				b.box(edge + way * ((i + 0.5) / teeth - 0.5) * length - Vector3.UP * 0.16, Vector3(0.2, 0.2, 0.04), str(r.get("paint", "cream")), turn * Basis(Vector3.BACK, PI * 0.25))
		b.box(mid + Vector3.UP * (rise + 0.05), Vector3(length + 0.5, 0.14, 0.09), timber, turn)
		# the gable ends: boards that shorten toward the ridge, and a bargeboard up each slope
		for end: float in [-1.0, 1.0]:
			var face := mid + way * end * (length * 0.5 + 0.2)
			for i in 4:
				var u := (i + 0.5) / 4.0
				b.box(face + Vector3.UP * rise * u, Vector3(0.04, rise / 4.0 - 0.01, half * 2.0 * (1.0 - u)), str(r.get("gable", "wood_red")), turn)
			for side: float in [-1.0, 1.0]:
				b.span(face + out * side * (half + 0.06) + Vector3.UP * 0.06, face + Vector3.UP * (rise + 0.12), 0.16, 0.05, str(r.get("paint", "cream")))
		var stations := {}
		for p: Array in r.get("posts", []):
			var base := float(p[2]) if p.size() > 2 else top
			var size := float(look.post_m) * 0.8
			var at := Vector3(p[0], base, p[1])
			b.box(at + Vector3.UP * (eave - 0.12 - base) * 0.5, Vector3(size, eave - 0.12 - base, size), timber)
			_solid(at + Vector3.UP * (eave - base) * 0.5, Vector3(size, eave - base, size), Basis.IDENTITY, base <= ground + 0.01)
			for along: float in [-1.0, 1.0]:
				b.span(at + Vector3.UP * (eave - 0.95 - base), at + way * along * 0.7 + Vector3.UP * (eave - 0.2 - base), 0.09, 0.09, timber)
			if base <= ground + 0.01:
				b.box(at + Vector3.UP * 0.18, Vector3(size + 0.24, 0.4, size + 0.24), "cellar_stone")
			stations[snappedf(at.dot(way), 0.05)] = true
		for where: float in stations:
			b.box(mid * (Vector3.ONE - way) + way * where - Vector3.UP * 0.2, Vector3(0.14, 0.16, half * 2.0 - inset), timber, turn)

	## A storm lantern on a rod [x, y, z] and its light.
	func _lamp(l: Array) -> void:
		var at := Vector3(l[0], l[1], l[2])
		b.pole(at + Vector3.UP * 0.2, at + Vector3.UP * (float(l[3]) if l.size() > 3 else 0.55), 0.03, "iron")
		var holder := Node3D.new()
		holder.name = "Lamp"
		holder.position = at
		stage.add_child(holder)
		Lamp.lantern(holder, Vector3.ZERO, 1.0, look.lamp, float(look.draw_m))

	## A lettered board {text, at, yaw, plate [w, h], px, unit, rods}. It reads from its own -Z. `rods`: how far up
	## its two hangers go.
	func _sign(s: Dictionary) -> void:
		var g := Props.group(stage, "Sign", ClimbLink._v3(s.at), float(s.get("yaw", 0.0)))
		var plate: Array = s.plate
		var k := Batch.new()
		k.box(Vector3.ZERO, Vector3(plate[0], plate[1], 0.07), str(s.get("finish", "nameplate")))
		for edge: float in [-1.0, 1.0]:
			k.box(Vector3(0, edge * (float(plate[1]) * 0.5 - 0.03), -0.04), Vector3(float(plate[0]) - 0.06, 0.03, 0.02), "brass_plate")
		k.box(Vector3(0, 0, 0.045), Vector3(float(plate[0]) + 0.1, float(plate[1]) + 0.1, 0.03), timber)
		if s.has("rods"):
			for side: float in [-1.0, 1.0]:
				k.pole(Vector3(side * float(plate[0]) * 0.4, float(plate[1]) * 0.5, 0.03), Vector3(side * float(plate[0]) * 0.4, float(plate[1]) * 0.5 + float(s.rods), 0.03), 0.03, "iron")
		k.emit(g, float(look.draw_m))
		var words := SurfaceText.make(g, str(s.text).format(fill), Vector3(0, 0, -0.045), int(s.get("px", 60)), Color(str(s.get("tint", "ffe4a6"))),
			float(s.get("unit", 0.005)), SurfaceText.PRINT)
		words.visibility_range_end = float(look.reading_m)

	func _prop(p: Dictionary) -> void:
		var item := PropLibrary.instance(str(p.key))
		if item == null:
			return
		stage.add_child(item)
		item.position = ClimbLink._v3(p.at)
		item.rotation_degrees.y = float(p.get("yaw", 0.0))
		for part in PropLibrary.meshes(item):
			part.visibility_range_end = float(look.reading_m)
		if p.has("solid"):
			var size: Array = p.solid
			_solid(item.position + Vector3.UP * float(size[1]) * 0.5, Vector3(size[0], size[1], size[2]), Basis(Vector3.UP, item.rotation.y))

	## The live notice {at, yaw, plate, px, unit, rods}: the service writes BOARD NOW, DEPARTS 04 s and the rest on
	## both its faces (the riders in the car read its back). `rods`: how far up its two hangers go.
	func _board(s: Dictionary) -> void:
		var g := Props.group(stage, "Notice", ClimbLink._v3(s.at), float(s.get("yaw", 0.0)))
		var plate: Array = s.plate
		var k := Batch.new()
		k.box(Vector3.ZERO, Vector3(float(plate[0]) + 0.08, float(plate[1]) + 0.08, 0.04), "iron")
		for face: float in [-1.0, 1.0]:
			k.box(Vector3(0, 0, face * 0.028), Vector3(plate[0], plate[1], 0.02), "nameplate")
		if s.has("rods"):
			for side: float in [-1.0, 1.0]:
				k.pole(Vector3(side * float(plate[0]) * 0.4, float(plate[1]) * 0.5, 0), Vector3(side * float(plate[0]) * 0.4, float(plate[1]) * 0.5 + float(s.rods), 0), 0.03, "iron")
		k.emit(g, float(look.draw_m))
		for face: float in [-1.0, 1.0]:
			var words := SurfaceText.make(g, "BOARD NOW", Vector3(0, 0, face * 0.042), int(s.get("px", 56)), Color("ffbe62"), float(s.get("unit", 0.0042)), SurfaceText.PRINT)
			if face > 0.0:
				words.rotation.y = 0.0
			words.shaded = false
			words.visibility_range_end = float(look.board_m)
			(stage.get_meta("boards") as Array).append(words)

	## The signal lamp [x, y, z]: green while a car stands here, amber while it stands at the far end, red on the way.
	func _signal(at: Array) -> void:
		var where := Vector3(at[0], at[1], at[2])
		b.box(where + Vector3.UP * 0.02, Vector3(0.2, 0.3, 0.14), "iron")
		var lens := MeshInstance3D.new()
		lens.name = "Signal"
		lens.mesh = Props.unit_sphere()
		lens.scale = Vector3.ONE * 0.13
		lens.position = where + Vector3.UP * 0.02
		lens.material_override = Mats.get_mat("lamp_amber")
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stage.add_child(lens)
		stage.set_meta("signal", lens)

	## The walk mesh. `walk` rows are rectangles {rect [x0, z0, x1, z1], y (one height, or [at the low x or z, at
	## the high one]), axis "x"|"z" for a slope}. Every rectangle is split on every other one's edges, so two that
	## touch share whole edges and the mesh is one piece; `seam` joins the stair foot to the ground's mesh.
	func _navigation() -> void:
		var pieces: Array = spec.get("walk", [])
		if pieces.is_empty():
			return
		var xs := {}
		var zs := {}
		for p: Dictionary in pieces:
			var r: Array = p.rect
			xs[snappedf(float(r[0]), 0.001)] = true
			xs[snappedf(float(r[2]), 0.001)] = true
			zs[snappedf(float(r[1]), 0.001)] = true
			zs[snappedf(float(r[3]), 0.001)] = true
		var all_x: Array = xs.keys()
		var all_z: Array = zs.keys()
		all_x.sort()
		all_z.sort()
		var verts := PackedVector3Array()
		var index := {}
		var polys: Array[PackedInt32Array] = []
		var layers := 1 << (int(spec.layer) - 1)
		for p: Dictionary in pieces:
			var r: Array = p.rect
			var ys: Array = p.y if p.y is Array else [p.y, p.y]
			var axis := str(p.get("axis", ""))
			var px := all_x.filter(func(v: float) -> bool: return v >= float(r[0]) - 0.0005 and v <= float(r[2]) + 0.0005)
			var pz := all_z.filter(func(v: float) -> bool: return v >= float(r[1]) - 0.0005 and v <= float(r[3]) + 0.0005)
			for i in px.size() - 1:
				for j in pz.size() - 1:
					var quad := PackedInt32Array()
					for corner: Array in [[px[i], pz[j]], [px[i + 1], pz[j]], [px[i + 1], pz[j + 1]], [px[i], pz[j + 1]]]:
						var u := 0.0
						if axis == "x":
							u = inverse_lerp(float(r[0]), float(r[2]), corner[0])
						elif axis == "z":
							u = inverse_lerp(float(r[1]), float(r[3]), corner[1])
						var v := Vector3(corner[0], lerpf(float(ys[0]), float(ys[1]), u), corner[1])
						var key := Vector3i(roundi(v.x * 200.0), roundi(v.y * 200.0), roundi(v.z * 200.0))
						if not index.has(key):
							index[key] = verts.size()
							verts.append(v)
						quad.append(index[key])
					polys.append(quad)
			_zone(p, r, ys)
		var mesh := NavigationMesh.new()
		var map := stage.get_world_3d().navigation_map if stage.is_inside_tree() else RID()
		if map.is_valid():
			mesh.cell_size = NavigationServer3D.map_get_cell_size(map)
			mesh.cell_height = NavigationServer3D.map_get_cell_height(map)
		mesh.vertices = verts
		for quad: PackedInt32Array in polys:
			mesh.add_polygon(quad)
		var region := NavigationRegion3D.new()
		region.name = "Navigation"
		region.navigation_layers = layers
		region.navigation_mesh = mesh
		stage.add_child(region)
		if spec.has("seam"):
			var link := NavigationLink3D.new()
			link.name = "Seam"
			link.start_position = ClimbLink._v3(spec.seam[0])
			link.end_position = ClimbLink._v3(spec.seam[1])
			link.navigation_layers = layers
			link.bidirectional = true
			stage.add_child(link)

	## Whoever stands on a piece of the walk area is in the zone below it.
	func _zone(p: Dictionary, r: Array, ys: Array) -> void:
		var margin := float(look.zone_margin_m)
		var low := minf(float(ys[0]), float(ys[1])) - 0.3
		var high := maxf(float(ys[0]), float(ys[1])) + float(look.zone_above_m)
		var zone := ZoneVolume.new()
		zone.name = "Zone"
		zone.zone_id = StringName(str(spec.zone))
		zone.roam = bool(spec.get("roam", false))
		zone.size = Vector3(float(r[2]) - float(r[0]) + margin * 2.0, high - low, float(r[3]) - float(r[1]) + margin * 2.0)
		zone.position = Vector3((float(r[0]) + float(r[2])) * 0.5, low + 0.5, (float(r[1]) + float(r[3])) * 0.5)
		stage.add_child(zone)
