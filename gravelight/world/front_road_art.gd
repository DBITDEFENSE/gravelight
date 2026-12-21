extends RefCounted
## Static crossing detail. Keep the deck exactly where the road hull ends.

static func deck(shell: Node3D, p: PackedVector3Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(p[i].x, p[i].z))
		st.add_vertex(p[i])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Mats.get_mat("snow_trodden")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.add_child(mi)
	# Dark parallel ruts make the through route legible in blowing snow.
	var a := (p[0]+p[1])*0.5
	var b := (p[2]+p[3])*0.5
	for side: float in [-1.0, 1.0]:
		var start := a + (p[1]-p[0]).normalized() * side
		var finish := b + (p[2]-p[3]).normalized() * side
		var delta := finish - start
		Props.obox(shell, (start+finish)*0.5, Vector3(0.26,0.012,delta.length()), "dirt",
				Vector3(0,rad_to_deg(atan2(delta.x,delta.z)),0))


static func fence(shell: Node3D, a: Vector3, b: Vector3, bridge: bool) -> void:
	var key := "iron" if bridge else "beam"
	var count := ceili(a.distance_to(b) / 2.8)
	for i in count:
		var foot := a.lerp(b, float(i)/count)
		var end := a.lerp(b, float(i+1)/count)
		Props.obox(shell, foot+Vector3.UP*0.65, Vector3(0.16,1.3,0.16), key)
		if bridge:
			Props.strut(shell, foot+Vector3.UP*0.12, end+Vector3.UP*1.14, 0.075, key)
			Props.strut(shell, foot+Vector3.UP*1.14, end+Vector3.UP*0.12, 0.075, key)
		elif i % 2 == 0:
			Props.snow_drift(shell, foot, Vector3(1.2,0.45,1.1))
	for h in [0.46, 1.13]:
		Props.strut(shell, a+Vector3.UP*h, b+Vector3.UP*h, 0.13, key)
	Props.strut(shell, a+Vector3.UP*1.21, b+Vector3.UP*1.21, 0.085, "snow")


static func track(line: Node3D, cfg: Dictionary) -> void:
	var points := PackedVector3Array()
	for i in cfg.rows.size():
		var offset: Variant = cfg.rows[i][2]
		if offset != null:
			points.append(line.centres[i] + line.axes[i] * float(offset))
	for a: Array in cfg.rail_lead:
		points.append(Vector3(a[0],cfg.deck_y,a[2]))
	for i in points.size()-1:
		var a := points[i]
		var b := points[i+1]
		var gap := a.distance_to(b)
		var span := Props.group(line, "Track%d" % i, a, rad_to_deg(atan2(b.x-a.x,b.z-a.z)))
		var n := ceili(gap / 0.75)
		for k in n:
			Props.obox(span, Vector3(0,0.012,(k+0.5)*gap/n), Vector3(2.4,0.04,0.2), "beam")
		for side: float in [-1.0, 1.0]:
			Props.obox(span, Vector3(side*0.72,0.045,gap*0.5), Vector3(0.10,0.06,gap+0.03), "iron")
		Props.bake(span)
	var at := int(cfg.crossing_row)
	for side: int in [-1, 1]:
		var marker := Props.group(line, "Crossbuck%d" % side, line.point(at,side*1.06), 64 if side>0 else -116)
		Props.obox(marker, Vector3(0,1.9,0), Vector3(0.14,3.8,0.15), "beam")
		for slope in [-35,35]:
			Props.obox(marker, Vector3(0,3.2,0), Vector3(2.4,0.23,0.12), "paint_cream", Vector3(0,0,slope))
			for tip in [-1,1]:
				Props.obox(marker, Vector3(0.8*tip,3.2+sin(deg_to_rad(slope))*tip,0), Vector3(0.44,0.24,0.14), "red_paint", Vector3(0,0,slope))
		Props.cyl(marker, Vector3(0,2.25,0),0.25,0.25,"iron",Vector3(90,0,0))
		Props.ball(marker, Vector3(0,2.25,0),Vector3(0.32,0.32,0.36),"lantern_glass")
		Props.bake(marker)


static func cover(shell: Node3D, spec: Dictionary) -> Vector3:
	match spec.type:
		"hut":
			# A glazed signal cabin. The chalk hangs on the long wall facing traffic.
			Props.obox(shell, Vector3(0,1.54,0), Vector3(2.45,3.08,5.1), "planks")
			Props.gable_roof(shell, Vector3(-1.39,3,-2.75),Vector3(1.39,3.08,2.75),0.87,false)
			for x: int in [-1,1]:
				for z: int in [-1,1]:
					Props.obox(shell, Vector3(1.18*x,1.52,2.49*z), Vector3(0.16,3.04,0.16), "beam")
				for j in 6:
					Props.obox(shell, Vector3(1.23*x,2.49,0.73*(j-2.5)), Vector3(0.04,0.6,0.65), "glass_amber")   # (T-566: a lit pane; a lantern flame's glow over 4 m of glass burned out white)
				Props.obox(shell, Vector3(1.24*x,2.09,0), Vector3(0.16,0.09,4.7), "beam")
			Props.cyl(shell, Vector3(0.72,3.95,1.65),0.16,1.35,"rust")
			Props.cyl(shell, Vector3(0.72,4.63,1.65),0.21,0.12,"iron")
			for side in [-1,1]:
				_placard(shell, "WEICHE %02d" % int(spec.row), Vector3(0,1.92,2.57*side), 0 if side>0 else PI)
			return Vector3(2.49,3.68,5.14)
		"coal":
			Props.obox(shell,Vector3(0,0.62,0),Vector3(2.25,0.3,6.2),"iron")
			Props.obox(shell,Vector3(0,1.37,0),Vector3(2.28,1.24,5.74),"rust")
			for side in [-1,1]:
				for z: float in [-2.18,-1.43,1.43,2.18]:
					Props.cyl(shell,Vector3(0.87*side,0.42,z),0.39,0.38,"iron",Vector3(0,0,90))
				for j in 6:
					Props.obox(shell,Vector3(1.15*side,1.32,1.12*(j-2.5)),Vector3(0.085,1.47,0.1),"iron")
				Props.obox(shell,Vector3(1.14*side,2,0),Vector3(0.12,0.1,5.92),"iron")
				_placard(shell, "K 307", Vector3(0,1.35,2.9*side), 0 if side>0 else PI)
			for j in 7:
				Props.ball(shell, Vector3(0,1.98,0.75*(j-3)), Vector3(2.1,0.45+0.19*sin(j),1.36), "coal")
			return Vector3(2.37,2.18,6.05)
		"crates":
			for i in 4:
				Props.crate(shell, Vector3(0,0,1.33*(i-1.5)), 1.3, 0, "MUN.")
			return Vector3(1.35,1.3,5.34)
		_:
			Props.sandbags(shell, Vector3(0,0,-2.6), Vector3(0,0,2.6), 4)
			return Vector3(0.6,0.9,5.35)


static func _placard(host: Node3D, text: String, at: Vector3, yaw: float) -> void:
	var sign := Label3D.new()
	sign.text = text
	sign.position = at
	sign.rotation.y = yaw
	sign.pixel_size = 0.005
	sign.font = MenuKit.font("stamp")
	sign.font_size = 42
	sign.modulate = Color(0.97,0.86,0.62)
	sign.visibility_range_end = 40
	host.add_child(sign)
