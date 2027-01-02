class_name AirfieldLights
extends Node3D
## T-336 (UPDATE 23 section 6, the owner: "The hangar graphics should be better. It's way too dark at night."): the
## airfield's lights at runtime. MapAirfieldGen builds this node (map root / AirfieldLights) with every lamp and
## glowing mesh of the field under it and tags each: a light with meta af_group (a group of
## data/gravelight/airfield_lights.json), a glowing mesh or MultiMesh with meta af_glow (a glow kind), a part's lantern
## with meta af_part (it goes out once that part is taken), the hut's beacon head as the node "BeaconPivot", the hangar
## dust as af_fx ("fog" FogVolume / "card" shaft cards / "motes" a box the motes fill), the parts chalkboard as
## "PartsBoard" (a "Tick_<part id>" and a "Strike_<part id>" per row) and the power hum's spot as "H2Hum".
##
## The table gives every number: colour, energy, range, falloff, spot angle, shadow, flicker, and the rule that says
## when a group is on (always, the field generator's `airfield_power`, or `airfield_power` or `ho229_flyable`).
## Everything reads GameState flags (replicated, and the state snapshot replays them through flag_changed for a late
## joiner), so every co-op peer shows the same lights and the same chalkboard. A group that comes on during play
## strikes lamp by lamp with a flicker and a hum. Presentation only: no collision, navmesh, timing or prompt here.
##
## For section 4 (the flight's render profile): the runway's, the approach bars' and the beacon's emissive meshes are
## in the node group `airfield_glow` (GLOW_GROUP); they stay visible at any distance (no visibility range).

const CONFIG: String = "res://data/gravelight/airfield_lights.json"
const GLOW_GROUP: StringName = &"airfield_glow"
const NODE_NAME: String = "AirfieldLights"

var cfg: Dictionary = {}
var _lights: Array = []          # [Light3D, group name, base energy]
var _glow_mats: Dictionary = {}  # glow kind -> StandardMaterial3D (shared by every mesh of the kind)
var _part_nodes: Array = []      # [Node3D, part id]
var _on: Dictionary = {}         # rule name -> bool (as last applied)
var _anim: Array = []            # [Light3D, base energy, delay s, t] lamps striking after a power-up
var _anim_glows: Array = []      # glow kinds striking with them
var _anim_t: float = 0.0
var _flicker: Array = []         # [Light3D, base energy, amount, phase]
var _beacon: Node3D
var _hum: AudioStreamPlayer3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func load_config() -> Dictionary:
	var f: FileAccess = FileAccess.open(CONFIG, FileAccess.READ)
	if f == null:
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


## True when a rule's flag list holds: an empty list is always on, else any flag set (pure, unit-tested).
static func rule_holds(flags: Array, has_flag: Callable) -> bool:
	if flags.is_empty():
		return true
	for f: Variant in flags:
		if bool(has_flag.call(StringName(str(f)))):
			return true
	return false


func _ready() -> void:
	cfg = load_config()
	_rng.seed = 336
	_beacon = get_node_or_null("BeaconPivot") as Node3D
	for n: Node in find_children("*", "", true, false):
		if n is Light3D and n.has_meta(&"af_group"):
			var l: Light3D = n as Light3D
			_style(l, _group(str(l.get_meta(&"af_group"))))
			_lights.append([l, str(l.get_meta(&"af_group")), l.light_energy])
			var fl: float = float(_group(str(l.get_meta(&"af_group"))).get("flicker", 0.0))
			if fl > 0.0:
				_flicker.append([l, l.light_energy, fl, _rng.randf() * 10.0])
		if (n is GeometryInstance3D) and n.has_meta(&"af_glow"):
			var kind: String = str(n.get_meta(&"af_glow"))
			(n as GeometryInstance3D).material_override = _glow_mat(kind)
			if kind in ["edge_white", "edge_amber", "threshold_green", "end_red", "approach_white", "approach_amber", "beacon_lens"]:
				n.add_to_group(GLOW_GROUP)
		if n.has_meta(&"af_part"):
			_part_nodes.append([n, StringName(str(n.get_meta(&"af_part")))])
	_setup_fx()
	GLBus.flag_changed.connect(_on_flag)
	refresh(false)


func _group(g: String) -> Dictionary:
	return (cfg.get("groups", {}) as Dictionary).get(g, {}) as Dictionary


func _rule_flags(rule: String) -> Array:
	return (cfg.get("rules", {}) as Dictionary).get(rule, []) as Array


## True when the named rule ("always", "power", "field") holds now.
func rule_on(rule: String) -> bool:
	return rule_holds(_rule_flags(rule), func(f: StringName) -> bool: return GameState.has_flag(f))


## True when a light group is on now.
func group_on(g: String) -> bool:
	return rule_on(str(_group(g).get("rule", "always")))


## Every light of a group.
func lights_in(g: String) -> Array[Light3D]:
	var out: Array[Light3D] = []
	for e: Array in _lights:
		if is_instance_valid(e[0]) and str(e[1]) == g:
			out.append(e[0] as Light3D)
	return out


func glow_material(kind: String) -> StandardMaterial3D:
	return _glow_mat(kind)


func _style(l: Light3D, g: Dictionary) -> void:
	if g.is_empty():
		return
	l.light_color = Color(str(g.get("color", "#ffffff")))
	l.light_energy = float(g.get("energy", 1.0))
	l.light_indirect_energy = float(g.get("indirect", 1.0))
	l.light_volumetric_fog_energy = float(g.get("volumetric", 0.0))
	l.shadow_enabled = bool(g.get("shadow", false))
	if l is OmniLight3D:
		(l as OmniLight3D).omni_range = float(g.get("range", 8.0))
		(l as OmniLight3D).omni_attenuation = float(g.get("attenuation", 1.0))
	elif l is SpotLight3D:
		var s: SpotLight3D = l as SpotLight3D
		s.spot_range = float(g.get("range", 10.0))
		s.spot_attenuation = float(g.get("attenuation", 1.0))
		s.spot_angle = float(g.get("angle", 40.0))
		s.spot_angle_attenuation = float(g.get("angle_attenuation", 1.0))
	if l.shadow_enabled:
		l.shadow_bias = 0.06
		l.shadow_normal_bias = 1.2


func _glow_mat(kind: String) -> StandardMaterial3D:
	if _glow_mats.has(kind):
		return _glow_mats[kind]
	var g: Dictionary = (cfg.get("glows", {}) as Dictionary).get(kind, {}) as Dictionary
	var c: Color = Color(str(g.get("color", "#ffe0b0")))
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = c.darkened(0.55)
	m.roughness = 0.25
	m.metallic_specular = 0.9
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = float(g.get("on", 4.0))
	m.disable_fog = bool(g.get("no_fog", false))   # (the field's lamps read through the night's distance fog from the air)
	_glow_mats[kind] = m
	return m


func _glow_rule(kind: String) -> String:
	return str(((cfg.get("glows", {}) as Dictionary).get(kind, {}) as Dictionary).get("rule", "always"))


func _glow_energy(kind: String, on: bool) -> float:
	var g: Dictionary = (cfg.get("glows", {}) as Dictionary).get(kind, {}) as Dictionary
	return float(g.get("on", 4.0)) if on else float(g.get("off", 0.0))


func _on_flag(f: StringName, _v: Variant) -> void:
	var s: String = String(f)
	if s.begins_with("ho229_fit_") or s.begins_with("part_"):
		_refresh_board()
		_refresh_parts()
	for rule: String in (cfg.get("rules", {}) as Dictionary).keys():
		if _rule_flags(rule).has(s):
			refresh(true)
			return


## Puts every light, glow, the beacon, the hum, the board and the part lanterns in the state the flags ask for.
## `animate`: a group that comes on now strikes lamp by lamp (a power-up during play); off is instant.
func refresh(animate: bool) -> void:
	var was: Dictionary = _on.duplicate()
	for rule: String in (cfg.get("rules", {}) as Dictionary).keys():
		_on[rule] = rule_on(rule)
	var striking: Dictionary = {}
	for rule2: String in _on.keys():
		striking[rule2] = animate and bool(_on[rule2]) and was.has(rule2) and not bool(was[rule2])
	for e: Array in _lights:
		var l: Light3D = (e[0] if is_instance_valid(e[0]) else null) as Light3D
		if not is_instance_valid(l):
			continue
		var rule3: String = str(_group(str(e[1])).get("rule", "always"))
		var on: bool = bool(_on.get(rule3, true))
		l.visible = on
		if bool(striking.get(rule3, false)):
			l.light_energy = 0.0
			_anim.append([l, float(e[2]), _rng.randf() * float(_power_up().get("stagger_s", 1.5)), 0.0])
		elif on and not _is_animating(l):
			l.light_energy = float(e[2])
	for kind: String in ((cfg.get("glows", {}) as Dictionary)).keys():
		if kind.begins_with("_"):
			continue
		var r: String = _glow_rule(kind)
		var m: StandardMaterial3D = _glow_mat(kind)
		if bool(striking.get(r, false)):
			m.emission_energy_multiplier = 0.0
			if not _anim_glows.has(kind):
				_anim_glows.append(kind)
		elif not _anim_glows.has(kind):
			m.emission_energy_multiplier = _glow_energy(kind, bool(_on.get(r, true)))
	if not _anim.is_empty():
		_anim_t = 0.0
		var pu: Dictionary = _power_up()
		if str(pu.get("strike", "")) != "" and is_inside_tree():
			AudioDirector.play_3d(str(pu["strike"]), _hum_pos(), float(pu.get("strike_db", -6.0)))
	_refresh_hum()
	if _beacon != null:
		_beacon.visible = bool(_on.get(str(_group("beacon").get("rule", "field")), false))
	_refresh_board()
	_refresh_parts()
	set_process(true)


func _power_up() -> Dictionary:
	return cfg.get("power_up", {}) as Dictionary


func _is_animating(l: Light3D) -> bool:
	for a: Array in _anim:
		if a[0] == l:
			return true
	return false


func _hum_pos() -> Vector3:
	var h: Node3D = get_node_or_null("H2Hum") as Node3D
	return h.global_position if h != null and h.is_inside_tree() else global_position


func _refresh_hum() -> void:
	var on: bool = bool(_on.get("power", false))
	var key: String = str(_power_up().get("hum", ""))
	if not on or key == "" or not is_inside_tree():
		if _hum != null:
			_hum.queue_free()
			_hum = null
		return
	if _hum == null and AudioDirector.has_sound(key):
		var h: Node3D = get_node_or_null("H2Hum") as Node3D
		_hum = AudioDirector.make_loop_3d(key, h if h != null else self, float(_power_up().get("hum_db", -14.0)))
		if _hum != null:
			_hum.play()


## The chalkboard: a row ticks and is struck through once its part is fitted (ho229_fit_<id>).
func _refresh_board() -> void:
	var b: Node = get_node_or_null("PartsBoard")
	if b == null:
		return
	for c: Node in b.get_children():
		var nm: String = String(c.name)
		if nm.begins_with("Tick_") or nm.begins_with("Strike_"):
			var pid: String = nm.substr(nm.find("_") + 1)
			(c as Node3D).visible = GameState.has_flag(StringName("ho229_fit_" + pid))


## True when the board shows a part as fitted.
func board_ticked(pid: StringName) -> bool:
	var t: Node3D = get_node_or_null("PartsBoard/Tick_" + String(pid)) as Node3D
	return t != null and t.visible


func _refresh_parts() -> void:
	for e: Array in _part_nodes:
		if is_instance_valid(e[0]):
			(e[0] as Node3D).visible = not GameState.has_flag(StringName("part_" + String(e[1])))


# ------------------------------------------------------------------ the hangar's air (shafts and dust)

func _setup_fx() -> void:
	var fx: Dictionary = cfg.get("fx", {}) as Dictionary
	var compat: bool = GLSettings.is_compat()
	for n: Node in find_children("*", "", true, false):
		if not n.has_meta(&"af_fx"):
			continue
		match str(n.get_meta(&"af_fx")):
			"fog":
				var fv: FogVolume = n as FogVolume
				fv.visible = not compat
				if compat:
					continue   # the light cards replace unsupported fog volumes
				var fm: FogMaterial = FogMaterial.new()
				fm.density = float(fx.get("fog_density", 0.05))
				fm.albedo = Color(str(fx.get("fog_albedo", "#c8c0b0")))
				fm.edge_fade = 0.3
				fv.material = fm
			"card":
				(n as Node3D).visible = compat
				if n is GeometryInstance3D:
					var cm: StandardMaterial3D = StandardMaterial3D.new()
					cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					cm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
					cm.cull_mode = BaseMaterial3D.CULL_DISABLED
					cm.albedo_color = Color(1.0, 0.9, 0.75, float(fx.get("card_alpha", 0.06)))
					(n as GeometryInstance3D).material_override = cm
					(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"motes":
				if not compat and int(fx.get("motes", 0)) > 0:
					_build_motes(n as Node3D, int(fx.get("motes", 60)))


## Dust motes drifting in the hangar's air (Forward+ only): tiny lit flecks filling the box the generator marked
## (the marker's scale is the box's size).
func _build_motes(box: Node3D, amount: int) -> void:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.name = "Motes"
	p.amount = amount
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var size: Vector3 = box.scale
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = size * 0.5
	pm.direction = Vector3(0.2, 1.0, 0.1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.08
	pm.gravity = Vector3(0, -0.004, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_noise_speed_random = 0.2
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	p.process_material = pm
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(0.018, 0.018)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.95, 0.9, 0.8, 0.55)
	m.roughness = 1.0
	q.material = m
	p.draw_pass_1 = q
	p.visibility_aabb = AABB(-size * 0.5, size)
	p.position = box.position
	box.get_parent().add_child(p)
	p.global_position = box.global_position
	box.visible = false


# ------------------------------------------------------------------ per frame (the beacon, strikes, the stove)

func _process(delta: float) -> void:
	var busy: bool = false
	if _beacon != null and _beacon.visible:
		_beacon.rotate_y(TAU * float((cfg.get("beacon", {}) as Dictionary).get("rpm", 12.0)) / 60.0 * delta)
		busy = true
	if not _anim.is_empty():
		busy = true
		_step_strikes(delta)
	if not _flicker.is_empty():
		busy = true
		for f: Array in _flicker:
			var l: Light3D = (f[0] if is_instance_valid(f[0]) else null) as Light3D
			if not is_instance_valid(l) or not l.visible or _is_animating(l):
				continue
			f[3] = float(f[3]) + delta
			var t: float = float(f[3])
			var k: float = 1.0 + float(f[2]) * (sin(t * 7.3) * 0.5 + sin(t * 13.1 + 1.7) * 0.3 + sin(t * 23.7) * 0.2)
			l.light_energy = float(f[1]) * k
	if not busy:
		set_process(false)


func _step_strikes(delta: float) -> void:
	_anim_t += delta
	var pu: Dictionary = _power_up()
	var fl_s: float = float(pu.get("flicker_s", 1.0))
	var hz: float = float(pu.get("flicker_hz", 14.0))
	var left: Array = []
	var lit_sum: float = 0.0
	for a: Array in _anim:
		var l: Light3D = (a[0] if is_instance_valid(a[0]) else null) as Light3D
		if not is_instance_valid(l):
			continue
		a[3] = float(a[3]) + delta
		var t: float = float(a[3]) - float(a[2])
		var k: float = 0.0
		if t >= fl_s:
			k = 1.0
		elif t > 0.0:
			# a struck lamp catches, dies, catches: on/off at `hz`, more on than off as it warms
			var phase: float = fmod(t * hz + float(a[2]) * 7.0, 1.0)
			k = (0.35 + 0.65 * t / fl_s) if phase < 0.25 + 0.6 * t / fl_s else 0.05
		l.light_energy = float(a[1]) * k
		lit_sum += k
		if t < fl_s:
			left.append(a)
	var frac: float = lit_sum / float(maxi(1, _anim.size()))
	for kind: String in _anim_glows:
		_glow_mat(kind).emission_energy_multiplier = _glow_energy(kind, true) * frac
	_anim = left
	if _anim.is_empty():
		for kind2: String in _anim_glows:
			_glow_mat(kind2).emission_energy_multiplier = _glow_energy(kind2, bool(_on.get(_glow_rule(kind2), true)))
		_anim_glows.clear()


## Finishes any strike now (tests, captures).
func settle() -> void:
	for a: Array in _anim:
		if is_instance_valid(a[0]):
			(a[0] as Light3D).light_energy = float(a[1])
	_anim.clear()
	for kind: String in _anim_glows:
		_glow_mat(kind).emission_energy_multiplier = _glow_energy(kind, bool(_on.get(_glow_rule(kind), true)))
	_anim_glows.clear()
