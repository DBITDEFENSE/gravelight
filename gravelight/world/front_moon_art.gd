extends RefCounted
## T-585: what the Moon line is made of (front_moon_line.gd says what it does): the bents under the launch ramp and
## the lamps on its lip, the lever on Kaltenbrunn's platform, the booster each side of an engine with its jet, and
## the Moon the train flies at. Shapes only: nothing here knows a round or a player. A booster is a painted tube
## with a nose, a bell and fins: no working detail is drawn or named.
const Batch := preload("res://gravelight/world/detail_batch.gd")
const Ride := preload("res://gravelight/world/ride_mesh.gd")
const Track := preload("res://gravelight/world/front_train_art.gd")


static func inside(at: Vector3, boxes: Array) -> bool:
	for r: Array in boxes:
		if at.x >= float(r[0]) and at.x <= float(r[2]) and at.z >= float(r[1]) and at.z <= float(r[3]):
			return true
	return false


## Where the ramp's bents stand: metres along the track, one every `spacing` and one under the lip.
static func stations(length: float, spacing: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var s := spacing
	while s < length - spacing * 0.45:
		out.append(s)
		s += spacing
	out.append(length - 0.6)
	return out


## The bents under the first `length` metres of `track` (the rails: the curve goes on into the sky). A low one is two posts and a brace each, as on the viaduct. A tall one is four
## legs that spread toward the ground, a frame every tier_m and a brace across each face of every tier. None stands
## on `spec.clear`. `foot`: the ground's height at a place (Callable(Vector3) -> float). The lip carries two red
## lamps. Where the deck crosses ground no bent may stand on, a deep girder carries it (_truss). The holder's meta
## `bents`: how many were built.
static func towers(parent: Node3D, track: Curve3D, length: float, spec: Dictionary, foot: Callable) -> Node3D:
	var holder := Node3D.new()
	holder.name = "MoonTowers"
	parent.add_child(holder)
	var b := Batch.new()
	var t: Dictionary = spec.tower
	var built := 0
	var prev := 0.0   # the last support: the gate's masts at the start of the rails, then each bent
	var at_lip := Transform3D.IDENTITY
	for s: float in stations(length, float(t.spacing_m)):
		var pose := Track.pose(track, s)
		at_lip = pose
		var at := pose.origin
		if inside(at, spec.clear):
			continue
		var across := Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized()
		var along := Vector3(pose.basis.x.x, 0, pose.basis.x.z).normalized()
		var top := at - Vector3.UP * 0.5
		var tall := top.y - float(foot.call(at))
		built += 1
		if s - prev > float(t.spacing_m) * 1.5:
			_truss(b, track, prev, s)
		prev = s
		if tall < float(t.plain_below_m):
			for side: float in [-1.0, 1.0]:
				var head := top + across * side
				var base := Vector3(head.x, float(foot.call(head)) - 0.3, head.z)
				b.span(base, head, 0.31, 0.31, "beam")
				b.span(base + Vector3.UP * 0.7, head - 2.0 * across * side, 0.14, 0.14, "iron")
			continue
		var wide := float(t.top_half_m)
		var deep := float(t.long_half_m)
		var grow := tall * float(t.splay)
		var heads: Array[Vector3] = []
		var bases: Array[Vector3] = []
		for corner: Array in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:   # round the tower
			var head := top + across * float(corner[0]) * wide + along * float(corner[1]) * deep
			var out := top + across * float(corner[0]) * (wide + grow) + along * float(corner[1]) * (deep + grow * 0.55)
			heads.append(head)
			bases.append(Vector3(out.x, float(foot.call(out)) - 0.3, out.z))
			b.span(bases[bases.size() - 1], head, 0.34, 0.34, "beam")
		var tiers := maxi(2, ceili(tall / float(t.tier_m)))
		for k in tiers:
			for c in 4:
				var d := (c + 1) % 4
				var a0 := heads[c].lerp(bases[c], float(k) / tiers)
				var b0 := heads[d].lerp(bases[d], float(k) / tiers)
				var a1 := heads[c].lerp(bases[c], float(k + 1) / tiers)
				var b1 := heads[d].lerp(bases[d], float(k + 1) / tiers)
				b.span(a0, b0, 0.2, 0.2, "beam")
				if (k + c) % 2 == 0:
					b.span(a0, b1, 0.13, 0.13, "iron")
				else:
					b.span(b0, a1, 0.13, 0.13, "iron")
	# the lip: a red lamp on a short post each side, so the end of the rails shows in the dark
	var lip_across := Vector3(at_lip.basis.z.x, 0, at_lip.basis.z.z).normalized()
	for side: float in [-1.0, 1.0]:
		var post := at_lip.origin + lip_across * side * 1.45
		b.span(post - Vector3.UP * 0.4, post + Vector3.UP * 1.3, 0.1, 0.1, "iron")
		b.box(post + Vector3.UP * 1.42, Vector3(0.22, 0.22, 0.22), "lamp_red_lit")
	b.emit(holder, float(t.draw_m))
	holder.set_meta(&"bents", built)
	return holder


## A deep girder under a stretch of deck that no bent can stand under: each side a chord hung below the deck, most
## at the middle of the span, a hanger every few metres and a tie across each bay, with a strut from side to side
## at every hanger. Never lower than three metres under the rails: people walk beneath it.
static func _truss(b: Batch, track: Curve3D, from: float, to: float) -> void:
	var bays := maxi(4, roundi((to - from) / 3.2))
	var sag := minf(1.9, (to - from) * 0.07)
	var last: Array = []
	for i in bays + 1:
		var f := float(i) / bays
		var pose := Track.pose(track, lerpf(from, to, f))
		var across := Vector3(pose.basis.z.x, 0, pose.basis.z.z).normalized()
		var row: Array = []
		for side: float in [-1.0, 1.0]:
			var top := pose.origin + across * side * 1.1 - Vector3.UP * 0.7
			var low := top - Vector3.UP * (0.25 + sag * sin(PI * f))
			if i > 0 and i < bays:
				b.span(low, top, 0.12, 0.12, "iron")
			if not last.is_empty():
				var was: Array = last[row.size()]
				b.span(was[1], low, 0.2, 0.16, "iron")
				if f <= 0.5:
					b.span(was[0], low, 0.08, 0.08, "iron")
				else:
					b.span(was[1], top, 0.08, 0.08, "iron")
			row.append([top, low])
		if i > 0 and i < bays:
			b.span(row[0][1], row[1][1], 0.1, 0.1, "iron")
		last = row


## The lever on the platform, in the lever's own frame (-Z faces the reader): a cast frame with its handle, two posts
## and the line's name board over it, the board that says whether the line is shut, and a signal lamp.
## Returns {handle, state (Label3D), lamp (MeshInstance3D)}.
static func lever(holder: Node3D, words: Dictionary) -> Dictionary:
	var visual := Node3D.new()
	visual.name = "Visual"
	holder.add_child(visual)
	var b := Batch.new()
	b.box(Vector3(0, 0.04, 0.1), Vector3(0.8, 0.08, 0.62), "iron")
	b.box(Vector3(0, 0.56, 0.18), Vector3(0.46, 1.04, 0.3), "loco_black")
	for side: float in [-1.0, 1.0]:
		b.box(Vector3(side * 0.86, 1.25, 0.24), Vector3(0.09, 2.5, 0.09), "iron")
		b.box(Vector3(side * 0.19, 0.6, 0.0), Vector3(0.04, 0.96, 0.08), "steel")   # the quadrant's cheeks
	b.box(Vector3(0, 2.2, 0.24), Vector3(1.86, 0.5, 0.06), "nameplate")
	b.box(Vector3(0, 1.74, 0.24), Vector3(1.3, 0.3, 0.05), "black_paint")
	b.emit(visual, 70.0)
	var handle := Node3D.new()
	handle.name = "Handle"
	handle.position = Vector3(0, 0.62, -0.02)
	visual.add_child(handle)
	var grip := Batch.new()
	grip.box(Vector3(0, 0.42, 0), Vector3(0.06, 0.9, 0.06), "steel")
	grip.box(Vector3(0, 0.9, 0), Vector3(0.2, 0.11, 0.1), "red_paint")
	grip.emit(handle, 70.0)
	SurfaceText.make(visual, str(words.sign), Vector3(0, 2.2, 0.2), 54, Color("ffd892"), 0.0042)
	var state := SurfaceText.make(visual, str(words.sign_shut), Vector3(0, 1.74, 0.205), 34, Color("ff9d8a"), 0.0038)
	var lamp := MeshInstance3D.new()
	lamp.name = "Signal"
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.16, 0.16, 0.08)
	lamp.mesh = bulb
	lamp.position = Vector3(0, 1.28, 0.02)
	lamp.material_override = Mats.get_mat("lamp_red_lit")
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(lamp)
	return {"handle": handle, "state": state, "lamp": lamp}


## An engine's two boosters (+X is the engine's front), on a rack over its boiler: each a painted tube with a stepped
## nose, a bell behind it, three fins and its bands. The rack is three frames that stand on the boiler's shoulders.
## There is no room beside an engine at a platform (the stations stand 1.5 m from the middle of the track, up to
## 5.3 m over the rails), so they ride above it, clear of the chimney and the cab's roof, and nothing of them is
## wider than 1.2 m from the middle. The rack is the same from either end, so the whole holder can be turned round
## (the engine at the back carries its boosters the other way). Hidden until the Moon line opens. The holder's
## child `Jets` holds what is seen when they burn (jets()).
static func pods(engine: Node3D, spec: Dictionary, draw_m: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "MoonPods"
	holder.visible = false
	engine.add_child(holder)
	var p: Dictionary = spec.pods
	var at := ClimbLink._v3(p.at)
	var half := float(p.length_m) * 0.5
	var r := float(p.radius_m)
	var k := Ride.new()
	var jets := Node3D.new()
	jets.name = "Jets"
	jets.visible = false
	holder.add_child(jets)
	for side: float in [-1.0, 1.0]:
		var mid := Vector3(at.x, at.y, at.z * side)
		var tail := mid - Vector3(half, 0, 0)
		var nose := mid + Vector3(half, 0, 0)
		k.tube(tail, nose, r, "zinc", 14)
		k.tube(nose, nose + Vector3(0.3, 0, 0), r * 0.84, "red_paint", 14)
		k.tube(nose + Vector3(0.3, 0, 0), nose + Vector3(0.55, 0, 0), r * 0.58, "red_paint", 12)
		k.tube(nose + Vector3(0.55, 0, 0), nose + Vector3(0.74, 0, 0), r * 0.27, "red_paint", 10)
		k.tube(tail - Vector3(0.14, 0, 0), tail, r * 0.72, "iron", 14)
		k.tube(tail - Vector3(0.62, 0, 0), tail - Vector3(0.14, 0, 0), r * 1.1, "soot", 14)
		for band: float in p.frames_x:
			var hoop := Vector3(mid.x + float(band), mid.y, mid.z)
			k.tube(hoop - Vector3(0.05, 0, 0), hoop + Vector3(0.05, 0, 0), r + 0.025, "iron", 14)
		for lean: float in [40.0, -40.0, 180.0]:   # two fins up in a V, one down between the frames
			var turn := Basis(Vector3.RIGHT, deg_to_rad(lean))
			k.box(tail + Vector3(0.42, 0, 0) + turn * Vector3(0, r + 0.15, 0), Vector3(0.74, 0.34, 0.04), "red_paint", turn)
		jets.add_child(_jet(tail - Vector3(0.62, 0, 0), r, side))
	# the rack: a beam under both boosters at each frame, a leg down to the boiler each side, a brace between frames
	var seat := at.y - r - 0.05
	var stand: Array = p.stand
	var frames: Array = p.frames_x
	for i in frames.size():
		var fx := at.x + float(frames[i])
		k.box(Vector3(fx, seat, 0), Vector3(0.12, 0.1, (absf(at.z) + r) * 2.0), "iron")
		for side: float in [-1.0, 1.0]:
			var foot := Vector3(fx, float(stand[1]), side * float(stand[0]))
			k.span(foot, Vector3(fx, seat, side * (absf(at.z) + r * 0.6)), 0.09, 0.09, "iron")
			if i > 0:
				k.span(Vector3(at.x + float(frames[i - 1]), float(stand[1]), side * float(stand[0])), Vector3(fx, seat, side * (absf(at.z) + r * 0.6)), 0.05, 0.05, "iron")
	k.emit(holder, draw_m)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.position = Vector3(at.x - half - 2.4, at.y, 0)
	glow.light_color = Color(1.0, 0.62, 0.28)
	glow.omni_range = float(p.light_range_m)
	glow.light_energy = 0.0
	glow.shadow_enabled = false
	jets.add_child(glow)
	# a flare over both bells, turned to whoever looks: from far off it is all that is seen of the train (jets())
	var flare := MeshInstance3D.new()
	flare.name = "Flare"
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	flare.mesh = card
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.93, 0.78, 1.0))
	fade.set_color(1, Color(1.0, 0.55, 0.16, 0.0))
	fade.add_point(0.22, Color(1.0, 0.8, 0.5, 0.55))
	var round_tex := GradientTexture2D.new()
	round_tex.gradient = fade
	round_tex.fill = GradientTexture2D.FILL_RADIAL
	round_tex.fill_from = Vector2(0.5, 0.5)
	round_tex.fill_to = Vector2(1.0, 0.5)
	round_tex.width = 64
	round_tex.height = 64
	var shine := StandardMaterial3D.new()
	shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shine.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shine.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	shine.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	shine.billboard_keep_scale = true
	shine.albedo_texture = round_tex
	shine.disable_fog = true
	shine.disable_receive_shadows = true
	flare.material_override = shine
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare.position = Vector3(at.x - half - 0.9, at.y, 0)
	jets.add_child(flare)
	return holder


## One booster's jet behind its bell at `at`: a bright core in a wider, redder sheath, a metre long until jets()
## stretches it.
static func _jet(at: Vector3, r: float, side: float) -> Node3D:
	var jet := Node3D.new()
	jet.name = "Jet%s" % ("L" if side < 0.0 else "R")
	jet.position = at
	for part: Array in [["Core", r * 0.8, Color(1.0, 0.8, 0.46, 0.92)], ["Sheath", r * 1.35, Color(1.0, 0.42, 0.13, 0.42)]]:
		var cone := MeshInstance3D.new()
		cone.name = str(part[0])
		var shape := CylinderMesh.new()
		shape.top_radius = float(part[1])
		shape.bottom_radius = 0.04
		shape.height = 1.0
		shape.radial_segments = 12
		shape.rings = 1
		cone.mesh = shape
		var fire := StandardMaterial3D.new()
		fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fire.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fire.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		fire.albedo_color = part[2]
		fire.disable_receive_shadows = true
		fire.disable_fog = true
		cone.material_override = fire
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.rotation.z = -PI * 0.5   # the wide end at the bell, the point trailing behind (-X)
		cone.position = Vector3(-0.5, 0, 0)
		jet.add_child(cone)
	return jet


## The boosters of `holder` burning at `k` (0 dark .. 1 full): how long the jets are and how bright their light.
## `eye`: where they are watched from: the flare grows with the distance (pods.flare_m: its size up close, metres
## of it per metre away, its most), so the train is still a light in the sky when it is too small to see.
static func jets(holder: Node3D, k: float, spec: Dictionary, eye: Vector3 = Vector3.INF) -> void:
	var all := holder.get_node("Jets") as Node3D
	all.visible = k > 0.001
	var p: Dictionary = spec.pods
	for jet: Node in all.get_children():
		if jet is OmniLight3D:
			(jet as OmniLight3D).light_energy = float(p.light_energy) * k
		elif jet is GPUParticles3D:
			(jet as GPUParticles3D).emitting = k > 0.5
		elif jet.name == &"Flare":
			var size: Array = p.flare_m
			var away := (jet as Node3D).global_position.distance_to(eye) if eye.is_finite() else 0.0
			(jet as Node3D).scale = Vector3.ONE * maxf(k, 0.001) * clampf(away * float(size[1]), float(size[0]), float(size[2]))
		else:
			(jet as Node3D).scale = Vector3(lerpf(0.8, float(p.jet_m), k), lerpf(0.6, 1.0, k), lerpf(0.6, 1.0, k))


## The smoke a burning engine leaves hanging in the air behind it, under the holder's `Jets` (nothing where
## nothing is drawn).
static func trail(holder: Node3D, spec: Dictionary) -> GPUParticles3D:
	if DisplayServer.get_name() == "headless":
		return null
	var p: Dictionary = spec.pods
	var smoke := GPUParticles3D.new()
	smoke.name = "Trail"
	smoke.amount = 180
	smoke.lifetime = 9.0
	smoke.local_coords = false
	smoke.visibility_aabb = AABB(Vector3(-900, -200, -900), Vector3(1800, 1400, 1800))
	var how := ParticleProcessMaterial.new()
	how.direction = Vector3(-1, 0, 0)
	how.spread = 16.0
	how.initial_velocity_min = 3.0
	how.initial_velocity_max = 9.0
	how.gravity = Vector3(0.3, 0.5, 0.0)
	how.damping_min = 1.0
	how.damping_max = 2.5
	how.scale_min = 0.9
	how.scale_max = 1.7
	how.scale_curve = Props._curve_tex([[0.0, 0.35], [1.0, 1.0]])
	how.color_ramp = Props._ramp_tex([[0.0, Color(1.0, 0.72, 0.36, 0.9)], [0.06, Color(0.86, 0.84, 0.82, 0.7)], [1.0, Color(0.72, 0.72, 0.75, 0.0)]])
	smoke.process_material = how
	var puff := QuadMesh.new()
	puff.size = Vector2(4.2, 4.2)
	puff.material = Props._particle_mat(Color(0, 0, 0), Color(0, 0, 0), 0.0, false)
	smoke.draw_pass_1 = puff
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.position = Vector3(float(p.at[0]) - float(p.length_m) * 0.5 - 1.6, float(p.at[1]), 0)
	smoke.emitting = false
	(holder.get_node("Jets") as Node3D).add_child(smoke)
	return smoke


## The Moon the train flies at: a pale, pitted ball that neither the night nor the haze dims, `radius` across its
## half, at `at`, its face turned to `toward` (the ball's poles, where its picture pinches, are kept at its rim).
## Drawn for the launch only.
static func disc(parent: Node3D, at: Vector3, radius: float, color: Color, toward: Vector3) -> MeshInstance3D:
	var moon := MeshInstance3D.new()
	moon.name = "LaunchMoon"
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 48
	ball.rings = 24
	moon.mesh = ball
	var face := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	noise.fractal_octaves = 4
	var seas := NoiseTexture2D.new()
	seas.noise = noise
	seas.width = 256
	seas.height = 128
	seas.seamless = true
	face.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	face.albedo_color = color
	face.albedo_texture = seas
	face.disable_fog = true
	moon.material_override = face
	moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(moon)
	moon.look_at_from_position(at, toward, Vector3.UP)
	return moon


## The gate at the end of Kaltenbrunn's track, where the buffer stop stood: a mast each side of the trestle, from
## the ground to well over an engine, a beam across their heads, and the red and white stop beam between them. The
## stop beam is what is returned: it hangs at the couplings' height while the line is shut and is hoisted when it
## opens. `pose`: the rail at the gate, +X the way the rails run on. `foot`: the ground's height at a place.
static func gate(parent: Node3D, pose: Transform3D, spec: Dictionary, foot: Callable) -> Node3D:
	var g: Dictionary = spec.gate
	var holder := Node3D.new()
	holder.name = "MoonGate"
	parent.add_child(holder)
	holder.global_transform = pose
	var half := float(g.half_m)
	var tall := float(g.tall_m)
	var b := Batch.new()
	for side: float in [-1.0, 1.0]:
		var low := float(foot.call(pose * Vector3(0, 0, side * half))) - pose.origin.y - 0.3
		b.box(Vector3(0, (tall + low) * 0.5, side * half), Vector3(0.3, tall - low, 0.3), "iron")
		b.span(Vector3(0, tall - 0.6, side * half), Vector3(0, tall, side * (half - 0.6)), 0.12, 0.12, "iron")
		b.span(Vector3(0, -0.5, side * 1.2), Vector3(0, -0.5, side * half), 0.2, 0.2, "beam")
	b.box(Vector3(0, tall, 0), Vector3(0.32, 0.32, half * 2.0 + 0.5), "iron")
	b.emit(holder, float(spec.tower.draw_m))
	var beam := Node3D.new()
	beam.name = "StopBeam"
	holder.add_child(beam)
	var s := Batch.new()
	var pieces := 8
	var piece := (half * 2.0 - 0.36) / pieces
	for i in pieces:
		s.box(Vector3(0, 0.78, (i + 0.5 - pieces * 0.5) * piece), Vector3(0.22, 0.3, piece), "red_paint" if i % 2 == 0 else "enamel_white")
	s.box(Vector3(-0.13, 0.78, 0), Vector3(0.04, 0.17, 0.17), "lamp_red_lit")
	s.emit(beam, float(spec.tower.draw_m))
	return beam
