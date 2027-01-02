class_name BankBranch
extends Node3D
## T-136: a savings bank branch (data/gravelight/bank.json "branches"): the Crossroads' Darlehenskasse in the old
## woodshed (its walls: gen_map00 build_bank_shed) and the pay office in Kaltenbrunn's administration block. Built
## at load, in the branch's own frame (origin = the counter's centre on the floor, +z = the customers' side): a walnut
## counter with a green baize top and a brass grille with the teller's window, a ledger, a bell, a safe behind, a
## lamp; the teller; and the counter (BankCounter) that opens the BankCard. MapRoot attaches it (and a BankLedger,
## the interest, on every map).
## T-586 (the owner's order): the teller was Erwin Lassmann, a junior clerk scared out of his wits, who clutched
## the counter and cowered when the dead came near. He is a BankTeller now: he stands at his window, facing it,
## with the house revolver, and shoots what comes at his customers (the guard section below; bank.json "guard").
## The furniture is richer (the panelled front, the framed window, the banker's lamp, the dressed shed at the
## Crossroads), and Ledger Lager's machine stands by every branch (ledger_spot, perk_spot).

## T-627 (the owner, 30 December: "The bank needs to be put in a better spot in all the areas", then "dont put the bank
## in everyroom ... the bank in toten and kalten can be there, they will hold different amounts"): One Front's bank is
## the hall on the town's square; Kaltenbrunn and Totenhafen have a kiosk of their own with a lit board (_build_kiosk)
## where one starts, on their own maps and on the joined one (bank.json "more"), each with an account of its own
## (`account`, BankAccount). ground() cuts their footprints out of the walk mesh at load.

const COUNTER_H: float = 1.05     # the counter's top over the floor
const COUNTER_D: float = 0.5      # its depth

var cfgb: Dictionary = {}         # this branch's bank.json row
var tcfg: Dictionary = {}         # this branch's teller row (bank.json tellers; T-141)
var account: String = ""          # whose money it keeps (bank.json accounts; "" the main account)
var construct: bool = false       # The garrison pay office: a speaking tube, no person (T-141)
var map: MapRoot
var teller: PatronBody
var counter: BankCounter
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _said_at: Dictionary = {}
var _last_line: String = ""
var _scared_t: float = 0.0
var _check_t: float = 0.0
var _greeted: bool = false
var lines_said: int = 0


## T-627: what a kiosk is made of: its boards, its posts and rails, its roof, the colour its board's letters are lit in.
const KIOSKS: Dictionary = {
	"green": ["paint_green", "frame_walnut", "zinc", Color(1.0, 0.86, 0.52)],
	"navy": ["enamel_blue", "frame_walnut", "zinc", Color(1.0, 0.9, 0.62)],
}


## T-627: every branch of `m`: the map's own (bank.json branches), then the rows of "more" that are for it. A row
## is another map's one ("like") set down in its district (the joined map's Kaltenbrunn and Totenhafen).
static func rows(m: MapRoot) -> Array:
	var out: Array = []
	var own: Dictionary = branch_for(String(m.map_id))
	if own.is_empty():
		return out
	out.append(own)
	for r: Dictionary in BankAccount.cfg().get("more", []):
		if not String(m.map_id).begins_with(str(r["map"])) or (bool(r.get("front", false)) and not m.one_front):
			continue
		if m.has_node(str(r["district"])):
			out.append(branch_for(str(r["like"])).merged(r, true))
	return out


## Where a branch's own frame is in the world (its counter's middle on the floor, +z = the customers).
static func frame_of(m: MapRoot, row: Dictionary) -> Transform3D:
	var a: Array = row.get("at", [0, 0, 0])
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(row.get("yaw", 0.0)))), Vector3(float(a[0]), float(a[1]), float(a[2])))
	return (m.get_node(str(row["district"])) as Node3D).global_transform * xf if row.has("district") else xf


## T-627: MapRoot, before TransitSite.finish: what stood where a branch stands now is taken away ("clear", boxes in the
## branch's own frame), and its footprint ("foot", x0 z0 x1 z1 in that frame, the tonic beside it included) is cut from
## the walk mesh.
static func ground(m: MapRoot) -> void:
	for row: Dictionary in rows(m):
		var xf: Transform3D = frame_of(m, row)
		var home: Node3D = m.get_node(str(row["district"])) as Node3D if row.has("district") else m
		for c: Array in row.get("clear", []):
			_clear_away(home, xf * AABB(Vector3(float(c[0]), float(c[1]), float(c[2])), Vector3(float(c[3]) - float(c[0]), float(c[4]) - float(c[1]), float(c[5]) - float(c[2]))))
		if row.has("nav_block") and row.has("kiosk"):
			_crates(home, row["nav_block"])
		if not row.has("foot"):
			continue
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "BankGround"
		body.collision_layer = 0
		body.collision_mask = 0
		m.add_child(body)
		body.global_transform = xf
		for f: Array in row["foot"]:
			var cs: CollisionShape3D = CollisionShape3D.new()
			var box: BoxShape3D = BoxShape3D.new()
			box.size = Vector3(float(f[2]) - float(f[0]), 1.2, float(f[3]) - float(f[1]))
			cs.shape = box
			cs.position = Vector3((float(f[0]) + float(f[2])) * 0.5, 0.62, (float(f[1]) + float(f[3])) * 0.5)
			body.add_child(cs)
			cs.add_to_group(&"transit_footprints")
			cs.set_meta("aprons", Vector2.ZERO)


## Where a branch stood before T-627: shipping crates now, for the baked walk mesh still goes round that place.
static func _crates(home: Node3D, box: Array) -> void:
	var lo: Vector3 = Vector3(float(box[0][0]), float(box[0][1]), float(box[0][2]))
	var hi: Vector3 = Vector3(float(box[1][0]), float(box[1][1]), float(box[1][2]))
	var g: Node3D = Node3D.new()
	g.name = "BankMoved"
	home.add_child(g)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 627
	var size: Vector3 = hi - lo
	var nx: int = maxi(1, int(round(size.x / 1.15)))
	var nz: int = maxi(1, int(round(size.z / 1.15)))
	for i: int in nx:
		for j: int in nz:
			var c: Vector3 = lo + Vector3((float(i) + 0.5) * size.x / float(nx), 0, (float(j) + 0.5) * size.z / float(nz))
			var at: float = lo.y
			for k: int in 1 + int(rng.randf() < 0.45):
				var s: Vector3 = Vector3(size.x / float(nx) * rng.randf_range(0.72, 0.86), rng.randf_range(0.6, 0.85), size.z / float(nz) * rng.randf_range(0.72, 0.86)) * (0.84 if k > 0 else 1.0)
				var yaw: Vector3 = Vector3(0, rng.randf_range(-5.0, 5.0), 0)
				Props.obox(g, c + Vector3(0, at + s.y * 0.5, 0) - Vector3(0, lo.y, 0), s, "planks", yaw)
				for sy: float in [-1.0, 1.0]:
					Props.obox(g, c + Vector3(0, at - lo.y + s.y * (0.5 + sy * 0.4), 0), Vector3(s.x + 0.03, 0.07, s.z + 0.03), "beam", yaw)
				at += s.y
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "wood")
	g.add_child(body)
	var cs2: CollisionShape3D = CollisionShape3D.new()
	var bs: BoxShape3D = BoxShape3D.new()
	bs.size = size * Vector3(0.9, 1.0, 0.9)
	cs2.shape = bs
	cs2.position = (lo + hi) * 0.5
	body.add_child(cs2)
	Props.settle(g)
	Props.bake(g)


## Every merged mesh and every box collider of `home` inside `hole` (world). Match-local, like StartYards.open_up.
static func _clear_away(home: Node, hole: AABB) -> void:
	for key: String in ["StaticBatches", "Dressing", "DressBatches"]:
		var h: Node = home.get_node_or_null(key)
		if h == null:
			continue
		EvacFront.cut(h, hole)
		for c: Node in h.find_children("*", "Node3D", true, false):
			if not c is MeshInstance3D:
				EvacFront.cut(c, hole)
	for key: String in ["Geometry", "Navigation/Geometry", "Dressing"]:
		var g: Node = home.get_node_or_null(key)
		if g == null:
			continue
		for n: Node in g.find_children("*", "CollisionShape3D", true, false):
			var cs: CollisionShape3D = n as CollisionShape3D
			if cs.disabled or not cs.shape is BoxShape3D:
				continue
			var size: Vector3 = (cs.shape as BoxShape3D).size
			if hole.encloses(cs.global_transform * AABB(-size * 0.5, size)):
				cs.disabled = true


static func branch_for(map_id: String) -> Dictionary:
	var all: Dictionary = BankAccount.cfg().get("branches", {})
	for k: Variant in all.keys():
		if map_id.begins_with(str(k)):
			return all[k]
	return {}


## T-586 (the owner: "I want the ledger perk to always be by the bank"): the perk spot Ledger Lager is pinned to on
## `map_id` (bank.json branches.<map>.ledger.spot; "" none). PerkLayout.rules_for reads it.
static func ledger_spot(map_id: String) -> String:
	return str((branch_for(map_id).get("ledger", {}) as Dictionary).get("spot", ""))


## T-586: the PerkShuffle row of the spot a branch builds itself ({} when it pins one of the map's own, or none).
static func ledger_row(map_id: String) -> Dictionary:
	var l: Dictionary = branch_for(map_id).get("ledger", {})
	if not l.has("at"):
		return {}
	return {"id": str(l.get("spot", "bank")), "zone": str(l.get("zone", "")), "outdoor": false, "start": false, "near": false, "node": "PerkSpot_Bank"}


## T-586: the branch's own perk spot, beside the counter in the customers' room (the Crossroads' shed has no spot of
## the map's near it). MapRoot calls this before PerkLayout.attach, so the deal finds it. Null when the branch has none.
static func perk_spot(m: MapRoot) -> PerkSpot:
	var row: Dictionary = branch_for(String(m.map_id))
	var l: Dictionary = row.get("ledger", {})
	if not l.has("at"):
		return null
	var a: Array = row.get("at", [0, 0, 0])
	var at: Array = l["at"]
	var frame: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(row.get("yaw", 0.0)))), Vector3(float(a[0]), float(a[1]), float(a[2])))
	var spot: PerkSpot = PerkSpot.new()
	spot.name = "PerkSpot_Bank"
	spot.spot_id = StringName(str(l.get("spot", "bank")))
	spot.zone_id = StringName(str(l.get("zone", "")))
	spot.flush = int(l.get("flush", 1))
	m.add_child(spot)
	spot.global_transform = frame * Transform3D(Basis(Vector3.UP, deg_to_rad(float(l.get("yaw", 0.0)))), Vector3(float(at[0]), 0.0, float(at[1])))
	return spot


static func attach(m: MapRoot) -> void:
	var led: BankLedger = BankLedger.new()
	led.name = "BankLedger"
	m.add_child(led)
	led.setup(m)
	var moved: bool = false
	for row: Dictionary in rows(m):
		moved = moved or row.has("cabinet")
		var b: BankBranch = BankBranch.new()
		b.name = "BankBranch"
		b.cfgb = row
		b.map = m
		(m.get_node(str(row["district"])) if row.has("district") else m).add_child(b)
		if row.has("cabinet"):
			_cabinet(m, row)
		if bool(row.get("mark", false)):
			b._mark.call_deferred()
	if moved:   # (the map and the compass find a tonic where it stands now)
		(func() -> void:
			var ms: MapState = MapState.current()
			if ms != null:
				ms.refresh_live_pois(["perk"])).call_deferred()


## T-627 (T-586: "I want the ledger perk to always be by the bank"): the savers' tonic beside a branch the deal knows
## nothing of ("cabinet": at x z, yaw, flush, in the branch's frame): the district's own machine moved there, or a new one.
static func _cabinet(m: MapRoot, row: Dictionary) -> void:
	var id: String = str(BankAccount.cfg().get("ledger_perk", "ledger_lager"))
	var home: Node = m.get_node(str(row["district"])) if row.has("district") else m
	var hall: Node = home.get_node_or_null("Gameplay")
	var pm: PerkMachine = hall.get_node_or_null("Perk_" + id) as PerkMachine if hall != null else null
	if pm == null:
		pm = PerkMachine.new()
		pm.name = "Perk_" + id
		pm.perk_id = StringName(id)
		pm.add_to_group(&"front_valley_perks")   # (a twin: the deal leaves it alone)
		(hall if hall != null else home).add_child(pm)
	if hall != null:
		for n: Node in hall.get_children():
			if n is PerkSpot and (n as PerkSpot).machine == pm:
				(n as PerkSpot).set_machine(null)
	var c: Dictionary = row["cabinet"]
	pm.global_transform = frame_of(m, row) * Transform3D(Basis(Vector3.UP, deg_to_rad(float(c.get("yaw", 180.0)))), Vector3(float(c["at"][0]), 0.0, float(c["at"][1])))
	pm.set_panel_side(int(c.get("flush", 1)))
	pm.reset_physics_interpolation()


## A branch no chart knows has its place on the map and the compass.
func _mark() -> void:
	var ms: MapState = MapState.current()
	if ms != null and ms.data != null:
		ms.add_marker({"pos": global_position + Vector3.UP * 2.6, "label": "Bank", "kind": "note", "color": Color("ebc579"), "owner": 0, "target": "any"})


func _ready() -> void:
	add_to_group(&"bank_branch")
	account = str(cfgb.get("account", ""))
	_rng.seed = 7151
	if map != null:
		global_transform = frame_of(map, cfgb)
	tcfg = BankAccount.teller_for(str(cfgb["teller_of"]) if cfgb.has("teller_of") else (String(map.map_id) if map != null else ""))
	construct = bool(cfgb.get("construct", false)) or bool(tcfg.get("construct", false))
	_build_furniture()
	if construct:
		_build_construct_window()
	else:
		# T-586: the teller stands at his window, facing it, armed (BankTeller; bank.json "guard")
		var g: Dictionary = BankAccount.cfg().get("guard", {})
		var stand: float = float(g.get("stand_m", 0.36))
		var bt: BankTeller = BankTeller.new()
		bt.name = "Teller"
		add_child(bt)
		bt.position = Vector3(0.0, 0.0, -(COUNTER_D * 0.5 + stand))
		bt.build(str(tcfg.get("id", "teller")), PI, g)
		bt.lay_gun(self, Vector3(-0.24, COUNTER_H + 0.027, -0.13), deg_to_rad(120.0))   # by his right hand, the butt toward him
		bt.enable_life()   # T-246: his eyes follow you to the counter
		if bt.person != null:   # his lines go out under his name (tcfg.display): his mouth moves on them
			bt.person.face.speakers.append(str(tcfg.get("display", "TELLER")))
		teller = bt
		rounds = int(g.get("shots", 6))
	counter = BankCounter.new()
	counter.name = "Counter"
	counter.branch = self
	add_child(counter)
	counter.position = Vector3(0.0, 0.0, 0.55)
	GLBus.weapon_fired.connect(_on_shot)


# ================================================================== the room

func _build_furniture() -> void:
	_batch = {}   # T-139: the boxes and cylinders below merge into one mesh per material (was ~65 draw calls + casters)
	_build_pieces()
	_flush_batch()


func _build_pieces() -> void:
	var w: float = float(cfgb.get("width", 4.5))
	var d: float = COUNTER_D
	var h: float = COUNTER_H
	_solid_box(Vector3(0, h * 0.5, 0), Vector3(w, h, d))   # one collider for the counter (the grille above is open)
	_box(Vector3(0, h * 0.5 - 0.02, 0), Vector3(w, h - 0.04, d), "walnut")
	_box(Vector3(0, h - 0.015, 0.02), Vector3(w + 0.06, 0.03, d + 0.1), "walnut")
	_box(Vector3(0, h + 0.004, 0.0), Vector3(w - 0.1, 0.008, d - 0.08), "felt_green")
	# T-586 (the owner: "make the overall design of the bank and how it looks just a little bit better"): the front
	# has a plinth, raised panels in their frames, a pilaster at each end, a moulding and a brass strip under the
	# top, and a brass foot rail on its brackets (drawn only: nothing new to walk into)
	var fz: float = d * 0.5
	_box(Vector3(0, 0.07, fz + 0.012), Vector3(w, 0.14, 0.024), "beam")
	_box(Vector3(0, h - 0.06, fz + 0.016), Vector3(w + 0.02, 0.05, 0.032), "frame_walnut")
	_box(Vector3(0, h - 0.098, fz + 0.008), Vector3(w, 0.012, 0.018), "brass")
	var panels: int = maxi(2, int(round(w / 0.8)))
	var pw: float = (w - 0.2) / float(panels)
	for i: int in panels:
		var x: float = -w * 0.5 + 0.1 + pw * (float(i) + 0.5)
		_box(Vector3(x, 0.55, fz + 0.006), Vector3(pw - 0.1, 0.7, 0.012), "frame_walnut")
		_box(Vector3(x, 0.55, fz + 0.014), Vector3(pw - 0.24, 0.56, 0.012), "walnut")
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(sx * (w * 0.5 - 0.045), h * 0.5 - 0.02, fz + 0.02), Vector3(0.09, h - 0.06, 0.04), "frame_walnut")
		_box(Vector3(sx * (w * 0.5 - 0.045), h - 0.14, fz + 0.03), Vector3(0.11, 0.05, 0.05), "frame_walnut")
	_cyl(Vector3(0, 0.2, fz + 0.11), 0.016, w - 0.3, "brass", Vector3(0, 0, 90))
	var brackets: int = maxi(2, int(round(w / 1.2)) + 1)
	for i2: int in brackets:
		_box(Vector3(lerpf(-w * 0.5 + 0.25, w * 0.5 - 0.25, float(i2) / float(brackets - 1)), 0.2, fz + 0.06), Vector3(0.02, 0.02, 0.1), "brass")
	# the brass grille. T-586: the teller's window is a framed opening to over his head (two rails used to cross
	# it at his throat): a post each side, corner brackets, a brass disc on the head rail; the mid rail runs on
	# the barred lengths only; a second rail under the top one
	var top: float = 1.98
	var win: float = 0.42
	var x0: float = -w * 0.5 + 0.03
	while x0 < w * 0.5:
		if absf(x0) > win + 0.05:
			_box(Vector3(x0, (h + top) * 0.5, -0.05), Vector3(0.012, top - h, 0.012), "brass")
		x0 += 0.11
	_box(Vector3(0, top, -0.05), Vector3(w, 0.03, 0.03), "brass")
	_box(Vector3(0, top - 0.09, -0.05), Vector3(w, 0.016, 0.016), "brass")
	var seg: float = w * 0.5 - win
	for sx2: float in [-1.0, 1.0]:
		_box(Vector3(sx2 * (win + seg * 0.5), h + 0.5, -0.05), Vector3(seg, 0.02, 0.02), "brass")
		_box(Vector3(sx2 * win, (h + top) * 0.5, -0.05), Vector3(0.034, top - h, 0.034), "brass")
		_obox(Vector3(sx2 * (win - 0.085), top - 0.15, -0.05), Vector3(0.2, 0.024, 0.024), "brass", Vector3(0, 0, sx2 * 38.0))
	_cyl(Vector3(0, top + 0.11, -0.05), 0.09, 0.018, "brass", Vector3(90, 0, 0))
	_cyl(Vector3(0, top + 0.11, -0.038), 0.066, 0.012, "brass_plate", Vector3(90, 0, 0))
	_box(Vector3(0, h + 0.012, 0.12), Vector3(win * 1.5, 0.012, 0.22), "brass_plate")   # the brass money tray
	# a ledger, an ink pot, the bell, the stamp; a lamp hanging over the window
	_box(Vector3(-0.62, h + 0.03, -0.14), Vector3(0.34, 0.04, 0.2), "leather")
	_box(Vector3(-0.62, h + 0.052, -0.14), Vector3(0.32, 0.004, 0.18), "paper_old")
	_box(Vector3(0.52, h + 0.03, -0.12), Vector3(0.05, 0.06, 0.05), "bottle_green")
	_cyl(Vector3(0.62, h + 0.03, 0.18), 0.045, 0.05, "brass")
	_cyl(Vector3(0.62, h + 0.065, 0.18), 0.008, 0.03, "iron")
	_box(Vector3(0.3, h + 0.04, 0.16), Vector3(0.06, 0.08, 0.04), "walnut")
	# T-586: rolled coin and bundled notes at his left hand; a banker's lamp at the customers' end of the counter
	for c: int in 5:
		_cyl(Vector3(0.24 + 0.034 * float(c), h + 0.024, -0.17), 0.015, 0.07, "brass", Vector3(90, 0, 0))
	for nb: int in 3:
		_box(Vector3(0.2, h + 0.022 + 0.03 * float(nb), -0.07), Vector3(0.13, 0.028, 0.07), "paper_old")
		_box(Vector3(0.2, h + 0.022 + 0.03 * float(nb), -0.07), Vector3(0.03, 0.03, 0.072), "cloth_red")
	var lx: float = minf(w * 0.5 - 0.3, 1.1)
	_cyl(Vector3(lx, h + 0.014, 0.12), 0.07, 0.016, "brass")
	_cyl(Vector3(lx, h + 0.13, 0.14), 0.009, 0.24, "brass")
	_cyl(Vector3(lx, h + 0.27, 0.1), 0.05, 0.26, "lamp_green", Vector3(0, 0, 90))
	var desk: OmniLight3D = OmniLight3D.new()
	desk.name = "BankDeskLamp"
	desk.light_color = Color(0.74, 1.0, 0.78)
	desk.light_energy = 0.5
	desk.omni_range = 1.7
	desk.omni_attenuation = 1.4
	add_child(desk)
	desk.position = Vector3(lx, h + 0.2, 0.12)
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.name = "BankLamp"
	lamp.light_color = Color(1.0, 0.74, 0.46)
	lamp.light_energy = 1.6
	lamp.omni_range = 5.5
	lamp.omni_attenuation = 1.3
	lamp.shadow_enabled = true
	add_child(lamp)
	lamp.position = Vector3(0, 2.05, -0.2)
	_cyl(Vector3(0, 2.2, -0.2), 0.12, 0.14, "lantern_glass")
	_cyl(Vector3(0, 2.32, -0.2), 0.008, 0.2, "iron")
	# the safe behind him (the Accounts window has none: the Provider keeps the books)
	if not construct:
		var sf: Array = cfgb.get("safe", [1.6, -1.0])
		var sp: Vector3 = Vector3(float(sf[0]), 0.0, float(sf[1]))
		_solid_box(sp + Vector3(0, 0.55, 0), Vector3(0.75, 1.1, 0.6))
		_box(sp + Vector3(0, 0.55, 0), Vector3(0.75, 1.1, 0.6), "loco_black")
		_box(sp + Vector3(0, 0.55, 0.302), Vector3(0.6, 0.92, 0.01), "steel")
		_cyl(sp + Vector3(0.12, 0.66, 0.32), 0.07, 0.03, "brass", Vector3(90, 0, 0))
		# T-586: its three-spoke wheel, its hinges and the maker's plate
		for k: int in 3:
			_obox(sp + Vector3(-0.1, 0.42, 0.322), Vector3(0.22, 0.02, 0.02), "brass", Vector3(0, 0, 60.0 * float(k)))
		_cyl(sp + Vector3(-0.1, 0.42, 0.33), 0.032, 0.03, "brass", Vector3(90, 0, 0))
		for hy: float in [0.24, 0.86]:
			_box(sp + Vector3(-0.31, hy, 0.31), Vector3(0.035, 0.13, 0.03), "iron")
		_box(sp + Vector3(0, 0.94, 0.31), Vector3(0.22, 0.06, 0.008), "brass_plate")
	# a sign over his head, where the branch has a wall for it (the Crossroads' is painted outside)
	if cfgb.has("sign"):
		var sa: Array = cfgb["sign"]
		var sp2: Vector3 = Vector3(float(sa[0]), float(sa[1]), float(sa[2]))
		var sw: float = float(cfgb.get("sign_width", 2.9))
		_box(sp2 + Vector3(0, 0, -0.02), Vector3(sw, 0.34, 0.03), "black_paint" if construct else "paint_green")
		var l: Label3D = Label3D.new()
		l.text = str(cfgb.get("title", "BANK"))
		l.font_size = 30
		l.pixel_size = 0.0034
		l.modulate = Color(0.78, 0.6, 1.0) if construct else Color(0.92, 0.84, 0.6)
		l.outline_size = 0
		SurfaceText.apply(l)   # T-247
		add_child(l)
		l.position = sp2 + Vector3(0, 0, 0.005)
	if str(cfgb.get("dress", "")) == "shed":
		_build_shed()
	if cfgb.has("kiosk"):
		_build_kiosk(str(cfgb["kiosk"]))


## T-586: the Crossroads' Darlehenskasse is a house of its own (gen_map00 build_bank_shed: its four walls), so it is
## dressed as one (bank.json branches.map00.room, in the branch's frame): a runner from the door to the window, a slip
## desk on the customers' wall, the books in their pigeonholes, the clock, the key board and the house shotgun on the
## wall behind him, a lantern over the door and the house's brass disc on its bracket outside. No lettering (T-247).
func _build_shed() -> void:
	var room: Dictionary = cfgb.get("room", {})
	var xs: Array = room.get("x", [-2.3, 2.3])
	var zs: Array = room.get("z", [-1.3, 1.9])
	var x0: float = float(xs[0])
	var zb: float = float(zs[0])
	var zf: float = float(zs[1])
	var out: float = zf + float(room.get("wall", 0.14))
	var fz: float = COUNTER_D * 0.5
	_box(Vector3(0, 0.036, (fz + zf) * 0.5 + 0.06), Vector3(1.5, 0.012, zf - fz - 0.3), "rug")
	# the slip desk on the customers' wall by the window, its slips, its ink and its pen
	_solid_box(Vector3(x0 + 0.15, 0.55, 1.1), Vector3(0.3, 1.1, 0.8))
	_box(Vector3(x0 + 0.16, 1.06, 1.1), Vector3(0.32, 0.035, 0.84), "walnut")
	for bz: float in [0.76, 1.44]:
		_obox(Vector3(x0 + 0.11, 0.84, bz), Vector3(0.04, 0.44, 0.04), "frame_walnut", Vector3(0, 0, -30))
	_box(Vector3(x0 + 0.17, 1.084, 0.98), Vector3(0.16, 0.012, 0.22), "paper_old")
	_box(Vector3(x0 + 0.2, 1.105, 1.36), Vector3(0.06, 0.05, 0.06), "bottle_green")
	_obox(Vector3(x0 + 0.2, 1.18, 1.36), Vector3(0.008, 0.15, 0.008), "black_paint", Vector3(14, 0, 10))
	# the wall behind him: the books in their pigeonholes on his right
	var cx: float = -1.3
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 586
	_box(Vector3(cx, 1.45, zb + 0.02), Vector3(1.3, 1.02, 0.03), "frame_walnut")
	for r: int in 4:
		_box(Vector3(cx, 0.955 + 0.33 * float(r), zb + 0.13), Vector3(1.3, 0.025, 0.22), "walnut")
	for u: int in 5:
		_box(Vector3(cx - 0.65 + 0.325 * float(u), 1.45, zb + 0.13), Vector3(0.025, 1.0, 0.22), "walnut")
	for r2: int in 3:
		for u2: int in 4:
			var cell: Vector3 = Vector3(cx - 0.4875 + 0.325 * float(u2), 0.97 + 0.33 * float(r2), zb + 0.13)
			var books: int = rng.randi_range(0, 4)
			for b: int in books:
				var tall: float = rng.randf_range(0.2, 0.27)
				_obox(cell + Vector3(-0.12 + 0.056 * float(b), tall * 0.5, 0.0), Vector3(0.045, tall, 0.17), ["leather", "cloth_red", "cloth_green", "cloth_navy", "leather"][rng.randi_range(0, 4)], Vector3(0, 0, rng.randf_range(-3.0, 3.0)))
			if books < 3:
				_box(cell + Vector3(0.09, 0.03, 0.0), Vector3(0.1, 0.05, 0.16), "paper_old")
	# the house shotgun on its pegs over them, the clock, the key board over the safe
	for g: float in [-0.014, 0.014]:
		_cyl(Vector3(cx - 0.12, 2.14 + g, zb + 0.07), 0.013, 0.74, "iron", Vector3(0, 0, 90))
	_obox(Vector3(cx + 0.42, 2.105, zb + 0.07), Vector3(0.36, 0.075, 0.036), "walnut", Vector3(0, 0, -9))
	for px: float in [cx - 0.36, cx + 0.3]:
		_box(Vector3(px, 2.1, zb + 0.05), Vector3(0.02, 0.02, 0.1), "iron")
	_cyl(Vector3(0.72, 1.86, zb + 0.035), 0.18, 0.07, "frame_walnut", Vector3(90, 0, 0))
	_cyl(Vector3(0.72, 1.86, zb + 0.072), 0.15, 0.008, "enamel_white", Vector3(90, 0, 0))
	_obox(Vector3(0.72 - 0.028, 1.86 + 0.034, zb + 0.08), Vector3(0.012, 0.09, 0.004), "black_paint", Vector3(0, 0, 40))
	_obox(Vector3(0.72 + 0.04, 1.86 + 0.045, zb + 0.08), Vector3(0.009, 0.125, 0.004), "black_paint", Vector3(0, 0, -42))
	_cyl(Vector3(0.72, 1.86, zb + 0.084), 0.012, 0.006, "brass", Vector3(90, 0, 0))
	_box(Vector3(1.72, 1.58, zb + 0.02), Vector3(0.5, 0.3, 0.02), "walnut")
	for ky: int in 6:
		var kp: Vector3 = Vector3(1.72 - 0.17 + 0.17 * float(ky % 3), 1.64 - 0.13 * float(int(ky / 3)), zb + 0.036)
		_box(kp, Vector3(0.012, 0.07, 0.006), "brass")
		_cyl(kp + Vector3(0, 0.045, 0), 0.014, 0.006, "brass", Vector3(90, 0, 0))
	if not bool(room.get("porch", true)):   # (T-627: the town's hall has its own front)
		return
	# outside: a lantern on its bracket over the door, the house's brass disc on a bracket at the corner
	_box(Vector3(0, 2.24, out + 0.15), Vector3(0.03, 0.03, 0.3), "iron")
	_box(Vector3(0, 2.07, out + 0.28), Vector3(0.15, 0.2, 0.15), "lantern_glass")
	_box(Vector3(0, 2.185, out + 0.28), Vector3(0.2, 0.03, 0.2), "iron")
	_box(Vector3(0, 1.96, out + 0.28), Vector3(0.17, 0.02, 0.17), "iron")
	var door: OmniLight3D = OmniLight3D.new()
	door.name = "BankDoorLamp"
	door.light_color = Color(1.0, 0.72, 0.42)
	door.light_energy = 1.2
	door.omni_range = 5.0
	door.omni_attenuation = 1.3
	add_child(door)
	door.position = Vector3(0, 2.0, out + 0.45)
	var sx: float = float(xs[1]) - 0.1
	_box(Vector3(sx, 2.26, out + 0.32), Vector3(0.03, 0.03, 0.64), "iron")
	_obox(Vector3(sx, 2.13, out + 0.16), Vector3(0.02, 0.02, 0.36), "iron", Vector3(42, 0, 0))
	for cz: float in [0.3, 0.56]:
		_box(Vector3(sx, 2.19, out + cz), Vector3(0.006, 0.12, 0.006), "iron")
	_cyl(Vector3(sx, 1.93, out + 0.43), 0.2, 0.03, "brass", Vector3(0, 0, 90))
	_cyl(Vector3(sx, 1.93, out + 0.43), 0.14, 0.038, "brass_plate", Vector3(0, 0, 90))


## T-627: the branch's own four walls and roof, the same on every map in that map's colours: boarded sides on a plinth,
## posts at the corners, a roof that leans out over whoever stands at the window, and along its front a board with BANK
## on it in lamps, read from across a yard. A brass coin hangs out at the side for whoever comes along the wall.
func _build_kiosk(style: String) -> void:
	var k: Array = KIOSKS.get(style, KIOSKS["green"])
	var wall: String = k[0]
	var trim: String = k[1]
	var top: String = k[2]
	var lit: Color = k[3]
	var white: bool = wall == "enamel_white"
	var hw: float = float(cfgb.get("width", 3.0)) * 0.5
	var zb: float = -1.62
	var zf: float = 0.3
	var h: float = float(cfgb.get("h", 2.5))
	# --- walls: one solid each, boards and rails outside, a lining inside
	_solid_box(Vector3(0, h * 0.5, zb), Vector3(hw * 2.0 + 0.2, h, 0.1))
	_box(Vector3(0, h * 0.5, zb), Vector3(hw * 2.0 + 0.16, h, 0.08), wall)
	_box(Vector3(0, h * 0.5, zb + 0.048), Vector3(hw * 2.0, h - 0.02, 0.012), "steel" if white else "wainscot_matte")
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * (hw + 0.05)
		_solid_box(Vector3(x, h * 0.5, (zb + zf) * 0.5), Vector3(0.1, h, zf - zb))
		_box(Vector3(x, h * 0.5, (zb + zf) * 0.5), Vector3(0.08, h, zf - zb - 0.06), wall)
		_box(Vector3(x, 0.09, (zb + zf) * 0.5), Vector3(0.13, 0.18, zf - zb + 0.02), "steel" if white else "stone")
		for y: float in [1.06, h - 0.1]:
			_box(Vector3(x + sx * 0.046, y, (zb + zf) * 0.5), Vector3(0.02, 0.08, zf - zb - 0.1), trim)
		for i: int in 5:   # the joints between its boards
			_box(Vector3(x + sx * 0.0405, h * 0.5, lerpf(zb + 0.2, zf - 0.2, float(i) / 4.0)), Vector3(0.006, h - 0.26, 0.014), "char")
		for z: float in [zb, zf]:
			_box(Vector3(x, h * 0.5 + 0.05, z), Vector3(0.14, h + 0.1, 0.12), trim)
	_box(Vector3(0, 0.09, zb), Vector3(hw * 2.0 + 0.24, 0.18, 0.12), "steel" if white else "stone")
	# --- the roof, higher in front; its rafters; the snow on it
	var lean: float = 5.0
	_solid_box(Vector3(0, h + 0.18, -0.3), Vector3(hw * 2.0 + 0.6, 0.16, 3.0))
	_obox(Vector3(0, h + 0.2, -0.3), Vector3(hw * 2.0 + 0.62, 0.07, 3.02), top, Vector3(-lean, 0, 0))
	for i2: int in 5:
		_obox(Vector3(lerpf(-hw - 0.1, hw + 0.1, float(i2) / 4.0), h + 0.13, -0.3), Vector3(0.07, 0.08, 2.9), trim, Vector3(-lean, 0, 0))
	if bool(cfgb.get("snow", false)):
		_obox(Vector3(0, h + 0.27, -0.42), Vector3(hw * 2.0 + 0.5, 0.08, 2.6), "snow", Vector3(-lean, 0, 0))
	# --- the board: a box with a frame, the word in lamps, a row of bulbs under it
	var by: float = h + 0.42
	var bw: float = minf(hw * 2.0 + 0.3, 3.4)
	_box(Vector3(0, by, 1.16), Vector3(bw, 0.62, 0.1), trim)
	_box(Vector3(0, by, 1.2), Vector3(bw - 0.12, 0.5, 0.05), "black_paint")
	for sy: float in [-1.0, 1.0]:
		_box(Vector3(0, by + sy * 0.29, 1.21), Vector3(bw + 0.004, 0.04, 0.08), "brass")
	for sx2: float in [-1.0, 1.0]:
		_box(Vector3(sx2 * (bw * 0.5 - 0.02), by, 1.21), Vector3(0.04, 0.6, 0.078), "brass")
		_obox(Vector3(sx2 * (bw * 0.5 - 0.2), by + 0.1, 0.72), Vector3(0.04, 0.04, 0.9), "iron", Vector3(24, 0, 0))
	for i3: int in 11:
		_cyl(Vector3(lerpf(-bw * 0.5 + 0.12, bw * 0.5 - 0.12, float(i3) / 10.0), by - 0.335, 1.2), 0.026, 0.05, "bulb_warm")
	for front: bool in [true, false]:   # read from the front, and from behind over the roof
		var word: Label3D = Label3D.new()
		word.name = "BankWord" if front else "BankWordBack"
		word.text = "BANK"
		word.font = MenuKit.type_font()
		word.font_size = 120
		word.pixel_size = 0.0036
		word.outline_size = 0
		word.modulate = Color(lit.r * 1.5, lit.g * 1.5, lit.b * 1.5)
		word.visibility_range_end = 70.0
		word.position = Vector3(0, by - 0.005, 1.232 if front else 1.104)
		word.rotation.y = 0.0 if front else PI
		add_child(word)
	# --- a boarded wing at the back for the tonic that stands beside it
	var tonic: Dictionary = cfgb.get("cabinet", cfgb.get("ledger", {}))
	if tonic.has("at") and absf(float(tonic["at"][0])) < hw + 1.5 and absf(float(tonic["at"][1])) < 1.3:
		var ws: float = signf(float(tonic["at"][0]))
		var wx: float = ws * (hw + 0.1 + 0.68)
		var wz: float = float(tonic["at"][1]) - 0.62
		_solid_box(Vector3(wx, 1.15, wz), Vector3(1.36, 2.3, 0.1))
		_box(Vector3(wx, 1.15, wz), Vector3(1.36, 2.3, 0.07), wall)
		_box(Vector3(wx, 0.09, wz), Vector3(1.38, 0.18, 0.12), "steel" if white else "stone")
		_box(Vector3(wx, 2.32, wz), Vector3(1.42, 0.07, 0.14), trim)
		_box(Vector3(ws * (hw + 0.1 + 1.34), 1.18, wz), Vector3(0.1, 2.36, 0.12), trim)
		for i4: int in 5:
			_box(Vector3(wx - 0.5 + 0.25 * float(i4), 1.2, wz + 0.036), Vector3(0.014, 2.1, 0.006), "char")
	# --- the coin on its bracket, both sides
	for sx3: float in [-1.0, 1.0]:
		var cx: float = sx3 * (hw + 0.44)
		_box(Vector3(sx3 * (hw + 0.3), 2.3, 0.02), Vector3(0.42, 0.03, 0.03), "iron")
		_cyl(Vector3(cx, 2.05, 0.02), 0.2, 0.04, "brass", Vector3(90, 0, 0))
		_cyl(Vector3(cx, 2.05, 0.02), 0.15, 0.056, "brass_plate", Vector3(90, 0, 0))
		_box(Vector3(cx, 2.26, 0.02), Vector3(0.014, 0.1, 0.014), "iron")
	# --- behind him: the books in their pigeonholes
	var shelf: float = minf(hw * 2.0 - 1.3, 1.5)
	if not construct and shelf > 0.6:
		var sc: float = -hw + shelf * 0.5 + 0.1
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 627
		var cols: int = maxi(2, int(shelf / 0.34))
		_box(Vector3(sc, 1.5, zb + 0.07), Vector3(shelf, 0.98, 0.03), "frame_walnut")
		for r: int in 4:
			_box(Vector3(sc, 1.02 + 0.32 * float(r), zb + 0.17), Vector3(shelf, 0.024, 0.2), "walnut")
		for u: int in cols + 1:
			_box(Vector3(sc - shelf * 0.5 + shelf * float(u) / float(cols), 1.5, zb + 0.17), Vector3(0.022, 0.97, 0.196), "walnut")
		for r2: int in 3:
			for u2: int in cols:
				for b: int in rng.randi_range(2, 5):
					var tall: float = rng.randf_range(0.19, 0.26)
					_obox(Vector3(sc - shelf * 0.5 + shelf * (float(u2) + 0.5) / float(cols) - 0.12 + 0.05 * float(b), 1.032 + 0.32 * float(r2) + tall * 0.5, zb + 0.17),
						Vector3(0.042, tall, 0.15), ["leather", "cloth_red", "cloth_green", "cloth_navy"][rng.randi_range(0, 3)], Vector3(0, 0, rng.randf_range(-3.0, 3.0)))
	var porch: OmniLight3D = OmniLight3D.new()
	porch.name = "BankPorchLamp"
	porch.light_color = Color(lit.r, lit.g * 0.94, lit.b * 0.9)
	porch.light_energy = 1.9
	porch.omni_range = 6.5
	porch.omni_attenuation = 1.2
	porch.distance_fade_enabled = true
	porch.distance_fade_begin = 38.0
	porch.distance_fade_length = 8.0
	add_child(porch)
	porch.position = Vector3(0, 2.3, 0.95)
	_cyl(Vector3(0, 2.5, 0.95), 0.09, 0.06, "iron")
	_cyl(Vector3(0, 2.44, 0.95), 0.06, 0.07, "bulb_warm")


func _obox(c: Vector3, sz: Vector3, mat: String, rot: Vector3) -> void:
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	var xf: Transform3D = Transform3D(Basis.from_euler(rot * (PI / 180.0)), c)
	if _add_piece(bm, mat, xf):
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = Mats.get_mat(mat)
	mi.transform = xf
	add_child(mi)


## T-139: material -> SurfaceTool while the furniture is built (null = add each piece as its own node).
var _batch: Variant = null


func _add_piece(mesh: PrimitiveMesh, mat: String, xf: Transform3D) -> bool:
	if not (_batch is Dictionary):
		return false
	var b: Dictionary = _batch
	if not b.has(mat):
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		b[mat] = st
	(b[mat] as SurfaceTool).append_from(mesh, 0, xf)
	return true


func _flush_batch() -> void:
	if not (_batch is Dictionary):
		return
	var b: Dictionary = _batch
	_batch = null
	for mat: String in b:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Furniture_" + mat
		mi.mesh = (b[mat] as SurfaceTool).commit()
		mi.material_override = Mats.get_mat(mat)
		add_child(mi)


## T-141: The garrison pay office (Mondlicht's concourse): no clerk, a brass plate on the wall behind the grille
## with three speaking tubes (the Operator answers), an amber pilot lamp and a brass bell pull. The Operator is "the
## teller": his lines play from the plate.
func _build_construct_window() -> void:
	var z: float = float(cfgb.get("teller_z", -0.5))
	_box(Vector3(0, 1.55, z - 0.1), Vector3(1.5, 0.9, 0.04), "brass_plate")
	_box(Vector3(0, 1.55, z - 0.07), Vector3(1.38, 0.78, 0.01), "black_paint")
	for i: int in 3:
		var x: float = -0.4 + i * 0.4
		_cyl(Vector3(x, 1.55, z + 0.0), 0.05, 0.14, "brass", Vector3(90, 0, 0))
		_cyl(Vector3(x, 1.55, z + 0.08), 0.085, 0.03, "brass", Vector3(90, 0, 0))
		_cyl(Vector3(x, 1.55, z + 0.098), 0.06, 0.012, "iron", Vector3(90, 0, 0))
	var pilot: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	pilot.mesh = sm
	pilot.material_override = Interactable.greybox_mat(Color(1, 0.65, 0.26), 1.5)
	pilot.position = Vector3(0.6, 1.88, z - 0.05)
	add_child(pilot)
	var vl: OmniLight3D = OmniLight3D.new()
	vl.name = "AccountsGlow"
	vl.light_color = Color(1, 0.65, 0.26)
	vl.light_energy = 0.5
	vl.omni_range = 3.0
	add_child(vl)
	vl.position = Vector3(0.6, 1.88, z + 0.1)
	_cyl(Vector3(-0.62, 1.86, z - 0.04), 0.03, 0.05, "brass", Vector3(90, 0, 0))   # the bell pull
	_voice_anchor = Vector3(0, 1.55, z + 0.1)


var _voice_anchor: Vector3 = Vector3.ZERO


func _box(c: Vector3, sz: Vector3, mat: String) -> void:
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	if _add_piece(bm, mat, Transform3D(Basis(), c)):
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = Mats.get_mat(mat)
	mi.position = c
	add_child(mi)


func _cyl(c: Vector3, r: float, h: float, mat: String, rot: Vector3 = Vector3.ZERO) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	if _add_piece(cm, mat, Transform3D(Basis.from_euler(rot * (PI / 180.0)), c)):
		mi.free()
		return
	mi.mesh = cm
	mi.material_override = Mats.get_mat(mat)
	mi.position = c
	mi.rotation_degrees = rot
	add_child(mi)


func _solid_box(c: Vector3, sz: Vector3) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	sb.set_meta("no_mantle", true)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var bs: BoxShape3D = BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	sb.add_child(cs)
	add_child(sb)
	sb.position = c


# ================================================================== the teller

func _physics_process(delta: float) -> void:
	_check_t -= delta
	_scared_t = maxf(0.0, _scared_t - delta)
	if armed():
		_guard(delta)
	if _check_t > 0.0 or (teller == null and not construct):
		return
	_check_t = 0.4
	var near: bool = _dead_near(float(BankAccount.cfg().get("teller_scared_m", 12.0)))
	if armed():
		# T-586: the dead about and nobody at the window to cover: he has a word for them, when somebody is near enough to hear it
		if near and target == null and _human_near(float((BankAccount.cfg().get("guard", {}) as Dictionary).get("watch_hear_m", 22.0))) != null:
			say("BANK_WATCH")
	else:
		if teller != null:
			teller.set_pose(&"cower" if near or _scared_t > 0.0 else &"clutch")
		if near:
			say("BANK_SCARED")
	var h: Player = _human_near(5.0)
	if h != null and not _greeted:
		_greeted = true
		say(str(cfgb.get("greet", "BANK_GREET")))


func _on_shot(_p: int, _w: StringName, _u: bool, origin: Vector3, _d: Vector3) -> void:
	if armed():
		return   # (T-586: a shot in his bank no longer makes him jump)
	if (teller != null or construct) and origin.distance_to(global_position) < 9.0:
		_scared_t = 2.5
		if teller != null:
			teller.flinch()


func _dead_near(r: float) -> bool:
	if map == null or map.director == null:
		return false
	for z: Variant in map.director.active_zombies():
		if is_instance_valid(z) and (z as Node3D).global_position.distance_to(global_position) < r:
			return true
	return false


func _human_near(r: float) -> Player:
	if map == null:
		return null
	for k: Variant in map.players.keys():
		var p: Player = map.players[k] as Player
		if p != null and not p.is_bot and p.global_position.distance_to(global_position) < r:
			return p
	return null


## T-586: the armed teller's own lines: BANK_GREET -> BANKER_GREET, ... (written for the man he is now; a teller
## with none in a category keeps the BANK_ ones).
static func steady_of(category: String) -> String:
	return "BANKER_" + category.trim_prefix("BANK_") if category.begins_with("BANK_") else category


func _pool(spk: String, category: String) -> Array:
	var pool: Array = []
	for id: String in GLVO.lines.keys():
		var rec: Dictionary = GLVO.lines[id]
		if str(rec.get("speaker", "")) == spk and str(rec.get("category", "")) == category and id != _last_line:
			pool.append(id)
	return pool


## One of his lines for a category (bank.json line_cooldown_s), positional at him, subtitled with his name.
func say(category: String) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var cds: Dictionary = BankAccount.cfg().get("line_cooldown_s", {})
	if now < float(_said_at.get(category, -INF)) + float(cds.get(category, 8.0)):
		return
	var spk: String = str(tcfg.get("speaker", "TEL"))
	var pool: Array = _pool(spk, steady_of(category)) if armed() else []
	if pool.is_empty():
		pool = _pool(spk, category)
	if pool.is_empty():
		return
	_said_at[category] = now
	var line: String = str(pool[_rng.randi_range(0, pool.size() - 1)])
	_last_line = line
	var rec2: Dictionary = GLVO.lines[line]
	var text: String = GLVO.strip_tags(str(rec2.get("text", "")))
	var dur: float = GLVO.duration_for(text, GLVO.rules)
	var path: String = GLVO.audio_path(StringName(line))
	GLVO.when_ready(path, _voice_line.bind(line, text, dur, path))   # T-265: when its file is in memory


func _voice_line(line: String, text: String, dur: float, path: String) -> void:
	if path != "":
		var stream: AudioStream = GLVO.load_stream(path)
		if stream != null:
			var ap: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
			ap.bus = GLVO.bus_for_line(StringName(line))   # T-205
			ap.stream = stream
			ap.unit_size = 5.0
			ap.max_distance = 30.0
			add_child(ap)
			ap.position = (teller.position + Vector3(0, 1.6, 0)) if teller != null else _voice_anchor
			ap.play()
			ap.finished.connect(ap.queue_free)
			dur = maxf(dur, stream.get_length())
	lines_said += 1
	GLBus.vo_line_started.emit(StringName(line), StringName(str(tcfg.get("display", "TELLER"))), text, dur)


# ================================================================== the guard (T-586)

var target: Zombie = null         # what he is aiming at (every peer picks its own; the host's is the one shot)
var rounds: int = 0               # left in the cylinder (the host)
var kills: int = 0
var shots_fired: int = 0
var _aim_t: float = 0.0
var _fire_cd: float = 0.0
var _reload_t: float = 0.0
var _keep_t: float = 0.0
var _scan_t: float = 0.0


## A teller of flesh and blood with the house revolver (not Darkmatter's speaking tube).
func armed() -> bool:
	return teller is BankTeller


## The living players he covers: those within `r` of the window.
func customers(r: float) -> Array[Player]:
	var out: Array[Player] = []
	if map == null or counter == null:
		return out
	for k: Variant in map.players.keys():
		var p: Player = (map.players[k] if is_instance_valid(map.players[k]) else null) as Player
		if p != null and is_instance_valid(p) and not p.downed and p.global_position.distance_to(counter.global_position) < r:
			out.append(p)
	return out


## What he shoots next: the dead thing nearest a customer, within threat_m of them and range_m of him, that he can
## see from where he stands (walls and doors block). Null: nothing, or nobody at the window.
func pick_target(g: Dictionary) -> Zombie:
	if map == null or map.director == null or teller == null or not is_inside_tree():
		return null
	var cust: Array[Player] = customers(float(g.get("cover_m", 4.0)))
	if cust.is_empty():
		return null
	var eye: Vector3 = teller.global_position + Vector3.UP * 1.5
	var range2: float = pow(float(g.get("range_m", 16.0)), 2.0)
	var best: Zombie = null
	var best_d: float = pow(float(g.get("threat_m", 10.0)), 2.0)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for z: Zombie in map.director.active_zombies():
		if not is_instance_valid(z) or not z.is_active() or z.is_reserved():
			continue
		if z.state == Zombie.State.EMERGE or z.state == Zombie.State.TO_WINDOW or z.state == Zombie.State.WAIT_WINDOW:
			continue   # still outside
		if CloseQuarters.is_boss(z) and not bool(g.get("bosses", false)):
			continue
		if z.global_position.distance_squared_to(eye) > range2:
			continue
		var d2: float = INF
		for p: Player in cust:
			d2 = minf(d2, z.global_position.distance_squared_to(p.global_position))
		if d2 >= best_d:
			continue
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, z.global_position + Vector3.UP * 1.3, 1 | (1 << 8))
		if not space.intersect_ray(q).is_empty():
			continue
		best = z
		best_d = d2
	return best


func _guard(delta: float) -> void:
	var g: Dictionary = BankAccount.cfg().get("guard", {})
	var bt: BankTeller = teller as BankTeller
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.2
		var was: Zombie = target
		target = pick_target(g)
		if target != null and was == null and _keep_t <= 0.0 and _rng.randf() < float(g.get("line_chance", 0.6)):
			say("BANK_COVER")
	if target != null and (not is_instance_valid(target) or not target.is_active()):
		target = null
	if target == null:
		_aim_t = 0.0
		_keep_t = maxf(0.0, _keep_t - delta)
		if _keep_t <= 0.0 and _reload_t <= 0.0:
			if bt.drawn:
				rounds = int(g.get("shots", 6))   # he fills the cylinder as he lays it down
			bt.stand_down()
	else:
		_keep_t = float(g.get("keep_out_s", 3.0))
		bt.aim_at(target.global_position + Vector3.UP * 1.25)
	if not Net.is_authority():
		return
	_fire_cd = maxf(0.0, _fire_cd - delta)
	if _reload_t > 0.0:
		_reload_t -= delta
		if _reload_t <= 0.0:
			rounds = int(g.get("shots", 6))
			_set_reloading(false)
		return
	if target == null:
		return
	_aim_t += delta
	if _aim_t >= float(g.get("aim_s", 0.45)) and _fire_cd <= 0.0:
		_fire_cd = float(g.get("interval_s", 0.6))
		shoot(target, g)


## What one of his shots does (pure): the weapon's damage in the form he carries it, a head head_mult times that.
static func shot_damage(g: Dictionary, head: bool) -> float:
	var table: Dictionary = GLData.table("weapons")
	var id: String = str(g.get("weapon", "webley"))
	var row: Dictionary = (table.get("weapons", {}) as Dictionary).get(id, {})
	if bool(g.get("upgraded", true)):
		row = (table.get("upgraded", {}) as Dictionary).get(str(row.get("upgraded", id + "_up")), row)
	return float(row.get("damage", 100.0)) * (float(g.get("head_mult", 2.0)) if head else 1.0)


## One shot (the host): a hit roll, the damage (by_player 0: no Scrip, nobody's kill), the stagger; shown everywhere.
func shoot(z: Zombie, g: Dictionary) -> void:
	rounds -= 1
	shots_fired += 1
	var hit: bool = _rng.randf() < float(g.get("hit_chance", 0.9))
	var head: bool = hit and _rng.randf() < float(g.get("head_chance", 0.35))
	var to: Vector3 = z.global_position + Vector3.UP * (1.55 if head else 1.2)
	if not hit:
		to += Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.1, 0.6), _rng.randf_range(-0.6, 0.6))
	_show_shot(to)
	Net.mirror(self, &"_net_shot", [to])
	if hit and z.is_active():
		if z.take_damage(shot_damage(g, head), &"head" if head else &"torso", StringName(str(g.get("weapon", "webley"))), 0, &"bullet"):
			kills += 1
			if _rng.randf() < float(g.get("line_chance", 0.6)):
				say("BANK_KILL")
				Net.mirror(self, &"_net_line", ["BANK_KILL"])
		else:
			z.stun(float(g.get("stagger_s", 0.7)))
	if rounds <= 0:
		_reload_t = float(g.get("reload_s", 3.0))
		_set_reloading(true)


func _show_shot(to: Vector3) -> void:
	var bt: BankTeller = teller as BankTeller
	if bt != null:
		bt.aim_at(to)
		bt.fire(to)


func _set_reloading(on: bool) -> void:
	_net_reload(on)
	Net.mirror(self, &"_net_reload", [on])


func _net_shot(to: Vector3) -> void:
	if not Net.is_authority():
		shots_fired += 1
		_keep_t = float((BankAccount.cfg().get("guard", {}) as Dictionary).get("keep_out_s", 3.0))
	_show_shot(to)


func _net_reload(on: bool) -> void:
	var bt: BankTeller = teller as BankTeller
	if bt == null:
		return
	bt.reloading = on
	if on:
		bt.drawn = true
	AudioDirector.play_3d("reload_start" if on else "reload_end", bt.global_position + Vector3.UP * 1.2, -6.0, 0.05)


func _net_line(category: String) -> void:
	say(category)
