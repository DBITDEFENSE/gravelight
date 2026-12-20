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


static func _quad(host: Node3D, label: String, p: Array, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(p[i].x, p[i].z))
		st.add_vertex(p[i])
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = st.commit()
	mi.material_override = mat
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
