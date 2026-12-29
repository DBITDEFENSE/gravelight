class_name TownGround
extends Node3D
## T-606 (the owner, 29 December: "I don't like the locations of the town, I wanted more area between the fence and the
## train station and the town to be there"): 64 m of new ground south of the Inn's old edge. The edge between the
## grounds and the Carters' road is taken down, its fence, its two spawn lanes and what stood behind it move out, and
## the station and its line stand at the far side (front_express.json, station_square.json). The map's scene and its
## baked walk mesh are not touched: the old edge is taken out of a match-local copy, and the new ground is a walk mesh
## of its own that joins it edge to edge.

const Site := preload("res://gravelight/world/transit_site.gd")
const Cuts := preload("res://gravelight/world/rocket/surface_damage.gd")
## The new play ground: x, z of its corner and its size. Its north side is the old edge.
const AREA := Rect2(-20.0, 64.0, 53.8, 64.0)
## The level ground under and round it (the landscape leaves it out: LandscapeTerrain.DEFAULT_ANNEX, on its 5 m lattice).
const ANNEX := Rect2(-45.0, 75.0, 80.0, 70.0)
const CLEARED := Rect2(-22.5, 62.5, 59.0, 74.0)   # no tree stands here (the new ground, the station, the track)
## How far the old edge's two spawn lanes move: [old x, new x]; both 64 m south. The first comes up the crossroads' road.
const LANES: Array = [[2.0, -10.75], [24.0, 29.5]]
const SOUTH: float = 64.0
const EDGE_Z: float = 64.25
const SEAM_Z: float = 62.25      # the walk meshes meet here, just inside the old edge
const NAV_Y: float = 0.3
const TILE: float = 4.0


## Before the fences are dressed (fence_detail.gd): the old south edge's own come away.
static func clear(root: Node3D) -> void:
	var grounds: Node = root.get_node_or_null("Dressing/Grounds")
	if grounds != null:
		for n: Node in grounds.get_children():
			if n is BakedMultiMesh and not (n as BakedMultiMesh).transforms.is_empty():
				var b: BakedMultiMesh = n
				var on_edge: bool = true
				for t: Transform3D in b.transforms:
					var p: Vector3 = b.transform * t.origin
					on_edge = on_edge and p.z > 63.3 and p.z < 64.8 and p.x < AREA.end.x + 0.6
				if on_edge:
					b.hide()
					b.transforms = []
			elif n is Node3D and _behind((n as Node3D).position):
				(n as Node3D).hide()
	var road: Node = root.get_node_or_null("Dressing/CartersRoad")
	if road != null:
		for n: Node in road.get_children():
			if n is Node3D and _behind((n as Node3D).position):
				(n as Node3D).hide()
	for n: Node in root.find_children("*", "NatureRows", true, false):
		_fell(n as NatureRows)
	var geo: Node = root.get_node("Navigation/Geometry")
	for n: Node in geo.get_children():
		var body: StaticBody3D = n as StaticBody3D
		if body == null or body.position.x > AREA.end.x or body.position.z < 62.6 or body.position.z > 64.6:
			continue
		if body.collision_layer & (1 << 10) == 0:   # the fence's own shapes and the barrier across the road
			body.collision_layer = 0
			body.hide()


## The tree line that stood just beyond the old edge: what grows where the town and its line stand now is gone.
static func _fell(rows: NatureRows) -> void:
	for n: Node in rows.get_children():
		var mmi: MultiMeshInstance3D = n as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var keep: Array[Transform3D] = []
		for i: int in mmi.multimesh.instance_count:
			var xf: Transform3D = mmi.multimesh.get_instance_transform(i)
			var at: Vector3 = mmi.global_transform * xf.origin
			if not CLEARED.has_point(Vector2(at.x, at.z)):
				keep.append(xf)
		if keep.size() == mmi.multimesh.instance_count:
			continue
		mmi.visible = not keep.is_empty()
		mmi.multimesh.instance_count = keep.size()
		for i: int in keep.size():
			mmi.multimesh.set_instance_transform(i, keep[i])


static func _behind(p: Vector3) -> bool:
	return p.x > AREA.position.x - 1.0 and p.x < AREA.end.x and p.z > 62.6 and p.z < 76.0


static func build(root: MapRoot) -> TownGround:
	var g: TownGround = TownGround.new()
	g.name = "TownGround"
	root.add_child(g)
	g._open_edge(root)
	g._cut_batches(root)
	g._move_lanes(root)
	g._take_down_lamps(root)
	g._lay()
	g._walk(root)
	g._walls()
	return g


## The invisible wall along the old edge: what stood west of the Carters' road goes, the rest keeps its place.
func _open_edge(root: Node3D) -> void:
	var hosts: Array[Node] = [root.get_node("Navigation/Geometry")]
	if root.has_node("FrontRoad"):
		hosts.append(root.get_node("FrontRoad"))
	for host: Node in hosts:
		for n: Node in host.get_children():
			var wall: StaticBody3D = n as StaticBody3D
			if wall == null or wall.collision_layer != 1 << 10 or absf(wall.position.z - EDGE_Z) > 0.3 or absf(wall.rotation.y) > 0.01:
				continue
			for c: Node in wall.get_children():
				var cs: CollisionShape3D = c as CollisionShape3D
				if cs == null or cs.disabled or not cs.shape is BoxShape3D:
					continue
				var size: Vector3 = (cs.shape as BoxShape3D).size
				var x0: float = wall.position.x + cs.position.x - size.x * 0.5
				var x1: float = wall.position.x + cs.position.x + size.x * 0.5
				if size.x < 1.0 or x0 > AREA.end.x - 0.1:
					continue
				cs.disabled = true
				if x1 > AREA.end.x + 0.3:
					_edge(Vector2(AREA.end.x, EDGE_Z), Vector2(x1, EDGE_Z))


## What the generator merged into the map's static meshes behind the old edge (trees, drifts, the road's barrier).
func _cut_batches(root: Node3D) -> void:
	var batches: Node = root.get_node_or_null("StaticBatches")
	if batches == null:
		return
	var holes: Array[AABB] = [AABB(Vector3(AREA.position.x + 0.4, 0.03, 63.2), Vector3(AREA.size.x - 0.9, 24.0, 1.6)),
		AABB(Vector3(AREA.position.x - 1.0, 0.004, 64.8), Vector3(AREA.size.x + 0.4, 24.0, 10.4)), AABB(Vector3(-13.6, 0.03, 62.3), Vector3(5.8, 2.6, 1.4)),
		AABB(Vector3(13.0, 0.001, 61.3), Vector3(14.0, 0.6, 2.6))]   # (the last: a drift that leaned on the old fence, T-609)
	for n: Node in batches.get_children():
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var box: AABB = mi.transform * mi.get_aabb()
		var arrays: Array = []
		var cut: bool = false
		for hole: AABB in holes:
			if not box.intersects(hole):
				continue
			if arrays.is_empty():
				arrays = mi.mesh.surface_get_arrays(0)
			cut = Cuts.cut_triangles(arrays, mi.transform, hole) or cut
		if not cut:
			continue
		if arrays[Mesh.ARRAY_INDEX] == null or (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			mi.hide()
			continue
		var kept: ArrayMesh = ArrayMesh.new()
		kept.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		kept.surface_set_material(0, mi.mesh.surface_get_material(0))
		mi.mesh = kept


## The two spawn lanes of the old edge, with their gates (shut to players only) and their zones.
func _move_lanes(root: Node3D) -> void:
	for l: Array in LANES:
		var by: Vector3 = Vector3(float(l[1]) - float(l[0]), 0, SOUTH)
		for path: String in ["Gameplay", "EdgeGates"]:
			for n: Node in root.get_node(path).get_children():
				var at: Node3D = n as Node3D
				if at != null and absf(at.position.x - float(l[0])) < 0.3 and at.position.z > 64.0 and at.position.z < 72.0 and at.position.y > -1.0 and (at is ZombieSpawn or at is ZoneVolume or at is StaticBody3D):
					at.position += by


## T-609: the runway's approach lamps whose poles stood where the town's ground is now (one hung in the air there).
func _take_down_lamps(root: Node3D) -> void:
	var field: Node = root.get_node_or_null("AirfieldLights")
	if field == null:
		return
	for n: Node in field.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi: MultiMeshInstance3D = n as MultiMeshInstance3D
		if mmi.multimesh == null:
			continue
		for i: int in mmi.multimesh.instance_count:
			var xf: Transform3D = mmi.multimesh.get_instance_transform(i)
			var at: Vector3 = mmi.global_transform * xf.origin
			if AREA.has_point(Vector2(at.x, at.z)):
				mmi.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), xf.origin + Vector3.DOWN * 20.0))


func _edge(a: Vector2, b: Vector2) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1 << 10
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(maxf(absf(b.x - a.x), 0.4), 6.5, maxf(absf(b.y - a.y), 0.4))
	cs.shape = box
	body.add_child(cs)
	body.position = Vector3((a.x + b.x) * 0.5, 2.75, (a.y + b.y) * 0.5)
	add_child(body)


## The ground itself: level, snowed over; trodden streets; the ruts of the crossroads' road.
func _lay() -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Ground"
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(ANNEX.size.x, 0.5, ANNEX.size.y)
	cs.shape = box
	body.add_child(cs)
	body.position = Vector3(ANNEX.get_center().x, -0.25, ANNEX.get_center().y)
	add_child(body)
	var g: Node3D = Props.group(self, "Snow", Vector3.ZERO)
	var slab: MeshInstance3D = Props.block(g, Vector3(ANNEX.position.x, -0.5, ANNEX.position.y), Vector3(ANNEX.end.x, 0.0, ANNEX.end.y), "snow", false)
	slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for s: Array in [[-13.3, 62.0, -8.2, 136.0], [1.8, 92.4, 24.6, 116.2], [12.2, 61.2, 17.8, 92.4], [15.9, 49.0, 20.1, 61.2], [-8.2, 107.2, 1.8, 109.0], [24.6, 98.4, 33.0, 103.6], [-0.4, 116.2, 28.0, 120.6]]:
		Props.block(g, Vector3(float(s[0]), -0.1, float(s[1])), Vector3(float(s[2]), 0.012, float(s[3])), "snow_trodden", false)
	for x: float in [-11.75, -9.75]:
		Props.block(g, Vector3(x - 0.14, -0.1, 62.0), Vector3(x + 0.14, 0.02, 136.0), "dirt", false)
	Props.settle(g)
	Props.bake(g)
	var zone: ZoneVolume = ZoneVolume.new()
	zone.zone_id = &"GROUNDS"
	zone.roam = true
	zone.position = Vector3(AREA.get_center().x, 0, AREA.get_center().y)
	zone.size = Vector3(AREA.size.x, 8.0, AREA.size.y + 1.0)
	add_child(zone)


## The walk mesh: the old edge comes out of the Inn's own (and of the one that takes its place when the breach opens)
## and the new ground goes in along SEAM_Z, point for point, so the two are one mesh. TransitSite.finish cuts the
## town's walls out of it. Match-local copies: the baked resource is never altered.
func _walk(root: Node3D) -> void:
	var x0: float = AREA.position.x + 0.75
	var x1: float = 33.25
	var hole: PackedVector2Array = PackedVector2Array([Vector2(x1, 72.0), Vector2(x0 - 1.0, 72.0), Vector2(x0 - 1.0, SEAM_Z), Vector2(x1, SEAM_Z)])
	var south: float = AREA.end.y - 0.5
	for path: String in ["Navigation", "NavigationBreachOpen"]:
		var region: NavigationRegion3D = root.get_node_or_null(path) as NavigationRegion3D
		if region == null or region.navigation_mesh == null:
			continue
		var mesh: NavigationMesh = region.navigation_mesh
		var polys: Array = []
		for i: int in mesh.get_polygon_count():
			polys.append(mesh.get_polygon(i))
		var cut: Dictionary = FlakLine.cut_polys(mesh.get_vertices(), polys, hole, NAV_Y, 0.8)
		var tidy: Dictionary = Site.weld(region.global_transform, cut.verts, cut.polys, [Rect2(x0 - 1.0, SEAM_Z, x1 - x0 + 1.0, 72.0 - SEAM_Z)] as Array[Rect2], 0.25, 0.07)
		var verts: PackedVector3Array = tidy.verts
		polys = tidy.polys
		# the seam: every point the old mesh has on it, west to east
		var on: Dictionary = {}
		for poly: PackedInt32Array in polys:
			for id: int in poly:
				var v: Vector3 = verts[id]
				if absf(v.z - SEAM_Z) < 0.01 and absf(v.y - NAV_Y) < 0.3 and v.x > x0 - 0.3 and v.x < x1 + 0.3:
					on[snappedf(v.x, 0.01)] = id
		var xs: Array = on.keys()
		xs.sort()
		var band: PackedInt32Array = PackedInt32Array()
		for x: float in xs:
			band.append(on[x])
		var cols: Array = [x0]
		for l: Array in LANES:
			cols.append(float(l[1]) - 1.5)
			cols.append(float(l[1]) + 1.5)
		cols.append(x1)
		cols = _tiles(cols)
		var zs: Array = _tiles([SEAM_Z + 0.75, south])   # (nothing may stand on the first 0.75 m: a cut there drops the seam's points)
		zs.append(south + 7.5)
		var rows: Array[PackedInt32Array] = []
		for z: float in zs:
			var row: PackedInt32Array = PackedInt32Array()
			for x: float in cols:
				row.append(verts.size())
				verts.append(Vector3(x, NAV_Y, z))
			rows.append(row)
		for i: int in range(cols.size() - 1, -1, -1):
			band.append(rows[0][i])
		polys.append(band)
		for i: int in cols.size() - 1:
			for j: int in rows.size() - 1:
				if j < rows.size() - 2 or LANES.any(func(l: Array) -> bool: return absf(float(l[1]) - (float(cols[i]) + float(cols[i + 1])) * 0.5) < 1.5):   # (past the edge only the lanes go on)
					polys.append(PackedInt32Array([rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]]))
		var edited: NavigationMesh = mesh.duplicate() as NavigationMesh
		edited.clear_polygons()
		edited.set_vertices(verts)
		for p: PackedInt32Array in polys:
			edited.add_polygon(p)
		region.navigation_mesh = edited


## The lines `at` with more between them, none further than TILE from the next, on the navigation server's lattice:
## walls cut out of one great tile leave long slivers, out of small ones they do not.
static func _tiles(at: Array) -> Array:
	var out: Array = [at[0]]
	for i: int in range(1, at.size()):
		var n: int = ceili((float(at[i]) - float(at[i - 1])) / TILE)
		for k: int in range(1, n):
			out.append(snappedf(lerpf(float(at[i - 1]), float(at[i]), float(k) / float(n)), 0.25))
		out.append(at[i])
	return out


## The new edge: a rail fence with the lanes left open (their gates stop a player), and the wall nobody sees.
func _walls() -> void:
	var g: Node3D = Props.group(self, "Fence", Vector3.ZERO)
	var a: Rect2 = AREA
	_edge(Vector2(a.position.x - 0.25, a.position.y), Vector2(a.position.x - 0.25, a.end.y + 0.4))
	_edge(Vector2(a.end.x, a.position.y), Vector2(a.end.x, a.end.y + 0.4))
	Props.fence(g, Vector3(a.position.x, 0, a.position.y), Vector3(a.position.x, 0, a.end.y), 641)
	Props.fence(g, Vector3(a.end.x - 0.1, 0, a.position.y + 7.0), Vector3(a.end.x - 0.1, 0, a.end.y), 642)
	var from: float = a.position.x
	for l: Array in LANES + [[0.0, a.end.x + 1.6]]:
		var to: float = float(l[1]) - 1.6
		_edge(Vector2(from, a.end.y + 0.25), Vector2(to, a.end.y + 0.25))
		Props.fence(g, Vector3(from, 0, a.end.y), Vector3(to, 0, a.end.y), 650 + int(to))
		from = to + 3.2
