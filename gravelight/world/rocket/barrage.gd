class_name Barrage
extends Node3D
## T-615 (the owner, 30 December: "At round 35 I want a barrage of v2s launch from underground silos in the v2 launch
## area (add it if needed) and destroy every building on the map except the train station I want this to look like a
## spectacle"). Round 35 on the Crossroads and One Front: a siren, the six silos of the battery (SiloField) slide
## open, and rocket after rocket climbs out, arcs over the map and comes down on a building, the far ones first, the
## launch bunker last. FrontRuins takes the buildings down.
## A rocket can be shot down with a launcher (RocketHunt) or from a jet, for Scrip. That buys its building time, not
## its life: whatever still stands is fired at again at the end, by rockets nothing stops. The station is no target.
##
## Every peer plays the same table (`shots`: building, silo, second) from its own clock, so the flights need no traffic.
## The host decides who shot what down, hurts the dead and the living, and keeps which buildings are gone in the match
## flag FLAG (a bit each), which is how a player who joins later finds them.

const FLAG: StringName = &"front_ruins"
const Force := preload("res://gravelight/world/rocket/impact_force.gd")
const Feedback := preload("res://gravelight/world/rocket/impact_feedback.gd")
const Stage := preload("res://gravelight/world/rocket/impact_stage.gd")
const Comfort := preload("res://gravelight/ui/combat_feedback.gd")
const DEPTH: float = -13.6                    # where a rocket's tail stands in its shaft
const WAITING: int = 0
const FLYING: int = 1
const GONE: int = 2


## A rocket on its way: what a launcher's shot and a jet's guns meet.
class Shot:
	extends Node3D
	var barrage: Barrage
	var index: int = -1
	var hunted: bool = true
	var hp: float = 700.0
	var vel: Vector3 = Vector3.ZERO

	func _ready() -> void:
		add_to_group(RocketHunt.GROUP)
		add_to_group(JetTargets.GROUP)

	func launcher_axis() -> Array:
		if not hunted or global_position.y < -6.0:
			return []
		return [global_position, global_position + global_transform.basis.y.normalized() * V2Model.LENGTH]

	func launcher_struck(by_player: int, _at: Vector3) -> void:
		if Net.is_authority():
			barrage.host_down(index, by_player)
		elif Net.session != null:
			Net.session.request_call(barrage, &"net_by_launcher", [index])

	func is_alive() -> bool:
		return hunted and hp > 0.0

	func jet_target_info() -> Dictionary:
		return {"pos": global_position + global_transform.basis.y * 7.0, "vel": vel, "radius": 5.0, "kind": &"v2", "hostile": true, "lock": hunted, "lock_mult": 1.0,
			"air": true, "label": str(V2Schedule.sec("names").get("short", "")), "remote": not Net.is_authority()}

	func take_hit(amount: float, by_player: int, _kind: StringName = &"cannon") -> bool:
		if not hunted or not Net.is_authority() or amount <= 0.0 or hp <= 0.0:
			return false
		hp -= amount
		if hp > 0.0:
			return false
		barrage.host_down(index, by_player)
		return true

	func jet_target_killed() -> void:
		pass


var map: MapRoot
var cfg: Dictionary = {}
var rows: Array = []                          # barrage.json "buildings", all of them (an index is a bit of FLAG)
var here: PackedInt32Array = PackedInt32Array()   # those whose district this map has
var ruins: FrontRuins
var silos: SiloField
var shots: Array[Dictionary] = []             # {b, silo, at, low, state, node, trail, mark, t}
var clock: float = -1.0
var done: bool = false
var downed: int = 0
var _last_at: float = 0.0
var _sirens: int = 0
var _over_at: float = -1.0
var _stages: Array = []
var _stage: int = 0
var _said_again: bool = false
var _doors: float = 0.0


static func attach(root: MapRoot, field: SiloField) -> Barrage:
	var b: Barrage = Barrage.new()
	b.name = "Barrage"
	b.map = root
	b.silos = field
	b.cfg = GLData.load_json("res://data/gravelight/barrage.json")
	b.rows = b.cfg.get("buildings", [])
	var known: Array = []
	for i: int in b.rows.size():
		var d: String = str((b.rows[i] as Dictionary).get("district", ""))
		var there: bool = d == "" or root.has_node(d)
		if there:
			b.here.append(i)
		known.append(b.rows[i] if there else {"id": "", "pieces": []})
	root.add_child(b)
	b.ruins = FrontRuins.attach(root, known)
	return b


func _ready() -> void:
	set_process(false)
	GLBus.round_started.connect(_round)
	GLBus.flag_changed.connect(_flag)
	if GameState.has_flag(FLAG):
		_flag.call_deferred(FLAG, GameState.flags[FLAG])


func _round(number: int, _special: bool) -> void:
	if number >= int(cfg.get("prepare_from", 32)) and not done:
		get_ready()
	# T-622: a squad that was on the Moon in that round finds it waiting when it is back (or the rest of it)
	var due: bool = number == int(cfg.get("round", 35)) or (WorldMemory.came_back and number > int(cfg.get("round", 35)))
	if Net.is_authority() and due and GameState.phase == GameState.Phase.PLAYING:
		begin()


## Ahead of time: the ruins are cut, the blast stages stand by.
func get_ready() -> void:
	ruins.prepare()
	if _stages.is_empty() and DisplayServer.get_name() != "headless":
		for i: int in 4:
			var s: Node3D = Stage.new()
			_stages.append(s)
			get_tree().create_timer(0.4 * i + 0.1, false).timeout.connect(add_child.bind(s))
		_warm()


## Everything the barrage draws is made once, far under the map, a piece at a time: what a graphics card has to
## compile for it is compiled rounds ahead.
func _warm() -> void:
	var deep: Vector3 = Vector3(100, -400, 0)
	var steps: Array[Callable] = [
		func() -> void:
			var n: Node3D = Node3D.new()
			add_child(n)
			n.global_position = deep
			n.add_child(V2Model.rocket())
			_jet(n)
			get_tree().create_timer(1.0, false).timeout.connect(n.queue_free),
		func() -> void:
			var t: GPUParticles3D = _trail(deep)
			get_tree().create_timer(1.0, false).timeout.connect(t.queue_free),
		func() -> void: _ring(deep, 4.0, true),
		func() -> void: _ball(deep, 0.5),
		func() -> void: ruins.warm(deep)]
	for i: int in steps.size():
		get_tree().create_timer(2.0 + 0.5 * i, false).timeout.connect(steps[i])


func _flag(flag: StringName, value: Variant) -> void:
	if flag != FLAG:
		return
	for i: int in here:
		if int(value) >> i & 1 == 1 and not ruins.fallen.has(i) and not _in_the_air(i):
			ruins.fall(i, false)
	if clock < 0.0 and order().is_empty():
		done = true


func _in_the_air(b: int) -> bool:
	return clock >= 0.0 and shots.any(func(s: Dictionary) -> bool: return int(s["b"]) == b and int(s["state"]) != GONE)


# ---------------------------------------------------------------- the table

## Host: the order of the buildings, the far ones first, the bunker at the battery last.
func order() -> PackedInt32Array:
	var mid: Vector3 = Vector3.ZERO
	var n: int = 0
	for p: Player in map.players.values():
		if is_instance_valid(p):
			mid += p.global_position
			n += 1
	mid /= maxf(1.0, n)
	var list: Array = []
	for i: int in here:
		if ruins.fallen.has(i) or (str(rows[i].get("kind", "")) == "inn" and _inn_gone()):
			continue
		var a: Array = rows[i]["aim"]
		list.append([-1.0 if str(rows[i]["id"]) == "bunker" else Vector2(float(a[0]) - mid.x, float(a[2]) - mid.z).length(), i])
	list.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
	var out: PackedInt32Array = PackedInt32Array()
	for e: Array in list:
		out.append(int(e[1]))
	return out


func _inn_gone() -> bool:
	var desk: Node = map.get_node_or_null("LaunchDesk")
	return desk == null or bool(desk.get("destroyed"))


## The second launch `i` of a run goes up (pure).
static func launch_at(i: int, c: Dictionary, silo_count: int) -> float:
	return float(c["alarm_s"]) + i * float(c["gap_s"]) + floorf(float(i) / silo_count) * float(c["salvo_gap_s"])


## Host: the barrage begins now, for everyone.
func begin() -> void:
	if done or clock >= 0.0 or silos == null:
		return
	get_ready()
	var list: PackedInt32Array = order()
	if list.is_empty():
		return
	Net.mirror(self, &"net_begin", [list])
	net_begin(list)


func net_begin(list: PackedInt32Array) -> void:
	get_ready()
	shots.clear()
	for i: int in list.size():
		shots.append(_shot(list[i], i % SiloField.SILOS.size(), launch_at(i, cfg, SiloField.SILOS.size()), false))
	_last_at = float(shots[-1]["at"])
	clock = 0.0
	_sirens = 0
	_over_at = -1.0
	_said_again = false
	silos.alarm(true)
	map.hud.show_banner(str(cfg["text"]["alarm"]), 4.0)
	set_process(true)


func _shot(b: int, silo: int, at: float, low: bool) -> Dictionary:
	var a: Array = rows[b]["aim"]
	var from: Vector3 = Vector3(float(SiloField.SILOS[silo][0]), DEPTH, float(SiloField.SILOS[silo][1]))
	var to: Vector3 = Vector3(float(a[0]), float(a[1]), float(a[2]))
	return {"b": b, "silo": silo, "at": at, "low": low, "state": WAITING, "node": null, "trail": null, "mark": -1, "from": from, "to": to,
		"time": float(cfg["flight_s"]) + from.distance_to(to) / float(cfg["pace_mps"]), "dived": false, "roll": float(b) * 0.7}


## Host: a building whose rocket was shot down is fired at once more, after all the others.
func net_add(b: int, silo: int, at: float) -> void:
	shots.append(_shot(b, silo, at, true))
	_last_at = maxf(_last_at, at)
	_over_at = -1.0


## Where the tail of a rocket is `u` of its way (pure): straight up out of the shaft, over, and steeply down.
static func way(from: Vector3, to: Vector3, climb: float, u: float) -> Vector3:
	var back: Vector3 = (from - to) * Vector3(1, 0, 1)
	var over: Vector3 = to + back.normalized() * minf(back.length() * 0.2, 34.0) + Vector3.UP * climb * 1.1
	var tail: Vector3 = to + (over - to).normalized() * (V2Model.LENGTH - 1.0)
	return from.bezier_interpolate(from + Vector3.UP * climb * 1.25, over, tail, u)


## How far along it is after `k` of its time (pure): slowly off the ground, fast into the roof.
static func pace(k: float) -> float:
	return k * k * (0.55 + 0.45 * k)


# ---------------------------------------------------------------- the play

func _process(delta: float) -> void:
	if clock < 0.0:
		set_process(false)
		return
	clock += delta
	var alarm: float = float(cfg["alarm_s"])
	if _sirens < 3 and clock >= _sirens * 5.4:
		AudioDirector.play_2d("a1_siren", -3.0)
		_sirens += 1
		if _sirens == 2:
			map.hud.show_banner(str(cfg["text"]["alarm_small"]), 5.0)
	_doors = clampf((clock - (alarm - float(cfg["open_s"]) - 1.5)) / float(cfg["open_s"]), 0.0, 1.0) if _over_at < 0.0 else _doors
	for i: int in SiloField.SILOS.size():
		silos.slide(i, clampf(_doors * 1.9 - i * 0.15, 0.0, 1.0))
	if clock - delta < alarm - float(cfg["open_s"]) - 1.5 and _doors > 0.0:
		for i: int in [0, 2, 4]:
			AudioDirector.play_3d("lift_winch", SiloField.mouth(i), 6.0)
		AudioDirector.play_2d("deep_tremor", -4.0)
	var live: bool = false
	for i: int in shots.size():
		var s: Dictionary = shots[i]
		if int(s["state"]) == WAITING:
			live = true
			if clock >= float(s["at"]):
				_launch(i, s)
		if int(s["state"]) == FLYING:
			live = true
			_fly(i, s, delta)
	_cool(delta)
	if not live and clock > _last_at:
		if _over_at < 0.0:
			_over_at = clock
		elif clock > _over_at + float(cfg["after_s"]):
			_end()


func _launch(i: int, s: Dictionary) -> void:
	s["state"] = FLYING
	var silo: int = int(s["silo"])
	var mouth: Vector3 = SiloField.mouth(silo)
	if bool(s["low"]) and not _said_again:
		_said_again = true
		map.hud.show_banner(str(cfg["text"]["again"]), 3.0)
	var node: Shot = Shot.new()
	node.name = "Shot%d" % i
	node.barrage = self
	node.index = i
	node.hunted = not bool(s["low"])
	node.hp = float(cfg.get("jet_health", 700.0))
	add_child(node)
	node.global_position = s["from"]
	s["node"] = node
	s["mark"] = Minimap.add_marker({"pos": Vector3((s["to"] as Vector3).x, 0, (s["to"] as Vector3).z), "kind": "danger", "label": str(rows[int(s["b"])]["name"]).capitalize(), "color": Color("ff5a3c"), "owner": 0, "target": "any"})
	AudioDirector.play_3d("jet_missile_launch", mouth, 9.0)
	AudioDirector.play_3d("blast_rumble_far", mouth, 6.0)
	ShermanEvent.shake_players(get_tree(), mouth, 1.5, 95.0)
	_heat[silo] = 1.0
	if DisplayServer.get_name() == "headless":
		return
	node.add_child(V2Model.rocket())
	_jet(node)
	s["trail"] = _trail(node.global_position)
	_ring(Vector3(mouth.x, 0.8, mouth.z), 4.4, true)


var _heat: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0])


## The shafts' light goes down after each launch.
func _cool(delta: float) -> void:
	for i: int in _heat.size():
		if _heat[i] > 0.0:
			_heat[i] = maxf(0.0, _heat[i] - delta * 0.42)
			silos.glow(i, _heat[i] * _heat[i])


func _fly(i: int, s: Dictionary, delta: float) -> void:
	var node: Shot = s["node"]
	var t: float = clock - float(s["at"])
	var k: float = clampf(t / float(s["time"]), 0.0, 1.0)
	var climb: float = float(cfg["climb_m"])
	var at: Vector3 = way(s["from"], s["to"], climb, pace(k))
	var ahead: Vector3 = way(s["from"], s["to"], climb, minf(1.0, pace(k) + 0.004)) - way(s["from"], s["to"], climb, minf(1.0, pace(k) + 0.004) - 0.004)
	var dir: Vector3 = ahead.normalized() if ahead.length_squared() > 0.000001 else Vector3.UP
	if is_instance_valid(node):
		node.vel = (at - node.global_position) / maxf(delta, 0.001)
		node.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)) * Basis(Vector3.UP, float(s["roll"]) + t * 0.5), at)
	if is_instance_valid(s["trail"]):
		(s["trail"] as Node3D).global_position = at
	if k > 0.74 and not s["dived"]:
		s["dived"] = true
		AudioDirector.play_3d("war_plane_down", s["to"], 5.0)
	if k >= 1.0:
		_arrive(i, s)


func _arrive(_i: int, s: Dictionary) -> void:
	var b: int = int(s["b"])
	_clear(s)
	if str(rows[b].get("kind", "")) == "inn":
		# the Inn has a collapse of its own (LaunchDesk): the host plays it for everyone
		if Net.is_authority() and not _inn_gone():
			map.get_node("LaunchDesk").call(&"_impact_at", s["to"], 0, true)
		ruins.fallen[b] = true
		_count(b)
		return
	if not Net.is_authority():
		_land(b)
		return
	_land(b)
	Net.mirror(self, &"net_fell", [b])
	Force.apply(map, s["to"], 0, self, false)
	GameState.set_flag(FLAG, int(GameState.flags.get(FLAG, 0)) | 1 << b)


## Every peer (the host's word, should a clock have run apart): building `b` is gone.
func net_fell(b: int) -> void:
	if ruins.fallen.has(b):
		return
	for s: Dictionary in shots:
		if int(s["b"]) == b and int(s["state"]) == FLYING:
			_clear(s)
	_land(b)


func _land(b: int) -> void:
	if ruins.fallen.has(b):
		return
	var a: Array = rows[b]["aim"]
	var at: Vector3 = Vector3(float(a[0]), float(a[1]), float(a[2]))
	ruins.fall(b, true)
	Feedback.hit(get_tree(), at)
	if not _stages.is_empty():
		_stages[_stage].detonate(at, true)
		_stage = (_stage + 1) % _stages.size()
	Effects.explosion(at, 26.0, "crossroads" if Comfort.strength(GLSettings.values) > 0.0 else "crossroads_quiet")
	AudioDirector.play_3d("a1_collapse", at, 6.0)
	if DisplayServer.get_name() != "headless":
		_ball(at, 1.0)
		_ring(Vector3(at.x, 0.9, at.z), 7.0, false)
		var big: Rect2 = Rect2(at.x, at.z, 0, 0)
		for p: Dictionary in rows[b].get("pieces", []):
			big = big.merge(Rect2(float(p["rect"][0]), float(p["rect"][1]), float(p["rect"][2]), float(p["rect"][3])))
		var n: int = clampi(int(big.get_area() / 110.0) + 2, 3, 9)
		for i: int in n:   # the fire runs through the building after the hit
			var u: float = (i + 0.5) / n
			var p: Vector3 = Vector3(big.position.x + big.size.x * (u if big.size.x > big.size.y else fposmod(u * 2.6, 1.0)), 1.8, big.position.y + big.size.y * (fposmod(u * 2.6, 1.0) if big.size.x > big.size.y else u))
			get_tree().create_timer(0.07 + 0.11 * i, false).timeout.connect(_after.bind(p, i))
	_count(b)


func _after(p: Vector3, i: int) -> void:
	Effects.explosion(p, 12.0 if i % 2 else 15.0, "crossroads_rubble" if i % 3 else "")
	_ball(p + Vector3.UP * 1.5, 0.55)
	BossFx.burst("smoke", p, get_tree(), 4, 7)


func _count(b: int) -> void:
	var gone: int = 0
	for i: int in here:
		gone += int(ruins.fallen.has(i))
	map.hud.show_banner(str(cfg["text"]["hit"]) % [str(rows[b]["name"]), gone, here.size()], 1.9)


## The rocket's node, its mark; its smoke stays where it hangs and thins out.
func _clear(s: Dictionary) -> void:
	s["state"] = GONE
	if is_instance_valid(s["node"]):
		(s["node"] as Node).queue_free()
	s["node"] = null
	if int(s["mark"]) >= 0 and MapState.current() != null:
		MapState.current().remove_marker(int(s["mark"]))
	s["mark"] = -1
	if is_instance_valid(s["trail"]):
		var tr: GPUParticles3D = s["trail"]
		tr.emitting = false
		get_tree().create_timer(tr.lifetime + 0.5, false).timeout.connect(tr.queue_free)
	s["trail"] = null


# ---------------------------------------------------------------- shot down

func net_callable() -> Array:
	return ["net_by_launcher"]


## Client -> host: player `pid`'s launcher met rocket `i`.
func net_by_launcher(pid: int, i: int) -> void:
	if not Net.is_authority() or i < 0 or i >= shots.size() or int(shots[i]["state"]) != FLYING or not is_instance_valid(shots[i]["node"]):
		return
	var p: Player = JetHub.player_by_id(get_tree(), pid)
	if p == null or not p.is_alive() or p.global_position.distance_to((shots[i]["node"] as Node3D).global_position) > float(RocketHunt.cfg().get("reach_m", 420.0)) * 1.3:
		return
	host_down(i, pid)


func host_down(i: int, pid: int) -> void:
	if not Net.is_authority() or i < 0 or i >= shots.size() or int(shots[i]["state"]) != FLYING or bool(shots[i]["low"]) or not is_instance_valid(shots[i]["node"]):
		return
	var at: Vector3 = (shots[i]["node"] as Node3D).global_position
	var paid: int = Economy.grant(pid, int(cfg.get("reward", 500))) if pid > 0 else 0
	Net.mirror(self, &"net_down", [i, at, paid])
	net_down(i, at, paid)
	var again: float = maxf(_last_at + float(cfg["gap_s"]), clock + 4.0)
	var silo: int = shots.size() % SiloField.SILOS.size()
	Net.mirror(self, &"net_add", [int(shots[i]["b"]), silo, again])
	net_add(int(shots[i]["b"]), silo, again)


func net_down(i: int, at: Vector3, paid: int) -> void:
	if i >= shots.size() or int(shots[i]["state"]) != FLYING:
		return
	downed += 1
	var b: int = int(shots[i]["b"])
	_clear(shots[i])
	if DisplayServer.get_name() != "headless":
		_ball(at, 1.25)
	Effects.explosion(at, 24.0, "crossroads" if Comfort.strength(GLSettings.values) > 0.0 else "crossroads_quiet")
	AudioDirector.play_3d("explosion_large", at, 8.0)
	map.hud.show_banner(str(cfg["text"]["down"]) % [str(rows[b]["name"]), paid], 2.4)


# ---------------------------------------------------------------- the end, and who comes later

func _end() -> void:
	clock = -1.0
	done = true
	silos.alarm(false)
	for i: int in SiloField.SILOS.size():
		silos.glow(i, 0.0)
	map.hud.show_banner(str(cfg["text"]["over"]), 6.0)
	set_process(false)


## Host: a player came in while it runs.
func resync(peer: int) -> void:
	if clock < 0.0:
		return
	var table: Array = []
	for s: Dictionary in shots:
		table.append([int(s["b"]), int(s["silo"]), float(s["at"]), bool(s["low"]), int(s["state"]) == GONE])
	Net._rpc_world.rpc_id(peer, String(map.get_path_to(self)), &"_restore", [table, clock])


func _restore(table: Array, at: float) -> void:
	get_ready()
	shots.clear()
	for r: Array in table:
		var s: Dictionary = _shot(int(r[0]), int(r[1]), float(r[2]), bool(r[3]))
		if bool(r[4]):
			s["state"] = GONE
		shots.append(s)
		_last_at = maxf(_last_at, float(r[2]))
	clock = at
	_sirens = 3
	_over_at = -1.0
	silos.alarm(true)
	set_process(true)


# ---------------------------------------------------------------- what is seen

static var _cone: CylinderMesh
static var _fire: Array[StandardMaterial3D] = []


## The jet: two additive cones, a hot light.
func _jet(node: Node3D) -> void:
	if _cone == null:
		_cone = CylinderMesh.new()
		_cone.top_radius = 0.44
		_cone.bottom_radius = 0.03
		_cone.height = 1.0
		_cone.radial_segments = 14
		for col: Color in [Color(2.6, 1.7, 0.85, 0.95), Color(1.9, 0.62, 0.16, 0.5)]:
			var m: StandardMaterial3D = StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.albedo_color = col
			m.disable_receive_shadows = true
			_fire.append(m)
	for i: int in 2:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = _cone
		mi.material_override = _fire[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var long: float = 9.0 if i == 0 else 13.5
		mi.scale = Vector3(1.15, long, 1.15) if i == 0 else Vector3(2.1, long, 2.1)
		mi.position = Vector3(0, -long * 0.5, 0)
		node.add_child(mi)
	var l: OmniLight3D = OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.26)
	l.light_energy = 11.0
	l.omni_range = 46.0
	l.position = Vector3(0, -3.0, 0)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 260.0
	l.distance_fade_length = 60.0
	node.add_child(l)
	# what is seen of it from the other end of the map: a star of its own light
	var star: MeshInstance3D = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(17, 17)
	star.mesh = q
	star.material_override = _halo_mat()
	star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	star.position = Vector3(0, -3.6, 0)
	node.add_child(star)


static var _halo: StandardMaterial3D


static func _halo_mat() -> StandardMaterial3D:
	if _halo == null:
		_halo = Props._particle_mat(Color(1.0, 0.62, 0.26), Color(1.0, 0.5, 0.18), 1.5, true)
		_halo.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_halo.vertex_color_use_as_albedo = false
		_halo.albedo_color = Color(1.0, 0.66, 0.32, 0.62)
	return _halo


## The smoke it draws across the sky: big soft puffs, lit from the jet at first, that hang and drift for a quarter of a
## minute. One material and one process for all of them.
static var _wisp_tex: ImageTexture


## A torn puff: a soft disc eaten into by noise. A plain disc reads as a string of white balls behind a fast rocket.
static func _wisp() -> ImageTexture:
	if _wisp_tex != null:
		return _wisp_tex
	const N: int = 96
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 615
	noise.frequency = 0.034
	noise.fractal_octaves = 4
	var v: PackedByteArray = noise.get_image(N, N).get_data()
	var out: PackedByteArray = PackedByteArray()
	out.resize(N * N * 4)
	for y: int in N:
		for x: int in N:
			var k: float = v[y * N + x] / 255.0
			var in_: float = 1.0 - Vector2(x - N * 0.5 + 0.5, y - N * 0.5 + 0.5).length() / (N * 0.5)
			var a: float = smoothstep(0.0, 0.7, in_ * 1.5 - (1.0 - k) * 0.72) * smoothstep(0.0, 0.18, in_)
			var lum: int = int(255.0 * (0.72 + 0.28 * k))
			var i: int = (y * N + x) * 4
			out[i] = lum
			out[i + 1] = lum
			out[i + 2] = lum
			out[i + 3] = int(255.0 * a)
	var im: Image = Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, out)
	im.generate_mipmaps()
	_wisp_tex = ImageTexture.create_from_image(im)
	return _wisp_tex


static var _puff: QuadMesh
static var _puffs: ParticleProcessMaterial


func _trail(at: Vector3) -> GPUParticles3D:
	if _puff == null:
		_puff = QuadMesh.new()
		_puff.size = Vector2(7.6, 7.6)
		var m: StandardMaterial3D = Props._particle_mat(Color(0, 0, 0), Color(0, 0, 0), 0.0, false)
		m.albedo_texture = _wisp()
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = 3.0
		m.distance_fade_max_distance = 14.0
		_puff.material = m
		_puffs = ParticleProcessMaterial.new()
		_puffs.direction = Vector3(0, -1, 0)
		_puffs.spread = 24.0
		_puffs.initial_velocity_min = 1.0
		_puffs.initial_velocity_max = 5.0
		_puffs.gravity = Vector3(0.35, 0.1, 0.12)
		_puffs.damping_min = 0.8
		_puffs.damping_max = 1.8
		_puffs.angle_min = -180.0
		_puffs.angle_max = 180.0
		_puffs.scale_min = 0.75
		_puffs.scale_max = 1.4
		_puffs.scale_curve = Props._curve_tex([[0.0, 0.62], [0.12, 0.85], [1.0, 1.75]])
		_puffs.color_ramp = Props._ramp_tex([[0.0, Color(1.0, 0.8, 0.46, 1.0)], [0.05, Color(1.0, 0.7, 0.42, 0.9)], [0.13, Color(0.78, 0.76, 0.78, 0.74)], [0.55, Color(0.58, 0.6, 0.66, 0.46)], [1.0, Color(0.44, 0.46, 0.52, 0.0)]])
	var p: GPUParticles3D = GPUParticles3D.new()
	p.amount = clampi(200 + 34 * int(Effects.quality().get("smoke_limit", 10)), 240, 620)
	p.lifetime = 14.0
	p.local_coords = false
	p.fixed_fps = 60
	p.interpolate = true
	p.visibility_aabb = AABB(Vector3(-420, -290, -420), Vector3(840, 560, 840))
	p.process_material = _puffs
	p.draw_pass_1 = _puff
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = at
	p.emitting = true
	return p


## A ring of steam (a silo's mouth and vents, `hot`) or of dust (a building hit) over the snow.
func _ring(at: Vector3, wide: float, hot: bool) -> void:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.amount = 60
	p.lifetime = 5.2
	p.one_shot = true
	p.explosiveness = 0.72
	p.visibility_aabb = AABB(Vector3(-40, -4, -40), Vector3(80, 40, 80))
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_height = 0.6
	pm.emission_ring_radius = wide
	pm.emission_ring_inner_radius = wide * 0.6
	pm.direction = Vector3(0, 0.25, 0)
	pm.spread = 80.0
	pm.radial_velocity_min = 7.0
	pm.radial_velocity_max = 15.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 5.0
	pm.damping_min = 4.0
	pm.damping_max = 7.0
	pm.gravity = Vector3(0.4, 0.9, 0.1)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.7
	pm.scale_max = 1.5
	pm.scale_curve = Props._curve_tex([[0.0, 0.3], [0.3, 1.0], [1.0, 1.9]])
	pm.color_ramp = Props._ramp_tex([[0.0, Color(1.0, 0.7, 0.36, 0.9)], [0.1, Color(0.86, 0.76, 0.66, 0.75)], [0.35, Color(0.62, 0.63, 0.68, 0.5)], [1.0, Color(0.5, 0.52, 0.58, 0.0)]] if hot else
		[[0.0, Color(0.9, 0.6, 0.34, 0.7)], [0.08, Color(0.5, 0.45, 0.42, 0.7)], [0.4, Color(0.34, 0.33, 0.34, 0.5)], [1.0, Color(0.3, 0.3, 0.32, 0.0)]])
	p.process_material = pm
	p.draw_pass_1 = _puff
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(6.5, false).timeout.connect(p.queue_free)


static var _flame: QuadMesh
static var _burst: ParticleProcessMaterial


## The fire of a hit: a burst of flame that rolls up and out, and for half a second its light on everything round it.
func _ball(at: Vector3, big: float) -> void:
	if _flame == null:
		_flame = QuadMesh.new()
		_flame.size = Vector2(7.6, 7.6)
		var m: StandardMaterial3D = Props._particle_mat(Color(1.0, 0.34, 0.04), Color(1.0, 0.16, 0.01), 0.55, true)
		m.albedo_texture = _wisp()
		_flame.material = m
		_burst = ParticleProcessMaterial.new()
		_burst.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		_burst.emission_sphere_radius = 3.4
		_burst.direction = Vector3(0, 1, 0)
		_burst.spread = 105.0
		_burst.initial_velocity_min = 5.0
		_burst.initial_velocity_max = 24.0
		_burst.damping_min = 9.0
		_burst.damping_max = 15.0
		_burst.gravity = Vector3(0.3, 4.2, 0.1)
		_burst.angle_min = -180.0
		_burst.angle_max = 180.0
		_burst.scale_min = 0.6
		_burst.scale_max = 1.5
		_burst.scale_curve = Props._curve_tex([[0.0, 0.35], [0.16, 1.0], [1.0, 1.25]])
		_burst.color_ramp = Props._ramp_tex([[0.0, Color(1.0, 0.78, 0.4, 0.75)], [0.12, Color(1.0, 0.42, 0.07, 0.55)], [0.5, Color(0.82, 0.17, 0.015, 0.4)], [1.0, Color(0.3, 0.03, 0.0, 0.0)]])
	var p: GPUParticles3D = GPUParticles3D.new()
	p.amount = 52 if big > 0.8 else 22
	p.lifetime = 1.7
	p.one_shot = true
	p.explosiveness = 0.86
	p.visibility_aabb = AABB(Vector3(-40, -25, -40), Vector3(80, 80, 80))
	p.process_material = _burst
	p.draw_pass_1 = _flame
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.global_position = at
	p.scale = Vector3.ONE * big
	p.emitting = true
	get_tree().create_timer(2.6, false).timeout.connect(p.queue_free)
	if big < 0.8:
		return
	var l: OmniLight3D = OmniLight3D.new()
	l.light_color = Color(1.0, 0.63, 0.3)
	l.light_energy = 21.0 * maxf(0.35, Comfort.strength(GLSettings.values))
	l.omni_range = 105.0
	l.omni_attenuation = 1.25
	add_child(l)
	l.global_position = at + Vector3.UP * 5.0
	var tw: Tween = l.create_tween()
	tw.tween_property(l, "light_energy", 9.0, 0.16)
	tw.tween_property(l, "light_energy", 0.0, 0.75)
	tw.tween_callback(l.queue_free)


func _exit_tree() -> void:
	_cone = null
	_fire.clear()
	_puff = null
	_puffs = null
	_wisp_tex = null
	_flame = null
	_burst = null
	_halo = null
