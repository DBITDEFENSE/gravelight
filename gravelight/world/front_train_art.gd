extends RefCounted
## Reuse the East Gallery switchgear and rolling stock with a larger twin
## tub. A handful of instanced meshes carries the entire underground link.
const Shuttle := preload("res://gravelight/world/rail_cart_art.gd")
var cars: Array[Node3D] = []
var stock: Array = []
var signals: Array[MeshInstance3D] = []
## T-567: the cars' sliding doors: [leaf, the dock whose platform it faces (-1: both)]. A leaf carries the same
## "shut" and "slide" metas as a platform gate (TransitStage.slide).
var door_leaves: Array = []
## T-590: the snow streaming in at the open sides of each coach (the Express: Stock.drift; Train._blow drives them).
var drifts: Array = []
var _distance := 0.0


static func pose(path: Curve3D, offset: float) -> Transform3D:
	var end := path.get_baked_length()
	var x := (path.sample_baked(minf(end, offset + 0.15)) - path.sample_baked(maxf(0.0, offset - 0.15))).normalized()
	var z := x.cross(Vector3.UP).normalized()
	return Transform3D(Basis(x, z.cross(x), z), path.sample_baked(offset, true))


func station(t: Interactable, label: String, subtitle := "SCHACHTBAHN") -> void:
	var g := Node3D.new()
	g.name = "Visual"
	t.add_child(g)
	Props.obox(g, Vector3(0, 1.5, 0.38), Vector3(3, 3, 0.25), "loco_black")
	for i in 11:
		Props.obox(g, Vector3((i - 5) * 0.245, 1.17, 0.2), Vector3(0.04, 2.34, 0.09), "iron")
	for sign_x: float in [-1.0, 1.0]:
		Props.obox(g, Vector3(sign_x * 1.36, 1.2, 0.12), Vector3(0.18, 2.4, 0.21), "steel")
		Props.obox(g, Vector3(sign_x * 0.67, 1.15, 0.09), Vector3(0.11, 2.46, 0.09), "iron", Vector3(0, 0, 28.0 * sign_x))
	Props.obox(g, Vector3(0, 2.55, 0.04), Vector3(3, 0.52, 0.14), "nameplate")
	SurfaceText.make(g, label.to_upper(), Vector3(0, 2.56, -0.04), 55, Color("ffd892"), 0.0036)
	InteractableArt.place(g, "shuttle_post", Shuttle._post)
	InteractableArt.place(g, "shuttle_lever", Shuttle._handle, Vector3(0, 1.08, -0.219)).rotation.z = 0.75
	SurfaceText.make(g, subtitle, Vector3(0, 1.89, -0.051), 42, Color("ffe0ae"), 0.00245)
	signals.append(InteractableArt.ell(g, Vector3(0, 1.53, -0.19), Vector3(0.155, 0.155, 0.097), "lamp_amber"))
	var block := StaticBody3D.new()
	t.add_child(block)
	_collision(block, Transform3D(Basis.IDENTITY, Vector3(0, 1.48, 0.22)), Vector3(3.0, 2.95, 0.4))
	_collision(block, Transform3D(Basis.IDENTITY, Vector3(0, 0.95, -0.17)), Vector3(0.46, 1.9, 0.34))
	_lamp(g, Vector3(0, 2.1, -0.8))


func doors(dock: int, open: bool, seconds: float) -> void:
	for row: Array in door_leaves:
		preload("res://gravelight/world/transit_stage.gd").slide(row[0], open and (int(row[1]) < 0 or int(row[1]) == dock), seconds)


func signal_state(dock: int, state: StringName) -> void:
	for i in signals.size():
		var ready := state in [&"idle", &"boarding", &"dwell"]
		signals[i].material_override = Mats.get_mat(("lamp_green" if dock == i else "lamp_amber") if ready else "lamp_red_lit")


func build(train: Node3D) -> void:
	var path: Curve3D = train.path
	var cfg: Dictionary = train.cfg
	var length := path.get_baked_length()
	var shell := StaticBody3D.new()
	shell.name = "Bore"
	train.add_child(shell)
	var width := float(cfg.track.width)
	var height := float(cfg.track.height)
	var spans := ceili(length / 2.0)
	var span := length / spans
	var segments := MultiMesh.new()
	segments.transform_format = MultiMesh.TRANSFORM_3D
	segments.mesh = InteractableArt.mesh("front_bore_%.4f_%.2f_%.2f" % [span, width, height], _segment.bind(span, width, height))
	segments.instance_count = spans
	for i in spans:
		var xf := pose(path, (i + 0.5) * span)
		segments.set_instance_transform(i, xf)
		_collision(shell, xf.translated_local(Vector3.DOWN * 0.14), Vector3(span + 0.27, 0.28, width))
		_collision(shell, xf.translated_local(Vector3.UP * (height + 0.14)), Vector3(span + 0.27, 0.28, width))
		for side: float in [-1.0, 1.0]:
			_collision(shell, xf.translated_local(Vector3(0, height / 2.0, side * (width / 2.0 + 0.16))), Vector3(span + 0.42, height, 0.32))
	_show_batch(shell, segments)
	var ties := MultiMesh.new()
	ties.transform_format = MultiMesh.TRANSFORM_3D
	ties.mesh = InteractableArt.mesh("shuttle_sleeper", Shuttle._sleeper)
	ties.instance_count = ceili(length / float(cfg.track.sleeper_gap))
	for i in ties.instance_count:
		ties.set_instance_transform(i, pose(path, (i + 0.5) * length / ties.instance_count).scaled_local(Vector3(1, 1, 1.86)))
	_show_batch(shell, ties)
	var lights := floori(length / float(cfg.lamp_spacing_m))
	for i in lights:
		var xf := pose(path, (i + 0.5) * length / lights)
		var at := xf * Vector3(0, height - 0.4, 0)
		_lamp(shell, at)
		Props.obox(shell, at, Vector3(0.32, 0.16, 0.32), "lamp_amber")
	var livery: String = RailStock.config().labels.locomotive.text
	for i in 2:
		var car := Node3D.new()
		train.add_child(car)
		cars.append(car)
		var tub := AnimatableBody3D.new()
		tub.collision_layer = 0
		tub.collision_mask = 0
		tub.sync_to_physics = false
		car.add_child(tub)
		var kit := Shuttle.new()
		kit.carriage(tub)
		stock.append(kit)
		for node: Node3D in tub.get_children():
			node.transform = node.transform.scaled(Vector3(1.67, 1.24, 1.86))
		Props.obox(car, Vector3(0, 0.27, 0), Vector3(3.62, 0.12, 0.29), "iron")
		for side: float in [-1.0, 1.0]:
			Props.obox(car, Vector3(1.58 * side, 0.94, 0), Vector3(0.055, 0.25, 1.67), "nameplate")
			var id := SurfaceText.make(car, livery, Vector3(1.54 * side, 0.94, 0), 32, Color("ffe0ae"), 0.0032)
			id.rotation.y = side * PI * 0.5
		_lamp(car, Vector3(0.0, 2.7, 0), true)
	signal_state(0, &"idle")


func turn_axles(delta: float) -> void:
	_distance += delta
	for kit: Shuttle in stock:
		kit.roll(_distance / 1.24)


static func _segment(g: Node3D, span: float, w: float, h: float) -> void:
	Props.obox(g, Vector3.DOWN * 0.14, Vector3(span + 0.32, 0.28, w), "rock_dark")
	Props.obox(g, Vector3.UP * (h + 0.14), Vector3(span + 0.32, 0.28, w), "rock_dark")
	Props.obox(g, Vector3(0, h - 0.2, 0), Vector3(0.23, 0.34, w), "beam")
	for side: float in [-1.0, 1.0]:
		Props.obox(g, Vector3(0, h / 2, side * (w / 2 + 0.16)), Vector3(span + 0.42, h, 0.32), "m2_bunker_wet")
		Props.obox(g, Vector3(0, h / 2, side * (w / 2 - 0.12)), Vector3(0.29, h, 0.28), "beam")
		Props.obox(g, Vector3(0, h - 0.83, side * (w / 2 - 0.66)), Vector3(0.18, 1.6, 0.19), "beam", Vector3(42 * side, 0, 0))
		Props.obox(g, Vector3(0, 0.084, side * 0.8928), Vector3(span + 0.18, 0.063, 0.115), "steel")
		Props.obox(g, Vector3(0, 1.15, side * (w / 2 - 0.21)), Vector3(0.31, 0.24, 0.2), "lamp_amber")


static func _show_batch(parent: Node3D, batch: MultiMesh) -> void:
	var vis := MultiMeshInstance3D.new()
	vis.multimesh = batch
	vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(vis)


static func _collision(parent: StaticBody3D, xf: Transform3D, size: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.transform = xf
	parent.add_child(collision)


static func _lamp(parent: Node3D, at: Vector3, moving := false) -> void:
	var bulb := OmniLight3D.new()
	bulb.position = at
	bulb.light_color = Color("ffb563") if not moving else Color("a9c8d4")
	bulb.omni_range = 7.4
	bulb.light_energy = 3.0 if not moving else 1.4
	bulb.distance_fade_enabled = true
	bulb.distance_fade_begin = 32.0
	bulb.distance_fade_length = 10.0
	parent.add_child(bulb)
