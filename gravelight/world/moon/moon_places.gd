class_name MoonPlaces
extends Node3D
## T-620 (the owner, 30 December: "Re work the moon map it's really bad right now"): what stands on the plain and what
## there is to do out there. The Express at the halt it flew to, a lander on its pad, the sun farm, the drill in the
## great crater, a hut with air in it, air posts so that a suit reaches everywhere, long launch plates over the craters,
## lamp masts for the night side, a signpost; and the numbers of the dead come up near whoever is out there.
##
## Everything stands on MoonGround.height and is the same on every peer; what is host-owned (plates, spawns) keeps its
## own rules (JumpPad, ZombieSpawn).

const Stock := preload("res://gravelight/world/front_express_art.gd")
const Rocket := preload("res://gravelight/world/front_moon_art.gd")
const Site := preload("res://gravelight/world/transit_site.gd")
const EXPRESS: String = "res://data/gravelight/front_express.json"

## x, z of the air posts out on the plain (the two by the base are the scene's own).
const AIR: Array = [[-45.0, 153.5], [56.0, 106.0], [-38.0, 108.0], [6.0, 132.0], [84.0, 142.0], [-70.0, 98.0], [44.0, 160.0],
	[-124.0, 98.0], [-124.0, 144.0], [-92.0, 122.0], [-105.0, 100.0]]
## name, from x z, to x z, seconds in the air.
const PADS: Array = [
	["YardPad_Halt", [-10.0, 98.0], [-30.0, 153.5], 4.6], ["YardPad_HaltBack", [-20.0, 154.0], [-6.0, 94.0], 4.6],
	["YardPad_Crater", [12.0, 118.0], [55.0, 140.0], 4.2], ["YardPad_CraterBack", [54.0, 146.0], [10.0, 122.0], 4.2],
	["YardPad_Lander", [41.0, 92.0], [64.0, 115.0], 3.6], ["YardPad_LanderBack", [62.0, 133.0], [44.0, 88.0], 4.2],
	["YardPad_Sun", [-36.0, 100.0], [-60.0, 126.5], 3.6],
	["YardPad_Rille", [-72.0, 113.5], [-123.0, 125.0], 4.6], ["YardPad_RilleBack", [-127.0, 131.0], [-77.0, 108.0], 4.6]]
## Where the vacuum-rated dead come up (x, z); each only while somebody is within SPAWN_REACH of it.
const SPAWNS: Array = [
	[-16.0, 124.0], [20.0, 148.0], [-56.0, 146.0], [-72.0, 122.0], [-62.0, 70.0], [-12.0, 170.0], [30.0, 172.0], [70.0, 154.0], [88.0, 128.0],
	[84.0, 100.0], [62.0, 74.0], [44.0, 112.0], [-50.0, 90.0], [6.0, 112.0],
	[-128.0, 106.0], [-154.0, 126.0], [-130.0, 164.0], [-152.0, 168.0], [-152.0, 88.0], [-130.0, 74.0], [-106.0, 86.0], [-103.0, 118.0], [-104.0, 162.0], [-82.0, 138.0], [-84.0, 98.0], [-74.0, 74.0]]
const SPAWN_REACH: float = 62.0
## The rovers' stands: x, z, heading (degrees; 180 = away from the base).
const ROVERS: Array = [[9.0, 71.0, 180.0], [-14.0, 160.5, 0.0], [-77.0, 118.0, 90.0]]
const MASTS: Array = [[-15.0, 86.0], [30.0, 92.0], [-28.0, 124.0], [52.0, 122.0], [-64.0, 142.0], [18.0, 160.0], [82.0, 82.0],
	[-121.0, 119.0], [-88.0, 106.0], [-131.0, 143.0], [-128.0, 95.0], [-156.0, 118.0], [72.0, 148.0]]
const HUT := Vector3(-34.0, 0.0, 139.0)
const HALT := Vector3(-45.0, 0.6, 166.0)         # the middle of the Express, on its rails
const LANDER := Vector3(73.0, 0.4, 124.0)
const DRILL := Vector2(34.0, 131.0)
const ICE_AT := Vector2(82.0, 160.0)

var map: MapRoot
var ground: MoonGround
var _g: Node3D
var _bit: Node3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func build(root: MapRoot, on: MoonGround) -> MoonPlaces:
	var p: MoonPlaces = MoonPlaces.new()
	p.name = "MoonPlaces"
	p.map = root
	p.ground = on
	p._rng.seed = 620
	root.add_child(p)
	p._settle_scene()
	p._air()
	p._plates()
	p._spawns()
	p._halt()
	LoadPump.tick(&"moon halt")
	p._lander()
	LoadPump.tick(&"moon lander")
	p._sun_farm()
	LoadPump.tick(&"moon sun farm")
	p._drill()
	LoadPump.tick(&"moon drill")
	p._hut()
	p._small_things()
	p._rovers()
	return p


func _part(n: String) -> void:
	_g = Props.group(self, n, Vector3.ZERO)


func _done() -> void:
	Props.settle(_g)
	Props.bake(_g)


## Solid; the dead walk round it (a tile of the plain's lattice is left out).
func _solid(lo: Vector3, hi: Vector3, nav: bool = true) -> void:
	Site.solid(self, (lo + hi) * 0.5, hi - lo, false)
	if nav:
		ground.blocks.append([(lo.x + hi.x) * 0.5, (lo.z + hi.z) * 0.5, (hi.x - lo.x) * 0.5, (hi.z - lo.z) * 0.5])


# ---------------------------------------------------------------- what the scene had out there, put on the new ground

func _settle_scene() -> void:
	var gameplay: Node = map.get_node("Gameplay")
	for n: Node in gameplay.get_children():
		var s: String = String(n.name)
		var n3: Node3D = n as Node3D
		if n3 == null:
			continue
		if n is ZoneVolume and (n as ZoneVolume).zone_id == &"C_YARD":
			var v: ZoneVolume = n as ZoneVolume
			var r: Rect2 = MoonGround.PLAY.grow_individual(8.0, 0.0, 8.0, 8.0)
			v.position = Vector3(r.get_center().x, -13.0, r.get_center().y)
			v.size = Vector3(r.size.x, 94.0, r.size.y)
		elif n3.global_position.z > 60.5 and (n is JumpPad or n is AirPost or n is ZombieSpawn or s == "SmileMarker"):
			n3.global_position.y = MoonGround.height(n3.global_position.x, n3.global_position.z)
			if n is JumpPad:
				(n as JumpPad).target.y = MoonGround.height((n as JumpPad).target.x, (n as JumpPad).target.z)


func _air() -> void:
	for i: int in AIR.size():
		var p: Vector3 = MoonGround.on(AIR[i][0], AIR[i][1])
		var a: AirPost = AirPost.new()
		a.name = "AirPost_P%d" % (i + 3)
		a.position = p
		add_child(a)
		_part("AirDress%d" % i)
		MoonKit.cyl(_g, p + Vector3.DOWN * 0.02, 2.35, 0.06, "dark")
		MoonKit.block(_g, p + Vector3(-2.95, 0.0, -0.45), p + Vector3(-2.55, 3.1, 0.45), "white")
		MoonKit.block(_g, p + Vector3(-2.98, 2.2, -0.48), p + Vector3(-2.52, 2.95, 0.48), "orange")
		MoonKit.cyl(_g, p + Vector3(-2.75, 3.25, 0), 0.13, 0.3, "glow_blue")
		for s: float in [-1.0, 1.0]:
			MoonKit.text(self, "AIR", p + Vector3(-2.75 + s * 0.24, 2.58, 0), 90.0 * s, 0.44, Color(1, 1, 1))
		_done()
		_solid(p + Vector3(-2.95, 0, -0.45), p + Vector3(-2.55, 3.1, 0.45), false)


func _plates() -> void:
	for r: Array in PADS:
		var pad: JumpPad = JumpPad.new()
		pad.name = str(r[0])
		pad.position = MoonGround.on(r[1][0], r[1][1])
		pad.target = MoonGround.on(r[2][0], r[2][1])
		pad.flight_s = float(r[3])
		pad.radius = 1.3
		pad.zone_id = &"C_YARD"
		add_child(pad)


func _spawns() -> void:
	for i: int in SPAWNS.size():
		var s: ZombieSpawn = ZombieSpawn.new()
		s.name = "PlainRise_%d" % i
		s.zone_id = &"C_YARD"
		s.kind = &"ground"
		s.player_zone_only = true
		s.reach_m = SPAWN_REACH
		s.hide_from_m = 9.0
		s.position = MoonGround.on(SPAWNS[i][0], SPAWNS[i][1])
		add_child(s)
	for n: Node in map.get_node("Gameplay").get_children():
		if n is ZombieSpawn and (n as ZombieSpawn).zone_id == &"C_YARD":
			(n as ZombieSpawn).reach_m = SPAWN_REACH


func _rovers() -> void:
	for i: int in ROVERS.size():
		var m: MoonBuggy = MoonBuggy.new()
		m.name = "Rover_%d" % (i + 1)
		m.home_pos = MoonGround.on(ROVERS[i][0], ROVERS[i][1], 0.02)
		m.home_yaw = deg_to_rad(float(ROVERS[i][2]))
		m.zones = ["C_YARD"]
		m.position = m.home_pos
		m.rotation.y = m.home_yaw
		add_child(m)


# ---------------------------------------------------------------- the Express at its halt

func _halt() -> void:
	_part("Halt")
	var y: float = HALT.y
	var z: float = HALT.z
	# the bed, the sleepers, the rails; a stop at either end
	MoonKit.block(_g, Vector3(-77, y - 1.3, z - 1.9), Vector3(-13, y + 0.06, z + 1.9), "grey")
	for i: int in 79:
		MoonKit.block(_g, Vector3(-76.4 + i * 0.8, y + 0.06, z - 1.25), Vector3(-76.1 + i * 0.8, y + 0.16, z + 1.25), "dark")
	for s: float in [-0.775, 0.775]:
		MoonKit.block(_g, Vector3(-77, y + 0.16, z + s - 0.04), Vector3(-13, y + 0.32, z + s + 0.04), "steel")
	for e: Array in [[-77.2, 1.0], [-12.8, -1.0]]:
		var x: float = float(e[0])
		MoonKit.block(_g, Vector3(x - 0.3, y, z - 1.3), Vector3(x + 0.3, y + 1.6, z + 1.3), "orange")
		MoonKit.block(_g, Vector3(x - 0.33, y + 0.9, z - 1.33), Vector3(x + 0.33, y + 1.2, z + 1.33), "white")
		MoonKit.strut(_g, Vector3(x, y + 1.3, z - 0.8), Vector3(x - float(e[1]) * 1.6, y, z - 0.8), 0.18, "steel", false)
		MoonKit.strut(_g, Vector3(x, y + 1.3, z + 0.8), Vector3(x - float(e[1]) * 1.6, y, z + 0.8), 0.18, "steel", false)
		MoonKit.ball(_g, Vector3(x, y + 1.75, z), Vector3.ONE * 0.24, "glow_red")
		_solid(Vector3(x - 0.4, y, z - 1.3), Vector3(x + 0.4, y + 1.6, z + 1.3))
	# the platform: paving, a yellow line, a roof of glass on white posts
	MoonKit.block(_g, Vector3(-67, y - 1.3, z - 10.2), Vector3(-23, y + 0.05, z - 2.1), "floor_white")
	MoonKit.block(_g, Vector3(-67, y + 0.05, z - 2.75), Vector3(-23, y + 0.058, z - 2.45), "yellow")
	for x: float in [-59.0, -51.0, -43.0, -35.0]:
		for dz: float in [-8.4, -4.2]:
			MoonKit.cyl(_g, Vector3(x, y + 1.9, z + dz), 0.11, 3.8, "white")
			_solid(Vector3(x - 0.13, y, z + dz - 0.13), Vector3(x + 0.13, y + 3.8, z + dz + 0.13), false)
		MoonKit.strut(_g, Vector3(x, y + 3.55, z - 9.6), Vector3(x, y + 4.15, z - 2.9), 0.16, "white", false)
	MoonKit.obox(_g, Vector3(-47, y + 3.95, z - 6.25), Vector3(26.5, 0.05, 6.8), "glass", Vector3(-5.1, 0, 0))
	for dz: float in [-9.6, -2.9]:
		var h: float = 3.55 if dz < -5.0 else 4.15
		MoonKit.block(_g, Vector3(-60.4, y + h - 0.09, z + dz - 0.09), Vector3(-33.6, y + h + 0.09, z + dz + 0.09), "orange")
	for x: float in [-55.0, -47.0, -39.0]:
		MoonKit.block(_g, Vector3(x - 1.4, y + 3.42, z - 6.3), Vector3(x + 1.4, y + 3.5, z - 6.1), "glow_warm")
		MoonKit.lamp(self, "HaltLamp%d" % int(x), Vector3(x, y + 3.2, z - 6.2), Color(1.0, 0.86, 0.66), 3.0, 10.0, &"C_YARD")
		var c: Vector3 = Vector3(x, y + 0.05, z - 8.0)
		MoonKit.block(_g, c + Vector3(-1.3, 0.3, -0.3), c + Vector3(1.3, 0.44, 0.3), "wood")
		MoonKit.obox(_g, c + Vector3(0, 0.74, -0.32), Vector3(2.6, 0.5, 0.07), "wood", Vector3(-9, 0, 0))
		for s: float in [-1.0, 1.0]:
			MoonKit.block(_g, c + Vector3(s - 0.05, 0, -0.28), c + Vector3(s + 0.05, 0.3, 0.28), "dark")
		_solid(c + Vector3(-1.3, 0, -0.4), c + Vector3(1.3, 0.95, 0.3), false)
	# its name both ways, the board, the clock
	MoonKit.block(_g, Vector3(-52.0, y + 2.65, z - 9.9), Vector3(-42.0, y + 3.4, z - 9.78), "navy")
	MoonKit.text(self, "MONDLICHT HALT", Vector3(-47, y + 3.02, z - 9.92), 180.0, 0.52, Color.WHITE)
	MoonKit.text(self, "MONDLICHT HALT", Vector3(-47, y + 3.02, z - 9.76), 0.0, 0.52, Color.WHITE)
	var b: Vector3 = Vector3(-31.0, y, z - 6.0)
	for s: float in [-0.9, 0.9]:
		MoonKit.cyl(_g, b + Vector3(0, 1.2, s), 0.06, 2.4, "steel")
	MoonKit.block(_g, b + Vector3(-0.08, 1.0, -1.1), b + Vector3(0.08, 2.5, 1.1), "black")
	# The lunar halt is a landmark. The return crossing is through the gate in the Rille.
	for row: Array in [["BEFEHL  07", 2.3, 0.2, Color(1.0, 0.75, 0.3)], ["FUNKSTELLE  7    /    MONDLICHT", 1.98, 0.12, Color(0.9, 0.95, 1.0)], ["RETURN TO EARTH", 1.68, 0.15, Color(0.9, 0.95, 1.0)], ["MOON GATE   /   RILLE WEST", 1.3, 0.13, Color(1.0, 0.63, 0.28)]]:
		MoonKit.text(self, row[0], b + Vector3(-0.1, row[1], 0), -90.0, row[2], row[3])
	_solid(b + Vector3(-0.1, 0, -1.1), b + Vector3(0.1, 2.5, 1.1), false)
	_done()
	_train(Vector3(HALT.x, y + 0.32, z))
	_solid(Vector3(HALT.x - 27.4, y, z - 1.6), Vector3(HALT.x + 27.4, y + 4.4, z + 1.6))


## The very stock that runs on One Front (T-585's rocket engines and all), standing.
func _train(at: Vector3) -> void:
	var cfg: Dictionary = GLData.load_json(EXPRESS)
	var t: Node3D = Node3D.new()
	t.name = "Express"
	t.position = at
	add_child(t)
	for i: int in 2:
		var car: Node3D = Stock.coach(t, i, cfg)
		car.position.x = (0.5 - i) * float(cfg.seat_spacing_m)
	for w: Array in [["van", 1.0], ["flat", -1.0]]:
		Stock.wagon(t, w[0], cfg).position.x = float(w[1]) * float(cfg.wagon_offset_m)
	for end: float in [1.0, -1.0]:
		var e: Node3D = Stock.locomotive(t, cfg)
		e.position.x = end * float(cfg.engine_offset_m)
		e.rotation.y = 0.0 if end > 0.0 else PI
		var pods: Node3D = Rocket.pods(e, cfg.moon, 220.0)
		pods.visible = true
		if end < 0.0:
			pods.rotation.y = PI   # (both pairs point the way it flew)


# ---------------------------------------------------------------- the lander

func _lander() -> void:
	_part("Lander")
	var c: Vector3 = LANDER
	MoonKit.cyl(_g, c + Vector3.DOWN * 0.16, 9.4, 0.4, "grey")
	MoonKit.cyl(_g, c + Vector3.DOWN * 0.13, 7.6, 0.42, "dark")
	for i: int in 36:
		var a: float = TAU * i / 36.0
		MoonKit.obox(_g, c + Vector3(cos(a) * 8.5, 0.045, sin(a) * 8.5), Vector3(0.5, 0.02, 1.0), "yellow" if i % 2 == 0 else "white", Vector3(0, -rad_to_deg(a), 0))
	for i: int in 8:
		var a: float = TAU * (i + 0.5) / 8.0
		var p: Vector3 = c + Vector3(cos(a) * 9.1, 0, sin(a) * 9.1)
		MoonKit.cyl(_g, p + Vector3.UP * 0.2, 0.16, 0.4, "white")
		MoonKit.cyl(_g, p + Vector3.UP * 0.45, 0.13, 0.12, "glow_orange" if i % 2 else "glow_blue")
	# below: eight sides of gold foil on four legs
	for i: int in 8:
		var a: float = TAU * (i + 0.5) / 8.0
		MoonKit.obox(_g, c + Vector3(cos(a) * 2.35, 2.55, sin(a) * 2.35), Vector3(0.12, 1.9, 2.05), "gold", Vector3(0, -rad_to_deg(a), 0))
		MoonKit.strut(_g, c + Vector3(cos(a + PI / 8.0) * 2.62, 1.55, sin(a + PI / 8.0) * 2.62), c + Vector3(cos(a + PI / 8.0) * 2.62, 3.55, sin(a + PI / 8.0) * 2.62), 0.12, "dark")
	MoonKit.cyl(_g, c + Vector3.UP * 3.55, 2.62, 0.16, "dark")
	MoonKit.cyl(_g, c + Vector3.UP * 1.56, 2.55, 0.14, "dark")
	MoonKit.cone(_g, c + Vector3.UP * 1.05, 0.95, 1.1, "steel")
	for i: int in 4:
		var a: float = TAU * i / 4.0 + PI / 4.0
		var out: Vector3 = Vector3(cos(a), 0, sin(a))
		var foot: Vector3 = c + out * 4.9 + Vector3.UP * 0.12
		MoonKit.strut(_g, c + out * 2.5 + Vector3.UP * 3.3, foot + Vector3.UP * 0.2, 0.2, "gold")
		var side: Vector3 = Vector3(-out.z, 0, out.x)
		for s: float in [-1.0, 1.0]:
			MoonKit.strut(_g, c + out * 2.2 + side * s * 1.1 + Vector3.UP * 1.7, c + out * 4.1 + Vector3.UP * 1.2, 0.09, "steel")
		MoonKit.cyl(_g, foot, 0.62, 0.14, "gold")
		_solid(foot - Vector3(0.5, 0.2, 0.5), foot + Vector3(0.5, 0.6, 0.5), false)
	# above: the cabin
	MoonKit.cyl(_g, c + Vector3.UP * 4.7, 1.75, 2.1, "white")
	MoonKit.obox(_g, c + Vector3(-1.0, 4.75, 0), Vector3(1.9, 2.0, 2.3), "white")
	MoonKit.obox(_g, c + Vector3(-1.98, 4.4, 0), Vector3(0.08, 1.1, 1.0), "dark")
	for s: float in [-1.0, 1.0]:
		MoonKit.obox(_g, c + Vector3(-1.93, 5.3, s * 0.72), Vector3(0.1, 0.52, 0.6), "glass_dark", Vector3(0, 0, 14))
		MoonKit.ball(_g, c + Vector3(0.7, 4.3, s * 1.75), Vector3(1.5, 1.5, 1.1), "gold")
		for x: float in [-1.4, 1.4]:
			var q: Vector3 = c + Vector3(x, 5.0, s * 1.75)
			MoonKit.obox(_g, q, Vector3(0.34, 0.34, 0.34), "steel")
			MoonKit.cone(_g, q + Vector3(0, 0.3, 0), 0.13, 0.26, "dark", Vector3(180, 0, 0))
			MoonKit.cone(_g, q + Vector3(0, -0.3, 0), 0.13, 0.26, "dark")
	MoonKit.cyl(_g, c + Vector3.UP * 5.95, 0.85, 0.45, "steel")
	MoonKit.cyl(_g, c + Vector3(0.9, 6.2, 0.9), 0.04, 1.3, "steel")
	MoonKit.cone(_g, c + Vector3(0.9, 6.9, 0.9), 0.62, 0.35, "white", Vector3(150, 40, 0))
	MoonKit.ball(_g, c + Vector3(-0.4, 6.25, -0.5), Vector3.ONE * 0.22, "glow_red")
	# the ladder down the front leg, a ramp's worth of rungs
	for i: int in 9:
		MoonKit.strut(_g, c + Vector3(-2.7 - i * 0.12, 3.5 - i * 0.38, -0.3), c + Vector3(-2.7 - i * 0.12, 3.5 - i * 0.38, 0.3), 0.045, "steel")
	for s: float in [-0.3, 0.3]:
		MoonKit.strut(_g, c + Vector3(-2.62, 3.75, s), c + Vector3(-3.78, 0.1, s), 0.06, "steel")
	MoonKit.text(self, "WIEDERKEHR 3", c + Vector3(0, 4.75, 1.79), 0.0, 0.3, Color(0.75, 0.2, 0.06))
	_solid(c + Vector3(-2.5, 0, -2.5), c + Vector3(2.5, 6.0, 2.5))
	# what came down with it, and the bowser that fills it
	for p: Array in [[5.9, 6.0, 1.1], [7.2, 5.0, 0.9], [-6.4, 6.4, 1.0]]:
		var at: Vector3 = c + Vector3(p[0], 0.05, p[1])
		var k: float = float(p[2])
		MoonKit.obox(_g, at + Vector3.UP * k * 0.5, Vector3.ONE * k, "white", Vector3(0, p[0] * 7.0, 0))
		MoonKit.obox(_g, at + Vector3.UP * k * 0.5, Vector3(k * 1.03, k * 0.2, k * 1.03), "orange", Vector3(0, p[0] * 7.0, 0))
		_solid(at - Vector3(k, 0, k) * 0.55, at + Vector3(k * 0.55, k, k * 0.55), false)
	var tank: Vector3 = c + Vector3(6.6, 0.0, -5.8)
	MoonKit.cyl(_g, tank + Vector3.UP * 1.25, 0.95, 3.6, "white", Vector3(90, 30, 0))
	MoonKit.cyl(_g, tank + Vector3.UP * 1.25, 0.98, 0.5, "orange", Vector3(90, 30, 0))
	for s: float in [-1.1, 1.1]:
		MoonKit.obox(_g, tank + Vector3(s * 0.5, 0.25, s * 0.87), Vector3(1.6, 0.5, 0.3), "dark", Vector3(0, 30, 0))
	MoonKit.strut(_g, tank + Vector3(-0.8, 0.6, 1.4), c + Vector3(2.3, 1.9, -1.8), 0.09, "rubber")
	_solid(tank - Vector3(1.3, 0, 1.7), tank + Vector3(1.3, 2.2, 1.7))
	MoonKit.lamp(self, "LanderLamp", c + Vector3(-4.6, 3.2, 0), Color(0.9, 0.95, 1.0), 3.0, 12.0, &"C_YARD")
	_done()


# ---------------------------------------------------------------- the sun farm

func _sun_farm() -> void:
	_part("SunFarm")
	var y: float = 0.3
	for x: float in [-74.0, -66.0, -58.0, -50.0]:
		for z: float in [105.0, 110.8, 118.4]:
			var c: Vector3 = Vector3(x, y + 2.0, z)
			MoonKit.obox(_g, c, Vector3(3.5, 0.08, 5.4), "solar", Vector3(0, 0, -56))
			MoonKit.obox(_g, c + Vector3(-0.07, -0.045, 0), Vector3(3.62, 0.08, 5.52), "white", Vector3(0, 0, -56))
			for s: float in [-1.7, 1.7]:
				MoonKit.strut(_g, Vector3(x - 0.05, y, z + s), Vector3(x - 0.05, y + 2.0, z + s), 0.13, "steel")
				MoonKit.strut(_g, Vector3(x - 1.3, y, z + s), Vector3(x - 0.55, y + 2.75, z + s), 0.08, "steel")
			MoonKit.block(_g, Vector3(x - 0.5, y - 0.3, z - 2.2), Vector3(x + 0.4, y + 0.14, z + 2.2), "grey")
			_solid(Vector3(x - 0.75, y, z - 2.6), Vector3(x + 0.75, y + 3.3, z + 2.6))
		MoonKit.strut(_g, Vector3(x - 1.5, y + 0.08, 102.6), Vector3(x - 1.5, y + 0.08, 121.0), 0.09, "rubber")
	var k: Vector3 = Vector3(-44.4, y, 114.6)
	MoonKit.block(_g, k + Vector3(-0.6, 0, -1.2), k + Vector3(0.6, 2.1, 1.2), "ribbed_orange")
	MoonKit.block(_g, k + Vector3(0.6, 1.2, -0.8), k + Vector3(0.64, 1.8, 0.8), "glow_green")
	MoonKit.text(self, "ACHTUNG   /   11 kV", k + Vector3(0.63, 0.8, 0), 90.0, 0.2, Color.WHITE)
	_solid(k + Vector3(-0.6, 0, -1.2), k + Vector3(0.6, 2.1, 1.2))
	_done()


# ---------------------------------------------------------------- the drill in the great crater

func _drill() -> void:
	_part("Drill")
	var c: Vector3 = MoonGround.on(DRILL.x, DRILL.y)
	var top: Vector3 = c + Vector3.UP * 14.0
	for i: int in 3:
		var a: float = TAU * i / 3.0 + 0.4
		var foot: Vector3 = MoonGround.on(c.x + cos(a) * 6.2, c.z + sin(a) * 6.2)
		var side: Vector3 = Vector3(-sin(a), 0, cos(a))
		for s: float in [-0.5, 0.5]:
			MoonKit.strut(_g, foot + side * s * 1.4, top + side * s * 0.5, 0.24, "orange", false)
		for k: int in 8:
			var t: float = k / 8.0
			var u: float = (k + 1) / 8.0
			var w0: float = lerpf(0.7, 0.25, t)
			var w1: float = lerpf(0.7, 0.25, u)
			MoonKit.strut(_g, foot.lerp(top, t) + side * w0, foot.lerp(top, u) - side * w1, 0.1, "orange", false)
			MoonKit.strut(_g, foot.lerp(top, t) - side * w0, foot.lerp(top, u) + side * w1, 0.1, "orange", false)
		MoonKit.block(_g, foot + Vector3(-0.9, -0.8, -0.9), foot + Vector3(0.9, 0.35, 0.9), "grey")
		_solid(foot + Vector3(-0.9, -0.5, -0.9), foot + Vector3(0.9, 2.6, 0.9))
	MoonKit.cyl(_g, top, 1.25, 1.1, "dark")
	MoonKit.cyl(_g, top + Vector3.UP * 0.9, 0.5, 0.9, "yellow")
	MoonKit.ball(_g, top + Vector3.UP * 1.6, Vector3.ONE * 0.36, "glow_red")
	# the hole, and what is in the rock down there
	MoonKit.cyl(_g, c + Vector3.UP * 0.12, 1.5, 0.3, "dark")
	MoonKit.cyl(_g, c + Vector3.UP * 0.24, 1.2, 0.1, "glow_violet")
	for i: int in 9:
		var a: float = TAU * i / 9.0 + _rng.randf_range(-0.2, 0.2)
		var p: Vector3 = c + Vector3(cos(a), 0, sin(a)) * 1.4
		for k: int in _rng.randi_range(3, 6):
			a += _rng.randf_range(-0.5, 0.5)
			var q: Vector3 = p + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(1.0, 1.9)
			q.y = MoonGround.height(q.x, q.z) + 0.03
			p.y = MoonGround.height(p.x, p.z) + 0.03
			MoonKit.strut(_g, p, q, 0.13 - k * 0.018, "glow_violet", false)
			p = q
	for i: int in 16:   # shards of it, thrown out
		var a: float = _rng.randf_range(0, TAU)
		var d: float = _rng.randf_range(2.2, 9.0)
		var p: Vector3 = MoonGround.on(c.x + cos(a) * d, c.z + sin(a) * d)
		MoonKit.cone(_g, p + Vector3.UP * 0.2, _rng.randf_range(0.1, 0.22), _rng.randf_range(0.5, 1.2), "glow_violet", Vector3(_rng.randf_range(-35, 35), 0, _rng.randf_range(-35, 35)))
	_solid(c + Vector3(-1.4, -0.5, -1.4), c + Vector3(1.4, 9.0, 1.4))
	# the belt that carries it out over the rim to the hopper
	var rim: Vector3 = MoonGround.on(16.0, 138.0, 3.2)
	var low: Vector3 = c + Vector3(-2.4, 1.2, 1.2)
	for s: float in [-0.45, 0.45]:
		MoonKit.strut(_g, low + Vector3(0, 0, s), rim + Vector3(0, 0, s), 0.18, "yellow", false)
	MoonKit.strut(_g, low + Vector3.UP * 0.12, rim + Vector3.UP * 0.12, 0.7, "rubber", false)
	for t: float in [0.3, 0.62, 0.95]:
		var p: Vector3 = low.lerp(rim, t)
		var f: Vector3 = MoonGround.on(p.x, p.z)
		for s: float in [-0.8, 0.8]:
			MoonKit.strut(_g, p + Vector3(0, -0.1, s * 0.5), f + Vector3(0, -0.2, s), 0.12, "steel")
		_solid(f + Vector3(-0.3, -0.3, -0.9), Vector3(f.x + 0.3, p.y, f.z + 0.9), false)
	for i: int in 9:
		MoonKit.ball(_g, low.lerp(rim, (i + 0.5) / 9.0) + Vector3(0, 0.5, _rng.randf_range(-0.15, 0.15)), Vector3(0.5, 0.38, 0.44), "grey" if i % 3 else "glow_violet")
	var hop: Vector3 = MoonGround.on(14.4, 138.6)
	MoonKit.block(_g, hop + Vector3(-1.3, -0.3, -1.3), hop + Vector3(1.3, 2.6, 1.3), "ribbed_orange")
	MoonKit.block(_g, hop + Vector3(-1.45, 2.6, -1.45), hop + Vector3(1.45, 2.8, 1.45), "dark")
	_solid(hop + Vector3(-1.4, -0.3, -1.4), hop + Vector3(1.4, 2.8, 1.4))
	_done()
	# the stem turns
	_bit = Node3D.new()
	_bit.name = "Bit"
	_bit.position = c
	add_child(_bit)
	MoonKit.cyl(_bit, Vector3(0, 6.9, 0), 0.34, 13.4, "chrome")
	for i: int in 22:
		MoonKit.obox(_bit, Vector3(0, 0.5 + i * 0.32, 0), Vector3(1.7, 0.09, 0.42), "steel", Vector3(0, i * 33.0, 0))
	Props.settle(_bit)
	Props.bake(_bit)
	MoonKit.lamp(self, "DrillGlow", c + Vector3(0, 2.4, 0), Color(0.62, 0.34, 1.0), 7.0, 20.0, &"C_YARD")
	MoonKit.lamp(self, "DrillFlood", top + Vector3(0, -2.4, 0), Color(1.0, 0.93, 0.82), 5.0, 17.0, &"C_YARD")
	var seen: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	seen.aabb = AABB(Vector3(-2, 0, -2), Vector3(4, 15, 4))
	_bit.add_child(seen)
	seen.screen_entered.connect(func() -> void: set_process(true))
	seen.screen_exited.connect(func() -> void: set_process(false))
	set_process(false)


func _process(delta: float) -> void:
	if _bit != null:
		_bit.rotate_y(delta * 1.9)


# ---------------------------------------------------------------- the hut

## A hut with its own air behind a curtain of it: breathe, look out, go on.
func _hut() -> void:
	_part("Hut")
	var c: Vector3 = Vector3(HUT.x, 0.5, HUT.z)
	var hx: float = 4.2
	var hz: float = 2.7
	MoonKit.block(_g, c + Vector3(-hx - 0.3, -0.5, -hz - 0.3), c + Vector3(hx + 0.3, 0.04, hz + 0.3), "floor_white")
	for w: Array in [[Vector3(-hx, 0, hz - 0.16), Vector3(hx, 1.0, hz)], [Vector3(-hx, 1.9, hz - 0.16), Vector3(hx, 2.7, hz)], [Vector3(-hx, 0, -hz), Vector3(-hx + 0.16, 2.7, hz)], [Vector3(hx - 0.16, 0, -hz), Vector3(hx, 2.7, hz)],
			[Vector3(-hx, 0, -hz), Vector3(-1.5, 2.7, -hz + 0.16)], [Vector3(1.5, 0, -hz), Vector3(hx, 2.7, -hz + 0.16)], [Vector3(-1.5, 2.3, -hz), Vector3(1.5, 2.7, -hz + 0.16)]]:
		MoonKit.block(_g, c + (w[0] as Vector3), c + (w[1] as Vector3), "wall_reception")
	MoonKit.block(_g, c + Vector3(-hx, 1.0, hz - 0.1), c + Vector3(hx, 1.9, hz - 0.06), "glass")
	for i: int in 5:
		MoonKit.block(_g, c + Vector3(lerpf(-hx, hx, i / 4.0) - 0.06, 1.0, hz - 0.18), c + Vector3(lerpf(-hx, hx, i / 4.0) + 0.06, 1.9, hz + 0.02), "white")
	for i: int in 8:   # a barrel roof
		var a: float = PI * i / 8.0
		var b: float = PI * (i + 1) / 8.0
		var p: Vector3 = Vector3(0, 2.7 + sin(a) * 1.05, cos(a) * (hz + 0.12))
		var q: Vector3 = Vector3(0, 2.7 + sin(b) * 1.05, cos(b) * (hz + 0.12))
		MoonKit.obox(_g, c + (p + q) * 0.5, Vector3(hx * 2.0 + 0.3, 0.14, p.distance_to(q) + 0.05), "hull", Vector3(-rad_to_deg(atan2(q.y - p.y, q.z - p.z)), 0, 0))
	for x: float in [-hx + 0.08, hx - 0.08]:   # its two ends, closed
		for i: int in 9:
			var h: float = sin(acos(clampf(absf(-hz + (i + 0.5) * hz * 2.0 / 9.0) / (hz + 0.1), 0.0, 1.0))) * 1.05
			MoonKit.block(_g, c + Vector3(x - 0.07, 2.68, -hz + i * hz * 2.0 / 9.0), c + Vector3(x + 0.07, 2.7 + h, -hz + (i + 1) * hz * 2.0 / 9.0), "white")
	for x: float in [-hx, 0.0, hx]:
		for i: int in 8:
			var a: float = PI * i / 8.0
			var b: float = PI * (i + 1) / 8.0
			MoonKit.strut(_g, c + Vector3(x, 2.72 + sin(a) * 1.15, cos(a) * (hz + 0.2)), c + Vector3(x, 2.72 + sin(b) * 1.15, cos(b) * (hz + 0.2)), 0.2, "orange", false)
	# the curtain of air in the doorway
	MoonKit.block(_g, c + Vector3(-1.62, 0, -hz - 0.1), c + Vector3(-1.5, 2.36, -hz + 0.26), "glow_blue")
	MoonKit.block(_g, c + Vector3(1.5, 0, -hz - 0.1), c + Vector3(1.62, 2.36, -hz + 0.26), "glow_blue")
	MoonKit.block(_g, c + Vector3(-1.62, 2.3, -hz - 0.1), c + Vector3(1.62, 2.42, -hz + 0.26), "glow_blue")
	var film: MeshInstance3D = MeshInstance3D.new()
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(3.0, 2.3)
	film.mesh = qm
	var fm: StandardMaterial3D = StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	fm.albedo_color = Color(0.2, 0.5, 1.0, 0.16)
	film.material_override = fm
	film.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	film.position = c + Vector3(0, 1.15, -hz + 0.08)
	add_child(film)
	# in it: a bunk, a table under the window, a stove of a heater, tins
	MoonKit.block(_g, c + Vector3(-hx + 0.2, 0.3, -1.6), c + Vector3(-hx + 1.2, 0.5, 1.2), "steel")
	MoonKit.block(_g, c + Vector3(-hx + 0.22, 0.5, -1.55), c + Vector3(-hx + 1.15, 0.66, 1.15), "cloth")
	MoonKit.block(_g, c + Vector3(-hx + 0.25, 0.66, 0.6), c + Vector3(-hx + 1.1, 0.78, 1.1), "white")
	MoonKit.block(_g, c + Vector3(-1.6, 0.72, hz - 1.0), c + Vector3(1.8, 0.8, hz - 0.2), "wood")
	for x: float in [-1.5, 1.7]:
		MoonKit.block(_g, c + Vector3(x - 0.04, 0, hz - 0.95), c + Vector3(x + 0.04, 0.72, hz - 0.25), "steel")
	for i: int in 5:
		MoonKit.cyl(_g, c + Vector3(-1.2 + i * 0.32, 0.88, hz - 0.5), 0.07, 0.16, ["red", "orange", "teal", "yellow", "white"][i])
	MoonKit.block(_g, c + Vector3(hx - 0.9, 0, 0.6), c + Vector3(hx - 0.2, 1.1, 1.8), "orange")
	MoonKit.block(_g, c + Vector3(hx - 0.93, 0.3, 0.8), c + Vector3(hx - 0.9, 0.8, 1.6), "glow_orange")
	MoonKit.block(_g, c + Vector3(-1.2, 2.62, -0.1), c + Vector3(1.2, 2.68, 0.1), "glow_warm")
	MoonKit.lamp(self, "HutLamp", c + Vector3(0, 2.3, 0), Color(1.0, 0.8, 0.55), 3.4, 9.0, &"C_YARD")
	MoonKit.text(self, "HÜTTE  1   /   HUT  1", c + Vector3(0, 2.52, -hz - 0.03), 180.0, 0.3, Color(0.85, 0.3, 0.06))
	MoonKit.text(self, "AIR INSIDE", c + Vector3(2.85, 1.7, -hz - 0.03), 180.0, 0.24, Color(0.1, 0.3, 0.6))
	_done()
	for w: Array in [[Vector3(-hx, 0, hz - 0.2), Vector3(hx, 3.4, hz)], [Vector3(-hx, 0, -hz), Vector3(-hx + 0.2, 3.4, hz)], [Vector3(hx - 0.2, 0, -hz), Vector3(hx, 3.4, hz)],
			[Vector3(-hx, 0, -hz), Vector3(-1.5, 3.4, -hz + 0.2)], [Vector3(1.5, 0, -hz), Vector3(hx, 3.4, -hz + 0.2)]]:
		var lo: Vector3 = c + (w[0] as Vector3)
		var hi: Vector3 = c + (w[1] as Vector3)
		Site.solid(self, (lo + hi) * 0.5, hi - lo, true)
	for w: Array in [[Vector3(-hx + 0.2, 0, -1.6), Vector3(-hx + 1.2, 0.7, 1.2)], [Vector3(-1.6, 0, hz - 1.0), Vector3(1.8, 0.8, hz - 0.2)], [Vector3(hx - 0.9, 0, 0.6), Vector3(hx - 0.2, 1.1, 1.8)]]:
		_solid(c + (w[0] as Vector3), c + (w[1] as Vector3), false)
	var v: ZoneVolume = ZoneVolume.new()   # (before the yard's own: the first volume that holds a point wins)
	v.name = "Zone_HUT"
	v.zone_id = &"C_YARD"
	v.roam = true
	v.size = Vector3(hx * 2.0, 3.6, hz * 2.0 - 0.1)
	v.position = c
	var gameplay: Node = map.get_node("Gameplay")
	gameplay.add_child(v)
	gameplay.move_child(v, 0)


# ---------------------------------------------------------------- masts, a signpost, the box the rifle hangs on

func _small_things() -> void:
	_part("Small")
	for i: int in MASTS.size():
		var p: Vector3 = MoonGround.on(MASTS[i][0], MASTS[i][1])
		MoonKit.cyl(_g, p + Vector3.UP * 0.15, 0.5, 0.5, "grey")
		MoonKit.strut(_g, p, p + Vector3.UP * 8.6, 0.17, "white")
		for a: float in [0.0, 120.0, 240.0]:
			var d: Vector3 = Vector3(cos(deg_to_rad(a)), 0, sin(deg_to_rad(a)))
			MoonKit.strut(_g, p + Vector3.UP * 8.4, p + Vector3.UP * 8.7 + d * 0.9, 0.07, "steel")
			MoonKit.obox(_g, p + Vector3.UP * 8.66 + d * 1.0, Vector3(0.55, 0.12, 0.4), "dark", Vector3(0, -a, -24))
			MoonKit.obox(_g, p + Vector3.UP * 8.58 + d * 0.98, Vector3(0.46, 0.04, 0.32), "glow_white", Vector3(0, -a, -24))
		MoonKit.lamp(self, "Mast%d" % i, p + Vector3.UP * 7.6, Color(0.84, 0.92, 1.0), 9.0, 26.0, &"C_YARD")
		_solid(p + Vector3(-0.3, -0.2, -0.3), p + Vector3(0.3, 8.0, 0.3), false)
	# which way to what
	var s: Vector3 = MoonGround.on(3.4, 72.0)
	MoonKit.strut(_g, s, s + Vector3.UP * 4.1, 0.12, "white")
	var rows: Array = [["EXPRESS HALT", Vector2(-45, 160), "orange"], ["DRILL", DRILL, "violet"], ["LANDER", Vector2(73, 124), "teal"], ["SUN FARM", Vector2(-60, 113), "navy"], ["HUT 1  AIR", Vector2(-34, 139), "red"], ["RILLE  GATE", Vector2(-108, 148), "violet"], ["ICE WORKS", ICE_AT, "teal"]]
	for i: int in rows.size():
		var to: Vector2 = (rows[i][1] as Vector2) - Vector2(s.x, s.z)
		var yaw: float = rad_to_deg(atan2(-to.y, to.x))
		var g: Node3D = Props.group(_g, "Arrow%d" % i, s + Vector3.UP * (3.9 - i * 0.4), yaw)
		MoonKit.block(g, Vector3(0.05, -0.16, -0.025), Vector3(1.75, 0.16, 0.025), rows[i][2])
		MoonKit.obox(g, Vector3(1.75, 0, 0), Vector3(0.226, 0.226, 0.05), rows[i][2], Vector3(0, 0, 45))
		var mid: Vector3 = s + Vector3.UP * (3.9 - i * 0.4) + Vector3(to.normalized().x, 0, to.normalized().y) * 0.9
		var n: Vector3 = Vector3(-to.normalized().y, 0, to.normalized().x) * 0.04
		var label: String = "%s  %d m" % [rows[i][0], int(to.length() / 5.0) * 5]
		MoonKit.text(self, label, mid + n, yaw, 0.17, Color.WHITE)
		MoonKit.text(self, label, mid - n, yaw + 180.0, 0.17, Color.WHITE)
	_solid(s + Vector3(-0.1, 0, -0.1), s + Vector3(0.1, 3.7, 0.1), false)
	# the patrol report board by the logbook
	MoonKit.block(_g, Vector3(-4.65, 1.55, 102.66), Vector3(-3.4, 2.55, 102.72), "navy")
	MoonKit.block(_g, Vector3(-4.69, 2.55, 102.62), Vector3(-3.36, 2.62, 102.76), "orange")
	for x: float in [-4.6, -3.45]:
		MoonKit.strut(_g, Vector3(x, -0.2, 102.74), Vector3(x, 2.6, 102.74), 0.08, "steel")
	_solid(Vector3(-4.7, 0, 102.6), Vector3(-3.35, 2.6, 102.8), false)
	# the freight box the rifle is chalked on
	var b: Vector3 = Vector3(-41.2, 0.0, 80.0)
	MoonKit.block(_g, b + Vector3(-1.2, 0, -3.0), b + Vector3(1.45, 2.7, 3.0), "ribbed_navy")
	for dz: float in [-3.0, 3.0]:
		for dx: float in [-1.2, 1.45]:
			MoonKit.block(_g, b + Vector3(dx - 0.07, 0, dz - 0.07), b + Vector3(dx + 0.07, 2.76, dz + 0.07), "orange")
	MoonKit.text(self, "EARTH TO MOON  1 OF 40 000", b + Vector3(1.47, 2.42, 0), 90.0, 0.26, Color(0.9, 0.93, 1.0))
	_solid(b + Vector3(-1.2, 0, -3.0), b + Vector3(1.45, 2.7, 3.0))
	_done()
