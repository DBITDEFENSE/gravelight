extends RefCounted
## T-565: mounts Totenhafen as the joined map's third district, the way front_valley.gd mounts Kaltenbrunn: the
## authored scene keeps its hierarchy and its local NodePaths, loses its own match script, sky and spawns, and only
## the Inn owns the match. Called during the Inn's _enter_tree, before the district can touch GameState.
## Standalone Totenhafen never loads this file. Numbers: data/gravelight/front_harbour.json.

const World := preload("res://gravelight/world/front_world.gd")
const CFG_PATH := "res://data/gravelight/front_harbour.json"
const QUEST_PREFIX := "map02_"


static func cfg() -> Dictionary:
	return GLData.load_json(CFG_PATH)


static func mount(root: Node3D, links: Dictionary, row: Dictionary) -> Node3D:
	var packed := load(str(row.scene)) as PackedScene
	if packed == null:
		return null
	var c := cfg()
	var harbour := packed.instantiate() as Node3D
	var id: StringName = harbour.get("map_id")
	var old_bits: Dictionary = harbour.get("nav_zone_bits").duplicate()
	var adj: Dictionary = harbour.get("zone_adjacency").duplicate(true)
	var files: PackedStringArray = root.get("quest_files")
	files = files.duplicate()
	files.append_array(harbour.get("quest_files"))
	root.set("quest_files", files)
	harbour.set_script(null)
	harbour.name = str(row.node)
	harbour.position = row.origin
	harbour.set_meta(World.META, str(row.id))
	harbour.set_meta(&"front_place", str(id))
	preload("res://gravelight/world/front_air.gd").read(harbour, str(id), str(row.id))   # T-566: before its WorldEnvironment goes
	for path: String in c.strip:
		var gone := harbour.get_node_or_null(path)
		if gone != null:
			gone.free()
	_backdrop(harbour, float(c.backdrop_min_y))
	_navigation(root, harbour, old_bits, adj, c)
	_travel(harbour, id, root.get("nav_zone_bits"))
	_objects(root, harbour)
	_share_power(root, harbour, str(c.power_switch))
	_view(harbour)
	_water(harbour, c)
	_lights(harbour, c.lights)
	_shore(harbour, c)
	root.add_child(harbour)
	return harbour


## The separate map stands between two 46 m cliff blocks with a church and house fronts on top. The joined landscape
## is the shore here, so every static batch and kept dressing node that reaches that height goes.
static func _backdrop(harbour: Node3D, min_y: float) -> void:
	var holder := harbour.get_node_or_null("StaticBatches")
	if holder != null:
		for group: Node in holder.get_children():
			for child: Node in group.get_children():
				var mi := child as MeshInstance3D
				if mi != null and mi.mesh != null and (mi.transform * mi.get_aabb()).end.y >= min_y:
					mi.free()
	for branch: String in ["Dressing", "Decals"]:
		var dress := harbour.get_node_or_null(branch)
		if dress == null:
			continue
		for child: Node in dress.get_children():
			if child is Node3D and (child as Node3D).position.y >= min_y:
				child.free()
	for child: Node in harbour.get_children():
		# (the storm's far flash north of the breakwater stays: Lightning_North is the harbour's own sky)
		if child is Light3D and (child as Light3D).position.y > min_y:
			child.free()


## Moves the seven zones onto the joined map's free navigation layers: every region and every door link, so a shut
## door stays shut. A zone with climb links brings its climb layer along; a plain zone has none.
static func _navigation(root: Node3D, harbour: Node3D, old_bits: Dictionary, adj: Dictionary, c: Dictionary) -> void:
	var new_bits: Dictionary = {}
	for zone: Variant in c.nav_bits:
		new_bits[StringName(zone)] = int(c.nav_bits[zone])
	var plain: Array[int] = []
	for zone: Variant in c.plain:
		plain.append(int(new_bits[StringName(zone)]))
	var walk := {}    # old walk layer bit -> new layer mask
	var climb := {}   # old climb layer bit -> new layer mask (0 for a plain zone: it has no ladder)
	for zone: Variant in old_bits:
		var was := int(old_bits[zone])
		var now := int(new_bits[StringName(zone)])
		walk[1 << (was - 1)] = 1 << (now - 1)
		climb[ClimbLink.climb_bit(was)] = 0 if plain.has(now) else ClimbLink.climb_bit(now)
	for node: Node in harbour.get_node("Navigation").get_children():
		if node is NavigationRegion3D:
			(node as NavigationRegion3D).navigation_layers = move_layers(int((node as NavigationRegion3D).navigation_layers), walk, climb)
		elif node is NavigationLink3D:
			(node as NavigationLink3D).navigation_layers = move_layers(int((node as NavigationLink3D).navigation_layers), walk, climb)
	var bits: Dictionary = (root.get("nav_zone_bits") as Dictionary).duplicate()
	for zone: StringName in new_bits:
		bits[zone] = new_bits[zone]
	root.set("nav_zone_bits", bits)
	var all_plain: Array = (root.get("nav_plain_bits") as Array).duplicate()
	var extra := 0
	for bit: int in plain:
		all_plain.append(bit)
	for zone: StringName in new_bits:
		if int(new_bits[zone]) > ClimbLink.CLIMB_OFFSET:
			extra |= 1 << (int(new_bits[zone]) - 1)
	root.set("nav_plain_bits", all_plain)
	ClimbLink.walk_extra |= extra   # the bots' walk mask learns the walk layers that sit above the first sixteen

	var joined: Dictionary = (root.get("zone_adjacency") as Dictionary).duplicate(true)
	for zone: Variant in adj:
		joined[zone] = adj[zone]
	for zone: Variant in c.adjacency:
		var list: Array = joined.get(StringName(zone), [])
		for other: Variant in c.adjacency[zone]:
			if not list.has(StringName(other)):
				list.append(StringName(other))
		joined[StringName(zone)] = list
	root.set("zone_adjacency", joined)


## One layer mask moved: each walk bit to its new place, each climb bit to its zone's new climb layer.
static func move_layers(layers: int, walk: Dictionary, climb: Dictionary) -> int:
	var out := 0
	for bit: int in walk:
		if layers & bit:
			out |= int(walk[bit])
	for bit: int in climb:
		if layers & bit:
			assert(int(climb[bit]) != 0, "a plain harbour zone has a climb link: give it a full layer pair")
			out |= int(climb[bit])
	return out


## Node origins and NavigationLink endpoints inherit the district's transform. Rider destinations and the line a
## climber hugs are world data.
static func _travel(harbour: Node3D, id: StringName, bits: Dictionary) -> void:
	var at := harbour.position
	var flat := Vector2(at.x, at.z)
	for link: NavigationLink3D in ClimbLink.spawn_all(harbour, id, bits):
		if link.has_meta(ClimbLink.LINE):
			var line: Vector2 = link.get_meta(ClimbLink.LINE)
			link.set_meta(ClimbLink.LINE, line + flat)
	for ladder: LadderClimb in LadderClimb.spawn_all(harbour, id):
		ladder.to_pos += at
		if ladder.line.is_finite():
			ladder.line += flat
		if is_finite(ladder.rung0):
			ladder.rung0 += at.y
	for zip: ZipLine in ZipLine.spawn_all(harbour, id):
		zip.end_pos += at
		zip.to_pos += at
	WallBuy.spawn_all(harbour, id)   # (T-628)


## The crate's spots follow the other districts', the zones join the drop recovery, and the tonic machines keep the
## scene's own deal (the Inn's deal is keyed by the Inn's spots).
static func _objects(root: Node3D, harbour: Node3D) -> void:
	var first := 0
	for crate: Node in _crates(root):
		first = maxi(first, (crate as MysteryCrate).spot_index + 1)
	var extra: Array[Rect2] = root.get("drop_extra").duplicate()
	var spots: Array[PerkSpot] = []
	var machines: Array[PerkMachine] = []
	for node: Node in harbour.get_node("Gameplay").get_children():
		if node is MysteryCrate:
			var crate := node as MysteryCrate
			crate.spot_index += first
			for i: int in crate.drummer_route.size():
				crate.drummer_route[i] += harbour.position
		elif node is ZoneVolume:
			var volume := node as ZoneVolume
			var corner := harbour.position + volume.position - volume.size * 0.5
			extra.append(Rect2(corner.x, corner.z, volume.size.x, volume.size.z))
		elif node is PerkSpot:
			node.add_to_group(&"front_valley_perks")
			spots.append(node)
		elif node is PerkMachine:
			node.add_to_group(&"front_valley_perks")
			machines.append(node)
		elif node is Crucible:
			(node as Crucible).requiem = false
	root.set("drop_extra", extra)
	for spot: PerkSpot in spots:
		var taken: PerkMachine = null
		for machine: PerkMachine in machines:
			if spot.position.distance_squared_to(machine.position) < 0.5 * 0.5:
				taken = machine
				break
		spot.set_machine(taken)


## Every crate already in the world: the Inn's and each mounted district's (a district is a direct child of the root).
static func _crates(root: Node3D) -> Array[Node]:
	var out: Array[Node] = []
	var holders: Array[Node] = [root.get_node_or_null("Gameplay")]
	for child: Node in root.get_children():
		if child.has_meta(World.META):
			holders.append(child.get_node_or_null("Gameplay"))
	for holder: Node in holders:
		if holder == null:
			continue
		for node: Node in holder.get_children():
			if node is MysteryCrate:
				out.append(node)
	return out


## One power flag for the whole match: whichever lever is thrown first runs every other circuit after its own.
static func _share_power(root: Node3D, harbour: Node3D, path: String) -> void:
	var pumps := harbour.get_node_or_null(path) as PowerSwitch
	if pumps == null:
		return
	var others: Array[PowerSwitch] = []
	var cellar := root.get_node_or_null("Gameplay/Kellerschalter") as PowerSwitch
	if cellar != null:
		others.append(cellar)
	for child: Node in root.get_children():
		if child.has_meta(World.META) and child != harbour:
			for node: Node in child.get_node("Gameplay").get_children():
				if node is PowerSwitch:
					others.append(node)
	var own := pumps.zone_order.duplicate()
	var mine := pumps.zone_order.duplicate()
	for other: PowerSwitch in others:
		var theirs := other.zone_order.duplicate()
		for zone: String in theirs:
			if not mine.has(zone):
				mine.append(zone)
		for zone: String in own:
			if not theirs.has(zone):
				theirs.append(zone)
		other.zone_order = theirs
	pumps.zone_order = mine


## The view cells' boxes are tested against the camera's world position.
static func _view(harbour: Node3D) -> void:
	var view := harbour.get_node_or_null("ViewCells") as ViewCells
	if view == null:
		return
	var moved: Array = []
	for cell: Variant in view.cells:
		var copy: Dictionary = (cell as Dictionary).duplicate(true)
		var box: AABB = copy.get("aabb", AABB())
		copy["aabb"] = AABB(box.position + harbour.position, box.size)
		moved.append(copy)
	view.cells = moved


## The pens' water plane ends with the dock basin (the separate map runs it to a painted horizon).
static func _water(harbour: Node3D, c: Dictionary) -> void:
	var tide := harbour.get_node_or_null("TideWater") as MeshInstance3D
	if tide == null or not tide.mesh is PlaneMesh:
		return
	var plane := tide.mesh.duplicate() as PlaneMesh
	plane.size = Vector2(plane.size.x, float(c.tide_water_z[1]))
	tide.mesh = plane
	tide.position.z = float(c.tide_water_z[0])


## The harbour's lamps are 200 m and more from the other two places: past that they cost nothing.
static func _lights(harbour: Node3D, c: Dictionary) -> void:
	for node: Node in harbour.find_children("*", "Light3D", true, false):
		var range_m := 0.0
		if node is OmniLight3D:
			range_m = (node as OmniLight3D).omni_range
		elif node is SpotLight3D:
			range_m = (node as SpotLight3D).spot_range
		else:
			continue
		if range_m > float(c.max_range_m):
			continue
		var lamp := node as Light3D
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = c.begin_m
		lamp.distance_fade_length = c.length_m
		lamp.distance_fade_shadow = c.shadow_m


## What the separate map's cliffs and painted horizon stood in for: level ground between the terrain's opening and
## the buildings, one flat sea out to the horizon inside the cove, and the dock basin's sea gate. Drawn only.
static func _shore(harbour: Node3D, c: Dictionary) -> void:
	var shore := Node3D.new()
	shore.name = "Shore"
	harbour.add_child(shore)
	var cove: Dictionary = GLData.load_json("res://data/gravelight/front_landscape.json").harbour
	# the sea: a trapezoid from just under the shingle to the horizon
	var sea: Dictionary = c.sea
	var near_z := float(cove.shore_z) + float(sea.overlap_m)
	var far_z := float(cove.shore_z) - float(sea.north_m)
	var near_half := float(cove.sea.half_width_m) + float(sea.grow_m)
	var far_half := near_half + float(sea.north_m) * float(cove.sea.spread)
	var cx := float(cove.sea.centre_x)
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(str(sea.color))
	water.roughness = sea.roughness
	water.metallic = 0.3
	_quad(shore, "FarSea", [Vector3(cx - near_half, sea.y, near_z), Vector3(cx + near_half, sea.y, near_z),
		Vector3(cx + far_half, sea.y, far_z), Vector3(cx - far_half, sea.y, far_z)], water)
	var ground: Material = Mats.get_mat(str(c.apron.material))
	var i := 0
	for r: Array in c.apron.rects:
		_quad(shore, "Apron%d" % i, [Vector3(r[0], c.apron.y, r[3]), Vector3(r[2], c.apron.y, r[3]),
			Vector3(r[2], c.apron.y, r[1]), Vector3(r[0], c.apron.y, r[1])], ground)
		i += 1
	var gate: Dictionary = c.sea_gate
	var at := Vector3(gate.pos[0], gate.pos[1], gate.pos[2])
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(str(gate.color))
	steel.roughness = 0.7
	steel.metallic = 0.5
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(str(gate.frame))
	stone.roughness = 0.95
	var w := float(gate.width)
	var h := float(gate.height)
	_block(shore, "SeaGate", at, Vector3(0.5, h, w), steel)
	for k: int in 5:   # the leaf's ribs
		_block(shore, "SeaGateRib%d" % k, at + Vector3(-0.3, 0.0, lerpf(-w * 0.5 + 0.6, w * 0.5 - 0.6, k / 4.0)), Vector3(0.22, h, 0.28), steel)
	for side: float in [-1.0, 1.0]:
		_block(shore, "SeaGatePier%s" % ("N" if side < 0.0 else "S"), at + Vector3(0.3, 0.6, side * (w * 0.5 + 1.1)), Vector3(2.6, h + 1.2, 2.2), stone)
	_block(shore, "SeaGateWalk", at + Vector3(0.3, h * 0.5 + 0.35, 0.0), Vector3(1.6, 0.3, w + 4.4), stone)
	if c.has("bunker"):
		_bunker(harbour, c.bunker)


static func _quad(host: Node3D, label: String, p: Array, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_face(st, p, Vector3.UP)
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)


## A convex polygon as a fan, seen from `outward`. A front face winds clockwise from outside: (b - a) x (c - a)
## points into the solid, so a corner order that points it outward is swapped.
static func _face(st: SurfaceTool, pts: Array, outward: Vector3) -> void:
	for i: int in range(1, pts.size() - 1):
		var a: Vector3 = pts[0]
		var b: Vector3 = pts[i]
		var c: Vector3 = pts[i + 1]
		var n := (b - a).cross(c - a)
		if n.dot(outward) > 0.0:
			var swap := b
			b = c
			c = swap
			n = -n
		var normal := (-n).normalized()
		for v: Vector3 in [a, b, c]:
			st.set_normal(normal)
			st.set_uv(Vector2(v.x + v.y, v.z))
			st.add_vertex(v)


static func _box_faces(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	_face(st, [Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, lo.y, hi.z)], Vector3.LEFT)
	_face(st, [Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, lo.y, hi.z)], Vector3.RIGHT)
	_face(st, [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)], Vector3.DOWN)
	_face(st, [Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)], Vector3.UP)
	_face(st, [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z)], Vector3.FORWARD)
	_face(st, [Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)], Vector3.BACK)


## One drawn mesh for many boxes of one material ([lo, hi] corners, the harbour's frame).
static func _boxes(host: Node, label: String, boxes: Array, mat: Material, shadows: bool) -> void:
	if boxes.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b: Array in boxes:
		_box_faces(st, b[0], b[1])
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = st.commit()
	mi.material_override = mat
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)


## The pen bunker's land faces. The separate map keeps the hall inside its cliffs, so nobody ever saw its outer
## walls: 30 m of bare concrete. Here the coast road passes under them. A snow cap and a cornice on the roof, pour
## bands and buttresses on the walls, drifts at the foot, a ladder, a shut service door and its lamp. Drawn only,
## and hung in the shell's own visibility group so it streams out with the walls it dresses.
static func _bunker(harbour: Node3D, b: Dictionary) -> void:
	var host := harbour.get_node_or_null("StaticBatches/VisGroup_ALL")
	if host == null:
		return
	var hall: Array = b.hall   # [x0, z0, x1, z1]
	var wall: Array = b.wall
	var top := float(b.top_y)
	var eave := float(b.eave_y)
	var x0 := float(hall[0])
	var z0 := float(hall[1])
	var x1 := float(hall[2])
	var z1 := float(hall[3])
	# the bunker's own concrete: the smallest shell batch around the roof mass
	var own: Material = Mats.get_mat(str(b.bands.material))
	var probe := Vector3((x0 + x1) * 0.5, top - 1.0, (z0 + z1) * 0.5)
	var least := INF
	for child: Node in host.get_children():
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var box: AABB = mi.transform * mi.get_aabb()
		if box.has_point(probe) and box.get_volume() < least:
			least = box.get_volume()
			own = mi.material_override if mi.material_override != null else mi.mesh.surface_get_material(0)
	var solid: Array = []
	var bands: Array = []
	var snow: Array = []
	var steel: Array = []
	var door: Array = []
	var lamp: Array = []
	var walk: Array = []
	var lip := float(b.cornice.proud_m)
	var lip_y := top - float(b.cornice.height_m)
	var cap := float(b.snow_m)
	# roof: the snow, the cornice round the three land faces, the vents
	snow.append([Vector3(x0 - lip, top, z0), Vector3(x1 + lip, top + cap, z1 + lip)])
	snow.append([Vector3(wall[0], top, wall[1]), Vector3(wall[2], top + cap, wall[3])])
	solid.append([Vector3(x0 - lip, lip_y, z0), Vector3(x0, top, z1 + lip)])
	solid.append([Vector3(x1, lip_y, z0), Vector3(x1 + lip, top, z1 + lip)])
	solid.append([Vector3(x0, lip_y, z1), Vector3(x1, top, z1 + lip)])
	# wind-packed snow hangs over the cornice: the white line that says where the roof ends
	var rim := float(b.snow_rim_m)
	snow.append([Vector3(x0 - lip - rim, top - rim, z0), Vector3(x0 - lip + rim, top + cap + 0.1, z1 + lip + rim)])
	snow.append([Vector3(x1 + lip - rim, top - rim, z0), Vector3(x1 + lip + rim, top + cap + 0.1, z1 + lip + rim)])
	snow.append([Vector3(x0 - lip, top - rim, z1 + lip - rim), Vector3(x1 + lip, top + cap + 0.1, z1 + lip + rim)])
	# a ledge at the eave, where the walls end and the roof mass begins, with snow lying on it
	var ledge := float(b.ledge.proud_m)
	var ledge_y := eave - float(b.ledge.height_m)
	var lie := float(b.ledge.snow_m)
	solid.append([Vector3(x0 - ledge, ledge_y, z0), Vector3(x0, eave, z1 + ledge)])
	solid.append([Vector3(x1, ledge_y, z0), Vector3(x1 + ledge, eave, z1 + ledge)])
	solid.append([Vector3(x0, ledge_y, z1), Vector3(x1, eave, z1 + ledge)])
	snow.append([Vector3(x0 - ledge, eave, z0), Vector3(x0, eave + lie, z1 + ledge)])
	snow.append([Vector3(x1, eave, z0), Vector3(x1 + ledge, eave + lie, z1 + ledge)])
	snow.append([Vector3(x0, eave, z1), Vector3(x1, eave + lie, z1 + ledge)])
	for v: Array in b.vents:
		var half := float(b.vent.half_m)
		var high := float(b.vent.height_m)
		solid.append([Vector3(v[0] - half, top, v[1] - half), Vector3(v[0] + half, top + high, v[1] + half)])
		snow.append([Vector3(v[0] - half - 0.08, top + high, v[1] - half - 0.08), Vector3(v[0] + half + 0.08, top + high + cap, v[1] + half + 0.08)])
	# T-566: the roof as the ropeway's riders cross it. The slab's pour joints lie under the snow as low ridges, and a
	# duckboard walk with a handrail runs from the south edge to the quay face, beside the two towers.
	var roof: Dictionary = b.get("roof", {})
	if not roof.is_empty():
		var jw := float(roof.joint_w_m) * 0.5
		var jh := float(roof.joint_h_m)
		var jx := x0 + float(roof.joint_m)
		while jx < x1 - 2.0:
			snow.append([Vector3(jx - jw, top + cap - 0.02, z0 + 0.4), Vector3(jx + jw, top + cap + jh, z1 - 0.4)])
			jx += float(roof.joint_m)
		var jz := z0 + float(roof.joint_m)
		while jz < z1 - 2.0:
			snow.append([Vector3(x0 + 0.4, top + cap - 0.02, jz - jw), Vector3(x1 - 0.4, top + cap + jh * 0.8, jz + jw)])
			jz += float(roof.joint_m)
		var deck := top + cap + float(roof.walk.lift_m)
		var half := float(roof.walk.width_m) * 0.5
		for run: Array in roof.walk.runs:   # [x0, z0, x1, z1]: straight along X or along Z
			var a := Vector3(run[0], deck, run[1])
			var c := Vector3(run[2], deck, run[3])
			var along_x := absf(c.x - a.x) > absf(c.z - a.z)
			var grow := Vector3(0.0, 0.0, half) if along_x else Vector3(half, 0.0, 0.0)
			var lo := Vector3(minf(a.x, c.x), deck - 0.05, minf(a.z, c.z)) - grow
			var hi := Vector3(maxf(a.x, c.x), deck, maxf(a.z, c.z)) + grow
			walk.append([lo, hi])
			# the rail on the side away from the rope: posts and one bar
			var side := float(roof.walk.rail_side)
			var edge := grow * side
			var n := maxi(1, int(a.distance_to(c) / float(roof.walk.post_m)))
			for i: int in n + 1:
				var foot := a.lerp(c, float(i) / float(n)) + edge
				steel.append([foot - Vector3(0.025, 0.05, 0.025), foot + Vector3(0.025, 1.0, 0.025)])
			var bar_lo := Vector3(minf(a.x, c.x), deck + 0.96, minf(a.z, c.z)) + edge - Vector3(0.02, 0.0, 0.02)
			var bar_hi := Vector3(maxf(a.x, c.x), deck + 1.0, maxf(a.z, c.z)) + edge + Vector3(0.02, 0.0, 0.02)
			steel.append([bar_lo, bar_hi])
	# the wall's two wings past the hall stand on piers
	for side: Array in [[float(wall[0]), 1.0], [float(wall[2]), -1.0]]:
		var at := float(side[0])
		var to := at + float(side[1]) * float(b.pier_m)
		solid.append([Vector3(minf(at, to), -0.2, float(wall[1]) + 0.1), Vector3(maxf(at, to), float(b.wall_base_y), float(wall[3]) - 0.1)])
	# pour bands and buttresses
	var step := float(b.bands.step_m)
	var proud := float(b.bands.proud_m)
	var thick := float(b.bands.height_m)
	var y := step
	while y < lip_y - 0.5:
		bands.append([Vector3(x0 - proud, y, z0), Vector3(x0, y + thick, z1)])
		bands.append([Vector3(x1, y, z0), Vector3(x1 + proud, y + thick, z1)])
		if y > eave + 0.5:
			bands.append([Vector3(x0, y, z1), Vector3(x1, y + thick, z1 + proud)])
		y += step
	var bw := float(b.buttress.width_m) * 0.5
	var bp := float(b.buttress.proud_m)
	var count := maxi(2, int(round((z1 - z0) / float(b.buttress.step_m))) + 1)
	for i: int in count:
		var z := lerpf(z0 + bw, z1 - bw, float(i) / float(count - 1))
		solid.append([Vector3(x0 - bp, -0.2, z - bw), Vector3(x0, lip_y, z + bw)])
		solid.append([Vector3(x1, -0.2, z - bw), Vector3(x1 + bp, lip_y, z + bw)])
	count = maxi(2, int(round((x1 - x0) / float(b.buttress.south_step_m))) + 1)
	for i: int in count:
		var x := lerpf(x0 + bw, x1 - bw, float(i) / float(count - 1))
		solid.append([Vector3(x - bw, eave, z1), Vector3(x + bw, lip_y, z1 + bp)])
	# the ladder up the west face
	var lz := float(b.ladder.z)
	var lw := float(b.ladder.width_m) * 0.5
	var lx := x0 - float(b.ladder.off_m)
	for side: float in [-1.0, 1.0]:
		steel.append([Vector3(lx - 0.03, 0.0, lz + side * lw - 0.03), Vector3(lx + 0.03, top + 1.1, lz + side * lw + 0.03)])
	y = float(b.ladder.rung_m)
	while y < top + 0.9:
		steel.append([Vector3(lx - 0.02, y - 0.02, lz - lw), Vector3(lx + 0.02, y + 0.02, lz + lw)])
		y += float(b.ladder.rung_m)
	y = float(b.ladder.stay_m)
	while y < top:
		steel.append([Vector3(lx, y - 0.03, lz - lw - 0.05), Vector3(x0, y + 0.03, lz - lw + 0.01)])
		steel.append([Vector3(lx, y - 0.03, lz + lw - 0.01), Vector3(x0, y + 0.03, lz + lw + 0.05)])
		y += float(b.ladder.stay_m)
	# the service door, its hood and its lamp
	var dz := float(b.door.z)
	var dw := float(b.door.width_m) * 0.5
	var dh := float(b.door.height_m)
	door.append([Vector3(x0 - 0.09, -0.1, dz - dw), Vector3(x0, dh, dz + dw)])
	solid.append([Vector3(x0 - 0.22, -0.2, dz - dw - 0.3), Vector3(x0, dh + 0.25, dz - dw)])
	solid.append([Vector3(x0 - 0.22, -0.2, dz + dw), Vector3(x0, dh + 0.25, dz + dw + 0.3)])
	solid.append([Vector3(x0 - 0.95, dh + 0.25, dz - dw - 0.45), Vector3(x0, dh + 0.5, dz + dw + 0.45)])
	# bulkhead lamps along the wall the road passes: a glowing box and a small pool of light, no shadows
	var shore := harbour.get_node_or_null("Shore")
	var glow: Dictionary = b.lamps
	for z: float in glow.z:
		var at := Vector3(x0 - float(glow.off_m), float(glow.y), z)
		lamp.append([at - Vector3(0.12, 0.09, 0.12), at + Vector3(0.12, 0.09, 0.12)])
		steel.append([Vector3(at.x, at.y + 0.09, z - 0.03), Vector3(x0, at.y + 0.15, z + 0.03)])
		if shore == null:
			continue
		var pool := OmniLight3D.new()
		pool.name = "BunkerLamp%d" % int(round(z))
		pool.position = at + Vector3(-0.5, -0.2, 0.0)
		pool.light_color = Color(str(glow.color))
		pool.light_energy = glow.energy
		pool.omni_range = glow.range_m
		pool.shadow_enabled = false
		pool.distance_fade_enabled = true
		pool.distance_fade_begin = glow.fade_begin_m
		pool.distance_fade_length = glow.fade_m
		shore.add_child(pool)
	# T-566: what the bunker shows the churchyard and the ropeway, 100 to 200 m off. From there it was one dark box
	# with nothing on it. Lamps under the eave over the pen's curtain, damp runs under the cornice and the eave
	# ledge, the lift head on the roof with a lit slit toward the Inn and one toward the rope, an aerial with a red lamp.
	var far: Dictionary = b.get("far", {})
	var streaks: Array = []
	var beacon: Array = []
	var window: Array = []
	if not far.is_empty():
		var fl: Dictionary = far.lamps
		var hang := ledge_y - 0.06
		for x: float in fl.x:
			var at := Vector3(x, hang - 0.1, z1 + float(fl.off_m))
			lamp.append([at - Vector3(0.14, 0.09, 0.12), at + Vector3(0.14, 0.09, 0.12)])
			steel.append([Vector3(x - 0.03, hang, z1), Vector3(x + 0.03, hang + 0.06, at.z + 0.12)])
			_pool(shore, "BunkerFar%d" % int(round(x)), at + Vector3(0.0, -float(fl.drop_m), float(fl.out_m)), fl)
		var fc: Dictionary = far.face   # the quay face above its floods, beside the rope's way down to the quay
		for p: Array in fc.points:
			var at := Vector3(p[0], p[1], float(wall[1]) - float(fc.off_m))
			lamp.append([at - Vector3(0.14, 0.09, 0.12), at + Vector3(0.14, 0.09, 0.12)])
			steel.append([Vector3(at.x - 0.03, at.y + 0.09, at.z), Vector3(at.x + 0.03, at.y + 0.15, float(wall[1]))])
			_pool(shore, "BunkerFace%d_%d" % [int(round(at.x)), int(round(at.y))], at + Vector3(0.0, -float(fc.drop_m), -float(fc.out_m)), fc)
		var sk: Dictionary = far.streaks
		var pr := float(sk.proud_m)
		for face: Array in [[z0, z1, 0], [z0, z1, 1], [x0, x1, 2]]:   # west, east, toward the Inn
			var which := int(face[2])
			var s := float(face[0]) + 1.5
			while s < float(face[1]) - 1.5:
				var r1 := absf(sin(s * 12.9898 + float(which) * 78.233))
				var r2 := absf(sin(s * 4.1414 + float(which) * 9.17 + 1.3))
				var w := lerpf(float(sk.width_m[0]), float(sk.width_m[1]), r1) * 0.5
				var run := lerpf(float(sk.length_m[0]), float(sk.length_m[1]), r2)
				for from: float in ([lip_y] if which == 2 else [lip_y, ledge_y]):
					var lo := maxf(from - run, eave + 0.1 if from == lip_y else 0.3)
					match which:
						0: streaks.append([Vector3(x0 - pr, lo, s - w), Vector3(x0, from, s + w)])
						1: streaks.append([Vector3(x1, lo, s - w), Vector3(x1 + pr, from, s + w)])
						_: streaks.append([Vector3(s - w, lo, z1), Vector3(s + w, from, z1 + pr)])
				s += float(sk.step_m) * (0.6 + 0.8 * r2)
		var house: Dictionary = far.house
		var hr: Array = house.rect
		var hy := top + float(house.height_m)
		var slab := float(house.slab_m)
		solid.append([Vector3(hr[0], top, hr[1]), Vector3(hr[2], hy, hr[3])])
		solid.append([Vector3(hr[0] - 0.2, hy, hr[1] - 0.2), Vector3(hr[2] + 0.2, hy + slab, hr[3] + 0.2)])
		snow.append([Vector3(hr[0] - 0.2, hy + slab, hr[1] - 0.2), Vector3(hr[2] + 0.2, hy + slab + cap * 0.8, hr[3] + 0.2)])
		var slit: Dictionary = house.slit
		var sw := float(slit.width_m) * 0.5
		var sy := top + float(slit.y)
		var mx := (float(hr[0]) + float(hr[2])) * 0.5
		var mz := (float(hr[1]) + float(hr[3])) * 0.5
		window.append([Vector3(mx - sw, sy, float(hr[3])), Vector3(mx + sw, sy + float(slit.height_m), float(hr[3]) + 0.03)])
		window.append([Vector3(float(hr[2]), sy, mz - sw), Vector3(float(hr[2]) + 0.03, sy + float(slit.height_m), mz + sw)])
		var mast: Dictionary = far.mast
		var foot := Vector3(mast.at[0], hy + slab, mast.at[1])
		var tip := float(mast.height_m)
		var pole := float(mast.pole_m) * 0.5
		steel.append([foot - Vector3(pole, 0.0, pole), foot + Vector3(pole, tip, pole)])
		for yard: Array in mast.yards:   # [share of the height, half length]
			var yy := foot.y + tip * float(yard[0])
			steel.append([Vector3(foot.x - float(yard[1]), yy - 0.03, foot.z - 0.03), Vector3(foot.x + float(yard[1]), yy + 0.03, foot.z + 0.03)])
		var bulb := float(mast.lamp_m) * 0.5
		beacon.append([foot + Vector3(-bulb, tip, -bulb), foot + Vector3(bulb, tip + bulb * 2.0, bulb)])
		_boxes(host, "BunkerStreaks", streaks, Mats.get_mat(str(sk.material)), false)
		_boxes(host, "BunkerWindow", window, Mats.get_mat(str(slit.material)), false)
		_boxes(host, "BunkerBeacon", beacon, Mats.get_mat(str(mast.lamp)), false)
	_boxes(host, "BunkerConcrete", solid, own, true)
	_boxes(host, "BunkerBands", bands, Mats.get_mat(str(b.bands.material)), false)
	_boxes(host, "BunkerSnow", snow, Mats.get_mat("snow"), false)
	_boxes(host, "BunkerLadder", steel, Mats.get_mat("steel"), false)
	if not walk.is_empty():
		_boxes(host, "BunkerRoofWalk", walk, Mats.get_mat(str(b.roof.walk.material)), false)
	_boxes(host, "BunkerDoor", door, Mats.get_mat(str(b.door.material)), false)
	_boxes(host, "BunkerLamp", lamp, Mats.get_mat(str(b.door.lamp)), false)
	_drifts(host, b, x0, x1, z0, z1)


## A lamp's pool on the bunker: a small light with no shadows that fades out with distance. `c`: {color, energy,
## range_m, fade_begin_m, fade_m}.
static func _pool(shore: Node, label: String, at: Vector3, c: Dictionary) -> void:
	if shore == null:
		return
	var pool := OmniLight3D.new()
	pool.name = label
	pool.position = at
	pool.light_color = Color(str(c.color))
	pool.light_energy = c.energy
	pool.omni_range = c.range_m
	pool.shadow_enabled = false
	pool.distance_fade_enabled = true
	pool.distance_fade_begin = c.fade_begin_m
	pool.distance_fade_length = c.fade_m
	shore.add_child(pool)


## Wind-packed snow against the foot of the two long walls: a wedge whose height wanders along the wall.
static func _drifts(host: Node, b: Dictionary, x0: float, x1: float, z0: float, z1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts := maxi(2, int(round((z1 - z0) / float(b.drift.step_m))))
	for side: Array in [[x0, -1.0], [x1, 1.0]]:
		var wx := float(side[0])
		var out := float(side[1])
		var last_top := Vector3.ZERO
		var last_toe := Vector3.ZERO
		for k: int in parts + 1:
			var z := lerpf(z0, z1, float(k) / float(parts))
			var swell := 0.45 + 0.55 * absf(sin(float(k) * 1.7 + wx))
			var crest := Vector3(wx, float(b.drift.base_y) + float(b.drift.height_m) * swell, z)
			var toe := Vector3(wx + out * float(b.drift.out_m) * (0.6 + 0.4 * swell), float(b.drift.base_y), z)
			if k > 0:
				_face(st, [last_top, crest, toe, last_toe], Vector3(out, 1.0, 0.0))
			else:
				_face(st, [crest, toe, Vector3(wx, float(b.drift.base_y), z)], Vector3.FORWARD)
			if k == parts:
				_face(st, [crest, toe, Vector3(wx, float(b.drift.base_y), z)], Vector3.BACK)
			last_top = crest
			last_toe = toe
	var mi := MeshInstance3D.new()
	mi.name = "BunkerDrifts"
	mi.mesh = st.commit()
	mi.material_override = Mats.get_mat("snow")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(mi)


static func _block(host: Node3D, label: String, at: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = label
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = at
	host.add_child(mi)


## Only coordinates consumed in world space move, on a private copy (GLData's cached definition, the scripted
## durations, the item ids and the separate map's playthrough stay as they are).
static func quest(def: Dictionary, links: Dictionary) -> Dictionary:
	if not str(def.get("id", "")).begins_with(QUEST_PREFIX):
		return def
	var row := World.by_id(links, "harbour")
	if row.is_empty():
		return def
	var result := def.duplicate(true)
	var at: Vector3 = row.origin
	for step: Dictionary in result.get("steps", []):
		var params: Dictionary = step.get("params", {})
		for key: String in ["near", "center", "at", "pos", "position"]:
			if params.get(key) is Array and (params[key] as Array).size() >= 3:
				shift(params[key], at)
		for key: String in ["points", "feed_points"]:
			for point: Variant in params.get(key, []):
				if point is Array and (point as Array).size() >= 3:
					shift(point, at)
	_summons(result, at)
	return result


## Every `summon_boss: [id, x, y, z]` action, wherever the quest keeps it (a step's on_start, a timeline).
static func _summons(node: Variant, at: Vector3) -> void:
	if node is Dictionary:
		for key: Variant in node:
			var value: Variant = node[key]
			if str(key) == "summon_boss" and value is Array and (value as Array).size() >= 4:
				shift(value, at, 1)
			else:
				_summons(value, at)
	elif node is Array:
		for item: Variant in node:
			_summons(item, at)


static func shift(point: Array, at: Vector3, index: int = 0) -> void:
	for axis: int in 3:
		point[index + axis] = float(point[index + axis]) + at[axis]
