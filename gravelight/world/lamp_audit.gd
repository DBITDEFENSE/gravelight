class_name LampAudit
extends Node
## T-616 (the owner, 30 December: "Audit the lighting of every light in the game. Goals increase graphics and decrease
## performance", read as: a better picture for less work). The census of all eight maps (probe_look --census) found
## three things a lamp does wrong:
##   1. Lamps shine through the ground. A lamp without a shadow lights whatever is in its reach, floors or not: in the
##      Inn's yard a third of the lamps in sight stood in the cellars under it, and the yard's lamps lit the cellars.
##      A lamp on the other side of the ground, further than NEAR_M away, is not drawn (nothing of it could be seen).
##   2. Hardly a lamp casts a shadow: 7 of One Front's 675, none in the town, at the mine or in the harbour. key()
##      gives the strongest lamps of every place one. What that costs stays bounded: ShadowBudget only ever lets the
##      nearest few of them draw it (High: 10 shadow views).
##   3. Outside the Crossroads no lamp ever faded with distance on High and Ultra (LightRange, fixed there).
## Presentation only. A lamp's own `visible` is never touched (its scripts own it): the renderer's instance is hidden.

const TICK_S: float = 0.25
const NEAR_M: float = 15.0
## Lamps under this height are under the ground (the Crossroads: the cellars; the mine: its levels; the harbour has
## open docks and pits, so only what is far below).
const UNDER: Dictionary = {"": -0.4, "Kaltenbrunn": -3.0, "Totenhafen": -4.5}
const MAPS: Dictionary = {&"map00_crossroads": "", &"map01_kaltenbrunn": "Kaltenbrunn", &"map02_totenhafen": "Totenhafen"}
const OUT: StringName = &"lamp_out"
const KEYS: int = 46
const KEY_SPACE_M: float = 11.0
const NOT_KEY: PackedStringArray = ["fill", "moon", "bounce", "glow", "wash", "pool", "haze", "lightning", "spill", "fire", "aid"]

var map: Node
var stats: Dictionary = {"lamps": 0, "out": 0, "keys": 0}
var _lamps: Array[Array] = []        # [lamp, the height its ground is at]
var _out: Dictionary = {}            # lamp -> true while the renderer does not draw it
var _t: float = 0.0


static func attach(root: Node) -> LampAudit:
	if GLSettings.is_compat() or not root is MapRoot or not MAPS.has((root as MapRoot).map_id):
		return null
	var a: LampAudit = LampAudit.new()
	a.name = "LampAudit"
	a.map = root
	a.stats["keys"] = key(root)
	root.add_child(a)
	return a


func _ready() -> void:
	for n: Node in map.find_children("*", "Light3D", true, false):
		_take(n)
	get_tree().node_added.connect(func(n: Node) -> void:
		if n is OmniLight3D or n is SpotLight3D:
			_late.call_deferred(n))


func _late(n: Variant) -> void:   # (untyped: it may have been freed again)
	if is_instance_valid(n) and (n as Node).is_inside_tree() and map.is_ancestor_of(n):
		_take(n)


func _take(n: Node) -> void:
	if (n is OmniLight3D or n is SpotLight3D) and not WebProfile._on_actor(n as Light3D):
		_lamps.append([n, ground_of(n)])
		stats["lamps"] = _lamps.size()


func ground_of(n: Node) -> float:
	var at: String = str(MAPS.get((map as MapRoot).map_id, ""))
	for d: String in ["Kaltenbrunn", "Totenhafen"]:
		var m: Node = map.get_node_or_null(d)
		if m != null and m.is_ancestor_of(n):
			at = d
	return float(UNDER.get(at, -0.4))


## Whether a lamp at `p` is on the other side of the ground from an eye (pure, unit-tested). `under`: the height below
## which a lamp there is under the ground.
static func hidden(p: Vector3, eye: Vector3, under: float) -> bool:
	if Vector2(p.x - eye.x, p.z - eye.z).length() < NEAR_M:
		return false
	if eye.y > 0.4:
		return p.y < under
	if eye.y < minf(under, 0.0) - 1.4:
		return p.y > 0.3
	return false


func _process(delta: float) -> void:
	_t += delta
	if _t < TICK_S:
		return
	_t = 0.0
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		look(cam.global_position)


func look(eye: Vector3) -> void:
	var gone: bool = false
	for e: Array in _lamps:
		if not is_instance_valid(e[0]):
			gone = true
			continue
		var l: Light3D = e[0]
		if not l.is_inside_tree():
			continue
		if hidden(l.global_position, eye, float(e[1])):
			if not _out.has(l):
				_out[l] = true
				l.set_meta(OUT, true)
			RenderingServer.instance_set_visible(l.get_instance(), false)   # (again each time: its own script may have shown it)
		elif _out.has(l):
			_out.erase(l)
			l.remove_meta(OUT)
			RenderingServer.instance_set_visible(l.get_instance(), l.is_visible_in_tree())
	if gone:
		_lamps = _lamps.filter(func(e: Array) -> bool: return is_instance_valid(e[0]))
		for l: Variant in _out.keys():
			if not is_instance_valid(l):
				_out.erase(l)
	stats["out"] = _out.size()


# ---------------------------------------------------------------- the lamps that cast a shadow

## The strongest standing lamps of the map, no two within KEY_SPACE_M of each other or of one that has a shadow
## already, cast one from now on. Before ShadowBudget.attach, which rations them. Returns how many.
static func key(root: Node) -> int:
	var have: PackedVector3Array = PackedVector3Array()
	var list: Array = []
	for n: Node in root.find_children("*", "Light3D", true, false):
		var l: Light3D = n as Light3D
		if l is DirectionalLight3D or WebProfile._on_actor(l) or not l.is_visible_in_tree():
			continue
		if l.shadow_enabled:
			have.append(l.global_position)
		elif may_key(String(l.name), l.global_position.y, l.light_energy, (l as OmniLight3D).omni_range if l is OmniLight3D else (l as SpotLight3D).spot_range):
			list.append(l)
	list.sort_custom(func(a: Light3D, b: Light3D) -> bool: return a.light_energy * a.get_param(Light3D.PARAM_RANGE) > b.light_energy * b.get_param(Light3D.PARAM_RANGE))
	var n_keys: int = 0
	for l: Light3D in list:
		if n_keys >= KEYS:
			break
		var p: Vector3 = l.global_position
		var free: bool = true
		for q: Vector3 in have:
			if p.distance_squared_to(q) < KEY_SPACE_M * KEY_SPACE_M:
				free = false
				break
		if not free:
			continue
		have.append(p)
		l.shadow_enabled = true
		l.shadow_opacity = 0.92
		l.shadow_blur = 1.4
		if l is OmniLight3D:
			(l as OmniLight3D).omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		n_keys += 1
	return n_keys


## A lamp that hangs over people's heads and is strong enough for its shadow to be seen (pure).
static func may_key(name_: String, y: float, energy: float, reach: float) -> bool:
	if y < 1.9 or y > 9.5 or energy < 1.7 or reach < 7.0 or reach > 24.0:
		return false
	var low: String = name_.to_lower()
	for w: String in NOT_KEY:
		if low.contains(w):
			return false
	return true
