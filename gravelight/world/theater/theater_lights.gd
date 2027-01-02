extends Node3D
## The Hollow Theater's light (T-640). Before the house board is thrown: the cold shaft through the broken dome, its
## bounce, and the few lamps that still gutter on the old line. After it: the chandeliers, sconces, footlights and stage
## lamps come up room by room, from the board outward (theater.json lights: `off` and `on` of each).

var house: Node3D
var rows: Array = []                # {light, off, on, flicker, room, seed}
var up: Dictionary = {}             # room -> 0..1, how far its lamps have come up
var lit: bool = false
var _on_at: float = -1.0
var _t: float = 0.0
var _tick: float = 0.0
var _parts: Array[GPUParticles3D] = []
var _fogs: Array[FogVolume] = []
var _probes: Dictionary = {}        # room -> ReflectionProbe: the room's own fill, instead of the night sky's


func build(h: Node3D) -> void:
	house = h
	var cfg: Dictionary = h.cfg
	var lamp: Dictionary = cfg["lamp"]
	var i: int = 0
	for r: Dictionary in cfg["lights"]:
		var l: Light3D
		if r.has("to"):
			var s: SpotLight3D = SpotLight3D.new()
			s.spot_range = float(r["range"])
			s.spot_angle = float(r["angle"])
			s.spot_attenuation = 0.5
			l = s
		else:
			var o: OmniLight3D = OmniLight3D.new()
			o.omni_range = float(r["range"])
			o.omni_attenuation = 1.1
			l = o
		l.name = "Lamp_%d" % i
		l.light_color = Color(str(r["color"]))
		l.light_energy = float(r["off"])
		l.shadow_enabled = bool(r.get("shadow", false)) and not GLSettings.is_compat()
		l.shadow_bias = 0.06
		l.light_specular = 0.45
		l.light_volumetric_fog_energy = float(r.get("fog", 0.5))
		l.distance_fade_enabled = not r.has("to")
		l.distance_fade_begin = float(lamp["fade_begin_m"])
		l.distance_fade_length = float(lamp["fade_m"])
		(h.rooms[str(r["room"])] as Node3D).add_child(l)
		l.position = h.v3(r["at"])
		if r.has("to"):
			var d: Vector3 = (h.v3(r["to"]) - l.position).normalized()
			l.basis = Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT)
		rows.append({"light": l, "off": float(r["off"]), "on": float(r["on"]), "flicker": float(r.get("flicker", 0.0)), "room": str(r["room"]), "seed": float(i) * 7.31})
		i += 1
	for id: String in h.rooms:
		up[id] = 0.0
	_air(cfg)
	_fill(cfg["fill"])
	GLBus.flag_changed.connect(_on_flag)
	if GameState.has_flag(StringName(str(cfg["power"]["flag"]))):
		lit = true
		for id2: String in up:
			up[id2] = 1.0
	_glow()


func _on_flag(flag: StringName, value: Variant) -> void:
	if flag != StringName(str(house.cfg["power"]["flag"])) or bool(value) == lit:
		return
	lit = bool(value)
	_on_at = 0.0 if lit else -1.0
	if not lit:
		for id: String in up:
			up[id] = 0.0
	_glow()
	_apply()


## One probe a room: what its walls send back (the sky over the map must not reach down here), and its reflections.
func _fill(f: Dictionary) -> void:
	if GLSettings.is_compat():
		return
	for id: String in house.rooms:
		var box: AABB = house.boxes[id]
		var p: ReflectionProbe = ReflectionProbe.new()
		p.name = "Fill"
		p.interior = true
		p.box_projection = not id in ["TunnelA", "TunnelB", "House"]
		p.update_mode = ReflectionProbe.UPDATE_ONCE
		p.size = box.size + Vector3.ONE * float(f["margin_m"]) * 2.0
		p.blend_distance = float(f["margin_m"])
		p.max_distance = 40.0
		p.intensity = float(f["reflect"])
		p.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		p.cull_mask = 1
		(house.rooms[id] as Node3D).add_child(p)
		p.position = box.get_center()
		_probes[id] = p


func _fill_at(id: String) -> void:
	var p: ReflectionProbe = _probes.get(id)
	if p == null:
		return
	var f: Dictionary = house.cfg["fill"]
	var k: float = float(up[id])
	var own: Array = (f["rooms"] as Dictionary).get(id, [f["on"], f["on_energy"]])
	p.ambient_color = Color(str(f["off"])).lerp(Color(str(own[0])), k)
	p.ambient_color_energy = lerpf(float(f["off_energy"]), float(own[1]), k)


## The bulbs' own glass follows the lamps.
func _glow() -> void:
	var k: float = 0.0
	for id: String in up:
		k = maxf(k, float(up[id]))
	for slot: Array in [["th_bulb", 5.0], ["th_shade", 2.2], ["th_lens", 6.0]]:
		(house._own(slot[0]) as StandardMaterial3D).emission_energy_multiplier = lerpf(0.05, slot[1], k)
	(house._own("th_glass") as StandardMaterial3D).emission_energy_multiplier = lerpf(0.4, 1.3, k)


func set_near(on: bool) -> void:
	set_process(on)
	for p: GPUParticles3D in _parts:
		p.emitting = on
	for f: FogVolume in _fogs:
		f.visible = on


func rooms_changed() -> void:
	for p: GPUParticles3D in _parts:
		p.emitting = p.is_visible_in_tree()


func _process(delta: float) -> void:
	_t += delta
	if _on_at >= 0.0:
		_on_at += delta
		var pw: Dictionary = house.cfg["power"]
		var order: Array = pw["rooms"]
		var done: bool = true
		for i: int in order.size():
			var k: float = clampf((_on_at - float(i) * float(pw["room_s"])) / float(pw["fade_s"]), 0.0, 1.0)
			if k > 0.0 and float(up[order[i]]) <= 0.0 and (house.rooms[order[i]] as Node3D).visible:
				AudioDirector.play_3d("af_lamp_strike", house.global_position + (house.boxes[order[i]] as AABB).get_center(), -4.0)
			up[order[i]] = k
			done = done and k >= 1.0
		_glow()
		if done:
			_on_at = -1.0
			for p: ReflectionProbe in _probes.values():   # (a probe looks again when it is moved)
				p.position.y += 0.01
	_tick -= delta
	if _tick <= 0.0 or _on_at >= 0.0:
		_tick = 0.05
		_apply()


func _apply() -> void:
	var gain: float = float(house.cfg["lamp"]["gain"])
	var gain_off: float = float(house.cfg["lamp"]["gain_off"])
	for id: String in _probes:
		_fill_at(id)
	var steady: bool = preload("res://gravelight/world/deep_atmosphere.gd").comfort()
	for r: Dictionary in rows:
		var l: Light3D = r["light"]
		if not l.is_visible_in_tree():
			continue
		var k: float = float(up[r["room"]])
		var e: float = lerpf(float(r["off"]) * gain_off, float(r["on"]), k)
		if k > 0.0 and k < 1.0 and not steady:
			e *= 0.55 + 0.45 * sin(_t * 47.0 + float(r["seed"]))   # (the filaments catch)
		var f: float = float(r["flicker"]) * (1.0 - 0.6 * k)
		if f > 0.0 and not steady:
			var w: float = sin(_t * 9.1 + float(r["seed"])) * sin(_t * 23.7 + float(r["seed"]) * 2.0)
			e *= 1.0 - f * maxf(0.0, w) - (f if sin(_t * 0.83 + float(r["seed"])) > 0.985 else 0.0)
		e = maxf(0.0, e * lerpf(1.0, gain, k))
		if not is_equal_approx(l.light_energy, e):
			l.light_energy = e


# ---------------------------------------------------------------- dust, snow, mist

func _air(cfg: Dictionary) -> void:
	for m: Dictionary in cfg["motes"]:
		_cloud(m, Color(0.9, 0.86, 0.74, 0.5), 0.018, 0.02, 9.0)
	var s: Dictionary = (cfg["snow"] as Dictionary).duplicate()
	s["room"] = "House"
	_cloud(s, Color(0.92, 0.96, 1.0, 0.85), 0.035, float(s["fall"]), 11.0)
	if GLSettings.is_compat():
		return
	for f: Dictionary in cfg["fog"]:
		var v: FogVolume = FogVolume.new()
		v.size = house.v3(f["size"])
		v.position = house.v3(f["at"])
		var fm: FogMaterial = FogMaterial.new()
		fm.density = float(f["density"])
		fm.albedo = Color(0.72, 0.76, 0.82)
		fm.edge_fade = 0.25
		v.material = fm
		house.add_child(v)
		_fogs.append(v)


func _cloud(m: Dictionary, tint: Color, size: float, fall: float, life: float) -> void:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.amount = int(m["n"])
	p.lifetime = life
	p.preprocess = life
	p.fixed_fps = 30
	p.local_coords = true
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var half: Vector3 = house.v3(m["size"])
	var drop: float = fall * life
	p.visibility_aabb = AABB(-half - Vector3(1, drop + 1.0, 1), half * 2.0 + Vector3(2, drop + 2.0, 2))
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = half
	pm.direction = Vector3.DOWN
	pm.spread = 40.0 if fall < 0.5 else 9.0
	pm.initial_velocity_min = fall * 0.7
	pm.initial_velocity_max = fall * 1.15
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.25
	pm.turbulence_noise_scale = 2.4
	pm.turbulence_influence_min = 0.03
	pm.turbulence_influence_max = 0.09
	var g: Gradient = Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.12, 0.85, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	var gt: GradientTexture1D = GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = _speck(tint)
	p.draw_pass_1 = q
	(house.rooms[str(m["room"])] as Node3D).add_child(p)
	p.position = house.v3(m["at"])
	_parts.append(p)


static var _specks: Dictionary = {}


static func _speck(tint: Color) -> StandardMaterial3D:
	if _specks.has(tint):
		return _specks[tint]
	var sm: StandardMaterial3D = StandardMaterial3D.new()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.vertex_color_use_as_albedo = true
	sm.albedo_color = tint
	var gr: Gradient = Gradient.new()
	gr.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	var tx: GradientTexture2D = GradientTexture2D.new()
	tx.gradient = gr
	tx.width = 32
	tx.height = 32
	tx.fill = GradientTexture2D.FILL_RADIAL
	tx.fill_from = Vector2(0.5, 0.5)
	tx.fill_to = Vector2(1.0, 0.5)
	sm.albedo_texture = tx
	sm.disable_receive_shadows = true
	_specks[tint] = sm
	return sm
