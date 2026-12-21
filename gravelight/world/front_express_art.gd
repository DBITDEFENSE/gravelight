extends RefCounted
## The same rolling stock as the Kaltenbrunn shed. Batch the fixed trestle,
## sleepers and open-sided dispatch coaches by material.
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Track := preload("res://gravelight/world/front_train_art.gd")

static func bridge(parent: Node3D, path: Curve3D, cfg: Dictionary) -> void:
	var deck := StaticBody3D.new()
	deck.name = "Viaduct"
	parent.add_child(deck)
	var b := Batch.new()
	var length := path.get_baked_length()
	var n := ceili(length / float(cfg.span_m))
	var width := float(cfg.track_span_m)
	for i in n:
		var a := path.sample_baked(length * i / n)
		var c := path.sample_baked(length * (i+1) / n)
		var middle := Track.pose(path, length*(i+0.5)/n)
		var z := middle.basis.z
		b.span(a-Vector3.UP*0.31, c-Vector3.UP*0.31, 0.38, width, "beam")
		for sign_z: float in [-1.0,1.0]:
			var rail := z * sign_z * float(cfg.rail_gauge_m) * 0.5
			b.span(a+rail, c+rail, 0.14, 0.095, "steel")
			var girder := z*sign_z*width*0.5 - Vector3.UP*0.51
			b.span(a+girder,c+girder,0.76,0.16,"iron")
			b.span(a+girder-Vector3.UP*0.35,c+girder-Vector3.UP*0.35,0.1,0.28,"steel")
		Track._collision(deck,middle.translated(Vector3.DOWN*0.49),Vector3(a.distance_to(c)+0.1,0.9,width))
	var sleepers := ceili(length / float(cfg.sleeper_spacing_m))
	for i in sleepers:
		var pose := Track.pose(path, length*i/sleepers)
		b.box(pose.origin-Vector3.UP*0.09,Vector3(0.24,0.15,width), "beam",pose.basis)
	var piers := ceili(length / float(cfg.pier_spacing_m))
	for i in piers+1:
		var pose := Track.pose(path, length*i/piers)
		var at := pose.origin
		var clear := false
		for span: Array in cfg.clear_spans_x:
			if at.x >= span[0] and at.x <= span[1]:
				clear = true
		if clear:
			continue
		for side: float in [-1.0,1.0]:
			var top := at + pose.basis.z * side - Vector3.UP*0.5
			var base := Vector3(top.x,-0.4,top.z)
			b.span(base,top,0.31,0.31,"beam")
			b.span(base+Vector3.UP*0.4,top-2.0*pose.basis.z*side,0.14,0.14,"iron")
		Track._collision(deck,Transform3D(pose.basis,Vector3(at.x,at.y*0.5-0.5,at.z)),Vector3(0.32,at.y,2.32))
	b.emit(deck,float(cfg.bridge_draw_m))


static func locomotive(parent: Node3D) -> Node3D:
	var engine := Node3D.new()
	engine.name = "ExpressEngine"
	parent.add_child(engine)
	var loco := RailStock.new()
	loco.kind = "locomotive"
	loco.rotation.y = -PI*0.5
	engine.add_child(loco)
	return engine


static func coach(parent: Node3D, i: int, cfg: Dictionary) -> Node3D:
	var car := Node3D.new()
	car.name = "Coach%d" % (i+1)
	parent.add_child(car)
	var b := Batch.new()
	var top := float(cfg.deck_m)
	b.box(Vector3(0,top-0.15,0),Vector3(5.98,0.3,2.91),"beam")
	b.box(Vector3(0,top-0.38,0),Vector3(6.02,0.24,2.62),"iron")
	b.box(Vector3(0,top+2.68,0),Vector3(5.97,0.18,3.21),"loco_black")
	for side: float in [-1.0,1.0]:
		b.box(Vector3(0,top+0.49,side*1.41),Vector3(5.86,0.98,0.12),"red_paint")
		b.box(Vector3(0,top+0.98,side*1.41),Vector3(5.86,0.08,0.16),"steel")
		b.box(Vector3(0,top+2.46,side*1.41),Vector3(5.92,0.30,0.14),"red_paint")
		for x in [-2.86,-1.25,1.25,2.86]:
			b.box(Vector3(x,top+1.28,side*1.41),Vector3(0.11,2.6,0.13),"beam")
		for x in [-2.1,2.1]:
			b.pole(Vector3(x,0.45,side*0.66),Vector3(x,0.45,side*0.88),0.84,"loco_black")
			b.pole(Vector3(x,0.45,side*0.88),Vector3(x,0.45,side*0.93),0.51,"iron")
		var signboard := SurfaceText.make(car,"KALTENBRUNN    /    0%d" % (i+1),Vector3(0,top+0.5,side*1.48),55,Color("ffe1ae"),0.006)
		signboard.rotation.y = PI if side < 0 else 0.0
		b.box(Vector3(side*2.87,top+0.38,0),Vector3(0.11,0.76,2.81),"beam")
	b.emit(car,float(cfg.bridge_draw_m))
	# T-566: two storm lanterns under the roof that light the coach (a glowing strip that lit nothing hung here)
	for x: float in cfg.lantern.x:
		preload("res://gravelight/world/front_coast_line_art.gd").lantern(car, Vector3(x, top+2.37, 0), 0.8, cfg.lantern, float(cfg.bridge_draw_m))
	return car
