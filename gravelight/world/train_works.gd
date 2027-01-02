class_name TrainWorks
extends Node3D
## T-637 (the owner, 1 January: "allow train upgrades"). The Express's upgrades, bought with Scrip at the works' board
## on each of its platforms and shared by the squad for the whole match (numbers: front_express.json "works"):
##   engine   the boiler: shorter rides and calls, a shorter wait between trips
##   armour   plates on the coaches: what gets aboard hits softer, and fewer get aboard
##   guns     machine guns on the coach roofs: while a paid trip is on they fire at whatever is near the train
##   supply   the supply car: every stop reached on a ticket fills the riders' ammunition, at the top level health too
## A child of the Express named "Works" on every peer. The host sells, keeps the levels in GameState.flags[FLAG]
## ([engine, armour, guns, supply]: an Array, so WorldMemory brings them back with the world after a trip to the Moon)
## and aims the guns; clients read the flag and show the shots they are told about.

signal changed

const FLAG: StringName = &"front_express_works"
const IDS: Array[String] = ["engine", "armour", "guns", "supply"]

var train: Node3D
var cfg: Dictionary = {}
var levels: Array = [0, 0, 0, 0]
var boards: Array[Node3D] = []
var shots: int = 0
var _buyer: Dictionary = {}        # upgrade id -> the player who paid for it last (the guns' kills are theirs)
var _mounts: Array[Node3D] = []    # the gun on each coach, its muzzle along -Z
var _cool: Array[float] = [0.0, 0.0]
var _dress: Dictionary = {}        # "armour:2" -> the nodes that level added
var _ray: PhysicsRayQueryParameters3D = null


class Board extends Interactable:
	var works: TrainWorks
	var _ui: CanvasLayer = null

	func _init() -> void:
		interact_size = Vector3(1.3, 1.9, 0.9)
		interact_offset = Vector3(0, 1.0, -0.35)

	func build_greybox() -> void:
		# an iron works' cabinet with a lit gauge, a lever and a slate of what the train carries
		Props.block(self, Vector3(-0.46, 0.0, -0.12), Vector3(0.46, 1.38, 0.12), "iron")
		Props.block(self, Vector3(-0.42, 0.06, -0.145), Vector3(0.42, 1.32, -0.115), "red_paint")
		Props.block(self, Vector3(-0.49, 1.38, -0.16), Vector3(0.49, 1.43, 0.14), "brass")
		Props.cyl(self, Vector3(-0.2, 1.06, -0.15), 0.13, 0.04, "brass", Vector3(90, 0, 0))
		Props.cyl(self, Vector3(-0.2, 1.06, -0.168), 0.11, 0.02, "gauge_face", Vector3(90, 0, 0))
		Props.cyl(self, Vector3(0.2, 1.06, -0.15), 0.13, 0.04, "brass", Vector3(90, 0, 0))
		Props.cyl(self, Vector3(0.2, 1.06, -0.168), 0.11, 0.02, "gauge_face", Vector3(90, 0, 0))
		Props.strut(self, Vector3(-0.2, 1.06, -0.18), Vector3(-0.13, 1.13, -0.18), 0.012, "black_paint")
		Props.strut(self, Vector3(0.2, 1.06, -0.18), Vector3(0.2, 1.15, -0.18), 0.012, "black_paint")
		Props.block(self, Vector3(-0.34, 0.3, -0.16), Vector3(0.34, 0.84, -0.14), "black_paint")
		Props.strut(self, Vector3(0.52, 0.72, -0.02), Vector3(0.56, 1.08, -0.16), 0.03, "steel")
		Props.ball(self, Vector3(0.565, 1.11, -0.175), Vector3(0.07, 0.07, 0.07), "red_paint")
		add_label(self, "ZUGWERK", Vector3(0, 1.27, -0.15), 20, Color(0.95, 0.88, 0.7, 0.95))
		var slate: Label3D = add_label(self, "TRAIN\nUPGRADES", Vector3(0, 0.57, -0.165), 20, Color(0.92, 0.9, 0.82, 0.95))
		slate.name = "Slate"

	## The screen opens on the user's own machine; the purchase goes to the host (TrainWorks.net_by_buy).
	func net_local() -> bool:
		return true

	func get_prompt(player: Player) -> String:
		if player == null or player.is_bot:
			return ""
		return "Hold [%s] for train upgrades" % prompt_key(&"interact")

	func can_interact(player: Player) -> bool:
		return player != null and not player.is_bot and player.carry == null

	func hold_time(_player: Player) -> float:
		return 0.25

	func interact(player: Player) -> void:
		if player == null or not player.is_local or (_ui != null and is_instance_valid(_ui)) or DisplayServer.get_name() == "headless":
			return
		_ui = (load("res://gravelight/ui/train_works_ui.gd") as GDScript).new() as CanvasLayer
		_ui.set("works", works)
		_ui.set("player", player)
		get_tree().current_scene.add_child(_ui)


# ================================================================== rules (pure)

static func row_of(c: Dictionary, id: String) -> Dictionary:
	return c.get(id, {})


static func top_level(c: Dictionary, id: String) -> int:
	return (row_of(c, id).get("cost", []) as Array).size()


## The price of the next level of `id` when it stands at `level` (0: there is none).
static func price(c: Dictionary, id: String, level: int) -> int:
	var costs: Array = row_of(c, id).get("cost", [])
	return int(costs[level]) if level >= 0 and level < costs.size() else 0


## The value of `key` at `level` (`base` at level 0): the row's list holds one for each level.
static func value(c: Dictionary, id: String, key: String, level: int, base: float) -> float:
	var v: Array = row_of(c, id).get(key, [])
	return float(v[mini(level, v.size()) - 1]) if level > 0 and not v.is_empty() else base


static func read_levels(v: Variant) -> Array:
	var out: Array = [0, 0, 0, 0]
	if v is Array:
		for i: int in mini(4, (v as Array).size()):
			out[i] = maxi(0, int((v as Array)[i]))
	return out


# ================================================================== the match

static func raise(express: Node3D) -> TrainWorks:
	var w: TrainWorks = TrainWorks.new()
	w.name = "Works"
	w.train = express
	w.cfg = (express.get("cfg") as Dictionary).get("works", {})
	express.add_child(w)
	w._install()
	return w


func _install() -> void:
	levels = read_levels(GameState.flags.get(FLAG, []))   # (a squad that comes back from the Moon finds its train as it left it)
	var at: Array = cfg.get("at", [])
	var stops: Array = train.get("terminals")
	for i: int in mini(at.size(), stops.size()):
		var t: Node3D = stops[i] as Node3D
		var b: Board = Board.new()
		b.name = "WorksBoard%d" % i
		b.works = self
		b.transform = t.transform * Transform3D(Basis(Vector3.UP, PI), Vector3(float(at[i][0]), 0.0, float(at[i][1])))
		add_child(b)
		boards.append(b)
	_show_all()


func level(id: String) -> int:
	return int(levels[IDS.find(id)])


func val(id: String, key: String, base: float) -> float:
	return value(cfg, id, key, level(id), base)


## Under way nothing is fitted: the ride's length is the same on every peer from the whistle to the stop.
func open() -> bool:
	return StringName(train.get("state")) not in [&"ride", &"call"]


## "" when `pid` may buy the next level of `id` now, else why not.
func refusal(pid: int, id: String) -> String:
	if not IDS.has(id) or level(id) >= top_level(cfg, id):
		return "fitted"
	if not open():
		return "moving"
	if Economy.get_scrip(pid) < price(cfg, id, level(id)):
		return "scrip"
	return ""


## The local player's purchase (the screen).
func buy(pid: int, id: String) -> void:
	if Net.is_client():
		if Net.session != null:
			Net.session.request_call(self, &"net_by_buy", [id])
		return
	net_by_buy(pid, id)


func net_callable() -> Array:
	return ["net_by_buy"]


func net_by_buy(pid: int, id: Variant) -> void:
	var what: String = str(id)
	if not Net.is_authority() or refusal(pid, what) != "":
		return
	var at: int = level(what)
	if not Economy.spend(pid, StringName("train_%s_%d" % [what, at + 1]), price(cfg, what, at)):
		return
	levels[IDS.find(what)] = at + 1
	_buyer[what] = pid
	GameState.flags[FLAG] = levels.duplicate()
	var line: String = "%s   /   %s %s" % ["TRAIN UPGRADED", str(row_of(cfg, what).get("name", what)).to_upper(), "I".repeat(at + 1)]
	_fitted(what, at + 1, line)
	Net.mirror(self, &"_fitted", [what, at + 1, line])


## Every peer: a level is on.
func _fitted(id: String, lvl: int, line: String) -> void:
	levels[IDS.find(id)] = lvl
	_show_all()
	var near: Vector3 = (train.get("platforms") as Array)[int(train.get("dock"))] if not (train.get("platforms") as Array).is_empty() else global_position
	AudioDirector.play_3d(str(cfg.get("sound", "door_buy")), near + Vector3.UP, 0.0)
	var map: Node = train.get("map")
	if map != null and map.get("hud") != null:
		(map.get("hud") as Node).call(&"show_banner", line, 2.5)
	changed.emit()


func _physics_process(dt: float) -> void:
	if not Net.is_authority():
		var told: Array = read_levels(GameState.flags.get(FLAG, levels))
		if told != levels:   # (someone who joined late)
			levels = told
			_show_all()
			changed.emit()
		return
	_fire_tick(dt)


# ================================================================== what the levels do

## Ride and call times, and the wait after a trip.
func time_mult() -> float:
	return val("engine", "time_mult", 1.0)


func cooldown_mult() -> float:
	return val("engine", "cooldown_mult", 1.0)


func hit_mult() -> float:
	return val("armour", "hit_mult", 1.0)


func fewer() -> int:
	return int(val("armour", "fewer_boarders", 0.0))


## Host: a stop reached on a ticket: the supply car serves everybody aboard.
func serve(riders: Array) -> void:
	var lvl: int = level("supply")
	if lvl <= 0 or not Net.is_authority():
		return
	var mags: int = int(val("supply", "magazines", 0.0))
	for pid: Variant in riders:
		var p: Player = ((train.get("map") as Node).get("players") as Dictionary).get(pid) as Player if int(pid) > 0 else null
		if p == null or not p.is_alive() or p.weapons == null:
			continue
		if mags < 0:
			p.weapons.refill_all()
		else:
			for i: int in mags:
				p.weapons.gift_mag()
		if val("supply", "heal", 0.0) > 0.0:
			_healed(int(pid))
			Net.mirror(self, &"_healed", [int(pid)])
		GLBus.bonus_awarded.emit(int(pid), &"train_supply", 0, "SUPPLY CAR: %s" % ("AMMO FULL" if mags < 0 else "+%d MAGAZINES" % mags))


## Every peer: this rider is patched up (each player's own machine keeps their health).
func _healed(pid: int) -> void:
	var p: Player = (((train.get("map") as Node).get("players") as Dictionary).get(pid) if is_instance_valid(((train.get("map") as Node).get("players") as Dictionary).get(pid)) else null) as Player
	if p != null and is_instance_valid(p) and not p.downed:
		p.hp = maxf(p.hp, p.max_hp)


# ---------------------------------------------------------------- the roof guns (host aims, everyone sees)

func _fire_tick(dt: float) -> void:
	var lvl: int = level("guns")
	if lvl <= 0 or StringName(train.get("state")) not in [&"boarding", &"ride", &"dwell"]:
		return
	var n: int = mini(_mounts.size(), int(val("guns", "count", 1.0)))
	for i: int in n:
		_cool[i] -= dt
		if _cool[i] > 0.0 or not _mounts[i].is_visible_in_tree():
			continue
		_cool[i] = val("guns", "interval_s", 0.5)
		var from: Vector3 = _mounts[i].global_position + Vector3.UP * 0.12
		var z: Zombie = _target(from, _mounts[i])
		if z == null:
			_cool[i] = 0.25   # (nothing to shoot at: look again in a moment)
			continue
		var to: Vector3 = z.global_position + Vector3.UP * 0.95
		var dmg: float = maxf(float(row_of(cfg, "guns").get("damage", 40.0)), RoundManager.current_health() * val("guns", "round_frac", 0.3))
		shots += 1
		z.take_damage(dmg, &"torso", &"m1919", int(_buyer.get("guns", 0)), &"bullet")
		_shot(i, to)
		Net.mirror(self, &"_shot", [i, to])


## The nearest of the dead the gun can see: not under its own roof line, nothing solid between.
func _target(from: Vector3, mount: Node3D) -> Zombie:
	var dir: Node = (train.get("map") as Node).get("director") as Node
	if dir == null:
		return null
	var reach: float = float(row_of(cfg, "guns").get("range_m", 24.0))
	var near: Array = []
	for z: Zombie in dir.call(&"active_zombies"):
		var d: float = z.global_position.distance_to(from)
		if d <= reach and d > 1.2:
			near.append([d, z])
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var space: PhysicsDirectSpaceState3D = mount.get_world_3d().direct_space_state
	if _ray == null:
		_ray = PhysicsRayQueryParameters3D.new()
		_ray.collision_mask = 1
	for row: Array in near.slice(0, 5):
		var to: Vector3 = (row[1] as Zombie).global_position + Vector3.UP * 0.95
		# over the roof, or under a platform's canopy from the coach's own eaves
		var flat: Vector3 = Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
		for start: Vector3 in [from, from + flat * 1.7 - Vector3.UP * 2.1] as Array[Vector3]:
			_ray.from = start
			_ray.to = to
			if space.intersect_ray(_ray).is_empty():
				return row[1] as Zombie
	return null


func _shot(i: int, to: Vector3) -> void:
	if i < 0 or i >= _mounts.size() or not _mounts[i].is_inside_tree():
		return
	var m: Node3D = _mounts[i]
	var from: Vector3 = m.global_position + Vector3.UP * 0.12
	if from.distance_to(to) < 0.5:
		return
	m.look_at(to - Vector3.UP * 0.12, Vector3.UP)
	var aim: Vector3 = from.direction_to(to)
	var muzzle: Vector3 = from + aim * 1.05
	Effects.tracer(muzzle, to, false, &"lmg")
	Effects.muzzle_flash(muzzle, aim, &"m1919", false, 0.8, false)
	AudioDirector.play_3d("fire_m1919", muzzle, -7.0, 0.06)


# ================================================================== what the levels look like

func _show_all() -> void:
	var cars: Array = (train.get("art") as Object).get("cars")
	if cars.size() < 2:
		return
	_guns(cars)
	_plates(cars)
	_crates(cars)
	_stacks()


## Shows or makes the dressing `key` under `parent` when `on`.
func _piece(key: String, parent: Node3D, on: bool, make: Callable) -> void:
	if not _dress.has(key):
		if not on:
			return
		var n: Node3D = Node3D.new()
		n.name = "Works_" + key.replace(":", "_")
		parent.add_child(n)
		make.call(n)
		_dress[key] = n
	(_dress[key] as Node3D).visible = on


func _guns(cars: Array) -> void:
	var n: int = int(val("guns", "count", 0.0)) if level("guns") > 0 else 0
	var y: float = float(row_of(cfg, "guns").get("roof_y", 3.86))
	for i: int in 2:
		var x: float = -1.0 if i == 0 else 1.0
		_piece("gun:%d" % i, cars[i] as Node3D, i < n, func(g: Node3D) -> void:
			Props.cyl(g, Vector3(x, y + 0.05, 0), 0.34, 0.1, "iron")
			Props.cyl(g, Vector3(x, y + 0.24, 0), 0.05, 0.3, "steel")
			var m: Node3D = Node3D.new()
			m.name = "Mount"
			m.position = Vector3(x, y + 0.42, 0)
			g.add_child(m)
			Props.block(m, Vector3(-0.3, -0.12, -0.16), Vector3(-0.27, 0.3, 0.1), "iron")   # the gun's shield, a slot in the middle
			Props.block(m, Vector3(0.27, -0.12, -0.16), Vector3(0.3, 0.3, 0.1), "iron")
			Props.block(m, Vector3(-0.3, -0.12, -0.2), Vector3(-0.07, 0.34, -0.17), "iron")
			Props.block(m, Vector3(0.07, -0.12, -0.2), Vector3(0.3, 0.34, -0.17), "iron")
			m.add_child(WeaponModels.build(&"m1919", false, &"", {}, true))
			while _mounts.size() <= i:
				_mounts.append(null)
			_mounts[i] = m)
	_mounts = _mounts.filter(func(m: Variant) -> bool: return m != null)


func _plates(cars: Array) -> void:
	for lvl: int in range(1, 4):
		for i: int in 2:
			_piece("armour:%d:%d" % [lvl, i], cars[i] as Node3D, level("armour") >= lvl, _make_plates.bind(lvl))


## One coach's armour of one level, both sides, either side of the doors.
func _make_plates(g: Node3D, lvl: int) -> void:
	var s: Dictionary = (train.get("cfg") as Dictionary).stock
	var z: float = float(s.sill[1]) + 0.03
	var y0: float = float(s.sill[0]) + 0.06
	for side: float in [-1.0, 1.0]:
		for x: Array in [[-2.6, -0.74], [0.74, 2.6]]:
			if lvl == 1:   # riveted plates over the panels
				Props.block(g, Vector3(x[0], y0, side * z), Vector3(x[1], y0 + 0.62, side * (z + 0.03)), "iron")
				for k: int in 5:
					var rx: float = lerpf(float(x[0]) + 0.08, float(x[1]) - 0.08, float(k) / 4.0)
					for ry: float in [y0 + 0.07, y0 + 0.55]:
						Props.ball(g, Vector3(rx, ry, side * (z + 0.032)), Vector3(0.04, 0.04, 0.025), "steel")
			elif lvl == 2:   # shutters low in the windows
				Props.block(g, Vector3(x[0], y0 + 0.9, side * (z - 0.02)), Vector3(x[1], y0 + 1.18, side * (z + 0.01)), "iron")
				Props.block(g, Vector3(x[0], y0 + 1.16, side * (z - 0.03)), Vector3(x[1], y0 + 1.2, side * (z + 0.02)), "steel")
			else:   # a skirt over the bogies and a red band
				Props.block(g, Vector3(x[0], y0 - 0.62, side * (z + 0.01)), Vector3(x[1], y0 - 0.06, side * (z + 0.04)), "iron")
				Props.block(g, Vector3(x[0], y0 + 0.66, side * (z + 0.005)), Vector3(x[1], y0 + 0.74, side * (z + 0.03)), "red_paint")


func _crates(cars: Array) -> void:
	for lvl: int in range(1, 4):
		_piece("supply:%d" % lvl, cars[(lvl + 1) % 2] as Node3D, level("supply") >= lvl, func(g: Node3D) -> void:
			var x: float = [-2.35, 2.35, -2.35][lvl - 1]
			var side: float = -1.0 if lvl < 3 else 1.0
			var floor_y: float = float((train.get("cfg") as Dictionary).deck_m)
			Props.block(g, Vector3(x - 0.3, floor_y, side * 0.95), Vector3(x + 0.3, floor_y + 0.34, side * 1.28), "olive_drab")
			Props.block(g, Vector3(x - 0.31, floor_y + 0.3, side * 0.94), Vector3(x + 0.31, floor_y + 0.35, side * 1.29), "steel")
			Props.block(g, Vector3(x - 0.24, floor_y + 0.35, side * 0.98), Vector3(x + 0.18, floor_y + 0.6, side * 1.25), "planks"))


## The boiler: a pair of chimneys behind each cab, one pair more a level, a red lamp between them at the top.
func _stacks() -> void:
	for e: String in ["engine", "tail"]:
		var car: Node3D = train.get(e) as Node3D
		if car == null:
			continue
		for lvl: int in range(1, 4):
			_piece("%s:%d" % [e, lvl], car, level("engine") >= lvl, _make_stacks.bind(lvl))


func _make_stacks(g: Node3D, lvl: int) -> void:
	var x: float = 1.2 - 0.62 * float(lvl - 1)
	for side: float in [-1.0, 1.0]:
		Props.cyl(g, Vector3(x, 4.05, side * 0.42), 0.085, 0.62, "chrome")
		Props.cyl(g, Vector3(x, 4.37, side * 0.42), 0.11, 0.05, "brass")
	if lvl == 3:
		Props.ball(g, Vector3(x, 3.98, 0), Vector3(0.2, 0.2, 0.2), "bulb_warm")
