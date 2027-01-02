class_name FlakLine
extends Node3D
## UPDATE 29 (T-394): the flak line on Map 0 (data/gravelight/flak_line.json; docs/u29/t394_flak_line.md). Three flak
## emplacements (FlakEmplacement) a player or a squad bot buys with Scrip; a bought one has its own crew, stays for
## the match and fires by itself on the airship TOTENVOGEL every time it comes. This node is their holder
## ("FlakLine" under the map, the same path on every peer; MapRoot attaches it at map load) and the rules as pure
## functions over the table, so the emplacements, the encounter, the bots and the tests all ask the same ones. Every
## function takes the table as `c` (empty = the live table) so a test can feed its own numbers.
##
## Online: the host sells (Economy.spend on the host, as every purchase) and owns every hit (JetTargets.hit on the
## host's own parts); a bought emplacement is a GameState flag (flag_prefix + id), so it reaches clients and late
## joiners with the state snapshot; every peer aims and draws its own tracers and bursts from the same rule.

const TABLE_PATH: String = "res://data/gravelight/flak_line.json"
const GROUP: StringName = &"flak_line"
const SHIP_GROUP: StringName = &"totenvogel"
const R = preload("res://gravelight/enemies/totenvogel/totenvogel_rules.gd")

static var _cfg: Dictionary = {}

var guns: Array[FlakEmplacement] = []
var cut_by_region: Dictionary = {}   # region name -> polygons cut round the emplacements (every NavigationRegion3D of the map)
var hinted: bool = false          # the none-bought hint was shown this match
var crewed_said: bool = false     # the Tower's "crewed" line was said this match


# ================================================================== the table

static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GLData.load_json(TABLE_PATH)
	return _cfg


## Reads the table again (the tuning panel's reload, a test that changed the file).
static func reload() -> void:
	_cfg = {}


static func _c(c: Dictionary) -> Dictionary:
	return c if not c.is_empty() else cfg()


static func sec(name: String, c: Dictionary = {}) -> Dictionary:
	var v: Variant = _c(c).get(name, {})
	return v if v is Dictionary else {}


static func price(c: Dictionary = {}) -> int:
	return int(_c(c).get("price", 4000))


static func rows(c: Dictionary = {}) -> Array:
	var v: Variant = _c(c).get("emplacements", [])
	return v if v is Array else []


static func flag_of(id: String, c: Dictionary = {}) -> StringName:
	return StringName(str(_c(c).get("flag_prefix", "flak_line_")) + id)


## A line of the flak line's own ({speaker, text}); {} when the id is not one.
static func line(id: String, c: Dictionary = {}) -> Dictionary:
	var v: Variant = sec("lines", c).get(id, {})
	return v if v is Dictionary else {}


## The ids of the emplacements `flags` (GameState.flags, a client's copy of them) says are bought.
static func bought_ids(flags: Dictionary, c: Dictionary = {}) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for row: Variant in rows(c):
		var id: String = str((row as Dictionary).get("id", ""))
		if bool(flags.get(flag_of(id, c), false)):
			out.append(id)
	return out


## The Tower's line on the siren for `n` bought guns.
static func siren_line(n: int, c: Dictionary = {}) -> String:
	var l: Array = sec("tell", c).get("siren_lines", [])
	return str(l[clampi(n, 0, l.size() - 1)]) if not l.is_empty() else ""


## Damage a second one gun does while it bears and every shell bursts on its part (before armour).
static func nominal_dps(c: Dictionary = {}) -> float:
	var g: Dictionary = sec("gun", c)
	var n: int = maxi(1, int(g.get("salvo", 4)))
	return float(n) * float(g.get("damage", 10.5)) / maxf(0.05, float(g.get("salvo_gap_s", 2.6)) + float(n - 1) * float(g.get("shell_gap_s", 0.12)))


## The factor on a shell's damage against a ship scaled for `humans`: the ship's own health scale for that count over
## the one-human row (TotenvogelRules.part_hp; the same for every kind of part), so three guns do the same share of
## it at any human count. 1 with gun.damage_follows_ship_hp off.
static func damage_scale(humans: int, c: Dictionary = {}) -> float:
	if not bool(sec("gun", c).get("damage_follows_ship_hp", true)):
		return 1.0
	var one: float = R.part_hp(&"gondola", 1)
	return R.part_hp(&"gondola", maxi(1, humans)) / one if one > 0.0 else 1.0


# ================================================================== the gun's rule (pure)

## The kind of part the guns go for in `phase` (the phase's own end kind: turrets, engines, gas cells, the gondola).
static func phase_kind(phase: int, tv: Dictionary = {}) -> StringName:
	if phase >= R.DOWN:
		return &""
	return StringName(str(R.phase_cfg(phase, tv).get("end_kind", "")))


## Degrees over the horizon from `from` to `to`.
static func elevation_deg(from: Vector3, to: Vector3) -> float:
	var d: Vector3 = to - from
	return rad_to_deg(atan2(d.y, maxf(0.001, Vector2(d.x, d.z).length())))


## Can a gun at `from` bear on `to` (inside its range and its mount's arc)?
static func bears(from: Vector3, to: Vector3, c: Dictionary = {}) -> bool:
	var g: Dictionary = sec("gun", c)
	if from.distance_to(to) > float(g.get("range_m", 1000.0)):
		return false
	var e: float = elevation_deg(from, to)
	return e >= float(g.get("min_elev_deg", 4.0)) and e <= float(g.get("max_elev_deg", 84.0))


## The part a gun at `from` takes in `phase`: a live part of the phase's kind it can bear on; one a searchlight holds
## (`lit`: (part) -> bool) first, else the nearest. `parts`: the ship's parts (anything with kind, is_alive() and a
## global_position). null when there is none.
static func pick(from: Vector3, parts: Array, phase: int, lit: Callable = Callable(), c: Dictionary = {}, tv: Dictionary = {}) -> Node3D:
	var kind: StringName = phase_kind(phase, tv)
	if kind == &"":
		return null
	var beam_first: bool = bool(sec("targets", c).get("beam_first", true))
	var best: Node3D = null
	var best_d: float = INF
	var best_lit: bool = false
	for v: Variant in parts:
		var p: Node3D = (v if is_instance_valid(v) else null) as Node3D
		if p == null or not is_instance_valid(p) or StringName(str(p.get(&"kind"))) != kind or not bool(p.call(&"is_alive")):
			continue
		var at: Vector3 = p.global_position
		if not bears(from, at, c):
			continue
		var is_lit: bool = beam_first and lit.is_valid() and bool(lit.call(p))
		var d: float = from.distance_squared_to(at)
		if (is_lit and not best_lit) or (is_lit == best_lit and d < best_d):
			best = p
			best_d = d
			best_lit = is_lit
	return best


## A shell's offset from its aim point at the target (a seeded disc of spread_m): `r01`, `a01` two rolls in 0..1.
static func scatter(r01: float, a01: float, right: Vector3, up: Vector3, c: Dictionary = {}) -> Vector3:
	var s: float = float(sec("gun", c).get("spread_m", 6.0)) * sqrt(clampf(r01, 0.0, 1.0))
	var a: float = TAU * a01
	return (right * cos(a) + up * sin(a)) * s


## Does a shell's flight from `p0` to `p1` burst on a part at `part_pos` of hit volume `part_r`?
static func bursts_on(p0: Vector3, p1: Vector3, part_pos: Vector3, part_r: float, c: Dictionary = {}) -> bool:
	var reach: float = part_r + float(sec("gun", c).get("burst_m", 7.0))
	return Geometry3D.get_closest_point_to_segment(part_pos, p0, p1).distance_to(part_pos) <= reach


# ================================================================== the navmesh round an emplacement (pure)
# Map 0 is not regenerated for the emplacements, so its baked navmesh runs straight through them: a zombie whose
# path crossed a ring within a metre of its middle hung on it for 10 s and was recycled as stuck (probe_flak_walk).
# At map load each emplacement's footprint is cut out of a copy of the regions' navmeshes instead: no file changes,
# every path goes round.

## The hole an emplacement makes: a polygon of `sides` whose flats lie `r` from `center` (x, z).
static func nav_hole(center: Vector2, r: float, sides: int) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var n: int = maxi(3, sides)
	var rr: float = r / cos(PI / float(n))
	for i: int in n:
		var a: float = TAU * (float(i) + 0.5) / float(n)
		out.append(center + Vector2(cos(a), sin(a)) * rr)
	return out


## `polys` (index lists into `verts`) with the convex `hole` (x, z) cut out of every polygon within `y_tol` of height
## `y`. Returns {"verts", "polys", "cut": the polygons it touched}. New corners are made only on the hole's outline
## and where it crosses an edge (the same point for both neighbours), so every shared edge still has both its ends.
static func cut_polys(verts: PackedVector3Array, polys: Array, hole: PackedVector2Array, y: float, y_tol: float) -> Dictionary:
	var out_verts: PackedVector3Array = verts.duplicate()
	var out_polys: Array = []
	var made: Dictionary = {}   # a new corner's key -> its index
	var lo: Vector2 = hole[0]
	var hi: Vector2 = hole[0]
	var mid: Vector2 = Vector2.ZERO
	for h: Vector2 in hole:
		lo = lo.min(h)
		hi = hi.max(h)
		mid += h / float(hole.size())
	var cut: int = 0
	for pv: Variant in polys:
		var poly: PackedInt32Array = pv
		var p2: PackedVector2Array = PackedVector2Array()
		var plo: Vector2 = Vector2(INF, INF)
		var phi: Vector2 = Vector2(-INF, -INF)
		var near_y: bool = false
		for idx: int in poly:
			var v: Vector3 = verts[idx]
			var q: Vector2 = Vector2(v.x, v.z)
			p2.append(q)
			plo = plo.min(q)
			phi = phi.max(q)
			near_y = near_y or absf(v.y - y) <= y_tol
		if not near_y or plo.x > hi.x or phi.x < lo.x or plo.y > hi.y or phi.y < lo.y or poly.size() < 3 or Geometry2D.intersect_polygons(p2, hole).is_empty():
			out_polys.append(poly)
			continue
		cut += 1
		var cw: bool = Geometry2D.is_polygon_clockwise(p2)
		var plane: Plane = Plane(verts[poly[0]], verts[poly[1]], verts[poly[2]])
		var flat_y: float = verts[poly[0]].y
		var local: Dictionary = {}
		for k: int in poly.size():
			local[_nav_key(p2[k])] = poly[k]
		var pieces: Array = []   # of PackedVector2Array
		var rest: Array = Geometry2D.clip_polygons(p2, hole)
		var ringed: bool = false
		for r: Variant in rest:
			if Geometry2D.is_polygon_clockwise(r):
				ringed = true
		if ringed:
			pieces = _nav_annulus(p2, hole, mid)
		else:
			for r2: Variant in rest:
				var convex: Array = Geometry2D.decompose_polygon_in_convex(r2)
				if convex.is_empty():
					var tri: PackedInt32Array = Geometry2D.triangulate_polygon(r2)
					for t: int in range(0, tri.size() - 2, 3):
						convex.append(PackedVector2Array([(r2 as PackedVector2Array)[tri[t]], (r2 as PackedVector2Array)[tri[t + 1]], (r2 as PackedVector2Array)[tri[t + 2]]]))
				pieces.append_array(convex)
		for piece: Variant in pieces:
			var pts: PackedVector2Array = piece
			if pts.size() < 3 or absf(_nav_area(pts)) < 0.0005:   # literal-ok: a sliver of under 5 cm2 is no floor
				continue
			if Geometry2D.is_polygon_clockwise(pts) != cw:
				pts.reverse()
			var ids: PackedInt32Array = PackedInt32Array()
			for q2: Vector2 in pts:
				var key: Vector2i = _nav_key(q2)
				if local.has(key):
					ids.append(int(local[key]))
				elif made.has(key):
					ids.append(int(made[key]))
				else:
					var vy: float = flat_y
					if absf(plane.normal.y) > 0.01:   # literal-ok: not a wall
						vy = (plane.d - plane.normal.x * q2.x - plane.normal.z * q2.y) / plane.normal.y
					made[key] = out_verts.size()
					ids.append(out_verts.size())
					out_verts.append(Vector3(q2.x, vy, q2.y))
			out_polys.append(ids)
	return {"verts": out_verts, "polys": out_polys, "cut": cut}


static func _nav_key(q: Vector2) -> Vector2i:
	return Vector2i(roundi(q.x * 1000.0), roundi(q.y * 1000.0))   # literal-ok: corners are told apart to the millimetre


static func _nav_area(pts: PackedVector2Array) -> float:
	var a: float = 0.0
	for i: int in pts.size():
		a += pts[i].cross(pts[(i + 1) % pts.size()])
	return a * 0.5


## The triangles between a convex polygon and a convex hole strictly inside it (both walked by angle round `mid`).
static func _nav_annulus(outer: PackedVector2Array, hole: PackedVector2Array, mid: Vector2) -> Array:
	var o: Array = Array(outer)
	var h: Array = Array(hole)
	var by_angle: Callable = func(a: Vector2, b: Vector2) -> bool: return (a - mid).angle() < (b - mid).angle()
	o.sort_custom(by_angle)
	h.sort_custom(by_angle)
	var no: int = o.size()
	var nh: int = h.size()
	var out: Array = []
	var i: int = 0
	var j: int = 0
	while i < no or j < nh:
		var next_o: float = ((o[(i + 1) % no] as Vector2) - mid).angle() + (TAU if i + 1 >= no else 0.0)
		var next_h: float = ((h[(j + 1) % nh] as Vector2) - mid).angle() + (TAU if j + 1 >= nh else 0.0)
		if j >= nh or (i < no and next_o <= next_h):
			out.append(PackedVector2Array([o[i % no], o[(i + 1) % no], h[j % nh]]))
			i += 1
		else:
			out.append(PackedVector2Array([h[j % nh], o[i % no], h[(j + 1) % nh]]))
			j += 1
	return out


## Cuts every emplacement's footprint out of the map's navigation regions (copies: the baked resources stay as they
## are). Returns the polygons touched.
func cut_navmesh() -> int:
	var m: Dictionary = sec("model")
	if not bool(m.get("nav_cut", true)):
		return 0
	var r: float = float(m.get("ring_r_m", 2.6)) + float(m.get("bag_w_m", 0.45)) + float(m.get("nav_margin_m", 0.4))
	var total: int = 0
	cut_by_region.clear()
	for c: Node in get_parent().get_children():
		var region: NavigationRegion3D = c as NavigationRegion3D
		if region == null or region.navigation_mesh == null:
			continue
		var nm: NavigationMesh = region.navigation_mesh
		var verts: PackedVector3Array = nm.get_vertices()
		var polys: Array = []
		for i: int in nm.get_polygon_count():
			polys.append(nm.get_polygon(i))
		var inv: Transform3D = region.global_transform.affine_inverse()
		var touched: int = 0
		for g: FlakEmplacement in guns:
			var at: Vector3 = inv * g.global_position
			var res: Dictionary = cut_polys(verts, polys, nav_hole(Vector2(at.x, at.z), r, int(m.get("nav_sides", 8))), at.y, float(m.get("nav_y_tol_m", 0.6)))
			verts = res["verts"]
			polys = res["polys"]
			touched += int(res["cut"])
		if touched > 0:
			var copy: NavigationMesh = nm.duplicate() as NavigationMesh
			copy.clear_polygons()
			copy.set_vertices(verts)
			for p: Variant in polys:
				copy.add_polygon(p)
			region.navigation_mesh = copy
			total += touched
			cut_by_region[String(region.name)] = touched
	return total


# ================================================================== the holder

## MapRoot: spawns the table's emplacements on the map that has them (every peer, the same names and paths).
static func attach(map: Node) -> FlakLine:
	var c: Dictionary = cfg()
	var mid: Variant = map.get("map_id")
	var map_id: String = String(mid) if mid != null else String(GameState.map_id)
	if c.is_empty() or str(c.get("map", "")) != map_id or rows(c).is_empty():
		return null
	var fl: FlakLine = FlakLine.new()
	fl.name = "FlakLine"
	map.add_child(fl)
	return fl


static func find(tree: SceneTree) -> FlakLine:
	if tree == null:
		return null
	for n: Node in tree.get_nodes_in_group(GROUP):
		if n is FlakLine:
			return n
	return null


## The airship in the sky right now (null when none): the node in the group the ship joins.
static func ship_of(tree: SceneTree) -> Node3D:
	if tree == null:
		return null
	for n: Node in tree.get_nodes_in_group(SHIP_GROUP):
		if n is Node3D and is_instance_valid(n) and not n.is_queued_for_deletion():
			return n as Node3D
	return null


func _ready() -> void:
	add_to_group(GROUP)
	for row: Variant in rows():
		var e: FlakEmplacement = FlakEmplacement.new()
		e.spot = row as Dictionary
		e.name = "Flak_%s" % str((row as Dictionary).get("id", str(guns.size())))
		add_child(e)
		guns.append(e)
	var t0: int = Time.get_ticks_usec()
	var cut: int = cut_navmesh()
	print("[flakline] %d emplacements on the map; %d navmesh polygons cut round them in %.1f ms %s" % [guns.size(), cut, float(Time.get_ticks_usec() - t0) / 1000.0, str(cut_by_region)])
	GLConsole.register("flakline", _cmd, "flakline [status|buy <id|all>]: the flak emplacements (T-394)")


func _exit_tree() -> void:
	if GLConsole.get("_commands") is Dictionary:
		var cmds: Dictionary = GLConsole.get("_commands")
		if cmds.has("flakline") and (cmds["flakline"]["fn"] as Callable).get_object() == self:
			cmds.erase("flakline")


func gun_by_id(id: String) -> FlakEmplacement:
	for g: FlakEmplacement in guns:
		if g.spot_id == id:
			return g
	return null


func bought_count() -> int:
	var n: int = 0
	for g: FlakEmplacement in guns:
		if g.bought:
			n += 1
	return n


func unbought() -> Array[FlakEmplacement]:
	var out: Array[FlakEmplacement] = []
	for g: FlakEmplacement in guns:
		if not g.bought:
			out.append(g)
	return out


## Every peer, when an emplacement was just bought (not a late joiner's catch-up): the Tower says so once a match.
func on_bought(_gun: FlakEmplacement) -> void:
	if crewed_said:
		return
	crewed_said = true
	var enc: TotenvogelEncounter = TotenvogelEncounter.find(get_tree())
	var id: String = str(sec("tell").get("crewed_line", ""))
	if enc != null and id != "":
		enc.say(id)


## The encounter, every peer, when a visit begins: the Tower counts the guns on the siren; with none bought the
## players get the hint once a match.
func on_visit(enc: TotenvogelEncounter) -> void:
	var tell: Dictionary = sec("tell")
	enc.at(float(tell.get("siren_line_at", 13.0)), func() -> void:
		var n: int = bought_count()
		var id: String = siren_line(n)
		if id != "":
			enc.say(id)
		if n == 0 and not hinted:
			hinted = true
			var hud: Node = get_tree().get_first_node_in_group(&"hud")
			var text: String = str(tell.get("hint", ""))
			if hud != null and hud.has_method(&"show_banner") and text != "":
				hud.call(&"show_banner", text, float(tell.get("hint_s", 8.0))))


## Dev launcher / smokes (host): every emplacement (or the first `n`) crewed at no charge. Returns how many are bought.
static func dev_buy(tree: SceneTree, n: int = -1) -> int:
	var fl: FlakLine = find(tree)
	if fl == null or not Net.is_authority():
		return 0
	var left: int = n if n >= 0 else fl.guns.size()
	for g: FlakEmplacement in fl.guns:
		if left <= 0:
			break
		if not g.bought:
			g.buy(0)
		left -= 1
	return fl.bought_count()


func _cmd(a: PackedStringArray) -> String:
	var what: String = a[0] if not a.is_empty() else "status"
	if what == "buy":
		if not Net.is_authority():
			return "Only the host crews an emplacement from the console."
		var which: String = a[1] if a.size() > 1 else "all"
		for g: FlakEmplacement in guns:
			if (which == "all" or g.spot_id == which) and not g.bought:
				g.buy(0)
	var out: PackedStringArray = PackedStringArray()
	for g2: FlakEmplacement in guns:
		out.append("%s %s at %s: %d shells, %d bursts on a part, %.0f damage" % [g2.spot_id, "crewed" if g2.bought else "for sale (%d)" % price(),
			str(g2.global_position.round()), g2.shots, g2.shell_hits, g2.damage_done])
	return "Flak line: " + "; ".join(out)
