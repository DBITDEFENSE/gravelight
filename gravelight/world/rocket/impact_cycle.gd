extends Node
## Crossroads environmental event. The console and the interceptable airfield
## launch keep their own state, even during an incoming round-eight strike.
const Chart := preload("res://gravelight/world/rocket/strike_chart.gd")
const INTERVAL := 8
const NOTICE := 5.0
const DESCENT := 0.90
signal arrived(point: Vector3)

var last_round := 0
var point := Vector3.INF
var seconds := -1.0
var _marker := -1
var _visual: Node3D
var _descending := false
var _previous := Vector3.INF
var _map: MapRoot
var _rng := RandomNumberGenerator.new()


static func due(number: int, previous: int) -> bool:
	return number > previous and number > 0 and number % INTERVAL == 0


## The returning prop is inverted. Both views use the same accelerating
## animation, sampled from the host countdown rather than accumulated speed.
static func approach(at: Vector3, left: float) -> Vector3:
	var u := clampf(left / DESCENT, 0.0, 1.0)
	# Derivative at contact is the configured terminal velocity. Keep the
	# same network countdown and exact chart x/z, even on the roof of the inn.
	var speed := maxf(1.0,float(V2Schedule.sec("impact").get("terminal_speed_mps",1900.0)))
	return at + Vector3.UP * (13.9 + speed * DESCENT * u * (1.0 - 0.38*u))


static func nose(at: Vector3, left: float) -> Vector3:
	return approach(at,left) - Vector3.UP*13.9


static func sweep(root: Node3D, from: Vector3, to: Vector3, final: bool) -> Vector3:
	# The surveyed roof can change during the warning. Test the entire
	# travelled distance, including a one-frame dive after a hitch.
	if final:
		to.y = minf(to.y, -0.4)
	if from.distance_squared_to(to) < 0.000001:
		return Vector3.INF
	var mask := Zombie.LAYER_WORLD | Zombie.LAYER_DOOR | Zombie.LAYER_ZBODY | Zombie.LAYER_PLAYER | Barricade.LAYER_BARRICADE
	var ray := PhysicsRayQueryParameters3D.create(from, to, mask)
	ray.hit_from_inside = true
	var hit := root.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.get("position", Vector3.INF)


static func streak(parent: Node3D) -> void:
	# Two coaxial, tapering emissive shells, aligned with the rocket tail.
	for i in 2:
		var mi := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.height = 114.0 if i == 0 else 72.0
		mesh.top_radius = 0.74 if i == 0 else 1.93
		mesh.bottom_radius = 0.025
		mesh.radial_segments = 10
		mesh.rings = 1
		mi.mesh = mesh
		mi.position.y = -mesh.height*0.5
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(4.7,2.2,0.7,0.93) if i == 0 else Color(2.6,0.39,0.06,0.44)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


static func incoming_visual(parent: Node, at: Vector3, left: float) -> Node3D:
	var model := V2Model.rocket()
	model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	parent.add_child(model)
	model.global_rotation.z = PI
	model.global_position = approach(at, left)
	streak(model)
	Props.smoke(model, Vector3(0,-0.2,0), 2.5, 1.65, 124)
	var vapour := model.get_node("Smoke") as GPUParticles3D
	if vapour != null:
		vapour.lifetime = 0.6
		vapour.local_coords = false
		vapour.visibility_aabb = AABB(Vector3(-32,-1600,-32),Vector3(64,1800,64))
	return model


## Pick a surface district first so the long runway does not absorb most hits.
## The minimap polygons exclude blank margins, cellars and the distant skybox.
static func pick(data: MapData, rng: RandomNumberGenerator, previous := Vector2.INF) -> Vector2:
	if data == null:
		return Vector2.INF
	var districts: Array = []
	for zone: Dictionary in data.zones:
		if zone.y_min > 0.35 or zone.y_max < 0.35:
			continue
		var sections: Array[PackedVector2Array] = []
		var levels: Array = zone.get("ys", [])
		for i in zone.polys.size():
			if i < levels.size() and (levels[i][0] > 0.35 or levels[i][1] < 0.35):
				continue
			var poly: PackedVector2Array = zone.polys[i]
			if poly.size() >= 3:
				sections.append(poly)
		if not sections.is_empty():
			districts.append(sections)
	var fallback := Vector2.INF
	while not districts.is_empty():
		var regions: Array = districts.pop_at(rng.randi_range(0, districts.size() - 1))
		var polygon: PackedVector2Array = regions[rng.randi_range(0, regions.size() - 1)]
		var rect := Rect2(polygon[0], Vector2.ZERO)
		for vertex in polygon:
			rect = rect.expand(vertex)
		for attempt in 12:
			var at := rect.position + rect.size * Vector2(rng.randf(), rng.randf())
			if not Geometry2D.is_point_in_polygon(at, polygon) or not Chart.on_chart(data, at):
				continue
			if not previous.is_finite() or at.distance_squared_to(previous) >= 144.0:
				return at
			fallback = at
	return fallback


static func surface(root: Node3D, at: Vector2) -> Vector3:
	return Chart.column(root, at).get("position", Vector3(at.x, 0.0, at.y))   # (T-568: the chart asks the same ray)


func _ready() -> void:
	_map = get_parent().get_parent() as MapRoot
	set_process(false)
	if Net.is_authority():
		GLBus.round_started.connect(_round)


## Draw one of the mounted sheets uniformly, then an eligible surface zone
## in that sheet. The same translation serves the chart and the countdown.
static func pick_front(places: Array[Dictionary], rng: RandomNumberGenerator, previous: Vector2) -> Vector2:
	var sheets: Array[Dictionary] = []
	for sheet in places:
		if sheet.id != Chart.FRONT:
			sheets.append(sheet)
	while not sheets.is_empty():
		var row: Dictionary = sheets.pop_at(rng.randi_range(0, sheets.size() - 1))
		var offset: Vector2 = row.origin
		var site := pick(row.data, rng, previous - offset)
		if site.is_finite():
			return site + offset
	return Vector2.INF


func _round(number: int, _special: bool) -> void:
	if not Net.is_authority() or not due(number, last_round) or _departing():
		return
	var last := Vector2(point.x, point.z)
	var at := pick_front(Chart.front_places(_map), _rng, last) if _map.one_front else pick(MapData.for_map(Chart.HOME), _rng, last)
	if not at.is_finite():
		return
	last_round = number
	var site := surface(_map, at)
	net_warning(site, NOTICE)
	Net.mirror(self, &"net_warning", [site, NOTICE])


func _departing() -> bool:
	return get_parent().bomber.departing or GameState.phase != GameState.Phase.PLAYING


func net_warning(site: Vector3, duration: float) -> void:
	finish()
	point = site
	flyover(_map, site, duration)
	_previous = nose(point,duration)
	seconds = duration
	var data := MapData.for_map(Chart.HOME)
	var district := data.zone_label_at(Vector3(site.x, 0.35, site.z))
	if _map.one_front:
		var place: Dictionary = Chart._routes().place(_map, site)
		district = place.name
	_marker = Minimap.add_marker({"pos":site, "kind":"danger", "label":"Incoming", "color":Color("ff8051"), "owner":0, "target":"any"})
	var inn: bool = Chart.INN.has_point(Vector2(site.x, site.z)) and not get_parent().destroyed
	var label := "INN COLLAPSE   /   GET OUTSIDE" if inn else "INCOMING   /   " + district.to_upper()
	_map.hud.show_banner(label, minf(duration, 3.0))
	AudioDirector.play_2d("a1_siren", -6.0)
	set_process(true)


func _process(delta: float) -> void:
	if _departing():
		finish()
		return
	seconds = maxf(seconds - delta, 0.0)
	if seconds <= DESCENT and not _descending:
		_descending = true
		AudioDirector.play_3d("war_plane_down", point, 3.0)
		if seconds > 0.0 and DisplayServer.get_name() != "headless":
			_visual = incoming_visual(self, point, seconds)
	if is_instance_valid(_visual):
		_visual.global_position = approach(point, seconds)
	if not _descending:
		return
	var tip := nose(point,seconds)
	var hit := sweep(_map,_previous,tip,seconds <= 0.0) if Net.is_authority() else Vector3.INF
	_previous = tip
	if hit.is_finite() or seconds <= 0.0:
		finish()
		if Net.is_authority():
			arrived.emit(hit if hit.is_finite() else point)


func finish() -> void:
	set_process(false)
	if _marker >= 0 and MapState.current() != null:
		MapState.current().remove_marker(_marker)
	_marker = -1
	if is_instance_valid(_visual):
		_visual.queue_free()
	_visual = null
	_descending = false
	seconds = -1.0


## A distant observer sees the hot trail cross the near sky and recede
## towards the impact. It carries no collision. The desk owns impact time,
## world flash, and the speed-of-sound delay on every peer.
static func flyover(map: MapRoot, site: Vector3, duration: float) -> void:
	if not map.one_front or DisplayServer.get_name() == "headless" or duration <= 0:
		return
	var camera := map.get_viewport().get_camera_3d()
	if camera == null:
		return
	var cfg: Dictionary = Chart._routes().config().front.flyover
	var eye := camera.global_position
	var toward := (site - eye).slide(Vector3.UP)
	if toward.length() < float(cfg.near_m):
		return
	var end := eye + toward.limit_length(float(cfg.range_m)) + Vector3.UP * float(cfg.end_m)
	var start := eye - toward.normalized() * float(cfg.behind_m) + Vector3.UP * float(cfg.height_m)
	var tail := Node3D.new()
	map.add_child(tail)
	tail.global_position = start
	tail.quaternion = Quaternion(Vector3.UP, (end - start).normalized())
	tail.scale = Vector3.ONE * float(cfg.scale)
	streak(tail)
	var flight := tail.create_tween()
	flight.tween_property(tail, "global_position", end, duration)
	flight.tween_callback(tail.queue_free)
