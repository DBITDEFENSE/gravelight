class_name InnTown
extends Node3D
## T-603 / T-604: what stands behind the Inn (the owner, 28 December: "make the stable much bigger, and make the
## building for the bank and train station bigger, add two stores and a town hall. add a dog house with a dog in it"):
##   the great barn against the stable's east side, two big doors, six stalls, two horses;
##   the savings bank's stone hall (T-627: on the square; the old shed in the yard keeps the firewood again);
##   the station's waiting hall beside the parcels office (One Front only: the train stops there);
##   MERCHANT (power-ups) and GUNSMITH (chalks, ammunition), and the town hall: its bell and the board of the
##   bosses to come; Bruno's house.
## Built at load on every peer from the same code; the walls are cut out of the walk mesh by TransitSite.finish, so
## the map's scene is not touched. World coordinates throughout. Prices: data/gravelight/inn_town.json.

const Site := preload("res://gravelight/world/transit_site.gd")
const T: float = 0.26
const BARN := Rect2(25.65, 19.2, 10.75, 14.7)
const BARN_MID := Vector3(31, 1, 27)
const BANK := Rect2(-7.75, 49.4, 6.9, 11.5)
const HALL := Rect2(49.2, 41.2, 8.7, 7.8)
const STORE := Rect2(40.2, 41.2, 5.6, 6.4)
const GUNS := Rect2(40.2, 20.2, 6.3, 5.8)
const WAIT := Rect2(8.6, 57.2, 8.4, 6.0)

var map: MapRoot
var horses: Array[HorseRig] = []
var board: Label3D
var dog: FarmDog
var shelves: Array[TownShelf] = []
var _board_t: float = 0.0
var _horse_dt: float = 0.0
var _horse_n: int = 0
## T-606: where the carpenter is at work: the town itself, or a plot (see _plot).
var here: Node3D = self
var plots: Dictionary = {}


static func table() -> Dictionary:
	return GLData.load_json("res://data/gravelight/inn_town.json")


static func build(root: MapRoot) -> InnTown:
	var town: InnTown = InnTown.new()
	town.name = "InnTown"
	town.map = root
	root.add_child(town)
	TownGround.build(root)
	town._barn()
	town._plot("bank", BANK)   # T-627: on the square beside the town hall (it stood round the old shed in the Inn's yard)
	town._bank_hall()
	town.here = town
	town._woodshed()
	if root.has_node("Stations"):
		town._plot("wait", WAIT)
		town._waiting_hall()
	town._plot("store", STORE)
	town._general_store()
	town._plot("guns", GUNS)
	town._gunsmith()
	town._plot("hall", HALL)
	town._town_hall()
	town.here = town
	town._dog()
	TownHouses.build(town)
	TownDress.build(town)   # T-605: the signs, the street's furniture, Christmas
	print("[InnTown] drawn in few pieces: %s" % str(TownBatch.gather(town)))
	var began: int = Time.get_ticks_usec()
	var flush: int = BatchSettle.apply(root)
	print("[BatchSettle] %d corners moved in %.0f ms" % [flush, float(Time.get_ticks_usec() - began) * 0.001])
	town._keep_snow_out()
	town._mark.call_deferred()
	return town


## T-606: a building is written where it first stood (its Rect2 and every number in it) and set down in the town by its
## plot: inn_town.json plots.<key> [x, z of its middle, degrees it is turned]. A quarter turn at a time: the walk
## mesh is cut along the world's axes.
func _plot(key: String, r: Rect2) -> void:
	var row: Array = table()["plots"][key]
	here = Node3D.new()
	here.name = "Plot_" + key
	here.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(row[2]))), Vector3(float(row[0]), 0, float(row[1]))) * Transform3D(Basis.IDENTITY, -Vector3(r.get_center().x, 0, r.get_center().y))
	add_child(here)
	plots[key] = here


## A point given where a building was drawn, in the world.
func spot(key: String, p: Vector3) -> Vector3:
	return (plots[key] as Node3D).transform * p if plots.has(key) else p


# ---------------------------------------------------------------- the carpenter

## One storey of walls round `r`. openings: [side n/s/w/e, centre along the wall, width, sill, lintel, kind door/window/open].
func _walls(g: Node3D, r: Rect2, y0: float, h: float, key: String, openings: Array, skip: String = "") -> void:
	for side: String in ["n", "s", "w", "e"]:
		if skip.contains(side):
			continue
		var along_x: bool = side == "n" or side == "s"
		var a: float = r.position.x if along_x else r.position.y + T
		var b: float = r.end.x if along_x else r.end.y - T
		var face: float = r.position.y if side == "n" else (r.end.y - T if side == "s" else (r.position.x if side == "w" else r.end.x - T))
		var cuts: Array = openings.filter(func(o: Array) -> bool: return str(o[0]) == side)
		cuts.sort_custom(func(p: Array, q: Array) -> bool: return float(p[1]) < float(q[1]))
		var at: float = a
		for o: Array in cuts:
			var c0: float = float(o[1]) - float(o[2]) * 0.5
			var c1: float = float(o[1]) + float(o[2]) * 0.5
			_slab(g, along_x, face, at, c0, y0, h, key, true)
			if float(o[3]) > y0 + 0.02:
				_slab(g, along_x, face, c0, c1, y0, float(o[3]), key, true)
			if float(o[4]) < h - 0.02:
				_slab(g, along_x, face, c0, c1, float(o[4]), h, key, false)
			_trim(g, along_x, face, c0, c1, maxf(y0, float(o[3])), float(o[4]), str(o[5]), side)
			at = c1
		_slab(g, along_x, face, at, b, y0, h, key, true)


func _slab(g: Node3D, along_x: bool, face: float, u0: float, u1: float, y0: float, y1: float, key: String, nav: bool) -> void:
	if u1 - u0 < 0.02 or y1 - y0 < 0.02:
		return
	var lo: Vector3 = Vector3(u0, y0, face) if along_x else Vector3(face, y0, u0)
	var hi: Vector3 = Vector3(u1, y1, face + T) if along_x else Vector3(face + T, y1, u1)
	_solid(g, lo, hi, key, nav and y0 < 1.0)


func _solid(g: Node3D, lo: Vector3, hi: Vector3, key: String, nav: bool = true) -> void:
	if key != "":
		Props.block(g, lo, hi, key)
	Site.solid(here, (lo + hi) * 0.5, hi - lo, nav)
	if nav:
		var box: Node = here.get_node("Structure")
		box.get_child(box.get_child_count() - 1).set_meta("stage", true)   # TransitSite.weld tidies the cut's edges


func _trim(g: Node3D, along_x: bool, face: float, u0: float, u1: float, y0: float, y1: float, kind: String, side: String) -> void:
	var north: bool = side == "n" or side == "w"
	var out: float = face - 0.05 if north else face - 0.012
	var w: float = T + 0.062   # (proud of the plaster inside too: flush, the two flashed)
	for u: float in [u0 - 0.1, u1]:
		Props.block(g, _p(along_x, out, u, y0), _p(along_x, out + w, u + 0.1, y1 + 0.1), "beam")
	Props.block(g, _p(along_x, out, u0, y1), _p(along_x, out + w, u1, y1 + 0.12), "beam")
	if kind != "window":
		return
	var mid: float = face + T * 0.5
	Props.block(g, _p(along_x, mid - 0.015, u0, y0), _p(along_x, mid + 0.015, u1, y1), "window_lit", false)
	Site.solid(here, (_p(along_x, mid - 0.04, u0, y0) + _p(along_x, mid + 0.04, u1, y1)) * 0.5, (_p(along_x, mid + 0.04, u1, y1) - _p(along_x, mid - 0.04, u0, y0)), false)
	Props.block(g, _p(along_x, out - 0.04, u0 - 0.12, y0 - 0.08), _p(along_x, out + w + 0.04, u1 + 0.12, y0), "beam")
	var n: int = maxi(1, int((u1 - u0) / 0.5))
	for i: int in range(1, n):
		var u2: float = lerpf(u0, u1, float(i) / float(n))
		Props.block(g, _p(along_x, mid - 0.03, u2 - 0.02, y0), _p(along_x, mid + 0.03, u2 + 0.02, y1), "beam", false)
	Props.block(g, _p(along_x, mid - 0.03, u0, (y0 + y1) * 0.5 - 0.02), _p(along_x, mid + 0.03, u1, (y0 + y1) * 0.5 + 0.02), "beam", false)


func _p(along_x: bool, face: float, u: float, y: float) -> Vector3:
	return Vector3(u, y, face) if along_x else Vector3(face, y, u)


func _floor(g: Node3D, r: Rect2, key: String) -> void:
	Props.block(g, Vector3(r.position.x + 0.02, -0.02, r.position.y + 0.02), Vector3(r.end.x - 0.02, 0.06, r.end.y - 0.02), key, false)


func _ceiling(g: Node3D, r: Rect2, y: float, key: String) -> void:
	_solid(g, Vector3(r.position.x, y, r.position.y), Vector3(r.end.x, y + 0.14, r.end.y), key, false)


func _light(at: Vector3, energy: float = 1.6, reach: float = 8.0, tint: Color = Color("ffc88a")) -> void:
	var l: OmniLight3D = OmniLight3D.new()
	l.light_color = tint
	l.light_energy = energy * 2.2   # (the nights here are dark: a room you buy in has to read)
	l.omni_range = reach
	l.omni_attenuation = 1.2
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 27.0
	l.distance_fade_length = 9.0
	l.position = at
	here.add_child(l)


func _lamp(g: Node3D, at: Vector3, ceiling: float, energy: float = 1.6, reach: float = 8.0) -> void:
	Props.lantern(g, at, ceiling)
	_light(at - Vector3(0, 0.25, 0), energy, reach)


func _done(g: Node3D) -> void:
	Props.settle(g)
	Props.bake(g)


# ---------------------------------------------------------------- the great barn

func _barn() -> void:
	var g: Node3D = Props.group(here, "Barn", Vector3.ZERO)
	var r: Rect2 = BARN
	var h: float = 7.0
	_floor(g, r, "straw_floor")
	_walls(g, r, 0.0, h, "planks", [["n", 32.2, 4.0, 0.0, 3.3, "door"], ["e", 28.4, 4.2, 0.0, 3.5, "door"], ["e", 22.4, 1.5, 4.2, 5.4, "window"],
		["s", 30.6, 1.6, 4.2, 5.4, "window"], ["s", 34.0, 1.6, 4.2, 5.4, "window"], ["n", 32.2, 1.6, 4.6, 5.8, "window"]].filter(func(o: Array) -> bool: return not (str(o[0]) == "n" and float(o[3]) > 1.0)), "w")
	_solid(g, Vector3(r.position.x, 0, r.position.y), Vector3(r.position.x + T, h, 22.0), "planks")
	_ceiling(g, r, h, "planks")
	Props.gable_roof(g, Vector3(r.position.x + 0.2, h + 0.14, r.position.y - 0.5), Vector3(r.end.x + 0.6, h + 0.14, r.end.y + 0.45), 3.7, true)
	for x: float in [r.end.x + 0.02]:   # the gable's timber, and the hoist over the big door
		Props.block(g, Vector3(x, 3.75, 20.0), Vector3(x + 0.08, 3.95, 33.2), "beam")
		Props.block(g, Vector3(x, 6.7, 19.2), Vector3(x + 0.1, 7.0, 33.9), "beam")
		Props.block(g, Vector3(x, 7.9, 28.2), Vector3(x + 1.5, 8.1, 28.45), "beam")
		Props.cable(g, Vector3(x + 1.4, 7.9, 28.3), Vector3(x + 1.4, 5.6, 28.3), 0.0, 0.02, 2)
		for z: float in [19.35, 22.0, 24.6, 32.2, 33.7]:
			Props.block(g, Vector3(x, 0, z - 0.1), Vector3(x + 0.08, 7.0, z + 0.1), "beam")
	for s: float in [-1.0, 1.0]:   # the doors stand open against the wall
		Props.block(g, Vector3(r.end.x + 0.1, 0.05, 28.4 + s * 2.25 - (2.0 if s < 0 else 0.0)), Vector3(r.end.x + 0.17, 3.4, 28.4 + s * 2.25 + (2.0 if s > 0 else 0.0)), "wood_red")
		Props.block(g, Vector3(32.2 + s * 2.15 - (1.8 if s < 0 else 0.0), 0.05, r.position.y - 0.14), Vector3(32.2 + s * 2.15 + (1.8 if s > 0 else 0.0), 3.2, r.position.y - 0.07), "wood_red")
	# posts and tie beams
	for z: float in [22.2, 26.0, 29.8]:
		_solid(g, Vector3(28.45, 0, z - 0.13), Vector3(28.71, h, z + 0.13), "beam")
		Props.block(g, Vector3(r.position.x, h - 0.45, z - 0.12), Vector3(r.end.x, h - 0.15, z + 0.12), "beam")
		Props.obox(g, Vector3(29.2, h - 0.9, z), Vector3(1.5, 0.14, 0.14), "beam", Vector3(0, 0, 45))
	# a hay floor over the west stalls
	_solid(g, Vector3(r.position.x + 0.15, 3.2, 22.2), Vector3(28.6, 3.36, 29.9), "floorboards", false)
	for i: int in 9:
		Props.hay_bale(g, Vector3(26.5 + 0.95 * float(i % 2), 3.36 + (0.5 if i > 6 else 0.0), 22.9 + 0.95 * float(i / 2)), 90.0 if i % 3 == 0 else 4.0 * float(i))
	# the stalls: three on the west wall, three on the south
	for i: int in 3:
		_stall(g, Vector3(25.8, 0, 22.3 + 2.5 * float(i)), Vector3(28.4, 0, 24.75 + 2.5 * float(i)), true)
		_stall(g, Vector3(28.75 + 2.5 * float(i), 0, 31.2), Vector3(31.2 + 2.5 * float(i), 0, 33.6), false)
	for hs: Array in [["noriker", Vector3(27.0, 0.05, 26.05), -90.0], ["buckskin", Vector3(32.45, 0.05, 32.3), 0.0]]:
		var rig: HorseRig = HorseRig.new(str(hs[0]))
		rig.position = hs[1]
		rig.rotation.y = deg_to_rad(float(hs[2]))
		here.add_child(rig)
		horses.append(rig)
	# a feed corner by the north door
	_solid(g, Vector3(34.6, 0, 19.5), Vector3(36.1, 1.0, 21.4), "")
	for i: int in 6:
		Props.hay_bale(g, Vector3(35.0 + 0.72 * float(i % 2), 0.05 + 0.48 * float(i / 4), 19.85 + 0.55 * float((i / 2) % 2)), 0.0)
	Props.barrel(g, Vector3(28.6, 0.05, 20.0), 0.0)
	Props.sack(g, Vector3(29.4, 0.05, 19.9), 20.0)
	Props.sack(g, Vector3(29.9, 0.05, 20.2), -30.0)
	Props.wagon_wheel(g, Vector3(36.0, 0.9, 24.0), 0.62)
	_lamp(g, Vector3(32.2, 3.4, 22.6), h, 1.9, 10.0)
	_lamp(g, Vector3(32.2, 3.4, 28.4), h, 1.9, 10.0)
	_lamp(g, Vector3(27.0, 2.7, 25.9), 3.2, 1.0, 5.0)
	_done(g)


func _stall(g: Node3D, a: Vector3, b: Vector3, west: bool) -> void:
	Site.solid(here, (a + b) * 0.5 + Vector3.UP * 0.7, Vector3(b.x - a.x, 1.4, b.z - a.z))
	Props.block(g, Vector3(a.x, 0.05, a.z), Vector3(b.x, 0.12, b.z), "hay", false)
	for y: float in [0.25, 0.6, 0.95, 1.3]:
		if west:
			Props.block(g, Vector3(b.x - 0.07, y, a.z), Vector3(b.x, y + 0.22, b.z), "planks")
			Props.block(g, Vector3(a.x, y, b.z - 0.03), Vector3(b.x, y + 0.22, b.z + 0.03), "planks")
		else:
			Props.block(g, Vector3(a.x, y, a.z), Vector3(b.x, y + 0.22, a.z + 0.07), "planks")
			Props.block(g, Vector3(b.x - 0.03, y, a.z), Vector3(b.x + 0.03, y + 0.22, b.z), "planks")
	var trough: Vector3 = Vector3(a.x + 0.25, 0.8, (a.z + b.z) * 0.5) if west else Vector3((a.x + b.x) * 0.5, 0.8, b.z - 0.25)
	Props.obox(g, trough, Vector3(0.4, 0.3, 1.5) if west else Vector3(1.5, 0.3, 0.4), "furniture")
	Props.obox(g, trough + Vector3.UP * 0.14, Vector3(0.3, 0.12, 1.4) if west else Vector3(1.4, 0.12, 0.3), "hay")


# ---------------------------------------------------------------- the savings bank's hall

func _bank_hall() -> void:
	var g: Node3D = Props.group(here, "BankHall", Vector3.ZERO)
	var r: Rect2 = BANK
	var h: float = 5.2
	_floor(g, r, "tile_floor")
	_walls(g, r, 0.0, h, "stucco", [["n", -4.3, 2.6, 0.0, 3.1, "door"], ["e", 53.0, 2.2, 0.0, 2.7, "door"], ["w", 51.4, 1.3, 1.4, 3.6, "window"], ["w", 54.4, 1.3, 1.4, 3.6, "window"]])
	_ceiling(g, r, h, "stucco_trim")
	Props.block(g, Vector3(r.position.x - 0.1, h + 0.14, r.position.y - 0.1), Vector3(r.end.x + 0.1, h + 0.24, r.end.y + 0.1), "snow", false)
	for p: Array in [[Vector3(r.position.x - 0.12, h, r.position.y - 0.12), Vector3(r.end.x + 0.12, h + 0.75, r.position.y + 0.16)], [Vector3(r.position.x - 0.12, h, r.end.y - 0.16), Vector3(r.end.x + 0.12, h + 0.55, r.end.y + 0.12)],
			[Vector3(r.position.x - 0.12, h, r.position.y), Vector3(r.position.x + 0.16, h + 0.55, r.end.y)], [Vector3(r.end.x - 0.16, h, r.position.y), Vector3(r.end.x + 0.12, h + 0.55, r.end.y)]]:
		Props.block(g, p[0], p[1], "stucco_trim")
	Props.block(g, Vector3(r.position.x - 0.08, 0, r.position.y - 0.08), Vector3(-5.7, 0.8, r.position.y), "stone")
	Props.block(g, Vector3(-2.9, 0, r.position.y - 0.08), Vector3(r.end.x + 0.08, 0.8, r.position.y), "stone")
	# the portico: four columns and a pediment
	for x: float in [-7.2, -5.95, -2.65, -1.4]:
		_solid(g, Vector3(x - 0.24, 0, r.position.y - 1.05), Vector3(x + 0.24, 0.3, r.position.y - 0.57), "stone")
		Props.cyl(g, Vector3(x, 2.1, r.position.y - 0.81), 0.19, 3.6, "stucco_trim")
		Site.solid(here, Vector3(x, 2.1, r.position.y - 0.81), Vector3(0.36, 3.6, 0.36), false)
		Props.block(g, Vector3(x - 0.25, 3.9, r.position.y - 1.06), Vector3(x + 0.25, 4.1, r.position.y - 0.56), "stucco_trim")
	_solid(g, Vector3(r.position.x - 0.1, 4.1, r.position.y - 1.15), Vector3(r.end.x + 0.1, 4.6, r.position.y), "stucco_trim", false)
	Props.prism(g, Vector3(-4.3, 5.2, r.position.y - 0.6), Vector3(7.1, 1.2, 1.1), "stucco")
	Props.cyl(g, Vector3(-4.3, 5.1, r.position.y - 1.17), 0.34, 0.06, "gilt", Vector3(90, 0, 0))
	# the vault's round door on the west wall, and what a bank keeps in its hall
	var v: Node3D = Props.group(g, "Vault", Vector3(-1.17, 1.75, 55.0), 90.0)
	Props.cyl(v, Vector3(0, 0, -0.08), 1.22, 0.2, "steel", Vector3(90, 0, 0))
	Props.cyl(v, Vector3(0, 0, -0.22), 1.02, 0.14, "chrome_worn", Vector3(90, 0, 0))
	for i: int in 8:
		var a: float = TAU * float(i) / 8.0
		Props.cyl(v, Vector3(cos(a) * 1.1, sin(a) * 1.1, -0.2), 0.06, 0.08, "brass", Vector3(90, 0, 0))
		if i < 4:
			Props.obox(v, Vector3(0, 0, -0.38), Vector3(0.9, 0.05, 0.05), "brass", Vector3(0, 0, 45.0 * float(i)))
	Props.cyl(v, Vector3(0, 0, -0.34), 0.12, 0.16, "brass", Vector3(90, 0, 0))
	Props.block(g, Vector3(-4.85, 0.06, 49.9), Vector3(-3.75, 0.075, 56.3), "cloth_red", false)
	for z: float in [51.6, 53.4, 55.2]:
		for x: float in [-5.3, -3.3]:
			if x > -4.0 and z == 53.4:
				continue   # the side door's way
			Props.cyl(g, Vector3(x, 0.5, z), 0.035, 1.0, "brass")
			Props.cyl(g, Vector3(x, 0.08, z), 0.13, 0.05, "brass")
			Props.ball(g, Vector3(x, 1.03, z), Vector3(0.1, 0.1, 0.1), "brass")
	Props.cable(g, Vector3(-5.3, 0.93, 51.6), Vector3(-5.3, 0.93, 53.4), 0.12, 0.022, 6, "cloth_red")
	Props.cable(g, Vector3(-5.3, 0.93, 53.4), Vector3(-5.3, 0.93, 55.2), 0.12, 0.022, 6, "cloth_red")
	_solid(g, Vector3(-7.45, 0.06, 52.3), Vector3(-6.75, 0.86, 53.6), "walnut")
	Props.block(g, Vector3(-7.5, 0.86, 52.25), Vector3(-6.7, 0.92, 53.65), "felt_green")
	Props.block(g, Vector3(-7.2, 0.92, 52.7), Vector3(-6.95, 0.96, 53.1), "paper_old", false)
	for x: float in [-6.4, -2.2]:
		_lamp(g, Vector3(x, 3.5, 52.9), h, 1.5, 7.5)
	_done(g)
	_light(Vector3(-4.3, 3.3, r.position.y - 1.6), 1.4, 6.0)


## T-627: the shed by the yard's south-west corner that was the bank is a woodshed again: split logs along its walls, the block.
func _woodshed() -> void:
	var g: Node3D = Props.group(self, "Woodshed", Vector3(-4.5, 0, 58.8), 180.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6270
	for wall: Array in [[Vector3(0, 0, -0.95), 4.3, 0.0], [Vector3(-1.95, 0, 0.7), 1.7, 90.0], [Vector3(1.95, 0, 0.7), 1.7, 90.0]]:
		var stack: Node3D = Props.group(g, "Stack", wall[0], float(wall[2]))
		var n: int = int(float(wall[1]) / 0.19)
		for row: int in 8:
			for i: int in n - (row % 2):
				var x: float = -float(wall[1]) * 0.5 + 0.1 + 0.19 * (float(i) + 0.5 * float(row % 2))
				Props.cyl(stack, Vector3(x, 0.14 + 0.165 * float(row), rng.randf_range(-0.03, 0.03)), rng.randf_range(0.08, 0.098), 0.55, "pine" if rng.randf() < 0.7 else "beam", Vector3(90, 0, rng.randf_range(0, 40)))
		_solid_at(g.transform * stack.transform * AABB(Vector3(-float(wall[1]) * 0.5, 0, -0.3), Vector3(float(wall[1]), 1.4, 0.6)))
	Props.cyl(g, Vector3(0.7, 0.26, 0.6), 0.24, 0.52, "beam")
	Props.strut(g, Vector3(0.68, 0.5, 0.6), Vector3(0.98, 1.05, 0.72), 0.035, "walnut", true)
	Props.obox(g, Vector3(0.66, 0.54, 0.6), Vector3(0.05, 0.13, 0.22), "steel", Vector3(0, 20, 24))
	_done(g)
	for l: Node in map.get_node("Dressing").find_children("*", "Label3D", true, false):   # (the bank's name over its door)
		if (l as Label3D).text == "DARLEHENSKASSE":
			(l as Label3D).hide()


func _solid_at(b: AABB) -> void:
	Site.solid(self, b.get_center(), b.size, true)


# ---------------------------------------------------------------- the station's waiting hall

func _waiting_hall() -> void:
	var g: Node3D = Props.group(here, "WaitingHall", Vector3.ZERO)
	var r: Rect2 = WAIT
	var h: float = 5.4
	_floor(g, r, "tile_floor")
	_walls(g, r, 0.0, h, "brick", [["n", 13.0, 2.8, 0.0, 3.2, "door"], ["w", 60.4, 2.4, 0.0, 2.8, "door"], ["n", 10.2, 1.5, 1.1, 3.4, "window"], ["n", 15.7, 1.4, 1.1, 3.4, "window"],
		["s", 9.8, 1.1, 1.1, 3.4, "window"], ["s", 15.9, 1.1, 1.3, 3.4, "window"]])
	_ceiling(g, r, h, "wainscot")
	Props.gable_roof(g, Vector3(r.position.x - 0.5, h + 0.14, r.position.y - 0.6), Vector3(r.end.x + 0.3, h + 0.14, r.end.y + 0.5), 2.7, true)
	Props.block(g, Vector3(r.position.x - 0.06, 0, r.position.y - 0.06), Vector3(11.5, 0.7, r.position.y), "cellar_stone")
	Props.block(g, Vector3(14.5, 0, r.position.y - 0.06), Vector3(r.end.x, 0.7, r.position.y), "cellar_stone")
	Props.block(g, Vector3(r.position.x - 0.05, 3.85, r.position.y - 0.08), Vector3(r.end.x, 4.05, r.position.y), "stucco_trim")
	# the porch over the doors
	Props.obox(g, Vector3(13.0, 3.55, r.position.y - 0.75), Vector3(4.2, 0.1, 1.6), "zinc", Vector3(-8, 0, 0))
	for x: float in [11.1, 14.9]:
		_solid(g, Vector3(x - 0.08, 0, r.position.y - 1.45), Vector3(x + 0.08, 3.4, r.position.y - 1.29), "iron")
	# the hall's clock, out over the street
	Props.cyl(g, Vector3(13.0, 5.02, r.position.y - 0.12), 0.52, 0.14, "loco_black", Vector3(90, 0, 0))
	Props.cyl(g, Vector3(13.0, 5.02, r.position.y - 0.17), 0.45, 0.12, "cream", Vector3(90, 0, 0))
	Props.obox(g, Vector3(13.0, 5.15, r.position.y - 0.25), Vector3(0.035, 0.3, 0.02), "loco_black", Vector3(0, 0, 0))
	Props.obox(g, Vector3(13.09, 5.06, r.position.y - 0.25), Vector3(0.24, 0.045, 0.02), "loco_black", Vector3(0, 0, 25))
	# the ticket counter, the benches, the stove, the board
	_solid(g, Vector3(15.3, 0.06, 59.2), Vector3(16.7, 1.1, 61.6), "walnut")
	Props.block(g, Vector3(15.2, 1.1, 59.1), Vector3(16.74, 1.16, 61.7), "brass_2s")
	for z: float in [59.3, 60.1, 60.9, 61.5]:
		Props.cyl(g, Vector3(15.35, 1.75, z), 0.018, 1.2, "brass")
	Props.block(g, Vector3(15.3, 2.3, 59.1), Vector3(15.42, 2.45, 61.7), "walnut")
	for x: float in [10.6, 13.2]:
		Props.bench(g, Vector3(x, 0.06, 62.3), 180.0, 1.9)
		Site.solid(here, Vector3(x, 0.35, 62.4), Vector3(1.9, 0.6, 0.6))
	Props.cyl(g, Vector3(9.5, 0.62, 58.1), 0.3, 1.1, "loco_black")
	Props.cyl(g, Vector3(9.5, 3.2, 58.1), 0.08, 4.2, "iron")
	Props.block(g, Vector3(9.32, 0.45, 57.78), Vector3(9.68, 0.7, 57.82), "ember", false)
	Site.solid(here, Vector3(9.5, 0.6, 58.1), Vector3(0.6, 1.2, 0.6))
	Props.block(g, Vector3(11.3, 1.6, 62.88), Vector3(14.1, 3.0, 62.94), "loco_black")
	for x: float in [10.8, 14.6]:
		_lamp(g, Vector3(x, 3.6, 60.2), h, 1.6, 8.0)
	_done(g)
	_light(Vector3(13.0, 3.1, r.position.y - 1.4), 1.3, 6.0)


# ---------------------------------------------------------------- the two stores

func _shopfront(g: Node3D, r: Rect2, h: float, front: float, key: String) -> void:
	# the false front stands proud of the roof, with a cornice; an awning over the door
	var out: float = -1.0 if front < r.get_center().y else 1.0
	Props.block(g, Vector3(r.position.x - 0.15, h, front - 0.12), Vector3(r.end.x + 0.15, h + 1.5, front + 0.12), key)
	Props.block(g, Vector3(r.position.x - 0.28, h + 1.5, front - 0.24), Vector3(r.end.x + 0.28, h + 1.68, front + 0.24), "paint_cream")
	Props.block(g, Vector3(r.position.x - 0.28, h + 1.68, front - 0.2), Vector3(r.end.x + 0.28, h + 1.76, front + 0.2), "snow", false)
	Props.obox(g, Vector3(r.get_center().x, 2.98, front + out * 0.85), Vector3(r.size.x + 0.2, 0.08, 1.7), "tarp", Vector3(out * 13.0, 0, 0))
	for x: float in [r.position.x + 0.1, r.end.x - 0.1]:
		_solid(g, Vector3(x - 0.07, 0, front + out * 1.6 - 0.07), Vector3(x + 0.07, 2.85, front + out * 1.6 + 0.07), "beam")
	Props.gable_roof(g, Vector3(r.position.x - 0.35, h + 0.14, r.position.y - 0.1), Vector3(r.end.x + 0.35, h + 0.14, r.end.y + 0.1), 1.3, false)


func _general_store() -> void:
	var g: Node3D = Props.group(here, "GeneralStore", Vector3.ZERO)
	var r: Rect2 = STORE
	var h: float = 3.7
	_floor(g, r, "floorboards")
	_walls(g, r, 0.0, h, "paint_green", [["n", 43.0, 2.2, 0.0, 2.5, "door"], ["s", 43.0, 2.2, 0.0, 2.5, "door"], ["n", 41.1, 1.0, 0.8, 2.3, "window"], ["n", 44.9, 1.0, 0.8, 2.3, "window"]])
	_ceiling(g, r, h, "planks")
	_shopfront(g, r, h, r.position.y, "paint_green")
	for side: float in [-1.0, 1.0]:
		var x: float = 43.0 + side * 2.2
		_solid(g, Vector3(minf(x, x + side * 0.34), 0.06, 43.3), Vector3(maxf(x, x + side * 0.34), 0.95, 46.4), "furniture")
		Props.block(g, Vector3(minf(x - side * 0.06, x + side * 0.36), 0.95, 43.25), Vector3(maxf(x - side * 0.06, x + side * 0.36), 1.0, 46.45), "walnut")
		Props.shelves(g, Vector3(x + side * 0.33, 1.15, 44.85), -90.0 if side < 0 else 90.0, 3.0, 1.9, 0.26, 3, 7 if side < 0 else 11)
	Props.barrel(g, Vector3(40.9, 0.06, 47.0), 0.0)
	Props.sack(g, Vector3(45.0, 0.06, 47.0), 40.0)
	Props.sack(g, Vector3(45.2, 0.06, 41.95), 10.0)
	Props.crate(g, Vector3(40.85, 0.06, 42.0), 0.5, 8.0)
	_lamp(g, Vector3(43.0, 2.7, 44.6), h, 1.7, 7.0)
	_done(g)
	_light(Vector3(43.0, 2.5, r.position.y - 1.2), 1.1, 5.0)
	for row: Dictionary in table()["shelves"]:
		_shelf(row)


func _shelf(row: Dictionary) -> void:
	var s: TownShelf = TownShelf.new()
	s.name = str(row["name"])
	s.row = row
	s.position = ClimbLink._v3(row["at"])
	s.rotation.y = deg_to_rad(float(row["yaw"]))
	here.add_child(s)
	shelves.append(s)
	var g: Node3D = Props.group(s, "Goods", Vector3(0, 0.08, 0.05))
	match str(row["powerup"]):
		"resupply":
			Props.block(g, Vector3(-0.3, 0, -0.16), Vector3(0.3, 0.26, 0.16), "olive_drab")
			Props.block(g, Vector3(-0.31, 0.1, -0.17), Vector3(0.31, 0.14, 0.17), "yellow_paint")
		"fortify":
			for i: int in 4:
				Props.obox(g, Vector3(0, 0.03 + 0.05 * float(i), 0), Vector3(0.62, 0.045, 0.13), "pine", Vector3(0, 7.0 * float(i) - 10.0, 0))
			Props.cyl(g, Vector3(0.18, 0.27, 0.0), 0.06, 0.1, "tin")
		"double_scrip":
			Props.block(g, Vector3(-0.2, 0, -0.14), Vector3(0.2, 0.07, 0.14), "cloth_red")
			for i: int in 5:
				Props.cyl(g, Vector3(-0.22 + 0.11 * float(i), 0.1 + 0.02 * float(i % 3), 0.0), 0.05, 0.08, "gilt")
		_:
			Props.cyl(g, Vector3(0, 0.14, 0), 0.075, 0.28, "bottle_green")
			Props.cyl(g, Vector3(0, 0.33, 0), 0.03, 0.12, "bottle_green")
			Props.block(g, Vector3(-0.055, 0.08, -0.079), Vector3(0.055, 0.2, -0.072), "paper", false)
	Props.settle(g)
	Props.bake(g)


func _gunsmith() -> void:
	var g: Node3D = Props.group(here, "Gunsmith", Vector3.ZERO)
	var r: Rect2 = GUNS
	var h: float = 3.7
	_floor(g, r, "floorboards")
	_walls(g, r, 0.0, h, "brick", [["s", 43.2, 2.2, 0.0, 2.5, "door"], ["e", 22.2, 2.2, 0.0, 2.5, "door"], ["s", 41.2, 1.1, 0.9, 2.3, "window"], ["s", 45.2, 1.1, 0.9, 2.3, "window"]])
	_ceiling(g, r, h, "planks")
	_shopfront(g, r, h, r.end.y, "wood_red")
	Props.block(g, Vector3(40.5, 0.95, 20.46), Vector3(46.2, 2.3, 20.5), "wainscot")   # the rack's back board
	Props.workbench(g, Vector3(40.9, 0.06, 22.0), 90.0, 1.7, 0.6)
	Site.solid(here, Vector3(40.85, 0.45, 22.0), Vector3(0.7, 0.9, 1.8))
	Props.crate(g, Vector3(45.9, 0.06, 25.4), 0.55, 12.0)
	Props.oil_drum(g, Vector3(41.0, 0.06, 25.5), "olive_drab")
	_lamp(g, Vector3(43.2, 2.7, 22.9), h, 1.7, 7.0)
	_done(g)
	_light(Vector3(43.2, 2.5, r.end.y + 1.2), 1.1, 5.0)
	var i: int = 0
	for row: Dictionary in table()["guns"]:
		var wb: WallBuy = WallBuy.new()
		wb.name = "TownBuy_%d" % i
		wb.weapon_id = StringName(str(row["weapon"]))
		wb.position = ClimbLink._v3(row["at"])
		wb.rotation.y = deg_to_rad(float(row["yaw"]))
		here.add_child(wb)
		i += 1
	var ab: AmmoBox = AmmoBox.new()
	ab.name = "AmmoBox_Gunsmith"
	ab.box_name = "gunsmith"
	ab.position = ClimbLink._v3(table()["ammo"]["at"])
	ab.rotation.y = deg_to_rad(float(table()["ammo"]["yaw"]))
	here.add_child(ab)
	Site.solid(here, ab.position + Vector3.UP * 0.3, Vector3(0.62, 0.6, 1.06))


# ---------------------------------------------------------------- the town hall

func _town_hall() -> void:
	var g: Node3D = Props.group(here, "TownHall", Vector3.ZERO)
	var r: Rect2 = HALL
	var h: float = 4.6
	var h2: float = 7.8
	var c: Vector2 = r.get_center()
	_floor(g, r, "floorboards")
	_walls(g, r, 0.0, h, "stucco", [["n", c.x, 2.8, 0.0, 3.1, "door"], ["w", 46.4, 2.2, 0.0, 2.6, "door"], ["e", 46.4, 2.2, 0.0, 2.6, "door"], ["n", 50.6, 1.3, 1.1, 3.2, "window"], ["n", 56.5, 1.3, 1.1, 3.2, "window"],
		["w", 43.3, 1.2, 1.1, 3.2, "window"], ["e", 43.3, 1.2, 1.1, 3.2, "window"]])
	_ceiling(g, r, h, "beam")
	_walls(g, r, h + 0.14, h2, "stucco", [["n", 50.6, 1.2, h + 0.9, h + 2.6, "window"], ["n", c.x, 1.6, h + 0.9, h + 2.7, "window"], ["n", 56.5, 1.2, h + 0.9, h + 2.6, "window"],
		["w", 43.3, 1.2, h + 0.9, h + 2.6, "window"], ["e", 43.3, 1.2, h + 0.9, h + 2.6, "window"], ["w", 46.8, 1.2, h + 0.9, h + 2.6, "window"], ["e", 46.8, 1.2, h + 0.9, h + 2.6, "window"]])
	Props.block(g, Vector3(r.position.x - 0.1, h - 0.05, r.position.y - 0.1), Vector3(r.end.x + 0.1, h + 0.2, r.position.y), "beam")
	for x: float in [r.position.x, 51.7, 55.4, r.end.x - 0.2]:   # half-timber on the upper front
		Props.block(g, Vector3(x, h + 0.2, r.position.y - 0.07), Vector3(x + 0.2, h2, r.position.y), "beam")
	for s: float in [-1.0, 1.0]:
		Props.obox(g, Vector3(c.x + s * 2.95, h + 0.6, r.position.y - 0.04), Vector3(1.3, 0.14, 0.07), "beam", Vector3(0, 0, s * 38.0))
	Props.gable_roof(g, Vector3(r.position.x - 0.6, h2, r.position.y - 0.6), Vector3(r.end.x + 0.6, h2, r.end.y + 0.6), 3.4, true)
	Site.solid(here, Vector3(c.x, h2 + 0.1, c.y), Vector3(r.size.x, 0.2, r.size.y), false)
	# the steps, the porch and its lamps
	Props.block(g, Vector3(c.x - 2.2, 0, r.position.y - 0.9), Vector3(c.x + 2.2, 0.07, r.position.y), "stone")
	for s: float in [-1.0, 1.0]:
		_solid(g, Vector3(c.x + s * 1.9 - 0.12, 0, r.position.y - 0.95), Vector3(c.x + s * 1.9 + 0.12, 3.4, r.position.y - 0.71), "beam")
	Props.gable_roof(g, Vector3(c.x - 2.3, 3.4, r.position.y - 1.1), Vector3(c.x + 2.3, 3.4, r.position.y), 0.9, false)
	# the bell tower
	var ty: float = h2 + 1.9
	Props.block(g, Vector3(c.x - 1.1, ty, c.y - 1.1), Vector3(c.x + 1.1, ty + 2.2, c.y + 1.1), "wood_red")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			Props.block(g, Vector3(c.x + sx * 1.0 - 0.1, ty + 2.2, c.y + sz * 1.0 - 0.1), Vector3(c.x + sx * 1.0 + 0.1, ty + 4.3, c.y + sz * 1.0 + 0.1), "beam")
	Props.cyl(g, Vector3(c.x, ty + 1.2, c.y - 1.12), 0.72, 0.1, "loco_black", Vector3(90, 0, 0))
	Props.cyl(g, Vector3(c.x, ty + 1.2, c.y - 1.16), 0.64, 0.1, "cream", Vector3(90, 0, 0))
	Props.obox(g, Vector3(c.x + 0.1, ty + 1.36, c.y - 1.23), Vector3(0.05, 0.42, 0.02), "loco_black", Vector3(0, 0, -32))
	Props.obox(g, Vector3(c.x - 0.12, ty + 1.24, c.y - 1.23), Vector3(0.3, 0.06, 0.02), "loco_black", Vector3(0, 0, -20))
	var hat: Node3D = Props.group(g, "Hat", Vector3(c.x, ty + 5.3, c.y))
	var cone: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.02
	cm.bottom_radius = 1.95
	cm.height = 2.1
	cm.radial_segments = 4
	cm.rings = 1
	cone.mesh = cm
	cone.rotation.y = PI * 0.25
	cone.material_override = Mats.get_mat("verdigris")
	hat.add_child(cone)
	Props.cyl(g, Vector3(c.x, ty + 6.8, c.y), 0.03, 1.2, "brass")
	# inside: the benches, the mayor's table, the board, the bell rope
	for row_i: int in 2:
		for s: float in [-1.0, 1.0]:
			var bz: float = 44.6 + 1.2 * float(row_i)
			Props.bench(g, Vector3(c.x + s * 2.35, 0.06, bz), 0.0, 1.8)
	_solid(g, Vector3(52.4, 0.06, 47.35), Vector3(54.7, 0.85, 48.05), "walnut")
	Props.block(g, Vector3(52.3, 0.85, 47.3), Vector3(54.8, 0.92, 48.1), "felt_green")
	Props.chair(g, Vector3(53.5, 0.06, 48.4), 180.0)
	for x: float in [51.4, 55.7]:
		_lamp(g, Vector3(x, 3.2, 44.9), h, 1.7, 8.0)
	_solid(g, Vector3(49.55, 0.9, 48.62), Vector3(52.15, 2.75, 48.74), "board_wood", false)
	Props.cyl(g, Vector3(56.6, 2.6, 47.9), 0.025, 4.0, "rope")
	Props.cyl(g, Vector3(56.6, 0.85, 47.9), 0.06, 0.5, "cloth_red")
	_done(g)
	var bell_at: Node3D = Props.group(here, "Bell", Vector3(c.x, ty + 4.15, c.y))
	Props.bell(bell_at, Vector3.ZERO, 1.25)
	Props.settle(bell_at)
	Props.bake(bell_at)
	_light(Vector3(c.x, 2.9, r.position.y - 1.3), 1.3, 6.0)
	var b: Dictionary = table()["bell"]
	var rope: TownShelf = TownShelf.new()
	rope.name = "TownBell"
	rope.row = b
	rope.bell = bell_at
	rope.interact_size = Vector3(1.0, 2.0, 1.2)
	rope.interact_offset = Vector3(0, 1.1, 0)
	rope.position = Vector3(56.6, 0, 47.9)
	here.add_child(rope)
	shelves.append(rope)
	board = Label3D.new()
	board.font = SurfaceText.font(SurfaceText.PRINT)
	board.font_size = 40
	board.pixel_size = 0.0036
	board.outline_size = 0
	board.modulate = Color(0.96, 0.9, 0.72)
	board.position = Vector3(50.85, 1.82, 48.6)
	board.rotation.y = PI
	board.width = 660.0
	board.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	here.add_child(board)


## The next rounds' bosses, chalked up.
func board_text() -> String:
	var bp: BossParade = map.get_node_or_null("BossParade") as BossParade
	var s: String = "BEKANNTMACHUNG\nWHAT IS COMING\n\n"
	if bp == null:
		return s
	var first: int = maxi(RoundManager.current_round, int(bp.cfg.get("from_round", 6)))
	for r: int in range(first, first + int(table()["board"].get("ahead", 4))):
		s += "Round %d   %s\n" % [r, bp.forecast(r)]
	return s


# ---------------------------------------------------------------- Bruno

func _dog() -> void:
	var c: Dictionary = FarmDog.table()
	dog = FarmDog.new()
	dog.name = "Bruno"
	dog.director = map.get("director") as ZombieDirector
	add_child(dog)
	var house: DogHouse = DogHouse.new()
	house.name = "DogHouse"
	house.dog = dog
	house.position = ClimbLink._v3(c["house"])
	house.rotation.y = deg_to_rad(float(c["yaw"]))
	add_child(house)
	Site.solid(here, house.position + Vector3.UP * 0.65, Vector3(1.45, 1.3, 1.3))


## The map's falling snow stops at these roofs: a collision box for the flakes over each building.
func _keep_snow_out() -> void:
	var fall: Node = map.get_node_or_null("Snowfall")
	if fall == null:
		return
	for r: Array in [[BARN, 7.2, ""], [BANK, 5.4, "bank"], [HALL, 7.9, "hall"], [STORE, 3.9, "store"], [GUNS, 3.9, "guns"], [WAIT, 5.5, "wait"]]:
		if r[2] != "" and not plots.has(r[2]):
			continue
		var b: GPUParticlesCollisionBox3D = GPUParticlesCollisionBox3D.new()
		b.size = Vector3((r[0] as Rect2).size.x, 0.5, (r[0] as Rect2).size.y)
		b.position = Vector3((r[0] as Rect2).get_center().x, float(r[1]), (r[0] as Rect2).get_center().y)
		(plots.get(r[2], self) as Node3D).add_child(b)
	for p: Node in fall.find_children("*", "GPUParticles3D", true, false):
		var m: ParticleProcessMaterial = (p as GPUParticles3D).process_material as ParticleProcessMaterial
		if m != null:
			m.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT


## The places on the map and the compass (once the map's own state is up; hung overhead, so no chalk cross is painted on the floor).
func _mark() -> void:
	var ms: MapState = MapState.current()
	if ms == null or ms.data == null:
		return
	var spots: Array = [["Great barn", Vector3(32.0, 0, 28.0)], ["Savings bank", spot("bank", Vector3(-4.4, 0, 53.0))], ["General store", spot("store", Vector3(43.0, 0, 44.4))], ["Gunsmith", spot("guns", Vector3(43.3, 0, 23.0))],
		["Town hall", spot("hall", Vector3(53.5, 0, 45.0))], ["Bruno's house", ClimbLink._v3(FarmDog.table()["house"])]]
	if map.has_node("Stations"):
		spots.append(["Waiting hall", spot("wait", Vector3(12.8, 0, 60.0))])
	for s: Array in spots:
		ms.add_marker({"pos": (s[1] as Vector3) + Vector3.UP * 2.4, "label": s[0], "kind": "note",
			"color": Color("ebc579"), "owner": 0, "target": "any"})


func _process(delta: float) -> void:
	_board_t -= delta
	if _board_t <= 0.0 and board != null:
		_board_t = 1.0
		var s: String = board_text()
		if s != board.text:
			board.text = s
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_squared_to(BARN_MID) > 900.0:
		return
	# T-606: the horses are posed only when they can be seen, and past a few metres every other frame
	_horse_dt += delta
	_horse_n += 1
	if cam.global_position.distance_squared_to(BARN_MID) > 81.0 and _horse_n % 2 != 0:
		return
	var dt: float = _horse_dt
	_horse_dt = 0.0
	if not Zombie.view_camera(get_viewport()):
		return
	for h: HorseRig in horses:
		if not Zombie.sphere_out_of_view(h.global_position + Vector3.UP - Zombie.vl_pos, 1.8, Zombie.vl_fwd, Zombie.vl_cos):
			h.tick(minf(dt, 0.1))
