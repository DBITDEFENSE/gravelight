class_name MoonGate
extends Interactable
## T-622 (the owner, 30 December: "Create a tele-porter between one front and the moon ... Put the tele-porter in
## underground area in one front"): the Moon Gate, one end of it. A steel plate big enough for a squad, three coil
## towers round it, three hoops hung over it. Woken once (moon_gate.json "price"), it takes the whole squad to the other
## end and back as often as they like: every living player in the ring, one of them on the desk's lever. The hoops come
## down over them and tumble faster and faster, the light goes white, the other map loads and they stand on the other
## plate with everything they carried (Campaign.snapshot, Campaign.travel), in the same round, and that map is as they
## left it (WorldMemory).
##
## The host decides (the price, the ballot, the jump); every machine plays the jump from the one call that starts it.
## The node stands in the middle of the plate; the desk is at its local +Z.

const DATA: String = "res://data/gravelight/moon_gate.json"
const AWAKE: StringName = &"moon_gate_awake"
const REST: StringName = &"moon_gate_rest"
const COUNT: StringName = &"gate_count"
const SETTLED: StringName = &"tide_settled"        # T-626: the Ring's king is down: the gate costs nothing and needs no rest
const DESK_Z: float = 4.15
const TOWERS: Array = [-90.0, 30.0, 150.0]         # where the coil towers stand (degrees round the plate, 90 = the desk's side)
const TOWER_R: float = 4.45
const HOOPS: Array = [[3.35, 0.13], [2.95, 0.115], [2.55, 0.1]]   # radius, tube

## Tests and tools: the jump runs this many times faster (1: real time).
static var speed: float = 1.0

var map: MapRoot
var cfg: Dictionary = {}
var side: Dictionary = {}
var votes: Dictionary = {}
var going: bool = false
var _payload: Dictionary = {}
var _t: float = 0.0
var _tick: float = 0.0
var _life: float = 0.0
var _whirl: float = 0.0          # how far the hoops are down and turning (0 idle .. 1)
var _hoops: Array[Node3D] = []
var _heart: Node3D
var _light: OmniLight3D
var _rays: MeshInstance3D
var _ray_mat: StandardMaterial3D
var _state: Label3D
var _lamps: Array[MeshInstance3D] = []
var _white: ColorRect
var _hum: AudioStreamPlayer3D
var _was: Dictionary = {}
var _marked: bool = false


static func table() -> Dictionary:
	return GLData.load_json(DATA)


static func side_of(map_id: StringName) -> Dictionary:
	return (table()["sides"] as Dictionary).get(String(map_id), {})


## The gate of this map, if it has an end here (null otherwise). Before MapRoot looks at lamps and shadows.
static func attach(root: MapRoot) -> MoonGate:
	var s: Dictionary = side_of(root.map_id)
	if s.is_empty() or (root.map_id == &"map00_crossroads" and root.get_node_or_null("TheDeep/TwinGalleries") == null):
		return null
	var g: MoonGate = MoonGate.new()
	g.name = "MoonGate"
	g.map = root
	g.cfg = table()
	g.side = s
	g.position = place(root.map_id)
	g.rotation.y = deg_to_rad(float(s["yaw"]))
	g.interact_size = Vector3(1.5, 1.6, 0.9)
	g.interact_offset = Vector3(0, 0.95, DESK_Z)
	root.add_child(g)
	return g


## The middle of the plate on `map_id` (the Moon's ground is a height field: it lies on it).
static func place(map_id: StringName) -> Vector3:
	var a: Array = side_of(map_id)["at"]
	var p: Vector3 = Vector3(float(a[0]), float(a[1]), float(a[2]))
	return MoonGround.lie(p) if map_id == &"map04d_mondlicht" else p


## Where player `pid` stands when the squad comes in by the gate: a transform, or null when they come another way.
static func arrival(root: MapRoot, pid: int) -> Variant:
	if not Campaign.arriving(root.map_id) or str(Campaign.carry.get("by", "")) != "gate":
		return null
	var i: int = maxi(0, GameState.player_ids.find(pid))
	var s: Dictionary = side_of(root.map_id)
	var yaw: float = deg_to_rad(float(s["yaw"]))
	var a: float = yaw + TAU * (i + 0.5) / maxf(4.0, GameState.player_ids.size())
	var at: Vector3 = place(root.map_id) + Vector3(sin(a), 0, cos(a)) * float(table()["stand_m"]) + Vector3.UP * 0.14
	return Transform3D(Basis(Vector3.UP, yaw + PI), at)   # (facing the desk and the way out)


func _ready() -> void:
	super._ready()
	add_to_group(&"moon_gate")
	GLBus.round_ended.connect(_rested)
	var pay: Dictionary = Campaign.arrival_payload(map.map_id)
	if str(pay.get("by", "")) == "gate":
		_whirl = 1.0
		if Net.is_authority():
			GameState.flags[REST] = true
		if map.one_front and not (pay.get("worlds", {}) as Dictionary).has(String(map.map_id)):   # (a squad that began on the Moon: the way up is open)
			GameState.flags[&"deep_well"] = true
		if not map.one_front or GameState.open_zones.has(&"GALLERIES"):
			return
		GameState.open_zones[&"GALLERIES"] = true


func _rested(_round: int) -> void:
	if Net.is_authority() and GameState.has_flag(REST):
		GameState.set_flag(REST, false)


# ---------------------------------------------------------------- who may, and what it says

func line_here() -> bool:
	return map != null and (map.one_front or map.map_id == &"map04d_mondlicht")


func powered() -> bool:
	return GameState.power_on or not map.one_front


func awake() -> bool:
	return GameState.has_flag(AWAKE)


func cost() -> int:
	return 0 if GameState.has_flag(SETTLED) else int(cfg["price"])


## Every living human who is still playing: the ones who must stand in the ring.
func needed() -> Array[int]:
	var ids: Array[int] = []
	for pid: int in GameState.human_ids():
		var p: Player = map.players.get(pid) as Player
		if p != null and p.is_alive() and not p.spectating:
			ids.append(pid)
	return ids


func in_ring(p: Player) -> bool:
	var d: Vector3 = p.global_position - global_position
	return absf(d.y) < 3.0 and Vector2(d.x, d.z).length() <= float(cfg["ring_m"])


func _there() -> int:
	var n: int = 0
	for pid: int in needed():
		if in_ring(map.players[pid] as Player):
			n += 1
	return n


## What stands in the way: "" nothing, else the key of the words for it.
func hindrance() -> String:
	if not line_here():
		return "dead"
	if not powered():
		return "power"
	if not awake():
		return "wake"
	if GameState.has_flag(&"boss_fight") or GameState.has_flag(&"holdout"):
		return "boss"
	if GameState.has_flag(REST) and not GameState.has_flag(SETTLED):
		return "rest"
	return ""


func can_interact(p: Player) -> bool:
	if going or p == null or p.is_bot or not p.is_alive() or p.spectating or p.carry != null or GameState.phase != GameState.Phase.PLAYING:
		return false
	return hindrance() in ["", "wake"]


func hold_time(_p: Player) -> float:
	return float(cfg["hold_s"])


func get_prompt(p: Player) -> String:
	if going:
		return ""
	var t: Dictionary = cfg["text"]
	var why: String = hindrance()
	match why:
		"":
			return str(t["ready_front" if map.one_front else "ready_moon"]) % [prompt_key(&"interact"), _there(), needed().size()]
		"wake":
			return str(t["wake"]) % [prompt_key(&"interact"), price_str(p, cost())]
	return str(t[why])


func interact(p: Player) -> void:
	if not Net.is_authority() or not can_interact(p):
		return
	if not awake():
		if try_purchase(p, &"moon_gate", cost()):
			GameState.set_flag(AWAKE)
			Net.mirror(self, &"_woken")
			_woken()
		return
	var party: Array[int] = needed()
	if _there() < party.size():
		p.flash_prompt_denied()
		feedback_2d(p, "deny", -4.0)
		return
	leave()


func _woken() -> void:
	AudioDirector.play_3d(str(cfg["sounds"]["wake"]), global_position + Vector3.UP * 3.0, 2.0)
	if map.hud != null:
		map.hud.show_banner(str(cfg["text"]["awake"]), 4.0)


# ---------------------------------------------------------------- the jump

## The round the squad left, so that the other side goes on with the same one (pure): the one under way begins again
## over there; between two rounds the next one comes.
static func left_round(current: int, between: bool) -> int:
	return maxi(0, current if between else current - 1)


func leave() -> void:
	var target: StringName = StringName(str(side["target"]))
	if not map.claim_departure(self):
		return
	var pay: Dictionary = Campaign.snapshot(map, target, "")
	var there: Dictionary = (pay.get("worlds", {}) as Dictionary).get(String(target), {})
	pay["by"] = "gate"
	pay["round"] = left_round(RoundManager.current_round, RoundManager.state == RoundManager.State.BREAK)
	pay["scene"] = str(there.get("scene", side["scene"]))
	if there.has("seed"):
		pay["seed"] = int(there["seed"])
	var errors: PackedStringArray = Campaign.validate_payload(pay.merged({"round": maxi(1, int(pay["round"]))}, true), GLData.table("weapons"))
	if not errors.is_empty():
		push_warning("[gate] payload: %s" % ", ".join(errors))
	RoundManager.stop()
	if map.director != null:
		map.director.kill_all(true)
	print("[gate] %s to %s in round %d (it goes on after round %d)" % [map.map_id, target, RoundManager.current_round, int(pay["round"])])
	Net.mirror(self, &"_jump", [pay])
	_jump(pay)


## Every machine: nobody can be hurt or steer, the other map loads on a thread, the hoops come down.
func _jump(pay: Dictionary) -> void:
	if going:
		return
	if not Net.is_authority():
		map.claim_departure(self)
	going = true
	_payload = pay
	_t = 0.0
	_was = {"god": GameState.god_mode, "input": GameState.input_blocked}
	GameState.god_mode = true
	GameState.input_blocked = true
	Campaign.carry = pay
	Campaign.preload_next(StringName(str(pay["to"])), str(pay.get("scene", "")))
	for bot: Node in get_tree().get_nodes_in_group(&"bots"):
		var brain: Node = bot.get_node_or_null("Brain")
		if brain != null:
			brain.set_physics_process(false)
	AudioDirector.play_3d(str(cfg["sounds"]["spin"]), global_position + Vector3.UP * 2.0, 4.0)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "GateWhite"
	layer.layer = 90
	add_child(layer)
	_white = ColorRect.new()
	_white.color = Color(1, 1, 1, 0)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_white)
	_white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _exit_tree() -> void:
	if going:
		GameState.god_mode = bool(_was.get("god", false))
		GameState.input_blocked = bool(_was.get("input", false))


func _physics_process(dt: float) -> void:
	_tick -= dt
	if _tick > 0.0 or map == null:
		return
	_tick = 0.25
	if not _marked and awake() and line_here():
		_marked = Minimap.add_marker({"pos": global_position, "kind": "exfil", "label": str(cfg["text"]["marker"]), "color": Color("c9b8ff"), "owner": 0, "target": "any"}) >= 0
	var h: String = hindrance()
	var s: int = 2 if h == "" else (0 if h in ["dead", "power", "wake"] else 1)
	if _state != null:
		_state.text = str((cfg["text"]["state"] as Array)[s])
		_state.modulate = [Color("ff9d8a"), Color("ffd27a"), Color("a8f5c0")][s]
	for l: MeshInstance3D in _lamps:
		l.material_override = MoonKit.mat(["glow_red", "glow_orange", "glow_green"][s])
	if map.one_front and map.player != null:   # (nothing of it is drawn from above ground)
		visible = map.player.global_position.y < -5.0 or map.player.carry is LadderClimb


func _process(dt: float) -> void:
	_life += dt
	if going:
		_t += dt * speed
		var whole: float = float(cfg["spin_s"])
		_whirl = clampf(_t / (whole * 0.62), 0.0, 1.0)
		_white.color.a = smoothstep(whole - 1.1, whole - 0.1, _t)
		if _t >= whole and not _payload.is_empty():
			var pay: Dictionary = _payload
			_payload = {}
			if Net.is_authority():
				Campaign.travel(pay, get_tree())
			return
	else:
		_whirl = move_toward(_whirl, 0.0, dt * 0.3)
	if not is_visible_in_tree():
		return
	_pose(dt)


## The hoops, the heart and the light: hung flat overhead and idling, or down round the squad and tumbling.
func _pose(dt: float) -> void:
	var on: float = 1.0 if awake() and powered() else 0.12
	var k: float = smoothstep(0.0, 1.0, _whirl)
	for i: int in _hoops.size():
		var h: Node3D = _hoops[i]
		h.position.y = lerpf(5.25 + i * 0.36 + sin(_life * 0.8 + i * 1.9) * 0.05 * on, 2.35, k)
		var axis: Vector3 = [Vector3(1, 0.2, 0.1), Vector3(0.15, 0.25, 1), Vector3(0.8, 0.3, -0.7)][i]
		h.rotate(axis.normalized(), dt * k * k * (3.4 + i * 1.6))
		if k < 0.02:   # at rest: flat again, turning slowly
			h.basis = h.basis.orthonormalized().slerp(Basis(Vector3.UP, _life * 0.35 * (1.0 if i % 2 == 0 else -1.0)), clampf(dt * 1.5, 0.0, 1.0))
	if _heart != null:
		_heart.rotate_y(dt * (0.5 * on + k * 9.0))
		_heart.position.y = lerpf(6.75, 7.05, k)
	if _light != null:
		_light.light_energy = lerpf(2.2 * on, 16.0, k) * (1.0 + 0.12 * k * sin(_life * 41.0))
	if _ray_mat != null:
		_ray_mat.albedo_color.a = 0.045 * on + 0.5 * k * k
		_rays.scale = Vector3(lerpf(0.5, 1.0, k), 1.0, lerpf(0.5, 1.0, k))
	if _hum != null:
		_hum.pitch_scale = lerpf(0.55, 1.7, k)
		_hum.volume_db = lerpf(-14.0 if on > 0.5 else -40.0, 3.0, k)


# ---------------------------------------------------------------- what it looks like

func build_greybox() -> void:
	var deep: bool = str(side.get("style", "deep")) == "deep"
	var metal: String = "iron" if deep else "white"
	var trim: String = "brass" if deep else "orange"
	var g: Node3D = Props.group(self, "Visual", Vector3.ZERO)
	# the plate: a steel disc, a rim, twelve wedges, two rings of light let into it
	MoonKit.cyl(g, Vector3(0, 0.03, 0), 3.75, 0.1, "dark")
	MoonKit.cyl(g, Vector3(0, 0.055, 0), 3.45, 0.09, "steel")
	MoonKit.cyl(g, Vector3(0, 0.07, 0), 1.35, 0.08, "dark")
	MoonKit.cyl(g, Vector3(0, 0.078, 0), 1.12, 0.08, trim)
	MoonKit.cyl(g, Vector3(0, 0.086, 0), 0.92, 0.08, "dark")
	for i: int in 48:
		var a: float = TAU * i / 48.0
		var out: Vector3 = Vector3(cos(a), 0, sin(a))
		MoonKit.obox(g, out * 3.18 + Vector3.UP * 0.102, Vector3(0.1, 0.012, 0.36), "glow_violet", Vector3(0, -rad_to_deg(a), 0))
		if i % 4 == 0:
			MoonKit.obox(g, out * 2.2 + Vector3.UP * 0.101, Vector3(1.5, 0.012, 0.07), "dark", Vector3(0, -rad_to_deg(a), 0))
			MoonKit.cyl(g, out * 3.6 + Vector3.UP * 0.09, 0.055, 0.05, trim)
			MoonKit.obox(g, out * 1.75 + Vector3.UP * 0.104, Vector3(0.5, 0.012, 0.09), "glow_violet", Vector3(0, -rad_to_deg(a), 0))
	# the coil towers: a foot, a lattice, copper in seven turns, a horn that points at the heart
	for deg: float in TOWERS:
		var a: float = deg_to_rad(deg)
		var c: Vector3 = Vector3(cos(a), 0, sin(a)) * TOWER_R
		var t: Node3D = Props.group(g, "Tower%d" % int(deg), c, -deg)
		MoonKit.block(t, Vector3(-0.62, 0, -0.62), Vector3(0.62, 0.34, 0.62), "grey" if not deep else "pier_concrete")
		MoonKit.block(t, Vector3(-0.5, 0.34, -0.5), Vector3(0.5, 0.46, 0.5), trim)
		for x: float in [-0.36, 0.36]:
			for z: float in [-0.36, 0.36]:
				MoonKit.strut(t, Vector3(x, 0.4, z), Vector3(x * 0.72, 6.0, z * 0.72), 0.085, metal, false)
		for i: int in 6:
			var y: float = 0.6 + i * 0.9
			var w: float = lerpf(0.36, 0.26, i / 6.0)
			for s: float in [-1.0, 1.0]:
				MoonKit.strut(t, Vector3(-w, y, s * w), Vector3(w * 0.95, y + 0.86, s * w), 0.04, metal, false)
				MoonKit.strut(t, Vector3(s * w, y, w), Vector3(s * w, y + 0.86, -w * 0.95), 0.04, metal, false)
		MoonKit.cyl(t, Vector3(0, 3.1, 0), 0.17, 5.2, "dark")
		for i: int in 11:
			var y: float = 1.05 + i * 0.4
			MoonKit.cyl(t, Vector3(0, y, 0), 0.31, 0.2, "copper")
			MoonKit.cyl(t, Vector3(0, y + 0.13, 0), 0.35, 0.035, "rubber")
		MoonKit.block(t, Vector3(-0.4, 6.0, -0.4), Vector3(0.4, 6.16, 0.4), trim)
		MoonKit.strut(t, Vector3(0, 6.1, 0), Vector3(-1.5, 6.75, 0), 0.2, metal)
		MoonKit.cone(t, Vector3(-1.72, 6.84, 0), 0.17, 0.55, trim, Vector3(0, 0, 66))
		MoonKit.ball(t, Vector3(-2.02, 6.97, 0), Vector3.ONE * 0.2, "glow_violet")
		MoonKit.ball(t, Vector3(0, 6.36, 0), Vector3.ONE * 0.34, "glow_violet")
		for i: int in 3:
			MoonKit.block(t, Vector3(0.52, 0.8 + i * 0.32, -0.2), Vector3(0.56, 0.98 + i * 0.32, 0.2), "glow_teal" if i == 0 else "dark")
	# the desk: a slope of instruments, the lever, the lamp, the board with its name
	var d: Node3D = Props.group(g, "Desk", Vector3(0, 0, DESK_Z))
	MoonKit.block(d, Vector3(-0.8, 0, -0.26), Vector3(0.8, 0.86, 0.26), "machine_green" if deep else "white")
	MoonKit.block(d, Vector3(-0.84, 0.0, -0.3), Vector3(0.84, 0.09, 0.3), "dark")
	MoonKit.obox(d, Vector3(0, 0.94, 0), Vector3(1.66, 0.06, 0.66), "dark", Vector3(14, 0, 0))
	for i: int in 5:
		MoonKit.cyl(d, Vector3(-0.62 + i * 0.22, 0.985 - 0.02 * (i % 2), 0.03), 0.075, 0.03, trim, Vector3(14, 0, 0))
		MoonKit.cyl(d, Vector3(-0.62 + i * 0.22, 1.0 - 0.02 * (i % 2), 0.03), 0.058, 0.03, "glow_warm" if i % 2 == 0 else "glow_teal", Vector3(14, 0, 0))
	for i: int in 6:
		MoonKit.block(d, Vector3(-0.7 + i * 0.13, 0.2, 0.262), Vector3(-0.62 + i * 0.13, 0.62, 0.275), "dark")
	MoonKit.strut(d, Vector3(0.58, 0.95, 0.05), Vector3(0.58, 1.34, -0.12), 0.045, "steel")
	MoonKit.ball(d, Vector3(0.58, 1.37, -0.13), Vector3.ONE * 0.12, "red")
	for s: float in [-0.98, 0.98]:
		MoonKit.strut(d, Vector3(s, 0, 0), Vector3(s, 2.62, 0), 0.075, metal)
	MoonKit.block(d, Vector3(-1.05, 2.12, -0.05), Vector3(1.05, 2.66, 0.05), "navy" if not deep else "char")
	MoonKit.block(d, Vector3(-1.09, 2.66, -0.07), Vector3(1.09, 2.72, 0.07), trim)
	MoonKit.block(d, Vector3(-1.09, 2.06, -0.07), Vector3(1.09, 2.12, 0.07), trim)
	Props.settle(g)
	Props.bake(g)
	var words: Dictionary = table()["text"]
	for s: float in [0.0, 180.0]:
		var z: float = DESK_Z + (0.062 if s == 0.0 else -0.062)
		MoonKit.text(self, str(words["sign"]), Vector3(0, 2.46, z), s, 0.25, Color(1.0, 0.93, 0.74))
		MoonKit.text(self, str(words["sign_small"]), Vector3(0, 2.23, z), s, 0.095, Color(0.86, 0.8, 1.0))
	_state = MoonKit.text(self, "", Vector3(-0.2, 1.12, DESK_Z + 0.32), 0.0, 0.1, Color.WHITE, -30.0)
	for x: float in [-1.2, 1.2]:
		var l: MeshInstance3D = MoonKit.ball(self, Vector3(x, 2.4, DESK_Z), Vector3.ONE * 0.17, "glow_red")
		_lamps.append(l)
	_moving(trim)
	var solid: GDScript = preload("res://gravelight/world/transit_site.gd")
	for deg: float in TOWERS:
		var a: float = deg_to_rad(deg)
		solid.call(&"solid", self, Vector3(cos(a), 0, sin(a)) * TOWER_R + Vector3.UP * 3.1, Vector3(1.0, 6.2, 1.0), false)
	solid.call(&"solid", self, Vector3(0, 0.48, DESK_Z), Vector3(1.68, 0.96, 0.6), false)
	for s: float in [-0.98, 0.98]:
		solid.call(&"solid", self, Vector3(s, 1.3, DESK_Z), Vector3(0.12, 2.6, 0.12), false)


## What turns and shines: three hoops with studs and a line of light, the heart, the shaft of light, the lamp.
func _moving(trim: String) -> void:
	for i: int in HOOPS.size():
		var r: float = float(HOOPS[i][0])
		var w: float = float(HOOPS[i][1])
		var h: Node3D = Node3D.new()
		h.name = "Hoop%d" % i
		h.position.y = 5.25 + i * 0.36
		add_child(h)
		for e: Array in [[r, w, "steel" if i != 1 else trim], [r + w * 0.92, w * 0.3, "glow_violet"], [r - w * 0.92, w * 0.3, "glow_violet"]]:
			var tm: TorusMesh = TorusMesh.new()
			tm.inner_radius = float(e[0]) - float(e[1])
			tm.outer_radius = float(e[0]) + float(e[1])
			tm.rings = 72
			tm.ring_segments = 10
			MoonKit.shape(h, tm, Transform3D.IDENTITY, str(e[2]))
		var studs: Node3D = Props.group(h, "Studs", Vector3.ZERO)
		for k: int in 12:
			var a: float = TAU * k / 12.0
			MoonKit.obox(studs, Vector3(cos(a), 0, sin(a)) * r, Vector3(w * 2.7, w * 2.5, 0.2), trim if i != 1 else "dark", Vector3(0, -rad_to_deg(a), 0))
		Props.bake(studs)
		_hoops.append(h)
	_heart = Node3D.new()
	_heart.name = "Heart"
	_heart.position.y = 6.75
	add_child(_heart)
	MoonKit.cone(_heart, Vector3(0, 0.42, 0), 0.34, 0.84, "glow_violet")
	MoonKit.cone(_heart, Vector3(0, -0.5, 0), 0.34, 1.0, "glow_violet", Vector3(180, 0, 0))
	for k: int in 4:
		var a: float = TAU * k / 4.0
		MoonKit.strut(_heart, Vector3(cos(a), 0, sin(a)) * 0.42 + Vector3(0, -0.5, 0), Vector3(cos(a), 0, sin(a)) * 0.42 + Vector3(0, 0.45, 0), 0.05, trim)
	_light = MoonKit.lamp(self, "GateLight", Vector3(0, 3.6, 0), Color(0.72, 0.55, 1.0), 2.2, 15.0)
	_light.set_meta("no_dim", true)
	_rays = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 3.1
	cm.height = 6.6
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 40
	_rays.mesh = cm
	_ray_mat = StandardMaterial3D.new()
	_ray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ray_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ray_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ray_mat.albedo_color = Color(0.62, 0.42, 1.0, 0.05)
	_rays.material_override = _ray_mat
	_rays.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rays.position.y = 3.4
	add_child(_rays)
	_hum = AudioDirector.make_loop_3d(str(cfg["sounds"]["hum"]), self, -14.0)
	if _hum != null:
		_hum.play()
