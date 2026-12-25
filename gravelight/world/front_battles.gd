extends Node3D
## One MultiMesh per site. No simulation, collision, combat groups or replicated state.
## Motion is evaluated analytically in the shader, even when joining during a retreat.
const BattleShader := preload("res://gravelight/world/front_battles.gdshader")
const STEEL := Color("41443f")
const ASH := Color("302d2c")
const FIRE := Color("ff802f")
const LIGHT := Color("ffcf78")
const DEAD := Color("47423e")
const COAT := Color("676750")
enum { STILL, SURGE, RETREAT, SHELL, TRACER, SMOKE, FIRELIGHT, FLAK, MORTAR, FLARE, PLANE, BEAM, MUZZLE }
var map: MapRoot
var cfg: Dictionary
var mat := ShaderMaterial.new()
var shape := BoxMesh.new()
var sound_sites: Array[Dictionary] = []
var mode := ""
var refresh := 0.0
var density := 0.0
var apple := false
var parts: Array = []
var rng := RandomNumberGenerator.new()

static func phase(seed_value: int, site: String, period: float) -> float:
	return float(hash([seed_value, site]) & 0xffff) / 65536.0 * period

static func battle_state(c: Dictionary, seed_value: int, site: String, seconds: float, metres: float) -> Dictionary:
	var t := seconds + phase(seed_value, site, c.cycle_s)
	return {"broken": fposmod(t, c.cycle_s) >= c.cycle_s * c.break_at,
		"flash": floori(t / c.shot_s), "heard": floori((t - metres / c.sound_mps) / c.shot_s)}

func setup(root: MapRoot, data: Dictionary) -> void:
	map = root
	cfg = data
	apple = not GLSettings.apple_model(RenderingServer.get_video_adapter_name()).is_empty()
	mat.shader = BattleShader
	for item: Dictionary in BattleShader.get_shader_uniform_list():
		var key := str(item.name)
		if cfg.has(key):
			mat.set_shader_parameter(key, float(cfg[key]))
	shape.material = mat
	_refresh()

func _refresh() -> void:
	var option := str(GLSettings.gfx("far_battles"))
	var preset := str(GLSettings.values.graphics_preset)
	if mode == option + preset:
		return
	mode = option + preset
	for node in get_children():
		node.queue_free()
	sound_sites.clear()
	if option == "off":
		return
	density = float(cfg.detail.get(preset, cfg.detail.low))
	if apple:
		density = minf(density, cfg.apple_limit)
	if option == "reduced":
		density = minf(density, cfg.reduced)
	for row: Dictionary in cfg.sites:
		var at: Vector3
		if row.has("route"):
			var train = map.get_node_or_null("FrontCoastLine" if row.route == "rope" else "FrontExpress")
			if train == null:
				continue
			var curve: Curve3D = train.north if row.route == "north" else train.path
			if curve == null:
				continue
			var tangent := curve.sample_baked(row.m + 1.0) - curve.sample_baked(row.m - 1.0)
			at = curve.sample_baked(row.m) + tangent.cross(Vector3.UP).normalized() * float(row.right)
		else:
			at = Vector3(row.at[0], 0, row.at[1])
		at.y = _ground(at)
		if row.kind == "ship":
			at.y = GLData.load_json("res://data/gravelight/front_landscape.json").harbour.sea_y
		_site(row, at, option == "reduced")

func _process(delta: float) -> void:
	refresh -= delta
	if refresh <= 0.0:
		refresh = cfg.check_s
		_refresh()
	if get_child_count() == 0:
		return
	var time := map.session.host_clock_seconds() if map.session != null else GameState.elapsed_seconds()
	mat.set_shader_parameter("clock", time)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for site in sound_sites:
		var distance := cam.global_position.distance_to(site.at)
		var heard := floori((time + float(site.offset) - distance / float(cfg.sound_mps)) / float(cfg.shot_s))
		if site.last == heard:
			continue
		if site.last != null and heard == site.last + 1 and distance < cfg.audible_m:
			var player := AudioDirector.play_3d("war_artillery_boom", site.at, site.db)
			if player != null:
				player.max_distance = cfg.audible_m
				player.unit_size = cfg.unit_m
		site.last = heard

func _ground(at: Vector3) -> float:
	return LandscapeTerrain.ground_height(at.x, at.z)

func _box(at: Vector3, size: Vector3, color: Color, motion := STILL, travel := Vector3.ZERO, delay := 0.0, tilt := 0.0) -> void:
	parts.append([Transform3D(Basis(Vector3.FORWARD, tilt).scaled_local(size), at),
		color.srgb_to_linear(), Color(motion + delay, travel.x, travel.y, travel.z)])

func _site(row: Dictionary, at: Vector3, reduced: bool) -> void:
	rng.seed = hash([Net.match_seed, row.id])
	var offset := phase(Net.match_seed, row.id, cfg.cycle_s)
	match row.kind:
		"armour", "guns", "wrecks":
			for j in int(cfg.vehicles):
				var foot: Vector3 = at + Vector3.RIGHT * ((j - (cfg.vehicles - 1.0) / 2.0) * cfg.vehicle_spacing_m)
				foot.y = _ground(foot)
				_vehicle(foot, row.kind, j)
		"ship":
			_ship(at)
		"village":
			for j in int(cfg.houses):
				var base := at + Vector3.RIGHT * float(j * cfg.vehicle_spacing_m)
				base.y = _ground(base)
				_box(base + Vector3.UP, Vector3(6, 5, 6), COAT)
				for sign_x in [-1, 1]:
					_box(base + Vector3(1.6 * sign_x,4.2,0), Vector3(4,.4,7), ASH, STILL, Vector3.ZERO, 0, sign_x * .5)
				if j % 2 == 0:
					_fire(base + Vector3.UP * 5)
	if row.kind in ["ship", "guns", "armour"]:
		sound_sites.append({"at":at, "offset":offset, "last":null, "db":cfg.volume_db + (cfg.reduced_db if reduced else 0.0)})
	if row.kind in ["village", "ship", "guns"]:
		_sky(at)
	if row.kind == "line":
		_defence(at)
	if row.kind not in ["village", "ship"]:
		_rush(at)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = shape
	mm.instance_count = parts.size()
	var bounds := AABB(at, Vector3.ZERO)
	for i in parts.size():
		var xf: Transform3D = parts[i][0]
		var custom: Color = parts[i][2]
		xf.origin -= at
		mm.set_instance_transform(i, xf)
		mm.set_instance_color(i, parts[i][1])
		mm.set_instance_custom_data(i, custom)
		var span := Vector3(custom.g, custom.b, custom.a)
		bounds = bounds.expand(at + xf.origin + span).expand(at + xf.origin - span)
	parts.clear()
	bounds.position -= at
	mm.custom_aabb = bounds.grow(cfg.mortar_m)
	var mesh := MultiMeshInstance3D.new()
	mesh.name = row.id
	mesh.multimesh = mm
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.visibility_range_end = cfg.reduced_m if reduced else cfg.draw_m
	mesh.position = at
	add_child(mesh)
	mesh.set_instance_shader_parameter("offset", offset)

func _fire(base: Vector3) -> void:
	for i in 3:
		_box(base + Vector3(i - 1, 1, 0), Vector3(1, 3, 1), FIRE, FIRELIGHT, Vector3.ZERO, i / 3.0)
	var n := ceili(cfg.puffs * density)
	for i in n:
		_box(base, Vector3(3,4,3), ASH, SMOKE, ClimbLink._v3(cfg.wind_m) + Vector3.UP * float(cfg.column_m), float(i)/n, i)

func _vehicle(base: Vector3, kind: String, index: int) -> void:
	var destroyed := kind == "wrecks" or index == 0
	_box(base + Vector3.UP * .7, Vector3(3, 1.1, 5), STEEL)
	for x in [-1.3, 1.3]:
		_box(base + Vector3(x,.42,0),Vector3(.55,.9,5.4),ASH)
	if kind == "wrecks":
		_box(base + Vector3(0,1.6,1.4), Vector3(2.7,1.3,1.6), COAT)
	else:
		_box(base + Vector3.UP * 1.6, Vector3(2,1.1,2.5), STEEL)
		_box(base + Vector3(0,1.9,2.4), Vector3(.22,.22,4.1), ASH)
		_box(base + Vector3(0,.2,3.4), Vector3(5.6,1.8,1.7), DEAD)
	if not destroyed:
		_box(base + Vector3(0,1.9,4.6), Vector3.ONE * 2, LIGHT, SHELL)
		_box(base + Vector3(0,2,4.6), Vector3.ONE * .28, FIRE, MORTAR, Vector3.FORWARD * -float(cfg.rush_m))
	else:
		if index == 0:
			_fire(base + Vector3.UP * 1.6)
		for i in 3:
			_figure(base + Vector3(1.2,1,i - 1), Vector3(-1,1,0), false, i / 3.0)

func _figure(at: Vector3, travel: Vector3, defender: bool, delay: float) -> void:
	var motion := RETREAT if defender else SURGE
	var color := COAT if defender else DEAD
	_box(at + Vector3.UP * 1.13, Vector3(.46,.74,.3), color, motion, travel, delay)
	_box(at + Vector3.UP * 1.69, Vector3(.32,.35,.34), ASH, motion, travel, delay)
	for side in [-1,1]:
		_box(at + Vector3(.13 * side,.39,.12 * side),Vector3(.16,.8,.23), ASH, motion, travel, delay, side * .12)
		_box(at + Vector3(.26 * side,1.29,.26 if defender else -.26),Vector3(.14,.19,.74), color, motion, travel, delay)

func _rush(at: Vector3) -> void:
	for i in ceili(cfg.horde * density):
		var x := rng.randf_range(-.5,.5)
		var p := at + Vector3(x * cfg.front_m, 0, cfg.rush_m + rng.randf() * cfg.depth_m)
		var end := at + Vector3(x * cfg.gap_m, 0, p.z - at.z - cfg.rush_m)
		p.y = _ground(p)
		end.y = _ground(end)
		_figure(p, end - p, false, rng.randf() * .99)

func _defence(at: Vector3) -> void:
	var n := ceili(cfg.soldiers * density)
	for i in n:
		var p := at + Vector3.RIGHT * float((float(i) / n - .5) * cfg.front_m)
		p.y = _ground(p)
		var end := p + Vector3.FORWARD * float(cfg.withdraw_m)
		end.y = _ground(end)
		var delay := rng.randf() * .99
		_figure(p, end - p, true, delay)
		_box(p + Vector3(0,.25,1), Vector3(cfg.front_m/n,1.4,1.4), DEAD)
		var muzzle := p + Vector3(0,1.27,.86)
		_box(muzzle, Vector3.ONE * .52, LIGHT, MUZZLE, Vector3.ZERO, delay)
		_box(muzzle, Vector3(.06,.06,3), FIRE, TRACER, Vector3.BACK * float(cfg.rush_m), delay)
	_box(at, Vector3.ONE * .8, LIGHT, FLARE, Vector3.UP * float(cfg.flare_m))

func _ship(at: Vector3) -> void:
	_box(at, Vector3(58,5,8), STEEL)
	_box(at + Vector3.UP * 4, Vector3(19,5,6), ASH)
	_box(at + Vector3.UP * 9, Vector3(1,11,1), ASH)
	for side in [-1,1]:
		var turret := at + Vector3(20 * side,3,0)
		_box(turret, Vector3(4,3,4), STEEL)
		_box(turret + Vector3(0,1,3), Vector3(.6,.6,5), ASH)
		_box(turret + Vector3(0,1,6), Vector3.ONE * 3, LIGHT, SHELL)

func _sky(at: Vector3) -> void:
	var high := at + Vector3.UP * float(cfg.ceiling_m)
	var flight := Vector3.RIGHT * float(cfg.flight_m)
	_box(high, Vector3(12,1.3,1.3), STEEL, PLANE, flight)
	_box(high, Vector3(2.1,.46,14), STEEL, PLANE, flight)
	_box(high - Vector3(5,-.6,0), Vector3(1.4,2,4), STEEL, PLANE, flight)
	_box(at + Vector3.UP * float(cfg.beam_m) * .5, Vector3(.46,cfg.beam_m,.46), Color("bbc7b4"), BEAM, Vector3.UP * float(cfg.beam_m))
	for i in ceili(cfg.flak * density):
		var pos := high + Vector3(rng.randf_range(-1,1),rng.randf_range(-.5,0),rng.randf_range(-1,1)) * float(cfg.flak_spread_m)
		_box(pos, Vector3.ONE * 4, Color("644531"), FLAK, ClimbLink._v3(cfg.wind_m), rng.randf() * .99, i)
