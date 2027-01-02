extends RefCounted
## Mount the authored mine as a district. Keep the node hierarchy (including local
## NodePaths for spawns, traps and doors), but let only the Inn own the match.
## Called during the Inn's _enter_tree, before the district can touch GameState.

static func mount(root: Node3D, cfg: Dictionary) -> Node3D:
	var packed := load(str(cfg["valley_scene"])) as PackedScene
	if packed == null:
		return null
	var valley := packed.instantiate() as Node3D
	var id: StringName = valley.get("map_id")
	var bits: Dictionary = valley.get("nav_zone_bits").duplicate()
	var adj: Dictionary = valley.get("zone_adjacency").duplicate(true)
	var files: PackedStringArray = root.get("quest_files")
	files = files.duplicate()
	files.append_array(valley.get("quest_files"))
	root.set("quest_files", files)
	valley.set_script(null)
	valley.name = "Kaltenbrunn"
	valley.position = ClimbLink._v3(cfg["valley_origin"])
	# Keep the cable car and siren, but skip the second sky and terrain.
	(valley.get_node("Landscape") as KaltenLandscape).district_only = true
	preload("res://gravelight/world/front_air.gd").read(valley, str(id), "valley")   # T-566: before its WorldEnvironment goes
	for path: String in ["WorldEnvironment", "Moon", "PostFx",
			"Gameplay/InnOpening", "Gameplay/InnSurvivors",
			"Gameplay/PlayerSpawn1", "Gameplay/PlayerSpawn2", "Gameplay/PlayerSpawn3", "Gameplay/PlayerSpawn4"]:
		var duplicate := valley.get_node_or_null(path)
		if duplicate != null:
			duplicate.free()
	if cfg.has("road"):
		_clear_road(root, cfg)
	_navigation(root, valley, bits, adj)
	_travel(valley, id, bits)
	_objects(root, valley, cfg)
	StoryProp.spawn_all(valley, "1")
	_share_power(root, valley)
	root.add_child(valley)
	return valley


static func _rows(node: Node, out: Array[NatureRows]) -> void:
	for child: Node in node.get_children():
		if child is NatureRows:
			out.append(child as NatureRows)
		_rows(child, out)


## The packed tree rows build before Landscape._ready. Trim their authored
## transform lists on this instance only. No reseeding or mutation of the scene.
static func _clear_road(root: Node3D, cfg: Dictionary) -> void:
	var cut := LandscapeTerrain.FrontRelief.new(cfg, GLData.load_json("res://data/gravelight/front_landscape.json"))
	var by_road: Array[Node] = []
	for path: String in ["Dressing/Grounds/EdgeTrees", "Dressing/RocketSite/RocketForest"]:
		by_road.append(root.get_node_or_null(path))
	# T-584: every packed row of the Inn's (the airfield's forest too) leaves the Express's line clear; the two
	# beside the road leave the road clear as well, as before
	var all_rows: Array[NatureRows] = []
	_rows(root, all_rows)
	for trees: NatureRows in all_rows:
		var at := trees.transform   # (the rows sit at the map's origin; a row that does not is still measured where it is)
		for key: String in NatureRows.MODELS:
			var kept: Array[Transform3D] = []
			for xf: Transform3D in trees.get(key):
				var here := at * xf.origin
				if (trees in by_road and cut.by_road(here)) or cut.on_track(here):
					continue
				kept.append(xf)
			trees.set(key, kept)


## Two isolated quads in the valley bake win closest-point queries for the
## cylinders. The first is inside the solid gatehouse and the second on top
## of the nursery dresser. Coordinates are local to the authored district.
const BLOCKED_SURFACES := {
	&"Nav_A_MINEHEAD_0": AABB(Vector3(4, 0.45, 4), Vector3(8, 0.1, 6)),
	&"Nav_H_LAB_8": AABB(Vector3(99, -10.55, 86), Vector3(2.5, 0.1, 1.6)),
}


static func _remove_island(region: NavigationRegion3D, box: AABB) -> void:
	var mesh := region.navigation_mesh
	var verts := mesh.get_vertices()
	var keep: Array[PackedInt32Array] = []
	var island := {}
	for i in mesh.get_polygon_count():
		var poly := mesh.get_polygon(i)
		var inside := poly.size() == 3
		for id in poly:
			if not box.has_point(verts[id]):
				inside = false
				break
		if inside:
			for id in poly:
				island[id] = true
		else:
			keep.append(poly)
	# Refuse to cut a rebaked walkway or a connected platform.
	if mesh.get_polygon_count() - keep.size() != 2 or island.size() != 4:
		return
	for poly in keep:
		for id in poly:
			if island.has(id):
				return
	var copy := mesh.duplicate() as NavigationMesh
	copy.clear_polygons()
	for poly in keep:
		copy.add_polygon(poly)
	region.navigation_mesh = copy


static func _navigation(root: Node3D, valley: Node3D, bits: Dictionary, adj: Dictionary) -> void:
	# The Inn uses layers 1 (walk) and 17 (climb). Move the ten valley pairs
	# over one place including ALL door links, so a locked door stays locked.
	for zone: Variant in bits:
		bits[zone] = int(bits[zone]) + 1
	for node: Node in valley.get_node("Navigation").get_children():
		if node is NavigationRegion3D:
			if BLOCKED_SURFACES.has(node.name):
				_remove_island(node, BLOCKED_SURFACES[node.name])
			(node as NavigationRegion3D).navigation_layers <<= 1
		elif node is NavigationLink3D:
			(node as NavigationLink3D).navigation_layers <<= 1
	root.set("nav_zone_bits", bits)
	root.set("nav_always_bits", [1, 1 + ClimbLink.CLIMB_OFFSET])

	# The Inn previously had no adjacency filter. Preserve that within its
	# borders, including the runtime Deep, without spawning across the valley.
	var inn: Array[StringName] = [&"GROUNDS", &"GALLERIES", &"WORKINGS", &"BOTTOM"]
	inn.append_array(HollowTheater.ZONES)
	for node: Node in root.get_node("Gameplay").get_children():
		if node is ZoneVolume or node is ZombieSpawn:
			var zone: StringName = node.get("zone_id")
			if zone != &"" and not inn.has(zone):
				inn.append(zone)
	for zone: StringName in inn:
		adj[zone] = inn.duplicate()
	adj[&"GROUNDS"].append(&"SWITCH")
	# MINE_GATE is an unlock, not a spatial zone.
	adj[&"SWITCH"] = [&"GROUNDS", &"A_MINEHEAD"]
	adj[&"A_MINEHEAD"].append("SWITCH")
	root.set("zone_adjacency", adj)


static func _travel(valley: Node3D, id: StringName, bits: Dictionary) -> void:
	# Node origins and NavigationLink endpoints inherit the district transform.
	# Rider destinations, hitch points and the line a climber hugs are world data.
	var at := valley.position
	var flat := Vector2(at.x, at.z)
	for link: NavigationLink3D in ClimbLink.spawn_all(valley, id, bits):
		if link.has_meta(ClimbLink.LINE):
			var line: Vector2 = link.get_meta(ClimbLink.LINE)
			link.set_meta(ClimbLink.LINE, line + flat)
	for ladder: LadderClimb in LadderClimb.spawn_all(valley, id):
		ladder.to_pos += at
		if ladder.line.is_finite():
			ladder.line += flat
		if is_finite(ladder.rung0):
			ladder.rung0 += at.y
	for zip: ZipLine in ZipLine.spawn_all(valley, id):
		zip.end_pos += at
		zip.to_pos += at
	WallBuy.spawn_all(valley, id)   # (T-628)
	for horse: Horse in Horse.spawn_all(valley, id):
		horse.home_pos += at
		horse.rail_pos += at


## A single power flag disables both switches. Each possible first lever must
## run the other circuit after its own, or half the map stays dark forever.
static func _share_power(root: Node3D, valley: Node3D) -> void:
	var cellar := root.get_node_or_null("Gameplay/Kellerschalter") as PowerSwitch
	var generator := valley.get_node("Gameplay/Hauptschalter") as PowerSwitch
	if cellar != null:
		var inn_order := cellar.zone_order.duplicate()
		cellar.zone_order = inn_order + generator.zone_order
		generator.zone_order = generator.zone_order + inn_order


static func _objects(root: Node3D, valley: Node3D, cfg: Dictionary) -> void:
	var first := 0
	for node: Node in root.get_node("Gameplay").get_children():
		if node is MysteryCrate:
			first = maxi(first, (node as MysteryCrate).spot_index + 1)
		elif node is Crucible:
			(node as Crucible).requiem = false
	var spots: Array[PerkSpot] = []
	var machines: Array[PerkMachine] = []
	var extra: Array[Rect2] = root.get("drop_extra").duplicate()
	if cfg.has("road_rect"):
		var rr: Array = cfg.road_rect
		extra.append(Rect2(rr[0], rr[1], rr[2], rr[3]))
	for node: Node in valley.get_node("Gameplay").get_children():
		if node is MysteryCrate:
			var crate := node as MysteryCrate
			crate.spot_index += first
			for i: int in crate.drummer_route.size():
				crate.drummer_route[i] += valley.position
		elif node is ZoneVolume:
			var volume := node as ZoneVolume
			var corner := valley.position + volume.position - volume.size * 0.5
			extra.append(Rect2(corner.x, corner.z, volume.size.x, volume.size.z))
		elif node is PerkSpot:
			node.add_to_group(&"front_valley_perks")
			spots.append(node)
		elif node is PerkMachine:
			node.add_to_group(&"front_valley_perks")
			machines.append(node)
	root.set("drop_extra", extra)
	# Keep the baked deal including the three standalone cabinets. Occupied
	# flush-wall spots may have a small depth offset. Never fill them with crates.
	for spot: PerkSpot in spots:
		for machine: PerkMachine in machines:
			if spot.position.distance_squared_to(machine.position) < 0.5 * 0.5:
				spot.set_machine(machine)
				break

	# SnowFootprints writes world transforms into a MultiMesh. Share the Inn's
	# sampler instead of scanning every walker twice or translating prints twice.
	var snow := root.get_node_or_null("SnowFootprints") as SnowFootprints
	var local := valley.get_node_or_null("Reactive/SnowFootprints") as SnowFootprints
	if snow != null and local != null:
		snow.areas = snow.areas.duplicate()
		snow.holes = snow.holes.duplicate()
		for box: AABB in local.areas:
			snow.areas.append(AABB(box.position + valley.position, box.size))
		for box: AABB in local.holes:
			snow.holes.append(AABB(box.position + valley.position, box.size))
		local.free()


## Only coordinates consumed in world space move. Keep GLData's cached definitions,
## scripted durations, item ids and every classic playthrough untouched.
static func quest(def: Dictionary, cfg: Dictionary) -> Dictionary:
	if not str(def.get("id", "")).begins_with("map01_"):
		return def
	var result := def.duplicate(true)
	var at := ClimbLink._v3(cfg["valley_origin"])
	for step: Dictionary in result.get("steps", []):
		# Shard delivery and the final holdout take place in the Core Vault.
		var task: Dictionary = step.get("bot_task", {})
		for key: String in ["target", "deliver"]:
			var spec: Variant = task.get(key)
			if spec is Dictionary and spec.get("class") == "Crucible":
				spec["where"] = {"requiem": true}
		var params: Dictionary = step.get("params", {})
		# The original ending expects a map-local Heart and a fixed rail yard.
		# Swap just the presentation adapter in this private runtime copy.
		if params.get("runner", "") == "res://gravelight/world/requiem_ending.gd":
			params.runner = "res://gravelight/world/front_ending.gd"
		for key: String in ["near", "center"]:
			if params.has(key):
				_shift(params[key], at)
		for key: String in ["points", "feed_points"]:
			for point: Array in params.get(key, []):
				_shift(point, at)
		var timeline: Dictionary = params.get("timeline", {})
		for actions: Array in timeline.values():
			for action: Dictionary in actions:
				if action.has("summon_boss"):
					_shift(action["summon_boss"], at, 1)
	return result


## The encounter director and Paul's actor both read the same canonical block.
## They need identical world-space coordinates, including both vault corners.
static func paul(block: Dictionary, links: Dictionary) -> Dictionary:
	if links.is_empty():
		return block
	var result := block.duplicate(true)
	var at := ClimbLink._v3(links.valley_origin)
	for key: String in ["headframe", "lift_top", "lift_bottom", "wait_point", "vault_box"]:
		_shift(result.arena[key], at)
	_shift(result.arena.vault_box, at, 3)
	_shift(result.arrival.radio_room_door, at)
	return result


static func _shift(point: Array, at: Vector3, index: int = 0) -> void:
	for axis: int in 3:
		point[index + axis] = float(point[index + axis]) + at[axis]
