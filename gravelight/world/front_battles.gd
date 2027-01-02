extends Node3D
## The far battles. Scenery only: no simulation, collision, combat groups or replicated state.
## One Node3D per site. Its people are posed copies of the game's own cast in a few MultiMeshes (FrontBattleFigures),
## its armour the Tiger and IS-2 models, its houses, line, guns, lorries and ships the maps' own prop kit
## (FrontBattleSet). Flashes, tracers, smoke, fire and flak are cards in one more MultiMesh.
## Motion is evaluated analytically in the shaders from the host clock, even when joining during a retreat.
const BattleShader := preload("res://gravelight/world/front_battles.gdshader")
const FigureShader := preload("res://gravelight/world/front_battles_figure.gdshader")
const Figures := preload("res://gravelight/world/front_battle_figures.gd")
const Scenery := preload("res://gravelight/world/front_battle_set.gd")
const Armour := preload("res://gravelight/world/front_armour_art.gd")
const ASH := Color("302d2c")
const FIRE := Color("ff802f")
const LIGHT := Color("ffcf78")
enum { STILL, SURGE, RETREAT, SHELL, TRACER, SMOKE, FIRELIGHT, FLAK, MORTAR, FLARE, PLANE, BEAM, MUZZLE }
## The stride's quarter a figure MultiMesh shows (0..3), HOLD for the firing stance.
const HOLD := 9.0
var map: MapRoot
var cfg: Dictionary
var mat := ShaderMaterial.new()
var shape := BoxMesh.new()
var figure_mats: Dictionary = {}   # cast id -> ShaderMaterial
var sound_sites: Array[Dictionary] = []
var planes: Array[Dictionary] = []
var mode := ""
var build := 0           # counts rebuilds, so a slower one in hand gives way
var refresh := 0.0
var density := 0.0
var apple := false
var parts: Array = []      # the cards of the site being built: [Transform3D, Color, Color]
var runners: Array = []    # its attackers: [foot, travel, delay]
var riflemen: Array = []   # its defenders: [foot, travel, delay]
var origin := Vector3.ZERO # the site being built
var rng := RandomNumberGenerator.new()
var space: PhysicsDirectSpaceState3D   # the world's collision, to find the ground that is drawn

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
	_tune(mat, BattleShader)
	shape.material = mat
	_refresh()

func _tune(material: ShaderMaterial, shader: Shader) -> void:
	for item: Dictionary in shader.get_shader_uniform_list():
		var key := str(item.name)
		if cfg.has(key):
			material.set_shader_parameter(key, float(cfg[key]))

func _figure_mat(cast_id: String, texture: Texture2D) -> ShaderMaterial:
	if not figure_mats.has(cast_id):
		var m := ShaderMaterial.new()
		m.shader = FigureShader
		_tune(m, FigureShader)
		m.set_shader_parameter("albedo_tex", texture)
		figure_mats[cast_id] = m
	return figure_mats[cast_id]

func _refresh() -> void:
	var option := str(GLSettings.gfx("far_battles"))
	var preset := str(GLSettings.values.graphics_preset)
	if mode == option + preset:
		return
	mode = option + preset
	build += 1
	for node in get_children():
		remove_child(node)   # at once: a rebuilt site takes the same name
		node.queue_free()
	sound_sites.clear()
	planes.clear()
	if option == "off":
		return
	density = float(cfg.detail.get(preset, cfg.detail.low))
	if apple:
		density = minf(density, cfg.apple_limit)
	if option == "reduced":
		density = minf(density, cfg.reduced)
	_raise(build, option == "reduced")

## One site a frame, so the map's first frames are not held up for scenery.
func _raise(ticket: int, reduced: bool) -> void:
	for i in 2:   # the map's static bodies are in the physics space after its first steps
		await get_tree().physics_frame
	if ticket != build or not is_inside_tree():
		return
	space = get_world_3d().direct_space_state
	for row: Dictionary in cfg.sites:
		if ticket != build or not is_inside_tree():
			return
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
		_site(row, at, reduced)
		if not is_inside_tree():
			return
		await get_tree().process_frame

func _process(delta: float) -> void:
	refresh -= delta
	if refresh <= 0.0:
		refresh = cfg.check_s
		_refresh()
	if get_child_count() == 0:
		return
	var time := map.session.host_clock_seconds() if map.session != null else GameState.elapsed_seconds()
	mat.set_shader_parameter("clock", time)
	for key: String in figure_mats:
		(figure_mats[key] as ShaderMaterial).set_shader_parameter("clock", time)
	_fly(time)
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

## The bombers cross on the site's own clock, and every few crossings one comes down (the cards' PLANE motion,
## front_battles.gdshader, kept here for a whole model).
func _fly(time: float) -> void:
	for plane in planes:
		var node := (plane.node if is_instance_valid(plane.node) else null) as Node3D
		if not is_instance_valid(node):
			continue
		var t := time + float(plane.offset)
		var p := fposmod(t / float(cfg.cycle_s), 1.0)
		var at: Vector3 = plane.high + (plane.flight as Vector3) * (p - 0.5)
		var size := 1.0
		var dive := 0.0
		if int(floor(t / float(cfg.cycle_s))) % int(cfg.fall_every) == 0:
			dive = smoothstep(0.44, 0.9, p)
			at.y -= float(cfg.ceiling_m) * dive
			size = 1.0 - smoothstep(0.8, 0.9, p)
		node.position = at - (plane.origin as Vector3)
		node.rotation = Vector3(-dive * 0.6, float(plane.yaw), dive * 1.1)
		node.scale = Vector3.ONE * maxf(size, 0.001)

## The ground that is drawn under a point: the world's own collision where it lies near the country's height
## (a district's floor, the banks by the line), else the country's height, which is all there is far out.
func _ground(at: Vector3) -> float:
	var country := LandscapeTerrain.ground_height(at.x, at.z)
	if space == null:
		return country
	var reach := float(cfg.ground_probe_m)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(at.x, country + reach, at.z), Vector3(at.x, country - reach, at.z), 1))
	return float(hit.position.y) if not hit.is_empty() else country

## Is this spot of the site being built open ground? Not where the world already has something standing:
## a roof or a wall inside the footprint shows as a step between the footprint's corners.
func _open(local: Vector3, radius: float) -> bool:
	if space == null:
		return true
	var at := origin + local
	var country := LandscapeTerrain.ground_height(at.x, at.z)
	var low := INF
	var high := -INF
	for off: Vector3 in [Vector3.ZERO, Vector3(radius, 0, radius), Vector3(-radius, 0, radius), Vector3(radius, 0, -radius), Vector3(-radius, 0, -radius)]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			Vector3(at.x + off.x, country + 40.0, at.z + off.z), Vector3(at.x + off.x, country - 12.0, at.z + off.z), 1))
		var y := float(hit.position.y) if not hit.is_empty() else country
		low = minf(low, y)
		high = maxf(high, y)
	return high - low < float(cfg.open_step_m)

## The ground under a point of the site being built, in the site's own space.
func _local_ground(local: Vector3) -> float:
	return _ground(origin + local) - origin.y

## Lays a vehicle of this length and width on the slope under it, keeping its heading and any lean it was given.
func _seat(node: Node3D, length: float, width: float) -> void:
	var lean := node.rotation.z
	var turn := Basis(Vector3.UP, node.rotation.y)
	var ahead := turn * Vector3.FORWARD * length * 0.5
	var across := turn * Vector3.RIGHT * width * 0.5
	var at := node.position
	var front := _local_ground(at + ahead)
	var back := _local_ground(at - ahead)
	var right := _local_ground(at + across)
	var left := _local_ground(at - across)
	# the country's height is coarser than the ground drawn near the maps: no more than a gentle bank either way
	var pitch := clampf(back - front, -length * 0.09, length * 0.09)
	var roll := clampf(right - left, -width * 0.09, width * 0.09)
	var z := (-ahead * 2.0 + Vector3.UP * pitch).normalized()
	var x := (across * 2.0 + Vector3.UP * roll).normalized()
	var y := z.cross(x).normalized()
	node.transform = Transform3D(Basis(y.cross(z).normalized(), y, z), Vector3(at.x, (front + back + right + left) * 0.25, at.z))
	node.rotate_object_local(Vector3.BACK, lean)

func _card(at: Vector3, size: Vector3, color: Color, motion := STILL, travel := Vector3.ZERO, delay := 0.0, tilt := 0.0) -> void:
	parts.append([Transform3D(Basis(Vector3.FORWARD, tilt).scaled_local(size), at),
		color.srgb_to_linear(), Color(motion + delay, travel.x, travel.y, travel.z)])

func _site(row: Dictionary, at: Vector3, reduced: bool) -> void:
	rng.seed = hash([Net.match_seed, row.id])
	origin = at
	var offset := phase(Net.match_seed, row.id, cfg.cycle_s)
	var reach: float = cfg.reduced_m if reduced else cfg.draw_m
	var site := Node3D.new()
	site.name = row.id
	site.position = at
	add_child(site)
	var scenery := Node3D.new()
	scenery.name = "Set"
	site.add_child(scenery)
	match row.kind:
		"armour", "guns", "wrecks":
			var tank := "tiger" if rng.randf() < 0.5 else "is2"
			for j in int(cfg.vehicles):
				var foot: Vector3 = at + Vector3.RIGHT * ((j - (cfg.vehicles - 1.0) / 2.0) * cfg.vehicle_spacing_m)
				foot.y = _ground(foot)
				_vehicle(scenery, foot, row.kind, j, tank)
		"ship":
			_ship(scenery, at)
		"village":
			var smokes: Array = Scenery.village(scenery, int(cfg.houses), float(cfg.vehicle_spacing_m), rng, _local_ground, _open)
			for smoke: Array in smokes:
				if bool(smoke[1]):
					_fire(at + (smoke[0] as Vector3))
				else:
					_chimney(at + (smoke[0] as Vector3))
	if row.kind in ["ship", "guns", "armour"]:
		sound_sites.append({"at":at, "offset":offset, "last":null, "db":cfg.volume_db + (cfg.reduced_db if reduced else 0.0)})
	if row.kind in ["village", "ship", "guns"]:
		_sky(site, at, offset)
	if row.kind == "line":
		_defence(scenery, at)
	if row.kind not in ["village", "ship"]:
		_rush(at)
	Props.bake(scenery)
	_commit_cards(site, at, offset)
	_commit_figures(site, at, offset, str(cfg.casts.attack), "attack", runners)
	_commit_figures(site, at, offset, str(cfg.casts.defend), "defend", riflemen)
	runners.clear()
	riflemen.clear()
	for node: Node in site.find_children("*", "GeometryInstance3D", true, false):
		var drawn := node as GeometryInstance3D
		drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		drawn.visibility_range_end = reach
	for node: Node in site.find_children("*", "Light3D", true, false):
		node.queue_free()   # a prop's own lamp would light the ground for nothing at this range

func _commit_cards(site: Node3D, at: Vector3, offset: float) -> void:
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
	mesh.name = "Cards"
	mesh.multimesh = mm
	site.add_child(mesh)
	mesh.set_instance_shader_parameter("offset", offset)

## One MultiMesh for each pose of a site's attackers or defenders. Every pose holds every figure; the shader shows a
## figure in the one its stride has reached (or in the firing stance while its line holds).
func _commit_figures(site: Node3D, at: Vector3, offset: float, cast_id: String, role: String, rows: Array) -> void:
	if rows.is_empty():
		return
	var tris: int = int(cfg.figure_tris[0] if density >= 0.5 else cfg.figure_tris[1])
	var figure: Dictionary = Figures.figure(cast_id, role, str(cfg.attack_clip), tris)
	if figure.is_empty():
		return
	var material := _figure_mat(cast_id, figure.texture)
	var bounds := AABB(Vector3.ZERO, Vector3.ZERO)
	var poses: Array = []
	for row: Array in rows:
		var foot: Vector3 = row[0]
		var travel: Vector3 = row[1]
		var heading := Vector3(travel.x, 0, travel.z)
		var facing := Basis.looking_at(heading.normalized()) if heading.length() > 0.05 else Basis.IDENTITY
		var size: float = rng.randf_range(0.93, 1.07)
		var tone: float = rng.randf_range(0.72, 1.0)
		poses.append([Transform3D(facing.scaled_local(Vector3.ONE * size), foot - at),
			Color(tone, tone * rng.randf_range(0.94, 1.0), tone * rng.randf_range(0.88, 1.0), 1.0),
			Color((RETREAT if role == "defend" else SURGE) + float(row[2]), travel.x, travel.y, travel.z)])
		bounds = bounds.expand(foot - at).expand(foot - at + travel)
	var frames: Array = (figure.frames as Array).duplicate()
	if figure.hold != null:
		frames.append(figure.hold)
	for k in frames.size():
		var holding := figure.hold != null and k == frames.size() - 1
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = frames[k]
		mm.instance_count = poses.size()
		for i in poses.size():
			var xf: Transform3D = poses[i][0]
			if holding:   # the firing stance faces the attack (+Z), not the way of the withdrawal
				xf.basis = Basis(Vector3.UP, PI).scaled_local(xf.basis.get_scale())
			mm.set_instance_transform(i, xf)
			mm.set_instance_color(i, poses[i][1])
			mm.set_instance_custom_data(i, poses[i][2])
		mm.custom_aabb = bounds.grow(2.5)
		var mesh := MultiMeshInstance3D.new()
		mesh.name = "%s%d" % [role.capitalize(), k]
		mesh.multimesh = mm
		mesh.material_override = material
		site.add_child(mesh)
		mesh.set_instance_shader_parameter("offset", offset)
		mesh.set_instance_shader_parameter("frame", HOLD if holding else float(k))

func _fire(base: Vector3) -> void:
	for i in 3:
		_card(base + Vector3(i - 1, 1, 0), Vector3(1, 3, 1), FIRE, FIRELIGHT, Vector3.ZERO, i / 3.0)
	var n := ceili(cfg.puffs * density)
	for i in n:
		_card(base, Vector3(3,4,3), ASH, SMOKE, ClimbLink._v3(cfg.wind_m) + Vector3.UP * float(cfg.column_m), float(i)/n, i)

## A thin thread of smoke from a house that still has its fire in.
func _chimney(base: Vector3) -> void:
	var n := maxi(2, ceili(cfg.puffs * density * 0.4))
	for i in n:
		_card(base, Vector3(1.1, 1.4, 1.1), Color("6c6a68"), SMOKE, ClimbLink._v3(cfg.wind_m) * 0.6 + Vector3.UP * float(cfg.column_m) * 0.35, float(i) / n, i)

func _vehicle(scenery: Node3D, base: Vector3, kind: String, index: int, tank: String) -> void:
	var destroyed := kind == "wrecks" or index == 0
	var yaw := 180.0 + rng.randf_range(-12.0, 12.0)   # the gun toward the attack (+Z)
	if not _open(base - origin, 2.6):
		return
	var turn := Basis(Vector3.UP, deg_to_rad(yaw))
	var muzzle := Vector3(0, 1.3, -4.1)
	match kind:
		"armour":
			var mount := Props.group(scenery, "Tank%d" % index, base - origin, yaw)
			var art = Armour.build(mount, tank)
			if art.model != null:
				art._set_level(1 if density >= 0.5 else 2)
				if destroyed:
					mount.rotation.z = deg_to_rad(rng.randf_range(-5.0, 5.0))
					art.turret.rotation.y = rng.randf_range(-1.3, 1.3)
					art.mantlet.rotation.x = deg_to_rad(9.0)
			_seat(mount, 6.4, 3.0)
			var spec: Dictionary = GLData.load_json(Armour.DATA)[tank]
			muzzle = Vector3(0, float(spec.mantlet[1]), float(spec.muzzle_z) - 0.3)
		"guns":
			_seat(Scenery.field_gun(scenery, base - origin, yaw, destroyed), 4.6, 1.9)
		"wrecks":
			_seat(Scenery.lorry_wreck(scenery, base - origin, yaw + rng.randf_range(-50.0, 50.0), rng), 6.2, 2.1)
	if not destroyed:
		var mouth := base + turn * muzzle
		_card(mouth, Vector3.ONE * 2, LIGHT, SHELL)
		_card(mouth, Vector3.ONE * .28, FIRE, MORTAR, Vector3.FORWARD * -float(cfg.rush_m))
	else:
		if index == 0:
			_fire(base + Vector3.UP * 1.6)
		for i in 3:
			runners.append([base + Vector3(1.6, 0, i - 1), Vector3(-1.2, 0.9, 0), i / 3.0])

func _rush(at: Vector3) -> void:
	for i in ceili(cfg.horde * density):
		var x := rng.randf_range(-.5,.5)
		var p := at + Vector3(x * cfg.front_m, 0, cfg.rush_m + rng.randf() * cfg.depth_m)
		var end := at + Vector3(x * cfg.gap_m, 0, p.z - at.z - cfg.rush_m)
		p.y = _ground(p)
		end.y = _ground(end)
		runners.append([p, end - p, rng.randf() * .99])

func _defence(scenery: Node3D, at: Vector3) -> void:
	Scenery.line(scenery, float(cfg.front_m), rng, _local_ground)
	var tris: int = int(cfg.figure_tris[0] if density >= 0.5 else cfg.figure_tris[1])
	var figure: Dictionary = Figures.figure(str(cfg.casts.defend), "defend", str(cfg.attack_clip), tris)
	var mouth: Vector3 = figure.get("muzzle", Vector3(0, 1.4, -0.95))
	mouth = Vector3(-mouth.x, mouth.y, -mouth.z)   # the stance is turned to face +Z
	var n := ceili(cfg.soldiers * density)
	for i in n:
		var p := at + Vector3.RIGHT * float((float(i) / n - .5) * cfg.front_m)
		p.y = _ground(p)
		var end := p + Vector3.FORWARD * float(cfg.withdraw_m)
		end.y = _ground(end)
		var delay := rng.randf() * .99
		riflemen.append([p, end - p, delay])
		_card(p + mouth, Vector3.ONE * .52, LIGHT, MUZZLE, Vector3.ZERO, delay)
		_card(p + mouth, Vector3(.06,.06,3), FIRE, TRACER, Vector3.BACK * float(cfg.rush_m), delay)
	_card(at, Vector3.ONE * .8, LIGHT, FLARE, Vector3.UP * float(cfg.flare_m))

func _ship(scenery: Node3D, at: Vector3) -> void:
	# broadside to the shore: the bow toward -X, the guns out toward +Z
	Scenery.warship(scenery, Vector3.ZERO, 90.0, float(cfg.ship_m))
	var scale_to := float(cfg.ship_m) / 97.0
	for z: float in [-31.0, 33.0]:
		var deck := 4.2 if z < 0.0 else 2.6
		_card(at + Vector3(z * scale_to, (deck + 1.1) * scale_to, 8.0 * scale_to + 1.5), Vector3.ONE * 3, LIGHT, SHELL)

func _sky(site: Node3D, at: Vector3, offset: float) -> void:
	var high := at + Vector3.UP * float(cfg.ceiling_m)
	var flight := Vector3.RIGHT * float(cfg.flight_m)
	var path := str(cfg.plane)
	if ResourceLoader.exists(path):
		var bomber := (load(path) as PackedScene).instantiate() as Node3D
		bomber.name = "Bomber"
		site.add_child(bomber)
		planes.append({"node": bomber, "high": high, "flight": flight, "offset": offset, "origin": at, "yaw": deg_to_rad(float(cfg.plane_yaw))})
	_card(at + Vector3.UP * float(cfg.beam_m) * .5, Vector3(.2,cfg.beam_m,.2), Color("8f9a8c"), BEAM, Vector3.UP * float(cfg.beam_m))
	for i in ceili(cfg.flak * density):
		var pos := high + Vector3(rng.randf_range(-1,1),rng.randf_range(-.5,0),rng.randf_range(-1,1)) * float(cfg.flak_spread_m)
		_card(pos, Vector3.ONE * 4, Color("644531"), FLAK, ClimbLink._v3(cfg.wind_m), rng.randf() * .99, i)
